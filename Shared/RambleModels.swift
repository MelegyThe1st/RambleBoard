import Foundation

/// Output tone & formatting style for Rambler transformations.
public enum RambleTone: String, CaseIterable, Codable, Identifiable, Sendable {
    case natural = "natural"
    case casual = "casual"
    case concise = "concise"
    case professional = "professional"
    case bullets = "bullets"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .natural: return "Natural"
        case .casual: return "Casual"
        case .concise: return "Concise"
        case .professional: return "Pro"
        case .bullets: return "Bullets"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .natural: return "sparkles"
        case .casual: return "bubble.left"
        case .concise: return "bolt.fill"
        case .professional: return "briefcase.fill"
        case .bullets: return "list.bullet"
        }
    }

    public var promptGuidance: String {
        switch self {
        case .natural:
            return "Keep the speaker's authentic voice and warmth, but make it clean, grammatical, and well-punctuated."
        case .casual:
            return "Keep it relaxed, friendly, and conversational like a text message to a friend. Avoid overly stiff phrasing."
        case .concise:
            return "Distill the spoken thoughts into crisp, tight, direct sentences with zero fluff."
        case .professional:
            return "Polish into clear, courteous, professional prose suitable for work emails, Slack, or client messages."
        case .bullets:
            return "Organize the spoken points into clean, scannable bullet points (using •) with a short lead-in only if needed."
        }
    }

    public var next: RambleTone {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .natural }
        return all[(idx + 1) % all.count]
    }
}

/// Dictation mode mirroring Gboard's Rambler vs Standard toggle.
public enum RambleDictationMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case rambler = "rambler"
    case standard = "standard"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rambler: return "Rambler (AI Cleanup & Voice Edit)"
        case .standard: return "Standard (Clean Verbatim)"
        }
    }

    public var shortName: String {
        switch self {
        case .rambler: return "Rambler"
        case .standard: return "Standard"
        }
    }
}

/// Live dictation lifecycle shared between the host app and keyboard extension.
public enum DictationPhase: String, Codable, Sendable {
    case idle
    case recording
    case processing
    case completed
    case error
}

/// Action returned by Gemini so the keyboard knows whether to insert new text or replace the existing draft.
public enum RambleEditAction: String, Codable, Sendable {
    case insert
    case replace
    case delete
    case noop
}

/// Context captured from the active text field before recording starts.
public struct RambleRequestContext: Codable, Sendable {
    public let requestID: String
    public let existingBeforeCursor: String
    public let existingAfterCursor: String
    public let selectedText: String
    public let tone: RambleTone
    public let mode: RambleDictationMode
    public let createdAt: Date

    public init(
        requestID: String = UUID().uuidString,
        existingBeforeCursor: String,
        existingAfterCursor: String,
        selectedText: String,
        tone: RambleTone,
        mode: RambleDictationMode,
        createdAt: Date = Date()
    ) {
        self.requestID = requestID
        self.existingBeforeCursor = existingBeforeCursor
        self.existingAfterCursor = existingAfterCursor
        self.selectedText = selectedText
        self.tone = tone
        self.mode = mode
        self.createdAt = createdAt
    }

    public var combinedExistingDraft: String {
        if !selectedText.isEmpty {
            return selectedText
        }
        return existingBeforeCursor + existingAfterCursor
    }

    public var hasExistingDraft: Bool {
        !combinedExistingDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Result written by the host app after Gemini processes the audio.
public struct RambleResultPayload: Codable, Sendable {
    public let requestID: String
    public let action: RambleEditAction
    public let text: String
    public let tone: RambleTone
    public let replaceCharactersBeforeCursor: Int
    public let replaceCharactersAfterCursor: Int
    public let createdAt: Date
    public var consumed: Bool

    public init(
        requestID: String,
        action: RambleEditAction,
        text: String,
        tone: RambleTone,
        replaceCharactersBeforeCursor: Int = 0,
        replaceCharactersAfterCursor: Int = 0,
        createdAt: Date = Date(),
        consumed: Bool = false
    ) {
        self.requestID = requestID
        self.action = action
        self.text = text
        self.tone = tone
        self.replaceCharactersBeforeCursor = replaceCharactersBeforeCursor
        self.replaceCharactersAfterCursor = replaceCharactersAfterCursor
        self.createdAt = createdAt
        self.consumed = consumed
    }
}

/// Saved local history item.
public struct RambleHistoryItem: Codable, Identifiable, Sendable {
    public let id: String
    public let text: String
    public let action: RambleEditAction
    public let tone: RambleTone
    public let durationSeconds: Double
    public let createdAt: Date

    public init(
        id: String = UUID().uuidString,
        text: String,
        action: RambleEditAction,
        tone: RambleTone,
        durationSeconds: Double,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.action = action
        self.tone = tone
        self.durationSeconds = durationSeconds
        self.createdAt = createdAt
    }
}

/// User settings shared between the host app and keyboard extension.
public struct RambleSettings: Codable, Sendable {
    public var geminiAPIKey: String
    public var modelID: String
    public var defaultTone: RambleTone
    public var dictationMode: RambleDictationMode
    public var voiceCommandsEnabled: Bool
    public var languageHint: String
    public var customInstructions: String
    public var customVocabulary: [String]
    public var sessionTimeoutMinutes: Int
    public var hapticsEnabled: Bool
    public var saveHistory: Bool

    public init(
        geminiAPIKey: String = "",
        modelID: String = AppConfig.defaultGeminiModel,
        defaultTone: RambleTone = .natural,
        dictationMode: RambleDictationMode = .rambler,
        voiceCommandsEnabled: Bool = true,
        languageHint: String = "Auto-detect",
        customInstructions: String = "",
        customVocabulary: [String] = [],
        sessionTimeoutMinutes: Int = 15,
        hapticsEnabled: Bool = true,
        saveHistory: Bool = true
    ) {
        self.geminiAPIKey = geminiAPIKey
        self.modelID = modelID
        self.defaultTone = defaultTone
        self.dictationMode = dictationMode
        self.voiceCommandsEnabled = voiceCommandsEnabled
        self.languageHint = languageHint
        self.customInstructions = customInstructions
        self.customVocabulary = customVocabulary
        self.sessionTimeoutMinutes = sessionTimeoutMinutes
        self.hapticsEnabled = hapticsEnabled
        self.saveHistory = saveHistory
    }
}
