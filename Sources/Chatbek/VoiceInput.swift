import AVFoundation
import Foundation
import whisper

// MARK: - Настройки голоса

/// Настройки голосового ввода: включён ли, какая модель, язык и словарь пользователя.
enum VoiceSettings {
    private static let enabledKey = "voiceEnabled"
    private static let modelKey = "voiceModel"
    private static let languageKey = "voiceLanguage"
    private static let vocabularyKey = "voiceVocabulary"
    private static let replacementsKey = "voiceReplacements"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var modelID: String {
        get { UserDefaults.standard.string(forKey: modelKey) ?? VoiceModel.recommended.id }
        set { UserDefaults.standard.set(newValue, forKey: modelKey) }
    }

    /// «auto» — выбирать между русским и английским, «ru» или «en» — всегда этот язык.
    static var language: String {
        get { UserDefaults.standard.string(forKey: languageKey) ?? "auto" }
        set { UserDefaults.standard.set(newValue, forKey: languageKey) }
    }

    /// Свои слова: по одному в строке или через запятую.
    static var vocabulary: String {
        get { UserDefaults.standard.string(forKey: vocabularyKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: vocabularyKey) }
    }

    /// Замены «как распознаёт → как надо», по одной в строке.
    static var replacements: String {
        get { UserDefaults.standard.string(forKey: replacementsKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: replacementsKey) }
    }

    /// Голос можно использовать: включён в настройках и выбранная модель скачана.
    static var isReady: Bool { isEnabled && VoiceModel.find(modelID)?.isInstalled == true }
}

// MARK: - Модели

/// Модели Whisper: в приложение не вшиты, пользователь скачивает нужную в настройках.
struct VoiceModel {
    let id: String
    let name: String
    let bytes: Int64
    let detail: String
    let file: String

    static let all = [
        VoiceModel(id: "base", name: "Base", bytes: 147_951_465,
                   detail: String(localized: "Fast, good for short phrases"), file: "ggml-base.bin"),
        VoiceModel(id: "small", name: "Small", bytes: 487_601_967,
                   detail: String(localized: "Balanced speed and accuracy"), file: "ggml-small.bin"),
        VoiceModel(id: "large-v3-turbo", name: "Large v3 Turbo", bytes: 574_041_195,
                   detail: String(localized: "Most accurate, best with mixed Russian and English"),
                   file: "ggml-large-v3-turbo-q5_0.bin"),
        VoiceModel(id: "large-v3-turbo-full", name: "Large v3 Turbo Full", bytes: 1_624_555_275,
                   detail: String(localized: "Full precision: a bit more accurate on hard audio, 3× larger"),
                   file: "ggml-large-v3-turbo.bin"),
    ]
    static var recommended: VoiceModel { find("large-v3-turbo")! }

    static func find(_ id: String) -> VoiceModel? { all.first { $0.id == id } }

    static let directory: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chatbek/Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    var localURL: URL { Self.directory.appendingPathComponent(file) }
    var remoteURL: URL { URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(file)")! }
    var isInstalled: Bool { FileManager.default.fileExists(atPath: localURL.path) }
    var sizeText: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

/// Скачивание моделей с прогрессом. Одна загрузка на модель, можно отменить.
@MainActor
final class VoiceModelStore: NSObject, URLSessionDownloadDelegate {
    static let shared = VoiceModelStore()

    /// Вызывается при изменении прогресса или состояния любой модели.
    var onChange: (() -> Void)?
    private(set) var progress: [String: Double] = [:]
    private(set) var errors: [String: String] = [:]
    private var tasks: [String: URLSessionDownloadTask] = [:]
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)

    func isDownloading(_ model: VoiceModel) -> Bool { tasks[model.id] != nil }

    func download(_ model: VoiceModel) {
        guard tasks[model.id] == nil else { return }
        errors[model.id] = nil
        progress[model.id] = 0
        let task = session.downloadTask(with: model.remoteURL)
        task.taskDescription = model.id
        tasks[model.id] = task
        task.resume()
        onChange?()
    }

    func cancel(_ model: VoiceModel) {
        tasks.removeValue(forKey: model.id)?.cancel()
        progress[model.id] = nil
        onChange?()
    }

    func delete(_ model: VoiceModel) {
        try? FileManager.default.removeItem(at: model.localURL)
        onChange?()
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription, let model = VoiceModel.find(id) else { return }
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : model.bytes
        MainActor.assumeIsolated {
            progress[id] = Double(totalBytesWritten) / Double(total)
            onChange?()
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription, let model = VoiceModel.find(id) else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        // Файл нужно забрать до выхода из метода, иначе система его удалит.
        var failure: String?
        if status == 200 {
            try? FileManager.default.removeItem(at: model.localURL)
            do { try FileManager.default.moveItem(at: location, to: model.localURL) } catch {
                failure = error.localizedDescription
            }
        } else {
            failure = String(localized: "Server returned error \(status)")
        }
        MainActor.assumeIsolated {
            tasks[id] = nil
            progress[id] = nil
            errors[id] = failure
            onChange?()
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription, let error, (error as? URLError)?.code != .cancelled else { return }
        MainActor.assumeIsolated {
            tasks[id] = nil
            progress[id] = nil
            errors[id] = error.localizedDescription
            onChange?()
        }
    }
}

// MARK: - Запись с микрофона

/// Пишет звук с микрофона сразу в формат Whisper: 16 кГц, моно, Float32.
final class AudioRecorder {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let lock = NSLock()
    private var samples: [Float] = []
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    static func requestPermission(_ completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in DispatchQueue.main.async { completion(granted) } }
        default: completion(false)
        }
    }

    func start() throws {
        lock.withLock { samples.removeAll() }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: format, to: target)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            self?.append(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    /// Останавливает запись и возвращает всё записанное.
    func stop() -> [Float] {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        return lock.withLock { samples }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var consumed = false
        converter.convert(to: output, error: nil) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        guard let channel = output.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
        lock.withLock { samples.append(contentsOf: chunk) }
    }
}

// MARK: - Распознавание

/// Обёртка над whisper.cpp. Модель загружается один раз и живёт, пока её не сменят.
final class WhisperTranscriber: @unchecked Sendable {
    static let shared = WhisperTranscriber()

    private let queue = DispatchQueue(label: "chatbek.whisper", qos: .userInitiated)
    private var context: OpaquePointer?
    private var loadedPath: String?
    private var idleUnload: DispatchWorkItem?
    /// Модель занимает сотни мегабайт памяти: если голосом не пользуются, выгружаем её.
    private let idleTimeout: TimeInterval = 300

    /// Распознаёт речь в фоне и возвращает текст на главном потоке.
    func transcribe(_ samples: [Float], modelURL: URL, language: String, prompt: String,
                    completion: @escaping @MainActor (Result<String, Error>) -> Void) {
        queue.async {
            self.idleUnload?.cancel()
            let result = Result { try self.run(samples, modelPath: modelURL.path, language: language, prompt: prompt) }
            let unload = DispatchWorkItem { self.freeContext() }
            self.idleUnload = unload
            self.queue.asyncAfter(deadline: .now() + self.idleTimeout, execute: unload)
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(result) } }
        }
    }

