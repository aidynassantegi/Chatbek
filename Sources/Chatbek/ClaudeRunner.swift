import Foundation

/// Запускает `claude -p` (Claude Code CLI) и стримит ответ. Работает по подписке, API-ключ не нужен.
@MainActor
final class ClaudeRunner: ChatEngine {
    typealias Outcome = ChatOutcome

    private enum Event { case session(String), text(String), blockBreak, error(String) }

    private static let systemPrompt = """
        You are Claude, a helpful AI assistant in a desktop chat app. Your replies are rendered as \
        GitHub-flavored Markdown: use headings, lists, **bold**, Markdown tables for tabular data, and fenced \
        code blocks with a language tag. Put ASCII art, diagrams and anything that needs alignment inside \
        a code block. When you write text the user is meant to copy and send or paste elsewhere \
        (a reply, a message, an email, a post, a translation), put exactly that text in a Markdown \
        blockquote and keep your own comments outside it. \
        You have no tools here: you cannot browse the web, read files or run commands. \
        Reply in the user's language.
        """

    private var process: Process?
    private var interrupted = false
    var isRunning: Bool { process != nil }

    /// Claude Code привязывает сессии к рабочей папке. Папка постоянная, поэтому чаты
    /// можно переименовывать и переносить, не теряя контекст.
    private static let workingDirectory: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chatbek")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static var isInstalled: Bool { claudeExecutable != nil }

    func send(_ prompt: String, model: String?, sessionID: String?, system: String? = nil,
              onSession: @escaping (String) -> Void,
              onText: @escaping (String) -> Void,
              onFinish: @escaping (Outcome) -> Void) {
        guard let executable = Self.claudeExecutable else {
            onFinish(.failed(String(localized: "Claude Code isn't installed. Install it and sign in: claude.com/claude-code")))
            return
        }

        // --tools "": обычный чат, без доступа к файлам и командам.
        var args = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                    "--tools", "", "--system-prompt", system ?? Self.systemPrompt]
        if let sessionID { args += ["--resume", sessionID] }
        if let model, model != "default" { args += ["--model", model] }

        let process = Process()
        process.executableURL = executable
        process.arguments = args
        process.currentDirectoryURL = Self.workingDirectory
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = executable.deletingLastPathComponent().path
            + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        process.environment = env

        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            onFinish(.failed(String(localized: "Couldn't start claude: \(error.localizedDescription)")))
            return
        }
        self.process = process
        interrupted = false

        // Промпт через stdin, чтобы текст вроде «--help» не принимался за флаг.
        stdin.fileHandleForWriting.write(Data(prompt.utf8))
        try? stdin.fileHandleForWriting.close()

        let deliver: (Event) -> Void = { event in
            DispatchQueue.main.async {
                switch event {
                case .session(let id): onSession(id)
                case .text(let text): onText(text)
                case .blockBreak, .error: break
                }
            }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            var errorData = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async {
                errorData = stderr.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }

            var resultError: String?
            var hasText = false
            var buffer = Data()
            let output = stdout.fileHandleForReading
            while true {
                let chunk = output.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[buffer.startIndex..<newline]
                    buffer.removeSubrange(buffer.startIndex...newline)
                    for event in Self.parse(line) {
                        switch event {
                        case .error(let message):
                            resultError = message
                        case .blockBreak:
                            // Разделитель только между текстовыми блоками, а не после блока размышлений.
                            if hasText { deliver(.text("\n\n")) }
                        case .text(let text) where !hasText:
                            let trimmed = String(text.drop(while: \.isNewline))
                            if !trimmed.isEmpty {
                                hasText = true
                                deliver(.text(trimmed))
                            }
                        default:
                            deliver(event)
                        }
                    }
                }
            }
            process.waitUntilExit()
            group.wait()

            let status = process.terminationStatus
            let stderrText = String(decoding: errorData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let wasInterrupted = self.interrupted
                    self.process = nil
                    if wasInterrupted {
                        onFinish(.interrupted)
                    } else if let resultError {
                        onFinish(.failed(resultError))
                    } else if status != 0 {
                        onFinish(.failed(stderrText.isEmpty ? String(localized: "claude exited with code \(Int(status))") : stderrText))
                    } else {
                        onFinish(.success)
                    }
                }
            }
        }
    }

    func stop() {
        guard let process else { return }
        interrupted = true
        process.interrupt()
    }

    /// Одна строка stream-json → события: id сессии, кусок текста ответа или ошибка.
    private nonisolated static func parse(_ line: Data) -> [Event] {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = json["type"] as? String else { return [] }

        switch type {
        case "system":
            if json["subtype"] as? String == "init", let id = json["session_id"] as? String {
                return [.session(id)]
            }
        case "stream_event":
            guard let event = json["event"] as? [String: Any] else { break }
            if event["type"] as? String == "content_block_start",
               (event["index"] as? Int ?? 0) > 0,
               (event["content_block"] as? [String: Any])?["type"] as? String == "text" {
                return [.blockBreak]
            }
            if event["type"] as? String == "content_block_delta",
               let delta = event["delta"] as? [String: Any],
               delta["type"] as? String == "text_delta",
               let text = delta["text"] as? String {
                return [.text(text)]
            }
        case "result":
            if json["is_error"] as? Bool == true || json["subtype"] as? String != "success" {
                let message = (json["result"] as? String) ?? (json["subtype"] as? String) ?? String(localized: "unknown error")
                return [.error(message)]
            }
        default:
            break
        }
        return []
    }

    /// GUI-приложения не видят PATH из шелла, поэтому ищем claude в обычных местах,
    /// а в крайнем случае спрашиваем у login-шелла.
    private static let claudeExecutable: URL? = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            "\(home)/.npm-global/bin/claude",
            "\(home)/.bun/bin/claude",
        ]
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return URL(fileURLWithPath: path)
        }

        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
        shell.arguments = ["-lic", "command -v claude"]
        let pipe = Pipe()
        shell.standardOutput = pipe
        shell.standardError = FileHandle.nullDevice
        guard (try? shell.run()) != nil else { return nil }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        shell.waitUntilExit()
        let path = output.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path)
            ? URL(fileURLWithPath: path) : nil
    }()
}
