import Foundation

/// Cross-process Darwin notification names for low-latency IPC between the
/// keyboard extension and the companion host app.
public enum RambleDarwinEvent: String, CaseIterable {
    /// Keyboard -> Host App: start capturing mic audio now.
    case startRecording = "com.rambleboard.ipc.startRecording"
    /// Keyboard -> Host App: stop capturing mic audio and run Gemini cleanup.
    case stopRecording = "com.rambleboard.ipc.stopRecording"
    /// Keyboard -> Host App: cancel the active recording or processing job.
    case cancelRecording = "com.rambleboard.ipc.cancelRecording"
    /// Keyboard -> Host App: ping to check if background session is alive.
    case pingSession = "com.rambleboard.ipc.pingSession"

    /// Host App -> Keyboard: state changed (recording / processing / completed / error / idle).
    case stateDidChange = "com.rambleboard.ipc.stateDidChange"
    /// Host App -> Keyboard: live audio meter level updated.
    case audioLevelDidUpdate = "com.rambleboard.ipc.audioLevelDidUpdate"
    /// Host App -> Keyboard: cleaned Gemini result is ready to insert.
    case resultReady = "com.rambleboard.ipc.resultReady"
    /// Host App -> Keyboard: background session heartbeat / pong.
    case sessionHeartbeat = "com.rambleboard.ipc.sessionHeartbeat"
}

/// Thread-safe wrapper around CFNotificationCenterGetDarwinNotifyCenter().
public final class DarwinNotificationBridge {
    public static let shared = DarwinNotificationBridge()

    private let lock = NSLock()
    private var handlers: [String: [UUID: () -> Void]] = [:]
    private var registeredNames: Set<String> = []

    private init() {}

    public func post(_ event: RambleDarwinEvent) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(event.rawValue as CFString),
            nil,
            nil,
            true
        )
    }

    @discardableResult
    public func observe(_ event: RambleDarwinEvent, handler: @escaping () -> Void) -> UUID {
        let token = UUID()
        let name = event.rawValue

        lock.lock()
        let needsRegistration = !registeredNames.contains(name)
        var eventHandlers = handlers[name] ?? [:]
        eventHandlers[token] = handler
        handlers[name] = eventHandlers
        if needsRegistration {
            registeredNames.insert(name)
        }
        lock.unlock()

        if needsRegistration {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterAddObserver(
                center,
                Unmanaged.passUnretained(self).toOpaque(),
                DarwinNotificationBridge.callback,
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
        return token
    }

    public func removeObserver(for event: RambleDarwinEvent, token: UUID) {
        let name = event.rawValue
        lock.lock()
        handlers[name]?[token] = nil
        let isEmpty = handlers[name]?.isEmpty ?? true
        if isEmpty {
            handlers.removeValue(forKey: name)
            registeredNames.remove(name)
        }
        lock.unlock()

        if isEmpty {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterRemoveObserver(
                center,
                Unmanaged.passUnretained(self).toOpaque(),
                CFNotificationName(name as CFString),
                nil
            )
        }
    }

    private func handleNotification(name: String) {
        lock.lock()
        let callbacks = Array((handlers[name] ?? [:]).values)
        lock.unlock()

        DispatchQueue.main.async {
            for callback in callbacks {
                callback()
            }
        }
    }

    private static let callback: CFNotificationCallback = { _, observer, name, _, _ in
        guard let observer, let cfName = name else { return }
        let bridge = Unmanaged<DarwinNotificationBridge>.fromOpaque(observer).takeUnretainedValue()
        bridge.handleNotification(name: cfName.rawValue as String)
    }
}
