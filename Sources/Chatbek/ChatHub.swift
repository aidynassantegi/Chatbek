import Foundation

/// Окно с чатом, которому интересны события двигателя. Каждое окно само решает, касается ли его событие.
@MainActor
protocol ChatHubObserver: AnyObject {
    func hub(didStream chunk: String, in chat: URL)
    func hub(didFinish chat: URL, outcome: ChatOutcome)
    func hub(didRename chat: URL, to renamed: URL)
    func hub(didDelete chat: URL)
    /// Изменился список чатов: новый чат, новое сообщение (порядок), удаление.
    func hubChatsChanged()
}

/// Общий двигатель всех окон: отправка вопросов, стриминг ответов, названия чатов, удаление.
/// Если один чат открыт в главном и мини-окне, ответ печатается в обоих.
@MainActor
final class ChatHub {
    let store: ChatStore
    let providers: ProviderStore
    static let autoTitleKey = "autoTitle"

    /// Ответы, которые ещё печатаются. Можно уйти в другой чат, ответ допишется в свою папку.
    private var runners: [URL: ChatEngine] = [:]
    private var partialAnswers: [URL: String] = [:]
    /// Названия, придуманные, пока в чате ещё печатался ответ: применим, когда он закончится.
    private var pendingTitles: [URL: String] = [:]
    /// Запросы за названиями держим здесь, пока не закончатся.
    private var titleEngines: [ObjectIdentifier: ChatEngine] = [:]
    private var observers: [WeakObserver] = []

    private struct WeakObserver { weak var value: ChatHubObserver? }

    init(store: ChatStore, providers: ProviderStore) {
        self.store = store
        self.providers = providers
    }

    func addObserver(_ observer: ChatHubObserver) {
        observers.append(WeakObserver(value: observer))
    }

    private func notify(_ body: (ChatHubObserver) -> Void) {
        observers.compactMap(\.value).forEach(body)
    }

    func isRunning(_ chat: URL?) -> Bool { chat.map { runners[$0] != nil } ?? false }
    func partialAnswer(_ chat: URL) -> String? { partialAnswers[chat] }

    func stop(_ chat: URL?) {
        if let chat { runners[chat]?.stop() }
    }

    func stopAll() { runners.values.forEach { $0.stop() } }

    func delete(_ chat: URL) throws {
        runners[chat]?.stop()
        try store.delete(chat)
        notify { $0.hub(didDelete: chat) }
        notify { $0.hubChatsChanged() }
    }

    // MARK: - Вопрос и ответ

    /// Сохраняет вопрос в chat.md и запускает ответ выбранной модели.
    func send(_ text: String, in chat: URL, model: ModelRef) {
        store.setModel(model, for: chat)
        store.append(text, role: .user, to: chat)
        ask(text, in: chat, model: model)
        notify { $0.hubChatsChanged() }
    }

    private func ask(_ text: String, in chat: URL, model: ModelRef, isRetry: Bool = false) {
        partialAnswers[chat] = ""
        let onText: (String) -> Void = { [weak self] chunk in
            guard let self else { return }
            self.partialAnswers[chat, default: ""] += chunk
            self.notify { $0.hub(didStream: chunk, in: chat) }
        }

        if model.provider == .claudeCode {
            let sessionID = store.sessionID(for: chat)
            let runner = ClaudeRunner()
            runners[chat] = runner
            runner.send(prompt(for: text, in: chat, hasSession: sessionID != nil), model: model.id,
                        sessionID: sessionID,
                onSession: { [weak self] id in self?.store.setSessionID(id, for: chat) },
                onText: onText,
                onFinish: { [weak self] outcome in
                    guard let self else { return }
                    // Сессия Claude Code пропала: начинаем новую, история чата уйдёт в промпт.
                    if case .failed = outcome, sessionID != nil, self.partialAnswers[chat]?.isEmpty != false, !isRetry {
                        self.runners[chat] = nil
                        self.store.setSessionID(nil, for: chat)
                        self.ask(text, in: chat, model: model, isRetry: true)
                        return
                    }
                    self.finish(chat, model: model, outcome: outcome)
                })
        } else {
            let engine = HTTPChatEngine()
            runners[chat] = engine
            engine.send(model: model, base: providers.baseURL(model.provider), key: providers.apiKey(model.provider),
                        maxTokens: providers.maxTokens(model), history: store.messages(in: chat),
                        onText: onText,
                        onFinish: { [weak self] outcome in self?.finish(chat, model: model, outcome: outcome) })
        }
    }