    /// Освободить модель. Вызывать перед выходом: иначе Metal падает при завершении процесса.
    func unload() {
        queue.sync {
            idleUnload?.cancel()
            freeContext()
        }
    }

    private func freeContext() {
        if let context { whisper_free(context) }
        context = nil
        loadedPath = nil
    }

    private func run(_ input: [Float], modelPath: String, language: String, prompt: String) throws -> String {
        // Тишину не отдаём модели: на пустом звуке Whisper любит выдумывать «Продолжение следует…».
        let rms = sqrt(input.reduce(0) { $0 + $1 * $1 } / Float(max(input.count, 1)))
        guard input.count > 8_000, rms > 0.004 else { return "" }

        if loadedPath != modelPath {
            if let context { whisper_free(context) }
            var params = whisper_context_default_params()
            params.use_gpu = true
            context = whisper_init_from_file_with_params(modelPath, params)
            loadedPath = context == nil ? nil : modelPath
        }
        guard let context else { throw ProviderError.message(String(localized: "Couldn't load the speech model")) }

        // Whisper ждёт хотя бы секунду звука: короткие фразы дополняем тишиной.
        var samples = input
        if samples.count < 17_600 { samples += [Float](repeating: 0, count: 17_600 - samples.count) }
        let threads = Int32(max(1, min(8, ProcessInfo.processInfo.activeProcessorCount - 2)))

        // «Авто» выбирает только между русским и английским: украинский, китайский и прочие исключены.
        var lang = language
        if lang == "auto" {
            samples.withUnsafeBufferPointer { _ = whisper_pcm_to_mel(context, $0.baseAddress, Int32($0.count), threads) }
            var probs = [Float](repeating: 0, count: Int(whisper_lang_max_id()) + 1)
            _ = whisper_lang_auto_detect(context, 0, threads, &probs)
            lang = probs[Int(whisper_lang_id("ru"))] >= probs[Int(whisper_lang_id("en"))] ? "ru" : "en"
        }

        var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        params.n_threads = threads
        params.translate = false
        params.no_timestamps = true
        params.print_progress = false
        params.print_realtime = false
        params.print_timestamps = false
        params.print_special = false
        params.suppress_nst = true

        let status: Int32 = lang.withCString { langPointer in
            prompt.withCString { promptPointer in
                params.language = langPointer
                params.initial_prompt = prompt.isEmpty ? nil : promptPointer
                return samples.withUnsafeBufferPointer { whisper_full(context, params, $0.baseAddress, Int32($0.count)) }
            }
        }
        guard status == 0 else { throw ProviderError.message(String(localized: "Speech recognition failed")) }

        var text = ""
        for index in 0..<whisper_full_n_segments(context) {
            if let segment = whisper_full_get_segment_text(context, index) { text += String(cString: segment) }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Словарь

/// Словарь пользователя: подсказка для распознавания и замены после него.
enum Vocabulary {
    static func words(_ text: String = VoiceSettings.vocabulary) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Подсказка Whisper: какие слова ожидать и как их писать. Модель подхватывает и написание, и язык слов.
    static func prompt() -> String {
        let list = words()
        return list.isEmpty ? "" : list.joined(separator: ", ") + "."
    }

    /// Строки вида «как распознаёт → как надо» (подходят и «->», «=»).
    static func rules(_ text: String = VoiceSettings.replacements) -> [(from: String, to: String)] {
        text.components(separatedBy: "\n").compactMap { line in
            for separator in ["→", "->", "="] {
                let parts = line.components(separatedBy: separator)
                if parts.count == 2 {
                    let from = parts[0].trimmingCharacters(in: .whitespaces)
                    let to = parts[1].trimmingCharacters(in: .whitespaces)
                    if !from.isEmpty { return (from, to) }
                }
            }
            return nil
        }
    }

    /// Замены только целых слов и без учёта регистра: правило «бек → Bek» не тронет «бекон».
    static func apply(_ text: String) -> String {
        var result = text
        for rule in rules() {
            let pattern = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: rule.from) + #"(?![\p{L}\p{N}])"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { continue }
            result = regex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result),
                                                    withTemplate: NSRegularExpression.escapedTemplate(for: rule.to))
        }
        return result
    }
}
