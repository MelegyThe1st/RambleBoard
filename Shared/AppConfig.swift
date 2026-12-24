import Foundation

public enum AppConfig {
    /// Reads the App Group ID injected via Info.plist from Config.xcconfig.
    public static var appGroupID: String {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "RAMBLEBOARD_APP_GROUP") as? String,
           !configured.isEmpty,
           !configured.contains("$(") {
            return configured
        }
        return "group.com.rambleboard.rambleboard"
    }

    /// URL scheme used by the keyboard extension to launch the host app when needed.
    public static let urlScheme = "rambleboard"

    /// Deep link to start a live background Ramble session in the host app.
    public static var startSessionURL: URL {
        URL(string: "\(urlScheme)://session?autostart=1")!
    }

    /// Deep link to immediately open the quick recorder sheet in the host app.
    public static var quickRecordURL: URL {
        URL(string: "\(urlScheme)://record")!
    }

    /// Deep link to open Settings inside the host app.
    public static var settingsURL: URL {
        URL(string: "\(urlScheme)://settings")!
    }

    /// Default Gemini model ID (fast, low-cost, native multimodal audio).
    public static let defaultGeminiModel = "gemini-3.5-flash-lite"

    /// Curated Gemini model presets shown in Settings.
    public static let geminiModelPresets: [GeminiModelOption] = [
        GeminiModelOption(
            id: "gemini-3.5-flash-lite",
            name: "Gemini 3.5 Flash-Lite",
            subtitle: "Fastest & lowest cost — recommended for real-time voice typing"
        ),
        GeminiModelOption(
            id: "gemini-helium",
            name: "Gemini Helium",
            subtitle: "Higher intelligence for complex edits & long rambles"
        ),
        GeminiModelOption(
            id: "gemini-4-neon",
            name: "Gemini 4 Neon",
            subtitle: "Deep reasoning for nuanced rewrites and structuring"
        ),
        GeminiModelOption(
            id: "gemini-2.5-flash",
            name: "Gemini 2.5 Flash",
            subtitle: "Classic Flash model with native audio support"
        )
    ]

    /// Base URL for the Gemini Developer REST API.
    public static let geminiBaseURL = "https://generativelanguage.googleapis.com/v1beta"
}

public struct GeminiModelOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String

    public init(id: String, name: String, subtitle: String) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
    }
}
