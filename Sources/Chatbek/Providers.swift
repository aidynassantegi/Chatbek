import Foundation
import Security

/// Откуда берутся ответы: программа-агент по подписке, облачный API по ключу или локальный сервер.
enum ProviderKind: String, CaseIterable, Codable {
    case claudeCode, anthropic, openai, gemini, openrouter, ollama, custom

    var title: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .anthropic: return "Anthropic API"
        case .openai: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .openrouter: return "OpenRouter"
        case .ollama: return "Ollama"
        case .custom: return String(localized: "Custom server")
        }
    }

    var subtitle: String {
        switch self {
        case .claudeCode: return String(localized: "with your Claude subscription, requires Claude Code")
        case .anthropic: return String(localized: "Claude models with an API key")
        case .openai: return String(localized: "GPT and o-series models with an API key")
        case .gemini: return String(localized: "Gemini models with an API key")
        case .openrouter: return String(localized: "hundreds of models from many companies with one key")
        case .ollama: return String(localized: "local models on this Mac, free")
        case .custom: return String(localized: "any OpenAI-compatible: LM Studio, Groq, DeepSeek, Mistral…")
        }
    }

    var needsKey: Bool { [.anthropic, .openai, .gemini, .openrouter].contains(self) }

    var defaultBaseURL: String {
        switch self {
        case .anthropic: return "https://api.anthropic.com/v1"
        case .openai: return "https://api.openai.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .ollama: return "http://localhost:11434/v1"
        case .custom: return "http://localhost:1234/v1"
        case .claudeCode: return ""
        }
    }

    /// Где получить ключ или скачать программу.
    var helpURL: URL? {
        switch self {
        case .claudeCode: return URL(string: "https://claude.com/claude-code")
        case .anthropic: return URL(string: "https://console.anthropic.com/settings/keys")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")
        case .openrouter: return URL(string: "https://openrouter.ai/keys")
        case .ollama: return URL(string: "https://ollama.com/download")
        case .custom: return nil
        }
    }
}

/// Выбранная модель: провайдер и id модели у него.
struct ModelRef: Codable, Hashable {
    let provider: ProviderKind
    let id: String
}

struct ModelInfo: Codable {
    let id: String
    let name: String
    /// Потолок ответа, если провайдер его сообщает (Anthropic).
    let maxTokens: Int?
}

/// Ключи, адреса и списки моделей всех провайдеров.
@MainActor
final class ProviderStore {
    private let modelsKey = "providerModels"
    private let lastModelKey = "lastModel"
    private let customURLKey = "customBaseURL"

    /// Вызывается, когда обновился список моделей.
    var onChange: (() -> Void)?

    private(set) var models: [ProviderKind: [ModelInfo]] = [:]
    private(set) var errors: [ProviderKind: String] = [:]

    static let claudeCodeModels = [
        ModelInfo(id: "default", name: String(localized: "Default"), maxTokens: nil),
        ModelInfo(id: "opus", name: "Opus", maxTokens: nil),
        ModelInfo(id: "sonnet", name: "Sonnet", maxTokens: nil),
        ModelInfo(id: "haiku", name: "Haiku", maxTokens: nil),
    ]

    init() {
        if let data = UserDefaults.standard.data(forKey: modelsKey),
           let cached = try? JSONDecoder().decode([ProviderKind: [ModelInfo]].self, from: data) {
            models = cached
        }
        models[.claudeCode] = ClaudeRunner.isInstalled ? Self.claudeCodeModels : nil
    }

    // MARK: - Настройки

    func apiKey(_ kind: ProviderKind) -> String? { Keychain.get(kind.rawValue) }

    func setAPIKey(_ key: String?, for kind: ProviderKind) {
        Keychain.set(key?.trimmingCharacters(in: .whitespacesAndNewlines), for: kind.rawValue)
    }

    var customBaseURL: String? {
        get { UserDefaults.standard.string(forKey: customURLKey) }
        set {
            let value = newValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(value?.isEmpty == false ? value : nil, forKey: customURLKey)
        }
    }

    func baseURL(_ kind: ProviderKind) -> String {
        let base = kind == .custom ? (customBaseURL ?? kind.defaultBaseURL) : kind.defaultBaseURL
        return base.hasSuffix("/") ? String(base.dropLast()) : base
    }

