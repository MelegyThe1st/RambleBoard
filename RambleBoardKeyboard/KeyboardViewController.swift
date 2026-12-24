import SwiftUI
import UIKit

/// Snapshot stored before an AI insert/replace so the user can undo with one tap.
private struct AIUndoSnapshot {
    let insertedLength: Int
    let previousBeforeCursor: String
    let previousAfterCursor: String
    let wasSelectionReplace: Bool
}

public final class KeyboardViewController: UIInputViewController {
    private let viewModel = KeyboardViewModel()
    private let store = SharedStore.shared
    private let darwin = DarwinNotificationBridge.shared

    private var hostingController: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?
    private var observerTokens: [(RambleDarwinEvent, UUID)] = []
    private var sessionPollTimer: Timer?
    private var lastSpaceTapDate: Date?
    private var lastUndoSnapshot: AIUndoSnapshot?

    public override func viewDidLoad() {
        super.viewDidLoad()

        wireViewModelCallbacks()
        embedSwiftUIKeyboard()
        registerDarwinObservers()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        refreshAppearanceAndProxyState()
        syncSettingsFromStore()
        checkAndApplyPendingResult()
        refreshSessionStatus()
        darwin.post(.pingSession)
        startSessionPollTimer()
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionPollTimer?.invalidate()
        sessionPollTimer = nil
    }

    deinit {
        sessionPollTimer?.invalidate()
        for (event, token) in observerTokens {
            darwin.removeObserver(for: event, token: token)
        }
    }

