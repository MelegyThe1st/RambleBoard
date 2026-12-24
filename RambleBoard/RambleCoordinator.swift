import Combine
import Foundation
import UIKit

/// Central coordinator in the RambleBoard host app.
/// Bridges keyboard IPC commands (via Darwin notifications + App Group SharedStore),
/// background audio capture, and Google Gemini API processing.
@MainActor
public final class RambleCoordinator: ObservableObject {
    public static let shared = RambleCoordinator()

    @Published public var settings: RambleSettings
    @Published public var history: [RambleHistoryItem]
    @Published public var isSessionActive: Bool = false
    @Published public var sessionExpiresAt: Date?
    @Published public var phase: DictationPhase = .idle
    @Published public var audioLevels: [Float] = Array(repeating: 0.08, count: 16)
    @Published public var statusMessage: String?
    @Published public var lastQuickResult: String?
    @Published public var showQuickRecordSheet: Bool = false
    @Published public var selectedTab: Int = 0
    @Published public var hasMicPermission: Bool = false
    @Published public var isKeyboardInstalled: Bool = false

    private let audioManager = AudioSessionManager()
    private let store = SharedStore.shared
    private let darwin = DarwinNotificationBridge.shared

    private var heartbeatTimer: Timer?
    private var activeTask: Task<Void, Never>?
    private var observerTokens: [(RambleDarwinEvent, UUID)] = []

    private init() {
        self.settings = store.loadSettings()
        self.history = store.loadHistory()
        self.hasMicPermission = audioManager.hasMicrophonePermission
        self.isKeyboardInstalled = Self.detectKeyboardInstalled()

        configureAudioCallbacks()
        registerDarwinObservers()
    }

    // MARK: - Settings & Environment Checks

    public func updateSettings(_ updated: RambleSettings) {
        self.settings = updated
        store.saveSettings(updated)
    }

    public func refreshSystemStatus() {
        hasMicPermission = audioManager.hasMicrophonePermission
        isKeyboardInstalled = Self.detectKeyboardInstalled()
        history = store.loadHistory()
        settings = store.loadSettings()
    }

    public func requestMicrophoneAccess() async {
        let granted = await audioManager.requestMicrophonePermission()
        hasMicPermission = granted
        if !granted {
            statusMessage = "Enable Microphone access in iOS Settings -> RambleBoard."
        }
    }

    public static func detectKeyboardInstalled() -> Bool {
        guard let keyboards = UserDefaults.standard.object(forKey: "AppleKeyboards") as? [String],
              let bundleID = Bundle.main.bundleIdentifier else {
            return false
        }
        return keyboards.contains { $0.hasPrefix(bundleID) }
    }

    // MARK: - URL Deep Link Handling

    public func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == AppConfig.urlScheme else { return }
        let host = url.host?.lowercased() ?? ""

