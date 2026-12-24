import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Shared persistence & IPC store backed by App Group UserDefaults + shared container.
/// Gracefully detects whether App Groups are configured (paid Apple Developer account)
/// and falls back to local UserDefaults + Pasteboard handoff when running on a free Personal Team.
public final class SharedStore {
    public static let shared = SharedStore()

    private enum Keys {
        static let settings = "rambleboard.settings.v1"
        static let history = "rambleboard.history.v1"
        static let phase = "rambleboard.ipc.phase"
        static let errorMessage = "rambleboard.ipc.errorMessage"
        static let sessionActive = "rambleboard.ipc.sessionActive"
        static let sessionHeartbeat = "rambleboard.ipc.sessionHeartbeat"
        static let sessionExpiresAt = "rambleboard.ipc.sessionExpiresAt"
        static let audioLevels = "rambleboard.ipc.audioLevels"
        static let requestContext = "rambleboard.ipc.requestContext"
        static let resultPayload = "rambleboard.ipc.resultPayload"
        static let pasteboardMagicPrefix = "__RAMBLEBOARD_RESULT__:"
    }

    private let defaults: UserDefaults
    public let isAppGroupAvailable: Bool

    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private init() {
        let groupID = AppConfig.appGroupID
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil,
           let groupDefaults = UserDefaults(suiteName: groupID) {
            self.defaults = groupDefaults
            self.isAppGroupAvailable = true
        } else {
            self.defaults = .standard
            self.isAppGroupAvailable = false
        }
    }

    // MARK: - Settings

    public func loadSettings() -> RambleSettings {
        guard let data = defaults.data(forKey: Keys.settings),
              let decoded = try? decoder.decode(RambleSettings.self, from: data) else {
            return RambleSettings()
        }
        return decoded
    }

    public func saveSettings(_ settings: RambleSettings) {
        if let data = try? encoder.encode(settings) {
            defaults.set(data, forKey: Keys.settings)
        }
    }

    // MARK: - History

    public func loadHistory() -> [RambleHistoryItem] {
        guard let data = defaults.data(forKey: Keys.history),
              let items = try? decoder.decode([RambleHistoryItem].self, from: data) else {
            return []
        }
        return items
    }

    public func appendHistory(_ item: RambleHistoryItem, maxCount: Int = 100) {
        var items = loadHistory()
        items.insert(item, at: 0)
        if items.count > maxCount {
            items = Array(items.prefix(maxCount))
        }
        if let data = try? encoder.encode(items) {
            defaults.set(data, forKey: Keys.history)
        }
    }

    public func deleteHistory(id: String) {
        var items = loadHistory()
        items.removeAll { $0.id == id }
        if let data = try? encoder.encode(items) {
            defaults.set(data, forKey: Keys.history)
        }
    }

    public func clearHistory() {
        defaults.removeObject(forKey: Keys.history)
    }

    // MARK: - Live Session & Phase State

    public var dictationPhase: DictationPhase {
        get {
            guard let raw = defaults.string(forKey: Keys.phase),
                  let phase = DictationPhase(rawValue: raw) else {
                return .idle
            }
            return phase
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.phase)
        }
    }

    public var lastErrorMessage: String? {
        get { defaults.string(forKey: Keys.errorMessage) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Keys.errorMessage)
            } else {
                defaults.removeObject(forKey: Keys.errorMessage)
            }
        }
    }

    public var isBackgroundSessionActive: Bool {
        get {
            guard defaults.bool(forKey: Keys.sessionActive) else { return false }
            let expiresAt = defaults.double(forKey: Keys.sessionExpiresAt)
            if expiresAt > 0, Date().timeIntervalSince1970 > expiresAt {
                return false
            }
            let heartbeat = defaults.double(forKey: Keys.sessionHeartbeat)
            // Consider session stale if no heartbeat in the last 12 seconds.
            guard heartbeat > 0 else { return false }
            return (Date().timeIntervalSince1970 - heartbeat) < 12.0
        }
        set {
            defaults.set(newValue, forKey: Keys.sessionActive)
            if newValue {
                touchSessionHeartbeat()
            } else {
                defaults.removeObject(forKey: Keys.sessionHeartbeat)
                defaults.removeObject(forKey: Keys.sessionExpiresAt)
            }
        }
    }

    public func setSessionExpiration(_ date: Date) {
        defaults.set(date.timeIntervalSince1970, forKey: Keys.sessionExpiresAt)
    }

    public func sessionExpirationDate() -> Date? {
        let ts = defaults.double(forKey: Keys.sessionExpiresAt)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    public func touchSessionHeartbeat() {
        defaults.set(Date().timeIntervalSince1970, forKey: Keys.sessionHeartbeat)
    }

    // MARK: - Live Audio Metering

    public var audioLevels: [Float] {
        get {
            (defaults.array(forKey: Keys.audioLevels) as? [Double])?.map { Float($0) } ?? []
        }
        set {
            defaults.set(newValue.map { Double($0) }, forKey: Keys.audioLevels)
        }
    }

    // MARK: - Request & Result IPC

    public func savePendingRequest(_ request: RambleRequestContext) {
        if let data = try? encoder.encode(request) {
            defaults.set(data, forKey: Keys.requestContext)
        }
    }

    public func loadPendingRequest() -> RambleRequestContext? {
        guard let data = defaults.data(forKey: Keys.requestContext),
              let req = try? decoder.decode(RambleRequestContext.self, from: data) else {
            return nil
        }
        return req
    }

    public func clearPendingRequest() {
        defaults.removeObject(forKey: Keys.requestContext)
    }

    public func savePendingResult(_ result: RambleResultPayload) {
        if let data = try? encoder.encode(result) {
            defaults.set(data, forKey: Keys.resultPayload)
            #if canImport(UIKit)
            // Personal-Team fallback when App Groups aren't enabled: place encoded result on pasteboard
            if !isAppGroupAvailable, let encodedString = String(data: data, encoding: .utf8) {
                UIPasteboard.general.string = Keys.pasteboardMagicPrefix + encodedString
            }
            #endif
        }
    }

    public func consumePendingResult() -> RambleResultPayload? {
        if let data = defaults.data(forKey: Keys.resultPayload),
           let result = try? decoder.decode(RambleResultPayload.self, from: data),
           !result.consumed {
            // Only consume recent results (within 5 minutes)
            if Date().timeIntervalSince(result.createdAt) < 300 {
                var consumed = result
                consumed.consumed = true
                if let updated = try? encoder.encode(consumed) {
                    defaults.set(updated, forKey: Keys.resultPayload)
                }
                return result
            }
        }

        #if canImport(UIKit)
        if !isAppGroupAvailable,
           let clip = UIPasteboard.general.string,
           clip.hasPrefix(Keys.pasteboardMagicPrefix) {
            let jsonString = String(clip.dropFirst(Keys.pasteboardMagicPrefix.count))
            if let data = jsonString.data(using: .utf8),
               let result = try? decoder.decode(RambleResultPayload.self, from: data),
               Date().timeIntervalSince(result.createdAt) < 300 {
                UIPasteboard.general.string = result.text
                return result
            }
        }
        #endif

        return nil
    }

    public func clearPendingResult() {
        defaults.removeObject(forKey: Keys.resultPayload)
    }
}
