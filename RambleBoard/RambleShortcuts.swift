import AppIntents
import Foundation

/// Assignable to iPhone's Action Button or Back Tap to start an in-keyboard Ramble Session.
struct StartRambleSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Ramble Session"
    static var description = IntentDescription("Arms the RambleBoard microphone session so you can dictate directly from the keyboard in any app.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        await RambleCoordinator.shared.startLiveSession()
        return .result()
    }
}

/// Assignable to iPhone's Action Button to stop an active Ramble Session.
struct StopRambleSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Ramble Session"
    static var description = IntentDescription("Ends the active RambleBoard microphone session.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        RambleCoordinator.shared.stopLiveSession(reason: "Session ended via Shortcut.")
        return .result()
    }
}

/// Assignable to iPhone's Action Button for instant recording right away.
struct QuickRambleIntent: AppIntent {
    static var title: LocalizedStringResource = "Quick Ramble"
    static var description = IntentDescription("Opens RambleBoard and immediately starts recording a ramble.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        RambleCoordinator.shared.showQuickRecordSheet = true
        await RambleCoordinator.shared.beginQuickRecord()
        return .result()
    }
}

struct RambleShortcutsProvider: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartRambleSessionIntent(),
            phrases: [
                "Start \(.applicationName) session",
                "Arm \(.applicationName)"
            ],
            shortTitle: "Start Ramble Session",
            systemImageName: "mic.badge.plus"
        )
        AppShortcut(
            intent: QuickRambleIntent(),
            phrases: [
                "Quick ramble with \(.applicationName)"
            ],
            shortTitle: "Quick Ramble",
            systemImageName: "waveform.circle.fill"
        )
    }
}
