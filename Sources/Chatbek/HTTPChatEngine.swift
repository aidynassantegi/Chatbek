import Foundation

enum ChatOutcome { case success, interrupted, failed(String) }

/// То, что печатает ответ: Claude Code или HTTP-провайдер. Нужен только, чтобы остановить.
@MainActor
protocol ChatEngine: AnyObject {
    func stop()
}

/// Стриминг ответа по HTTP: Anthropic Messages API или OpenAI-совместимый Chat Completions
/// (OpenAI, Gemini, OpenRouter, Ollama, LM Studio и другие).
@MainActor
final class HTTPChatEngine: ChatEngine {
    private static let systemPrompt = """
        You are a helpful AI assistant in a desktop chat app. Your replies are rendered as \
        GitHub-flavored Markdown: use headings, lists, **bold**, Markdown tables for tabular data, and fenced \
        code blocks with a language tag. Put ASCII art, diagrams and anything that needs alignment inside \
        a code block. When you write text the user is meant to copy and send or paste elsewhere \
        (a reply, a message, an email, a post, a translation), put exactly that text in a Markdown \
        blockquote and keep your own comments outside it. \
        Reply in the user's language.
        """

    /// Модели Anthropic, для которых включаем серверный запасной вариант при отказе модели.
    private static let anthropicFallbackModels: Set<String> = [
        "claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5",
    ]

    private var task: Task<Void, Never>?
    private var interrupted = false
    /// Ответ оборвался, упёршись в лимит длины.
    private(set) var isTruncated = false

    func send(model: ModelRef, base: String, key: String?, maxTokens: Int?,
              history: [(ChatStore.Role, String)], system: String? = nil,
              onText: @escaping (String) -> Void,
              onFinish: @escaping (ChatOutcome) -> Void) {
        let messages = Self.normalize(history)
        let request: URLRequest
        do {
            request = try Self.makeRequest(model: model, base: base, key: key, maxTokens: maxTokens,
                                           messages: messages, system: system ?? Self.systemPrompt)
        } catch {
            onFinish(.failed(error.localizedDescription))
            return
        }

        task = Task { [weak self] in
            var refused = false
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 200 {
                    var body = Data()
                    for try await byte in bytes { body.append(byte) }
                    throw ProviderError.message(Self.errorMessage(body, status: status))
                }
                for try await line in bytes.lines {
                    guard line.hasPrefix("data:") else { continue }
                    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload == "[DONE]" { break }
                    guard let data = payload.data(using: .utf8),
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                    if Self.hitLimit(json) { self?.isTruncated = true }
                    switch Self.parse(json, anthropic: model.provider == .anthropic) {
                    case .text(let text): onText(text)
                    case .refusal: refused = true
                    case .error(let message): throw ProviderError.message(message)
                    case .none: break
                    }
                }
                if refused { throw ProviderError.message(String(localized: "The model declined to answer this request")) }
                onFinish(.success)
            } catch {
                if self?.interrupted == true || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    onFinish(.interrupted)
                } else {
                    onFinish(.failed(error.localizedDescription))
                }
            }
        }
    }

    func stop() {
        interrupted = true
        task?.cancel()
    }

    // MARK: - Запрос

    nonisolated static func authorize(_ request: inout URLRequest, kind: ProviderKind, key: String?) {
        if kind == .anthropic {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        } else if let key, !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if kind == .openrouter {
            request.setValue("Chatbek", forHTTPHeaderField: "X-Title")
        }
    }

    private static func makeRequest(model: ModelRef, base: String, key: String?, maxTokens: Int?,
                                    messages: [[String: String]], system: String) throws -> URLRequest {
        let anthropic = model.provider == .anthropic
        guard let url = URL(string: base + (anthropic ? "/messages" : "/chat/completions")) else {
            throw ProviderError.message(String(localized: "Invalid server address"))
        }
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        authorize(&request, kind: model.provider, key: key)

        var body: [String: Any] = ["model": model.id, "stream": true]
        if anthropic {
            body["system"] = system
            body["messages"] = messages
            body["max_tokens"] = min(maxTokens ?? 16000, 64000)
            if anthropicFallbackModels.contains(model.id) {
                body["fallbacks"] = "default"
                request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            }
        } else {
            body["messages"] = [["role": "system", "content": system]] + messages
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// API ждут чередование user/assistant с первым и последним сообщением от пользователя.
    /// После ошибок в chat.md бывают два вопроса подряд — склеиваем их.
    private static func normalize(_ history: [(ChatStore.Role, String)]) -> [[String: String]] {
        var result: [[String: String]] = []
        for (role, text) in history where !text.isEmpty {
            let name = role == .user ? "user" : "assistant"
            if result.last?["role"] == name {
                result[result.count - 1]["content"]! += "\n\n" + text
            } else if !(result.isEmpty && name == "assistant") {
                result.append(["role": name, "content": text])
            }
        }
        return result
    }

    // MARK: - Ответ

    private enum Event { case text(String), refusal, error(String) }

    private static func parse(_ json: [String: Any], anthropic: Bool) -> Event? {
        if let error = json["error"] as? [String: Any] {
            return .error(error["message"] as? String ?? String(localized: "Server error"))
        }
        if anthropic {
            switch json["type"] as? String {
            case "content_block_delta":
                let delta = json["delta"] as? [String: Any]
                if delta?["type"] as? String == "text_delta", let text = delta?["text"] as? String { return .text(text) }
            case "message_delta":
                if (json["delta"] as? [String: Any])?["stop_reason"] as? String == "refusal" { return .refusal }
            default:
                break
            }
            return nil
        }
        let choice = (json["choices"] as? [[String: Any]])?.first
        if let text = (choice?["delta"] as? [String: Any])?["content"] as? String, !text.isEmpty {
            return .text(text)
        }
        return nil
    }

    private static func hitLimit(_ json: [String: Any]) -> Bool {
        (json["delta"] as? [String: Any])?["stop_reason"] as? String == "max_tokens"
            || (json["choices"] as? [[String: Any]])?.first?["finish_reason"] as? String == "length"
    }

    /// Понятный текст ошибки из тела ответа (у всех провайдеров `{"error": {"message": ...}}`).
    nonisolated static func errorMessage(_ body: Data, status: Int) -> String {
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let error = json?["error"]
        let message = (error as? [String: Any])?["message"] as? String ?? error as? String
        switch status {
        case 401, 403: return String(localized: "Invalid key (\(status))") + (message.map { ": \($0)" } ?? "")
        case 429: return String(localized: "Too many requests or quota exceeded") + (message.map { ": \($0)" } ?? "")
        default: return message ?? String(localized: "Server returned error \(status)")
        }
    }
}