        switch host {
        case "session":
            selectedTab = 0
            Task {
                await startLiveSession()
            }
        case "record":
            selectedTab = 0
            lastQuickResult = nil
            statusMessage = nil
            showQuickRecordSheet = true
            Task {
                await beginQuickRecord()
            }
        case "settings":
            selectedTab = 2
        default:
            break
        }
    }

    // MARK: - Live Background Session Management

    public func startLiveSession() async {
        if !audioManager.hasMicrophonePermission {
            let granted = await audioManager.requestMicrophonePermission()
            hasMicPermission = granted
            guard granted else {
                setError("Microphone permission denied. Enable it in iOS Settings.")
                return
            }
        }

        do {
            try audioManager.startSession()
            let timeout = max(1, settings.sessionTimeoutMinutes)
            let expiry = Date().addingTimeInterval(TimeInterval(timeout * 60))

            isSessionActive = true
            sessionExpiresAt = expiry
            statusMessage = "Session active — switch to any app and tap the Rambler mic!"

            store.isBackgroundSessionActive = true
            store.setSessionExpiration(expiry)
            store.dictationPhase = .idle
            store.lastErrorMessage = nil

            startHeartbeatTimer()
            darwin.post(.sessionHeartbeat)
            darwin.post(.stateDidChange)
        } catch {
            setError(error.localizedDescription)
        }
    }

    public func stopLiveSession(reason: String? = nil) {
        activeTask?.cancel()
        activeTask = nil
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil

        audioManager.stopSession()
        isSessionActive = false
        sessionExpiresAt = nil
        phase = .idle
        audioLevels = Array(repeating: 0.08, count: 16)
        if let reason {
            statusMessage = reason
        }

        store.isBackgroundSessionActive = false
        store.dictationPhase = .idle
        store.audioLevels = audioLevels
        darwin.post(.stateDidChange)
    }

    public func toggleLiveSession() async {
        if isSessionActive {
            stopLiveSession(reason: "Ramble Session ended.")
        } else {
            await startLiveSession()
        }
    }

    // MARK: - Capture & Gemini Pipeline

    public func beginQuickRecord() async {
        if !isSessionActive {
            await startLiveSession()
        }
        guard isSessionActive else { return }
        startCaptureFromTrigger()
    }

    public func startCaptureFromTrigger() {
        activeTask?.cancel()
        activeTask = nil
        lastQuickResult = nil
        statusMessage = nil

        do {
            try audioManager.beginCapture()
            phase = .recording
            extendSessionExpiration()

            store.dictationPhase = .recording
            store.lastErrorMessage = nil
            darwin.post(.stateDidChange)
        } catch {
            setError(error.localizedDescription)
        }
    }

    public func stopCaptureAndProcess(keepSessionAfter: Bool = true) {
        guard phase == .recording else { return }

        let clip: RecordedAudioClip
        do {
            clip = try audioManager.finishCapture()
        } catch {
            setError(error.localizedDescription)
            return
        }

        phase = .processing
        store.dictationPhase = .processing
        store.lastErrorMessage = nil
        darwin.post(.stateDidChange)

        let currentSettings = store.loadSettings()
        self.settings = currentSettings
        let pendingContext = store.loadPendingRequest()
        let activeTone = pendingContext?.tone ?? currentSettings.defaultTone

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let output = try await GeminiRamblerClient.shared.processAudio(
                    audioData: clip.data,
                    mimeType: clip.mimeType,
                    context: pendingContext,
                    settings: currentSettings
                )
                try Task.checkCancellation()

                let replaceBefore = pendingContext?.existingBeforeCursor.count ?? 0
                let replaceAfter = pendingContext?.existingAfterCursor.count ?? 0

                let payload = RambleResultPayload(
                    requestID: pendingContext?.requestID ?? UUID().uuidString,
                    action: output.action,
                    text: output.text,
                    tone: activeTone,
                    replaceCharactersBeforeCursor: replaceBefore,
                    replaceCharactersAfterCursor: replaceAfter,
                    createdAt: Date(),
                    consumed: false
                )

                self.store.savePendingResult(payload)
                self.store.clearPendingRequest()
                self.store.dictationPhase = .completed
                self.phase = .completed
                self.lastQuickResult = output.text.isEmpty ? "(No speech detected)" : output.text
                self.extendSessionExpiration()

                if currentSettings.saveHistory, !output.text.isEmpty, output.action != .noop {
                    let historyItem = RambleHistoryItem(
                        text: output.text,
                        action: output.action,
                        tone: activeTone,
                        durationSeconds: clip.durationSeconds
                    )
                    self.store.appendHistory(historyItem)
                    self.history = self.store.loadHistory()
                }

                self.darwin.post(.resultReady)
                self.darwin.post(.stateDidChange)

                if !keepSessionAfter {
                    self.stopLiveSession()
                } else {
                    // Return to idle shortly after emitting result so keyboard stays ready
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    if !Task.isCancelled && self.phase == .completed {
                        self.phase = .idle
                        self.store.dictationPhase = .idle
                        self.darwin.post(.stateDidChange)
                    }
                }
            } catch is CancellationError {
                // Intentionally cancelled
            } catch {
                self.setError(error.localizedDescription)
            }
        }
    }

    public func cancelCapture() {
        activeTask?.cancel()
        activeTask = nil
        audioManager.cancelCapture()
        phase = .idle
        audioLevels = Array(repeating: 0.08, count: 16)

        store.clearPendingRequest()
        store.dictationPhase = .idle
        store.audioLevels = audioLevels
        darwin.post(.stateDidChange)
    }

    // MARK: - History Actions

    public func deleteHistoryItem(id: String) {
        store.deleteHistory(id: id)
        history = store.loadHistory()
    }

    public func clearAllHistory() {
        store.clearHistory()
        history = []
    }

    // MARK: - Private Helpers

    private func setError(_ message: String) {
        phase = .error
        statusMessage = message
        store.lastErrorMessage = message
        store.dictationPhase = .error
        darwin.post(.stateDidChange)
    }

    private func extendSessionExpiration() {
        guard isSessionActive else { return }
        let timeout = max(1, settings.sessionTimeoutMinutes)
        let expiry = Date().addingTimeInterval(TimeInterval(timeout * 60))
        sessionExpiresAt = expiry
        store.setSessionExpiration(expiry)
    }

    private func startHeartbeatTimer() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isSessionActive else { return }
                if let expiry = self.sessionExpiresAt, Date() >= expiry, self.phase == .idle {
                    self.stopLiveSession(reason: "Session timed out to save battery.")
                    return
                }
                self.store.touchSessionHeartbeat()
                self.darwin.post(.sessionHeartbeat)
            }
        }
    }

    private func configureAudioCallbacks() {
        audioManager.onMeterLevel = { [weak self] levels in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.audioLevels = levels
                self.store.audioLevels = levels
                self.darwin.post(.audioLevelDidUpdate)
            }
        }

        audioManager.onSessionInterrupted = { [weak self] reason in
            Task { @MainActor [weak self] in
                self?.stopLiveSession(reason: reason)
            }
        }
    }

    private func registerDarwinObservers() {
        observerTokens.append((
            .startRecording,
            darwin.observe(.startRecording) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.startCaptureFromTrigger()
                }
            }
        ))

        observerTokens.append((
            .stopRecording,
            darwin.observe(.stopRecording) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.stopCaptureAndProcess(keepSessionAfter: true)
                }
            }
        ))

        observerTokens.append((
            .cancelRecording,
            darwin.observe(.cancelRecording) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.cancelCapture()
                }
            }
        ))

        observerTokens.append((
            .pingSession,
            darwin.observe(.pingSession) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.isSessionActive else { return }
                    self.store.touchSessionHeartbeat()
                    self.darwin.post(.sessionHeartbeat)
                }
            }
        ))
    }
}
