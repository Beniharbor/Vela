import Speech
import AVFoundation
import os

/// Live, on-device keyword spot for the "watermelon" voice stop-word. Whisper
/// only transcribes after recording ends, so stopping by voice needs a second,
/// low-latency recognizer running alongside the raw capture just to catch this
/// one word — on-device only (requiresOnDeviceRecognition), nothing leaves the Mac.
final class WatchwordListener {
    static let word = "watermelon"

    /// Built per take and dropped on stop(). A live SFSpeechRecognizer is a
    /// standing speech session as far as the system is concerned; idle Vela
    /// should hold no voice-input state at all, so other apps' audio is never
    /// competing with a recognizer that isn't being used.
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var fired = false
    /// Locales to try, in order — the first with on-device support is used.
    private let locales: [String]
    /// False for a preview-only listener in another language.
    private let detectsWord: Bool

    init(locales: [String] = ["en-US"], detectsWord: Bool = true) {
        self.locales = locales
        self.detectsWord = detectsWord
    }
    private let log = Logger(subsystem: "com.vela.app", category: "watchword")

    /// Fired once per take, hopped to the main actor, the moment "watermelon" is heard.
    var onDetected: (() -> Void)?

    /// Live preview: the running partial transcript of the take, hopped to the
    /// main actor on every update. Rough (en-US only, no cleanup) — the pasted
    /// text still comes from the real engine after recording stops.
    var onPartial: ((String) -> Void)?

    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// Call once recording has actually started (mirrors AudioRecorder.start()).
    @discardableResult
    func start() -> Bool {
        fired = false
        let recognizer = locales.lazy
            .compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
            .first { $0.isAvailable && $0.supportsOnDeviceRecognition }
        self.recognizer = recognizer
        guard let recognizer else {
            log.info("Speech recognizer unavailable for \(self.locales.joined(separator: ", "), privacy: .public)")
            return false
        }
        committed = ""
        lastPartial = ""
        generation += 1
        beginTask(generation: generation)
        return true
    }

    /// Text from earlier recognizer segments of this take. The recognizer
    /// finalizes (or restarts its partials from scratch) after a pause or its
    /// time limit, which used to wipe the preview; we bank each segment here
    /// and keep appending to it instead.
    private var committed = ""
    private var lastPartial = ""
    private var generation = 0
    private let lock = NSLock()

    private func join(_ a: String, _ b: String) -> String {
        a.isEmpty ? b : (b.isEmpty ? a : a + " " + b)
    }

    private func beginTask(generation gen: Int) {
        guard let recognizer else { return }
        let detectsWord = self.detectsWord
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        lock.lock()
        self.request = request
        lock.unlock()
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self, gen == self.generation else { return }
            if let error {
                self.log.error("Watchword recognition error: \(error.localizedDescription, privacy: .public)")
            }
            if let result {
                let partial = result.bestTranscription.formattedString
                if detectsWord, partial.lowercased().contains(Self.word) {
                    Task { @MainActor [weak self] in
                        guard let self, !self.fired else { return }
                        self.fired = true
                        self.onDetected?()
                    }
                } else {
                    // A partial that collapses to far less than before means a new segment began.
                    if partial.count * 2 < self.lastPartial.count {
                        self.committed = self.join(self.committed, self.lastPartial)
                    }
                    self.lastPartial = partial
                    let shown = self.join(self.committed, partial)
                    Task { @MainActor [weak self] in self?.onPartial?(shown) }
                }
            }
            if error != nil || result?.isFinal == true {
                // Segment ended while the take is still going: bank it and start a fresh task.
                self.committed = self.join(self.committed, self.lastPartial)
                self.lastPartial = ""
                self.lock.lock()
                let stillRunning = self.request === request
                self.lock.unlock()
                if stillRunning {
                    self.generation += 1
                    self.beginTask(generation: self.generation)
                }
            }
        }
    }

    /// Feed a raw mic buffer — called on the audio thread, same as AudioRecorder.append.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let r = request
        lock.unlock()
        r?.append(buffer)
    }

    func stop() {
        generation += 1
        lock.lock()
        let r = request
        request = nil
        lock.unlock()
        r?.endAudio()
        task?.cancel()
        task = nil
        recognizer = nil
    }
}