    public override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        refreshAppearanceAndProxyState()
        updateAutoCapitalization()
        checkAndApplyPendingResult()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshAppearanceAndProxyState()
    }

    // MARK: - SwiftUI Embedding

    private func embedSwiftUIKeyboard() {
        let rootView = KeyboardRootView(viewModel: viewModel)
        let host = UIHostingController(rootView: rootView)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear

        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let height = view.heightAnchor.constraint(equalToConstant: 274)
        height.priority = .defaultHigh
        self.heightConstraint = height

        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height
        ])

        self.hostingController = host
    }

    // MARK: - ViewModel Wiring

    private func wireViewModelCallbacks() {
        viewModel.onInsertText = { [weak self] text in
            guard let self else { return }
            self.lastSpaceTapDate = nil
            self.textDocumentProxy.insertText(text)
            self.updateDraftPresence()
        }

        viewModel.onDeleteBackward = { [weak self] in
            guard let self else { return }
            self.lastSpaceTapDate = nil
            self.textDocumentProxy.deleteBackward()
            self.updateAutoCapitalization()
            self.updateDraftPresence()
        }

        viewModel.onDeleteWord = { [weak self] in
            guard let self else { return }
            self.deletePreviousWord()
            self.updateAutoCapitalization()
            self.updateDraftPresence()
        }

        viewModel.onSpaceTap = { [weak self] in
            self?.handleSpaceKey()
        }

        viewModel.onReturnTap = { [weak self] in
            guard let self else { return }
            self.lastSpaceTapDate = nil
            self.textDocumentProxy.insertText("\n")
            self.updateAutoCapitalization()
            self.updateDraftPresence()
        }

        viewModel.onMoveCursor = { [weak self] offset in
            self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        }

        viewModel.onNextKeyboard = { [weak self] in
            self?.advanceToNextInputMode()
        }

        viewModel.onTapRamblerMic = { [weak self] in
            self?.handleRamblerMicTap()
        }

        viewModel.onStopRamblerMic = { [weak self] in
            self?.handleRamblerStopTap()
        }

        viewModel.onCancelRamblerMic = { [weak self] in
            self?.handleRamblerCancelTap()
        }

        viewModel.onTapInlinePolish = { [weak self] in
            self?.handleInlinePolishTap()
        }

        viewModel.onTapUndoAI = { [weak self] in
            self?.undoLastAIAction()
        }

        viewModel.onOpenSettingsApp = { [weak self] in
            self?.openHostApp(url: AppConfig.settingsURL)
        }
    }

    // MARK: - Typing Helpers

    private func handleSpaceKey() {
        let now = Date()
        let before = textDocumentProxy.documentContextBeforeInput ?? ""

        // Double-space inserts ". " just like iOS system keyboard & Gboard
        if let last = lastSpaceTapDate,
           now.timeIntervalSince(last) < 0.32,
           before.hasSuffix(" "),
           let prevChar = before.dropLast().last,
           prevChar.isLetter || prevChar.isNumber {
            textDocumentProxy.deleteBackward()
            textDocumentProxy.insertText(". ")
            lastSpaceTapDate = nil
        } else {
            textDocumentProxy.insertText(" ")
            lastSpaceTapDate = now
        }

        if viewModel.page != .letters {
            viewModel.page = .letters
        }
        updateAutoCapitalization()
        updateDraftPresence()
    }

    private func deletePreviousWord() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard !before.isEmpty else {
            textDocumentProxy.deleteBackward()
            return
        }

        var count = 0
        var chars = before
        while let last = chars.last, last.isWhitespace {
            chars.removeLast()
            count += 1
        }
        while let last = chars.last, !last.isWhitespace {
            chars.removeLast()
            count += 1
        }
        for _ in 0..<max(1, count) {
            textDocumentProxy.deleteBackward()
        }
    }

    private func updateAutoCapitalization() {
        guard viewModel.page == .letters, viewModel.shiftState != .capsLock else { return }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if before.isEmpty {
            viewModel.shiftState = .shifted
            return
        }
        let trimmedEnd = before.trimmingCharacters(in: .whitespaces)
        if trimmedEnd.isEmpty || before.hasSuffix("\n") {
            viewModel.shiftState = .shifted
            return
        }
        if before.hasSuffix(" "), let last = trimmedEnd.last, ".!?".contains(last) {
            viewModel.shiftState = .shifted
            return
        }
        viewModel.shiftState = .off
    }

    private func refreshAppearanceAndProxyState() {
        let isDark: Bool
        switch textDocumentProxy.keyboardAppearance ?? .default {
        case .dark:
            isDark = true
        case .light:
            isDark = false
        default:
            isDark = traitCollection.userInterfaceStyle == .dark
        }
        viewModel.isDarkAppearance = isDark
        viewModel.needsInputModeSwitchKey = needsInputModeSwitchKey
        viewModel.hasFullAccess = hasFullAccess
        viewModel.returnKeyLabel = returnKeyTitle(for: textDocumentProxy.returnKeyType ?? .default)
        updateDraftPresence()
    }

    private func updateDraftPresence() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        let selected = textDocumentProxy.selectedText ?? ""
        let combined = (selected.isEmpty ? (before + after) : selected)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        viewModel.hasExistingDraft = !combined.isEmpty
    }

    private func returnKeyTitle(for type: UIReturnKeyType) -> String {
        switch type {
        case .go: return "go"
        case .google, .search, .yahoo: return "search"
        case .join: return "join"
        case .next: return "next"
        case .route: return "route"
        case .send: return "send"
        case .done: return "done"
        case .continue: return "continue"
        default: return "return"
        }
    }

    // MARK: - Rambler Dictation Flow

    private func handleRamblerMicTap() {
        viewModel.triggerActionHaptic()

        guard hasFullAccess else {
            viewModel.showTransientStatus("Turn on Allow Full Access in iOS Settings -> Keyboards -> RambleBoard.", isError: true, duration: 4.0)
            return
        }

        let settings = store.loadSettings()
        if store.isAppGroupAvailable && settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            viewModel.showTransientStatus("Add your Gemini API key in RambleBoard first.", isError: true, duration: 3.5)
            openHostApp(url: AppConfig.settingsURL)
            return
        }

        // Snapshot current text field context for Rambler voice-command editing
        let request = RambleRequestContext(
            existingBeforeCursor: textDocumentProxy.documentContextBeforeInput ?? "",
            existingAfterCursor: textDocumentProxy.documentContextAfterInput ?? "",
            selectedText: textDocumentProxy.selectedText ?? "",
            tone: viewModel.selectedTone,
            mode: settings.dictationMode
        )
        store.savePendingRequest(request)
        store.clearPendingResult()

        // If a Live Background Ramble Session is active (and App Group is connected),
        // record right inside the keyboard without switching apps!
        if store.isAppGroupAvailable && store.isBackgroundSessionActive {
            viewModel.phase = .recording
            viewModel.audioLevels = Array(repeating: 0.12, count: 16)
            darwin.post(.startRecording)
        } else {
            // Otherwise open the companion RambleBoard app to immediately capture audio
            // (and optionally arm a Live Session for subsequent taps).
            viewModel.showTransientStatus("Opening RambleBoard to capture voice...", isError: false, duration: 2.0)
            openHostApp(url: AppConfig.quickRecordURL)
        }
    }

    private func handleRamblerStopTap() {
        viewModel.triggerActionHaptic()
        viewModel.phase = .processing
        darwin.post(.stopRecording)
    }

    private func handleRamblerCancelTap() {
        viewModel.triggerKeyHaptic()
        viewModel.phase = .idle
        darwin.post(.cancelRecording)
    }

    // MARK: - Inline Text Polish (No Mic Needed)

    private func handleInlinePolishTap() {
        viewModel.triggerActionHaptic()

        guard hasFullAccess else {
            viewModel.showTransientStatus("Enable Allow Full Access to use AI Polish.", isError: true)
            return
        }
        guard !viewModel.isPolishingInline else { return }

        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let after = textDocumentProxy.documentContextAfterInput ?? ""
        let selected = textDocumentProxy.selectedText ?? ""
        let draft = selected.isEmpty ? (before + after) : selected
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            viewModel.showTransientStatus("Type or ramble some text first to polish it.", isError: false, duration: 2.0)
            return
        }

        let settings = store.loadSettings()
        let tone = viewModel.selectedTone
        viewModel.isPolishingInline = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.viewModel.isPolishingInline = false }
            do {
                let polished = try await GeminiRamblerClient.shared.polishText(
                    draft: draft,
                    tone: tone,
                    settings: settings
                )
                guard !polished.isEmpty else { return }

                let payload = RambleResultPayload(
                    requestID: UUID().uuidString,
                    action: .replace,
                    text: polished,
                    tone: tone,
                    replaceCharactersBeforeCursor: selected.isEmpty ? before.count : 0,
                    replaceCharactersAfterCursor: selected.isEmpty ? after.count : 0
                )
                self.applyRambleResult(payload)
                self.viewModel.showTransientStatus("Polished (\(tone.displayName))", isError: false, duration: 1.8)
            } catch {
                self.viewModel.showTransientStatus(error.localizedDescription, isError: true, duration: 3.5)
            }
        }
    }

    // MARK: - Applying Gemini Results & Undo

    private func checkAndApplyPendingResult() {
        guard let result = store.consumePendingResult() else { return }
        applyRambleResult(result)
    }

    private func applyRambleResult(_ result: RambleResultPayload) {
        let proxy = textDocumentProxy
        let currentBefore = proxy.documentContextBeforeInput ?? ""
        let currentAfter = proxy.documentContextAfterInput ?? ""
        let currentSelected = proxy.selectedText ?? ""

        switch result.action {
        case .noop:
            viewModel.showTransientStatus("Didn't catch any speech.", isError: false, duration: 2.0)

        case .insert:
            guard !result.text.isEmpty else { return }
            let textToInsert = smartSpacedInsertion(result.text, beforeCursor: currentBefore)
            lastUndoSnapshot = AIUndoSnapshot(
                insertedLength: textToInsert.count,
                previousBeforeCursor: "",
                previousAfterCursor: "",
                wasSelectionReplace: false
            )
            proxy.insertText(textToInsert)
            viewModel.canUndoAI = true
            viewModel.triggerActionHaptic()

        case .replace:
            guard !result.text.isEmpty else { return }
            if !currentSelected.isEmpty {
                lastUndoSnapshot = AIUndoSnapshot(
                    insertedLength: result.text.count,
                    previousBeforeCursor: currentSelected,
                    previousAfterCursor: "",
                    wasSelectionReplace: true
                )
                proxy.insertText(result.text)
            } else {
                let deleteBefore = result.replaceCharactersBeforeCursor > 0
                    ? min(result.replaceCharactersBeforeCursor, currentBefore.count)
                    : currentBefore.count
                let deleteAfter = result.replaceCharactersAfterCursor > 0
                    ? min(result.replaceCharactersAfterCursor, currentAfter.count)
                    : currentAfter.count

                lastUndoSnapshot = AIUndoSnapshot(
                    insertedLength: result.text.count,
                    previousBeforeCursor: String(currentBefore.suffix(deleteBefore)),
                    previousAfterCursor: String(currentAfter.prefix(deleteAfter)),
                    wasSelectionReplace: false
                )

                if deleteAfter > 0 {
                    proxy.adjustTextPosition(byCharacterOffset: deleteAfter)
                    for _ in 0..<(deleteBefore + deleteAfter) {
                        proxy.deleteBackward()
                    }
                } else {
                    for _ in 0..<deleteBefore {
                        proxy.deleteBackward()
                    }
                }
                proxy.insertText(result.text)
            }
            viewModel.canUndoAI = true
            viewModel.triggerActionHaptic()

        case .delete:
            let deleteBefore = currentBefore.count
            let deleteAfter = currentAfter.count
            lastUndoSnapshot = AIUndoSnapshot(
                insertedLength: 0,
                previousBeforeCursor: currentBefore,
                previousAfterCursor: currentAfter,
                wasSelectionReplace: false
            )
            if deleteAfter > 0 {
                proxy.adjustTextPosition(byCharacterOffset: deleteAfter)
            }
            for _ in 0..<(deleteBefore + deleteAfter) {
                proxy.deleteBackward()
            }
            viewModel.canUndoAI = true
            viewModel.triggerActionHaptic()
        }

        viewModel.phase = .idle
        updateAutoCapitalization()
        updateDraftPresence()
    }

    private func undoLastAIAction() {
        guard let snapshot = lastUndoSnapshot else { return }
        viewModel.triggerKeyHaptic()

        for _ in 0..<snapshot.insertedLength {
            textDocumentProxy.deleteBackward()
        }
        if !snapshot.previousBeforeCursor.isEmpty {
            textDocumentProxy.insertText(snapshot.previousBeforeCursor)
        }
        if !snapshot.previousAfterCursor.isEmpty {
            textDocumentProxy.insertText(snapshot.previousAfterCursor)
            textDocumentProxy.adjustTextPosition(byCharacterOffset: -snapshot.previousAfterCursor.count)
        }

        lastUndoSnapshot = nil
        viewModel.canUndoAI = false
        updateAutoCapitalization()
        updateDraftPresence()
        viewModel.showTransientStatus("Undid Rambler edit", isError: false, duration: 1.4)
    }

    private func smartSpacedInsertion(_ text: String, beforeCursor: String) -> String {
        guard let lastChar = beforeCursor.last,
              !lastChar.isWhitespace,
              !lastChar.isNewline,
              !"([{\"'".contains(lastChar),
              let firstNew = text.first,
              !firstNew.isWhitespace,
              !".,!?;:)]}\"'".contains(firstNew) else {
            return text
        }
        return " " + text
    }

    // MARK: - Darwin IPC & Store Sync

    private func syncSettingsFromStore() {
        let settings = store.loadSettings()
        viewModel.selectedTone = settings.defaultTone
        viewModel.dictationMode = settings.dictationMode
        viewModel.hapticsEnabled = settings.hapticsEnabled
    }

    private func refreshSessionStatus() {
        viewModel.isSessionLive = store.isAppGroupAvailable && store.isBackgroundSessionActive
        let currentPhase = store.dictationPhase
        if viewModel.isSessionLive {
            viewModel.phase = (currentPhase == .completed || currentPhase == .error) ? .idle : currentPhase
        } else {
            viewModel.phase = .idle
        }
    }

    private func startSessionPollTimer() {
        sessionPollTimer?.invalidate()
        sessionPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshSessionStatus()
            }
        }
    }

    private func registerDarwinObservers() {
        observerTokens.append((
            .stateDidChange,
            darwin.observe(.stateDidChange) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let newPhase = self.store.dictationPhase
                    self.viewModel.isSessionLive = self.store.isAppGroupAvailable && self.store.isBackgroundSessionActive

                    switch newPhase {
                    case .recording:
                        self.viewModel.phase = .recording
                    case .processing:
                        self.viewModel.phase = .processing
                    case .completed:
                        self.checkAndApplyPendingResult()
                        self.viewModel.phase = .idle
                    case .error:
                        self.viewModel.phase = .idle
                        if let msg = self.store.lastErrorMessage {
                            self.viewModel.showTransientStatus(msg, isError: true, duration: 4.0)
                        }
                    case .idle:
                        self.viewModel.phase = .idle
                    }
                }
            }
        ))

        observerTokens.append((
            .audioLevelDidUpdate,
            darwin.observe(.audioLevelDidUpdate) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.viewModel.phase == .recording else { return }
                    let levels = self.store.audioLevels
                    if !levels.isEmpty {
                        self.viewModel.audioLevels = levels
                    }
                }
            }
        ))

        observerTokens.append((
            .resultReady,
            darwin.observe(.resultReady) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.checkAndApplyPendingResult()
                }
            }
        ))

        observerTokens.append((
            .sessionHeartbeat,
            darwin.observe(.sessionHeartbeat) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.viewModel.isSessionLive = true
                }
            }
        ))
    }

    // MARK: - Open Companion App (Extension-Safe API)

    private func openHostApp(url: URL) {
        if let context = self.extensionContext {
            context.open(url) { [weak self] success in
                if !success {
                    Task { @MainActor [weak self] in
                        self?.viewModel.pendingOpenURL = url
                    }
                }
            }
        } else {
            viewModel.pendingOpenURL = url
        }
    }
}
