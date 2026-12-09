import Foundation
import AVFoundation
import Speech
import UIKit
import CameraCore

/// Citeste alertele cu voce (in romana) si asculta ~8 secunde confirmarea:
/// „am înțeles”, „ok” sau „gata”.
final class VoiceService: NSObject, AVSpeechSynthesizerDelegate {
    var log: (String) -> Void = { _ in }
    var onListeningChanged: ((Bool) -> Void)?
    /// Rezultatul ultimei incercari de a asculta cu aplicatia in fundal (pentru ecranul de setari).
    private(set) var lastBackgroundListen: String?

    private let synth = AVSpeechSynthesizer()
    private var pendingUtterance: AVSpeechUtterance?
    private var afterSpeech: (() -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ro-RO"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeout: DispatchWorkItem?
    private var token = 0
    private(set) var isListening = false

    override init() {
        super.init()
        synth.delegate = self
    }

    // MARK: Ce se poate pe telefonul asta

    var hasRomanianVoice: Bool { AVSpeechSynthesisVoice(language: "ro-RO") != nil }
    var hasRomanianRecognizer: Bool { recognizer != nil }
    var recognizerAvailable: Bool { recognizer?.isAvailable ?? false }
    var recognizerOnDevice: Bool { recognizer?.supportsOnDeviceRecognition ?? false }
    var speechAuthorized: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }
    var micAuthorized: Bool { AVAudioApplication.shared.recordPermission == .granted }

    func requestPermissions(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async { done(status == .authorized && granted) }
            }
        }
    }

    // MARK: Sesiunea audio

    private func activate(record: Bool) {
        let s = AVAudioSession.sharedInstance()
        do {
            if record {
                // Microfon + difuzor; .duckOthers coboara radioul cat vorbeste/asculta.
                try s.setCategory(.playAndRecord, mode: .default,
                                  options: [.duckOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            } else {
                try s.setCategory(.playback, mode: .voicePrompt,
                                  options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            }
            try s.setActive(true)
        } catch {
            log("Sesiune audio: \(error.localizedDescription)")
        }
    }

    private func deactivate() {
        guard !synth.isSpeaking, !isListening else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Vorbit

    /// Citeste textul; daca `listen` e true si se poate, asculta apoi 8 secunde.
    func speak(_ text: String, listen: Bool, onConfirm: @escaping () -> Void) {
        stopListening()
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        let wantListen = listen && speechAuthorized && micAuthorized && recognizerAvailable
        if listen && !wantListen {
            log("Confirmarea vocală nu e disponibilă acum (permisiuni sau recunoaștere în română lipsă)")
        }
        activate(record: wantListen)
        let u = AVSpeechUtterance(string: AlertTexts.spoken(text))
        u.voice = AVSpeechSynthesisVoice(language: "ro-RO")
        u.volume = 1
        pendingUtterance = u
        afterSpeech = { [weak self] in
            guard let self else { return }
            if wantListen {
                self.listen(seconds: 8, onConfirm: onConfirm)
            } else {
                self.deactivate()
            }
        }
        synth.speak(u)
    }

    func say(_ text: String) {
        speak(text, listen: false, onConfirm: {})
    }

    func stopSpeaking() {
        afterSpeech = nil
        pendingUtterance = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.pendingUtterance else { return }
            self.pendingUtterance = nil
            let next = self.afterSpeech
            self.afterSpeech = nil
            next?()
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard utterance === self.pendingUtterance else { return }
            self.pendingUtterance = nil
            self.afterSpeech = nil
            self.deactivate()
        }
    }

    // MARK: Ascultat

    private func listen(seconds: Double, onConfirm: @escaping () -> Void) {
        let inBackground = UIApplication.shared.applicationState != .active
        guard let recognizer, recognizer.isAvailable else {
            log("Recunoașterea vocală în română nu e disponibilă acum")
            deactivate()
            return
        }
        token += 1
        let myToken = token
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.contextualStrings = ["am înțeles", "ok", "gata"]
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            note(background: inBackground, ok: false, "microfonul nu dă semnal (format audio gol)")
            deactivate()
            return
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            note(background: inBackground, ok: false, error.localizedDescription)
            deactivate()
            return
        }
        request = req
        isListening = true
        onListeningChanged?(true)
        note(background: inBackground, ok: true, nil)

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let heard = result?.bestTranscription.formattedString ?? ""
            let confirmed = VoiceMatcher.isConfirmation(heard)
            let finished = error != nil || (result?.isFinal ?? false)
            DispatchQueue.main.async {
                guard let self, self.token == myToken, self.isListening else { return }
                if confirmed {
                    self.log("Auzit: „\(heard)” → confirmat cu vocea")
                    self.stopListening()
                    onConfirm()
                } else if finished {
                    if !heard.isEmpty { self.log("Auzit: „\(heard)” (nu e confirmare)") }
                    self.stopListening()
                }
            }
        }

        let w = DispatchWorkItem { [weak self] in
            guard let self, self.token == myToken else { return }
            self.stopListening()
        }
        timeout = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    private func note(background: Bool, ok: Bool, _ detail: String?) {
        if ok {
            if background { lastBackgroundListen = "a mers (\(Self.now()))" }
            return
        }
        let msg = "Microfonul nu a pornit\(background ? " în fundal" : ""): \(detail ?? "")"
        log(msg)
        if background { lastBackgroundListen = "NU a mers (\(Self.now())): \(detail ?? "")" }
    }

    private static func now() -> String {
        let f = DateFormatter()
        f.dateFormat = "dd.MM HH:mm"
        return f.string(from: Date())
    }

    func stopListening() {
        timeout?.cancel()
        timeout = nil
        guard isListening else { return }
        isListening = false
        token += 1
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        onListeningChanged?(false)
        deactivate()
    }
}
