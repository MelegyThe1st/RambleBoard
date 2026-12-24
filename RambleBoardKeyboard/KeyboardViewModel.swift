import Combine
import Foundation
import UIKit

@MainActor
public final class KeyboardViewModel: ObservableObject {
    // MARK: - QWERTY State
    @Published public var page: KeyboardPage = .letters
    @Published public var shiftState: ShiftState = .shifted
    @Published public var isDarkAppearance: Bool = false
    @Published public var needsInputModeSwitchKey: Bool = true
    @Published public var returnKeyLabel: String = "return"
    @Published public var hasFullAccess: Bool = false

    // MARK: - Rambler State
    @Published public var selectedTone: RambleTone = .natural
    @Published public var dictationMode: RambleDictationMode = .rambler
    @Published public var isSessionLive: Bool = false
    @Published public var phase: DictationPhase = .idle
    @Published public var audioLevels: [Float] = Array(repeating: 0.12, count: 16)
    @Published public var hasExistingDraft: Bool = false
    @Published public var isPolishingInline: Bool = false
    @Published public var canUndoAI: Bool = false
    @Published public var statusBanner: String?
    @Published public var isStatusError: Bool = false
    @Published public var hapticsEnabled: Bool = true
    @Published public var pendingOpenURL: URL?

    // MARK: - Callbacks to UIInputViewController
    public var onInsertText: ((String) -> Void)?
    public var onDeleteBackward: (() -> Void)?
    public var onDeleteWord: (() -> Void)?
    public var onSpaceTap: (() -> Void)?
    public var onReturnTap: (() -> Void)?
    public var onMoveCursor: ((Int) -> Void)?
    public var onNextKeyboard: (() -> Void)?
    public var onTapRamblerMic: (() -> Void)?
    public var onStopRamblerMic: (() -> Void)?
    public var onCancelRamblerMic: (() -> Void)?
    public var onTapInlinePolish: (() -> Void)?
    public var onTapUndoAI: (() -> Void)?
    public var onOpenSettingsApp: (() -> Void)?

    private var lastShiftTapTime: Date?
    private let impactLight = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)

    public init() {
        let settings = SharedStore.shared.loadSettings()
        self.selectedTone = settings.defaultTone
        self.dictationMode = settings.dictationMode
        self.hapticsEnabled = settings.hapticsEnabled
    }

    public func triggerKeyHaptic() {
        guard hapticsEnabled else { return }
        impactLight.impactOccurred()
    }

    public func triggerActionHaptic() {
        guard hapticsEnabled else { return }
        impactMedium.impactOccurred()
    }

    public func handleCharacterTap(_ raw: String) {
        triggerKeyHaptic()
        let text: String
        if page == .letters && shiftState.isUppercased {
            text = raw.uppercased()
        } else {
            text = raw
        }
        onInsertText?(text)

        if page == .letters && shiftState == .shifted {
            shiftState = .off
        }
    }

    public func handleShiftTap() {
        triggerKeyHaptic()
        let now = Date()
        if let last = lastShiftTapTime, now.timeIntervalSince(last) < 0.32 {
            shiftState = (shiftState == .capsLock) ? .off : .capsLock
            lastShiftTapTime = nil
        } else {
            switch shiftState {
            case .off:
                shiftState = .shifted
            case .shifted, .capsLock:
                shiftState = .off
            }
            lastShiftTapTime = now
        }
    }

    public func cycleTone() {
        triggerKeyHaptic()
        selectedTone = selectedTone.next
        var settings = SharedStore.shared.loadSettings()
        settings.defaultTone = selectedTone
        SharedStore.shared.saveSettings(settings)
        showTransientStatus("Style: \(selectedTone.displayName)", isError: false, duration: 1.4)
    }

    public func showTransientStatus(_ message: String, isError: Bool, duration: Double = 3.0) {
        statusBanner = message
        isStatusError = isError
        let capturedMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, self.statusBanner == capturedMessage else { return }
            self.statusBanner = nil
            self.isStatusError = false
        }
    }
}
