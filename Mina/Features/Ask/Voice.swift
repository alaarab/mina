import AVFoundation
import Combine
import Foundation
import Speech

/// On-device dictation for the Ask composer. Refuses to run if the phone
/// can't recognise speech locally, so nothing is sent to a server.
@MainActor
final class Dictation: ObservableObject {
    /// One value, so the last words and the end of listening arrive together.
    struct State: Equatable {
        var text = ""
        var listening = false
        /// The parent finished talking, as opposed to a phone call, an error or
        /// Ask closing cutting them off.
        var complete = false
    }

    @Published private(set) var state = State()
    @Published var problem: String?
    var listening: Bool { state.listening }

    private let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Names the dictation under way. A permission prompt answered late, or a
    /// result still in flight, checks it before touching anything.
    private var current = 0
    private var finishing = false
    private var interruptions: Set<AnyCancellable> = []

    init() {
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
                self?.stop()
            }
            .store(in: &interruptions)
        // Headphones coming or going stops the engine without an error.
        center.publisher(for: Notification.Name.AVAudioEngineConfigurationChange, object: engine)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.listening, !self.finishing, !self.engine.isRunning else { return }
                self.stop()
            }
            .store(in: &interruptions)
    }

    func toggle() {
        if listening { finish() } else { Task { await start() } }
    }

    private func start() async {
        current += 1
        let mine = current
        problem = nil
        guard let recognizer, recognizer.isAvailable else { problem = "Speech recognition isn't available on this phone."; return }
        guard recognizer.supportsOnDeviceRecognition else { problem = "This phone can't recognise speech on-device, so dictation is off to keep everything private."; return }
        let speech = await withCheckedContinuation { (done: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0) }
        }
        guard mine == current else { return }
        guard speech == .authorized else { problem = "Allow speech recognition for Mina in Settings to dictate."; return }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mine == current else { return }
        guard mic else { problem = "Allow the microphone for Mina in Settings to dictate."; return }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            self.request = request
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            // With no input to be had, during a call for one, the format is
            // 0 Hz, and tapping that is a crash rather than an error.
            guard format.sampleRate > 0, format.channelCount > 0 else {
                problem = "Something else is using the microphone. Try again in a moment."
                stop()
                return
            }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            engine.prepare()
            try engine.start()
            state = State(listening: true)
            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString ?? ""
                let done = result?.isFinal == true, failed = error != nil
                Task { @MainActor in
                    guard let self, self.current == mine else { return }
                    if !text.isEmpty { self.state.text = text }
                    if done || failed { self.end(complete: done || self.finishing) }
                }
            }
        } catch {
            problem = "Couldn't start the microphone: \(error.localizedDescription)"
            stop()
        }
    }

    /// The parent tapped the mic to end it: stop recording, then give the
    /// recogniser a moment for the word it was still working on.
    private func finish() {
        guard !finishing else { return }
        finishing = true
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        let mine = current
        Task {
            try? await Task.sleep(for: .seconds(1))
            if current == mine { end(complete: true) }
        }
    }

    /// Ends it at once: Ask closed, a question was sent, or something else
    /// took the microphone. Also calls off one still waiting on a permission.
    func stop() { end(complete: false) }

    private func end(complete: Bool) {
        current += 1
        finishing = false
        guard let request else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request.endAudio()
        task?.cancel()
        task = nil
        self.request = nil
        state.listening = false
        state.complete = complete
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Reads answers aloud with the best voice installed for the user's language.
@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let key = "askSpeaks"
    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    static var voice: AVSpeechSynthesisVoice? {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language }
        return candidates.first { $0.quality == .premium } ?? candidates.first { $0.quality == .enhanced } ?? AVSpeechSynthesisVoice(language: language)
    }

    func speak(_ text: String) {
        stop()
        let cleaned = text.replacingOccurrences(of: #"[*_#`]"#, with: "", options: .regularExpression)
        guard !cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.voice = Self.voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        utterance.pitchMultiplier = 1.0
        current = utterance
        synthesizer.speak(utterance)
    }

    func stop() {
        guard current != nil else { return }
        synthesizer.stopSpeaking(at: .immediate)
        release()
    }

    /// Gives the audio back, or the white noise playing in another app stays
    /// turned down after the answer is over.
    private func release() {
        current = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finished = ObjectIdentifier(utterance)
        Task { @MainActor in
            // Not if a newer answer, or the microphone, has the audio by now.
            if let current = self.current, ObjectIdentifier(current) == finished { self.release() }
        }
    }
}