    private func finish(_ chat: URL, model: ModelRef, outcome: ChatOutcome) {
        let answer = partialAnswers.removeValue(forKey: chat) ?? ""
        runners[chat] = nil
        if !answer.isEmpty {
            let interrupted: Bool
            if case .interrupted = outcome { interrupted = true } else { interrupted = false }
            store.append(interrupted ? answer + "\n\n_" + String(localized: "[answer interrupted]") + "_" : answer,
                         role: .assistant, author: providers.author(model), to: chat)
        }
        notify { $0.hub(didFinish: chat, outcome: outcome) }
        notify { $0.hubChatsChanged() }

        // Первый ответ получен — придумываем название. Отложенное название применяем, когда чат освободился.
        if case .success = outcome, UserDefaults.standard.bool(forKey: Self.autoTitleKey),
           store.messages(in: chat).filter({ $0.0 == .assistant }).count == 1 {
            generateTitle(for: chat, model: model)
        }
        if let title = pendingTitles.removeValue(forKey: chat) { applyTitle(title, to: chat) }
    }

    /// Без сессии (первое сообщение или сессия потерялась) Claude получает историю чата из chat.md.
    private func prompt(for text: String, in chat: URL, hasSession: Bool) -> String {
        guard !hasSession else { return text }
        let history = store.messages(in: chat).dropLast()
        guard !history.isEmpty else { return text }
        let transcript = history.map { role, message in
            "\(role == .user ? "User" : "Assistant"): \(message)"
        }.joined(separator: "\n\n")
        return """
            Earlier messages of this conversation, for context:
            <history>
            \(transcript)
            </history>

            \(text)
            """
    }

    // MARK: - Названия чатов

    /// Просит ту же модель придумать короткое название по первому вопросу и ответу.
    private func generateTitle(for chat: URL, model: ModelRef) {
        let messages = store.messages(in: chat)
        guard let question = messages.first(where: { $0.0 == .user })?.1,
              let answer = messages.first(where: { $0.0 == .assistant })?.1 else { return }
        let prompt = """
            Write a short title (2–6 words) for this conversation, in the same language as the user's message. \
            Reply with the title only: no quotes, no trailing punctuation, no emoji.

            User: \(question.prefix(1500))

            Assistant: \(answer.prefix(1500))
            """

        var title = ""
        let runner = model.provider == .claudeCode ? ClaudeRunner() : nil
        let http = runner == nil ? HTTPChatEngine() : nil
        let engine: ChatEngine = runner ?? http!
        let onFinish: (ChatOutcome) -> Void = { [weak self] outcome in
            guard let self else { return }
            self.titleEngines[ObjectIdentifier(engine)] = nil
            guard case .success = outcome else { return }
            let clean = Self.cleanTitle(title)
            guard !clean.isEmpty else { return }
            if self.runners[chat] != nil {
                self.pendingTitles[chat] = clean // папку нельзя переносить, пока туда пишется ответ
            } else {
                self.applyTitle(clean, to: chat)
            }
        }
        titleEngines[ObjectIdentifier(engine)] = engine
        if let runner {
            runner.send(prompt, model: model.id, sessionID: nil, onSession: { _ in },
                        onText: { title += $0 }, onFinish: onFinish)
        } else if let http {
            http.send(model: model, base: providers.baseURL(model.provider), key: providers.apiKey(model.provider),
                      maxTokens: 1024, history: [(.user, prompt)], onText: { title += $0 }, onFinish: onFinish)
        }
    }

    /// Первая строка без кавычек, markdown, приставки «Title:» и точки в конце, не длиннее 60 символов.
    static func cleanTitle(_ raw: String) -> String {
        var title = raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let quotes = "\"'«»“”„`"
        // Спереди срезаем и «#» заголовка, сзади — нет: иначе «C#» станет «C».
        func trimStart() {
            while let first = title.first, first.isWhitespace || (quotes + "#*_").contains(first) { title.removeFirst() }
        }
        trimStart()
        for prefix in ["title:", "название:"] where title.lowercased().hasPrefix(prefix) {
            title.removeFirst(prefix.count)
            trimStart()
        }
        while let last = title.last, last.isWhitespace || (quotes + "*_.!?…:;").contains(last) { title.removeLast() }
        return String(title.prefix(60)).trimmingCharacters(in: .whitespaces)
    }

    private func applyTitle(_ title: String, to chat: URL) {
        guard FileManager.default.fileExists(atPath: chat.path),
              let renamed = try? store.rename(chat, to: title), renamed != chat else { return }
        notify { $0.hub(didRename: chat, to: renamed) }
        notify { $0.hubChatsChanged() }
    }
}
