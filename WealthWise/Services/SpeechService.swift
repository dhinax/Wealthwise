import Foundation
import AVFoundation
import Speech

/// Dictation for quick expense entry. Uses on-device recognition when the device supports it.
/// Not main-actor isolated on purpose: audio and recognition callbacks arrive on background threads.
final class SpeechService: ObservableObject {
    @Published var transcript = ""
    @Published var isRecording = false
    @Published var errorMessage: String?

    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func toggle() async {
        if isRecording { stop() } else { await start() }
    }

    func start() async {
        await MainActor.run { errorMessage = nil; transcript = "" }
        let speechOK: Bool = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
        }
        let micOK = await AVAudioApplication.requestRecordPermission()
        guard speechOK, micOK else {
            await publishError("Speech recognition or microphone access is turned off. Enable it in Settings > WealthWise.")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            await publishError("Speech recognition is not available right now.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
            request = req
            try SpeechService.startEngine(audioEngine, feeding: req)
            task = SpeechService.startTask(recognizer, request: req) { [weak self] text, finished in
                DispatchQueue.main.async {
                    if let text { self?.transcript = text }
                    if finished { self?.stop() }
                }
            }
            await MainActor.run { isRecording = true }
        } catch {
            stop()
            await publishError("Could not start recording.")
        }
    }

    func stop() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if Thread.isMainThread { isRecording = false } else { DispatchQueue.main.async { self.isRecording = false } }
    }

    @MainActor private func publishError(_ message: String) { errorMessage = message }

    // Kept nonisolated and static so the audio-thread closures are not inferred as main-actor closures.
    private static func startEngine(_ engine: AVAudioEngine, feeding request: SFSpeechAudioBufferRecognitionRequest) throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        engine.prepare()
        try engine.start()
    }

    private static func startTask(_ recognizer: SFSpeechRecognizer, request: SFSpeechAudioBufferRecognitionRequest,
                                  handler: @escaping (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            handler(result?.bestTranscription.formattedString, result?.isFinal == true || error != nil)
        }
    }
}
