import Foundation

/// Чаты на диске: <корень>/<тема>/chat.md и скрытый .session с id сессии Claude Code.
final class ChatStore {
    enum Role { case user, assistant }

    private let rootKey = "chatsRoot"
    private static var userHeader: String { "## \(String(localized: "You")) · " }
    /// Заголовки вопросов, которые понимаем при чтении: чат мог быть начат на другом языке системы.
    private static let userHeaders = ["## You · ", "## Вы · "]
    /// Заголовок ответа: «## <модель> · 2026-12-04 14:24». Дата в конце отличает его от заголовков внутри ответа.
    private static let assistantHeader = try! NSRegularExpression(
        pattern: #"^## .+ · \d{4}-\d{2}-\d{2} \d{2}:\d{2}$"#)

    var root: URL {
        get {
            UserDefaults.standard.string(forKey: rootKey).map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Chatbek")
        }
        set { UserDefaults.standard.set(newValue.path, forKey: rootKey) }
    }

    struct Info {
        let url: URL
        var title: String { url.lastPathComponent }
        let lastActivity: Date
    }

    /// Все чаты, сверху те, где писали последними.
    func infos() -> [Info] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                 options: [.skipsHiddenFiles])) ?? []
        return items
            .compactMap { chat -> Info? in
                guard let attributes = try? fm.attributesOfItem(atPath: Self.markdownURL(chat).path) else { return nil }
                return Info(url: chat, lastActivity: attributes[.modificationDate] as? Date ?? .distantPast)
            }
            .sorted { $0.lastActivity > $1.lastActivity }
    }

    func chats() -> [URL] { infos().map(\.url) }

    /// В Корзину, а не насовсем: случайно удалённый чат можно вернуть.
    func delete(_ chat: URL) throws {
        try FileManager.default.trashItem(at: chat, resultingItemURL: nil)
    }

    /// Переименовать чат по придуманному названию: папку и заголовок «# …» в chat.md. Возвращает новый адрес.
    func rename(_ chat: URL, to title: String) throws -> URL {
        let topic = Self.topic(from: title)
        let parent = chat.deletingLastPathComponent()
        var url = parent.appendingPathComponent(topic)
        // На нечувствительной к регистру файловой системе «чат» и «Чат» — одна папка: занятой её не считаем.
        var n = 2
        while url.path.lowercased() != chat.path.lowercased() && FileManager.default.fileExists(atPath: url.path) {
            url = parent.appendingPathComponent("\(topic) \(n)")
            n += 1
        }
        if url.path != chat.path { try FileManager.default.moveItem(at: chat, to: url) }

        let markdown = Self.markdownURL(url)
        if var text = try? String(contentsOf: markdown, encoding: .utf8), text.hasPrefix("# ") {
            let end = text.firstIndex(of: "\n") ?? text.endIndex
            text.replaceSubrange(text.startIndex..<end, with: "# \(title)")
            try? text.write(to: markdown, atomically: true, encoding: .utf8)
        }
        return url
    }

    func createChat(firstMessage: String) throws -> URL {
        let topic = Self.topic(from: firstMessage)
        var url = root.appendingPathComponent(topic)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = root.appendingPathComponent("\(topic) \(n)")
            n += 1
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try "# \(topic)\n\n".write(to: Self.markdownURL(url), atomically: true, encoding: .utf8)
        return url
    }

    func append(_ text: String, role: Role, author: String = "Claude", to chat: URL) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let header = role == .user ? Self.userHeader : "## \(author) · "
        let entry = "\(header)\(formatter.string(from: Date()))\n\n\(text)\n\n"

        guard let handle = try? FileHandle(forWritingTo: Self.markdownURL(chat)) else { return }
        defer { try? handle.close() }
        handle.seekToEndOfFile()
        handle.write(Data(entry.utf8))
    }

    /// Разбирает chat.md обратно в сообщения, чтобы показать их в окне.
    func messages(in chat: URL) -> [(Role, String)] {
        guard let text = try? String(contentsOf: Self.markdownURL(chat), encoding: .utf8) else { return [] }
        var result: [(Role, String)] = []
        var role: Role?
        var body: [Substring] = []

        func flush() {
            guard let role else { return }
            result.append((role, body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if Self.userHeaders.contains(where: line.hasPrefix) {
                flush(); role = .user; body = []
            } else if Self.assistantHeader.firstMatch(in: String(line), range: NSRange(line.startIndex..., in: line)) != nil {
                flush(); role = .assistant; body = []
            } else if role != nil {
                body.append(line)
            }
        }
        flush()
        return result
    }

    func sessionID(for chat: URL) -> String? {
        (try? String(contentsOf: Self.sessionURL(chat), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func setSessionID(_ id: String?, for chat: URL) {
        if let id {
            try? id.write(to: Self.sessionURL(chat), atomically: true, encoding: .utf8)
        } else {
            try? FileManager.default.removeItem(at: Self.sessionURL(chat))
        }
    }

    static func markdownURL(_ chat: URL) -> URL { chat.appendingPathComponent("chat.md") }
    private static func sessionURL(_ chat: URL) -> URL { chat.appendingPathComponent(".session") }
    private static func modelURL(_ chat: URL) -> URL { chat.appendingPathComponent(".model") }

    /// Модель, которая отвечает в этом чате.
    func model(for chat: URL) -> ModelRef? {
        (try? Data(contentsOf: Self.modelURL(chat))).flatMap { try? JSONDecoder().decode(ModelRef.self, from: $0) }
    }

    func setModel(_ model: ModelRef, for chat: URL) {
        try? JSONEncoder().encode(model).write(to: Self.modelURL(chat))
    }

    /// Тема для имени папки: первая строка первого сообщения, без символов, запрещённых в путях.
    private static func topic(from text: String) -> String {
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let cleaned = String(firstLine.prefix(40))
            .components(separatedBy: CharacterSet(charactersIn: "/:\\"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? String(localized: "chat") : cleaned
    }
}
