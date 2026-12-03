import AVFoundation
import Speech

/// The dictation widget's speech recognizer (Dictation.kt on Android).
///
/// Every session has an id; its events go to the panel as `window.onAndroidSpeech(kind, text, id)` with the kinds
/// Android sends: "ready", "partial", "end", "final" and "error" (Android's numeric codes where the panel knows them:
/// "7" no match, "2" network, or "permission", "permission-blocked", "unavailable", "offline-unavailable").
/// The microphone is open only during a session, at most a minute. Nothing is stored.
@MainActor
final class Dictation {
    private static let maxDuration: UInt64 = 60
    nonisolated private static let maxChars = 2000

    private let send: @MainActor (_ kind: String, _ text: String, _ id: Int) -> Void
    private var lastID = 0
    private var session = 0
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var limit: Task<Void, Never>?

    init(send: @escaping @MainActor (_ kind: String, _ text: String, _ id: Int) -> Void) {
        self.send = send
    }

    var available: Bool { SFSpeechRecognizer()?.isAvailable == true }

    /// Starts a session after the permissions are settled and returns its id at once, like Android.
    func start(lang: String, offline: Bool) -> Int {
        cancelAll()
        lastID += 1
        let id = lastID
        Task { await begin(id: id, lang: lang, offline: offline) }
        return id
    }

    func stop(_ id: Int) {
        guard id == session else { return }
        stopAudio()
        request?.endAudio()
        send("end", "", id)
    }

    func cancel(_ id: Int) {
        if id == lastID { lastID += 1 } // a session still asking for permission must not start
        guard id == session else { return }
        end()
    }

    func cancelAll() { cancel(lastID) }

    private func begin(id: Int, lang: String, offline: Bool) async {
        let status = await Self.speechAuthorization()
        guard id == lastID else { return }
        switch status {
        case .authorized: break
        case .denied, .restricted: send("error", "permission-blocked", id); return
        default: send("error", "permission", id); return
        }
        guard await AVAudioApplication.requestRecordPermission(), id == lastID else {
            if id == lastID { send("error", "permission-blocked", id) }
            return
        }
        let recognizer = lang.isEmpty ? SFSpeechRecognizer() : SFSpeechRecognizer(locale: Locale(identifier: lang))
        guard let recognizer, recognizer.isAvailable else { send("error", "unavailable", id); return }
        if offline, !recognizer.supportsOnDeviceRecognition { send("error", "offline-unavailable", id); return }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = offline
        let engine = AVAudioEngine()
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0), block: Self.tap(into: request))
            engine.prepare()
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            send("error", "unavailable", id)
            return
        }
        self.engine = engine
        self.request = request
        session = id
        task = recognizer.recognitionTask(with: request, resultHandler: Self.results { [weak self] text, final, error in
            self?.recognized(id: id, text: text, final: final, error: error)
        })
        limit = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.maxDuration * 1_000_000_000)
            if !Task.isCancelled { self?.stop(id) }
        }
        send("ready", "", id)
    }

    private func recognized(id: Int, text: String?, final: Bool, error: String?) {
        guard id == session else { return }
        if final {
            end()
            send("final", text ?? "", id)
        } else if let error {
            end()
            send("error", error, id)
        } else if let text {
            send("partial", text, id)
        }
    }

    private func stopAudio() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func end() {
        limit?.cancel()
        limit = nil
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
        session = 0
    }

    // Built outside the main actor: the audio tap and the recognizer call these on their own threads.
    nonisolated private static func tap(into request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in request.append(buffer) }
    }

    nonisolated private static func results(
        _ deliver: @escaping @MainActor (_ text: String?, _ final: Bool, _ error: String?) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result.map { String($0.bestTranscription.formattedString.prefix(maxChars)) }
            let final = result?.isFinal == true
            let code = (error as NSError?).map { $0.code == 1110 ? "7" : "2" } // 1110: no speech detected
            Task { @MainActor in deliver(text, final, code) }
        }
    }

    private static func speechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }
}
