import AVFoundation
import AppKit
import SwiftUI

/// 听稿校对：macOS 原生 AVSpeechSynthesizer（离线、零依赖），支持从光标/选区朗读、倍速与实时高亮
@MainActor
final class SpeechProofreader: NSObject, ObservableObject, @preconcurrency AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false
    @Published private(set) var isPaused = false
    @Published var speedMultiplier: Double = 1.25 { didSet { UserDefaults.standard.set(speedMultiplier, forKey: "speechSpeed") } }

    private let synth = AVSpeechSynthesizer()
    private var baseOffset = 0
    private var onHighlight: ((NSRange) -> Void)?

    override init() {
        super.init()
        let saved = UserDefaults.standard.double(forKey: "speechSpeed")
        if saved >= 0.7 && saved <= 2.2 { speedMultiplier = saved }
        synth.delegate = self
    }

    func speak(_ text: String, baseOffset: Int = 0, onHighlight: ((NSRange) -> Void)? = nil) {
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        self.baseOffset = baseOffset
        self.onHighlight = onHighlight
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        // AVSpeechUtteranceDefaultSpeechRate (~0.5) 对应 1.0x
        let raw = Float(AVSpeechUtteranceDefaultSpeechRate) * Float(speedMultiplier)
        u.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, raw))
        isSpeaking = true
        isPaused = false
        synth.speak(u)
    }

    func togglePause() {
        guard isSpeaking else { return }
        if isPaused {
            synth.continueSpeaking()
            isPaused = false
        } else {
            synth.pauseSpeaking(at: .word)
            isPaused = true
        }
    }

    func stop() {
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        isSpeaking = false
        isPaused = false
        onHighlight = nil
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        let r = NSRange(location: baseOffset + characterRange.location, length: characterRange.length)
        onHighlight?(r)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        isSpeaking = false
        isPaused = false
        onHighlight = nil
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        isSpeaking = false
        isPaused = false
        onHighlight = nil
    }
}

/// 码字冲刺：定时（如 25 分钟）或定字（如 1500 字），温和提示不锁屏
@MainActor
final class WritingSprint: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case timed = "定时"
        case words = "定字"
        var id: String { rawValue }
    }

    @Published var mode: Mode = .timed
    @Published var targetMinutes = 25
    @Published var targetWords = 1500
    @Published private(set) var active = false
    @Published private(set) var remainingSeconds = 0
    @Published private(set) var startTotalWords = 0
    @Published var finishedBanner: String?

    private var timerTask: Task<Void, Never>?

    func start(currentTotalWords: Int) {
        stop()
        finishedBanner = nil
        startTotalWords = currentTotalWords
        active = true
        remainingSeconds = mode == .timed ? targetMinutes * 60 : 0
        if mode == .timed {
            timerTask = Task { @MainActor [weak self] in
                while let self, !Task.isCancelled, self.active, self.remainingSeconds > 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, self.active else { break }
                    self.remainingSeconds -= 1
                    if self.remainingSeconds <= 0 {
                        self.finish(currentTotalWords: nil)
                    }
                }
            }
        }
    }

    func updateProgress(currentTotalWords: Int) {
        guard active else { return }
        let written = max(0, currentTotalWords - startTotalWords)
        if mode == .words && written >= targetWords {
            finish(currentTotalWords: currentTotalWords)
        }
    }

    func written(currentTotalWords: Int) -> Int { max(0, currentTotalWords - startTotalWords) }

    func stop() {
        timerTask?.cancel()
        timerTask = nil
        active = false
    }

    private func finish(currentTotalWords: Int?) {
        stop()
        NSSound(named: "Glass")?.play()
        if let cur = currentTotalWords {
            finishedBanner = "冲刺完成！本次净写 \(max(0, cur - startTotalWords)) 字。"
        } else {
            finishedBanner = "定时冲刺完成！"
        }
    }

    var formattedRemaining: String {
        String(format: "%02d:%02d", remainingSeconds / 60, remainingSeconds % 60)
    }
}

/// 中文成对标点自动补全与跳过（纯函数，便于属性测试）
enum AutoPair {
    static let pairs: [String: String] = [
        "“": "”", "‘": "’", "「": "」", "『": "』", "（": "）", "【": "】", "《": "》",
    ]
    static let closings: Set<String> = Set(pairs.values)

    static func closing(for open: String) -> String? { pairs[open] }
    static func isClosing(_ s: String) -> Bool { closings.contains(s) }
}