    /// Модель для новых чатов: последняя выбранная, иначе первая доступная.
    var defaultModel: ModelRef? {
        get {
            if let data = UserDefaults.standard.data(forKey: lastModelKey),
               let ref = try? JSONDecoder().decode(ModelRef.self, from: data), isAvailable(ref.provider) {
                return ref
            }
            return availableProviders.lazy.compactMap { kind in
                self.models[kind]?.first.map { ModelRef(provider: kind, id: $0.id) }
            }.first
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: lastModelKey) }
    }

    // MARK: - Доступность и названия

    func isAvailable(_ kind: ProviderKind) -> Bool {
        switch kind {
        case .claudeCode: return ClaudeRunner.isInstalled
        case .ollama, .custom: return !(models[kind] ?? []).isEmpty
        default: return apiKey(kind) != nil
        }
    }

    var availableProviders: [ProviderKind] { ProviderKind.allCases.filter(isAvailable) }

    func displayName(_ ref: ModelRef) -> String {
        let name = models[ref.provider]?.first { $0.id == ref.id }?.name ?? ref.id
        return ref.provider == .claudeCode ? "Claude Code · \(name)" : name
    }

    /// Подпись автора ответа в chat.md.
    func author(_ ref: ModelRef) -> String {
        ref.provider == .claudeCode ? displayName(ref) : "\(displayName(ref)) (\(ref.provider.title))"
    }

    func maxTokens(_ ref: ModelRef) -> Int? {
        models[ref.provider]?.first { $0.id == ref.id }?.maxTokens
    }

    // MARK: - Списки моделей

    func refreshAll() {
        for kind in ProviderKind.allCases { refresh(kind) }
    }

    func refresh(_ kind: ProviderKind) {
        if kind == .claudeCode {
            models[kind] = ClaudeRunner.isInstalled ? Self.claudeCodeModels : nil
            onChange?()
            return
        }
        let key = apiKey(kind)
        if kind.needsKey && key == nil {
            models[kind] = nil
            errors[kind] = nil
            save()
            onChange?()
            return
        }
        let base = baseURL(kind)
        Task {
            do {
                let list = try await Self.fetchModels(kind, base: base, key: key)
                models[kind] = list
                errors[kind] = nil
            } catch {
                models[kind] = nil
                errors[kind] = error.localizedDescription
            }
            save()
            onChange?()
        }
    }

    private func save() {
        var cache = models
        cache[.claudeCode] = nil
        UserDefaults.standard.set(try? JSONEncoder().encode(cache), forKey: modelsKey)
    }

    private nonisolated static func fetchModels(_ kind: ProviderKind, base: String,
                                                key: String?) async throws -> [ModelInfo] {
        let path = kind == .anthropic ? "/models?limit=1000" : "/models"
        guard let url = URL(string: base + path) else { throw ProviderError.message(String(localized: "Invalid server address")) }
        var request = URLRequest(url: url, timeoutInterval: kind == .ollama ? 3 : 20)
        HTTPChatEngine.authorize(&request, kind: kind, key: key)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw ProviderError.message(HTTPChatEngine.errorMessage(data, status: status)) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["data"] as? [[String: Any]] else { throw ProviderError.message(String(localized: "Unexpected server response")) }

        var list: [ModelInfo] = items.compactMap { item in
            guard var id = item["id"] as? String else { return nil }
            if id.hasPrefix("models/") { id = String(id.dropFirst(7)) } // Gemini
            let name = (item["display_name"] as? String) ?? (item["name"] as? String) ?? id
            return ModelInfo(id: id, name: name, maxTokens: item["max_tokens"] as? Int)
        }
        // У OpenAI и Gemini в списке есть модели не для чата: эмбеддинги, озвучка, картинки.
        if kind == .openai || kind == .gemini {
            let skip = ["embedding", "tts", "whisper", "dall-e", "moderation", "image", "audio", "realtime",
                        "transcribe", "search", "aqa", "imagen", "veo", "computer-use"]
            list = list.filter { model in !skip.contains { model.id.lowercased().contains($0) } }
        }
        if kind == .openai || kind == .ollama || kind == .custom {
            list.sort { $0.id < $1.id }
        }
        return list
    }
}

enum ProviderError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

/// API-ключи в Связке ключей macOS, а не в файлах настроек.
enum Keychain {
    private static let service = "Chatbek"

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty
        else { return nil }
        return value
    }

    static func set(_ value: String?, for account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(item as CFDictionary, nil)
    }
}
