import Foundation

public enum GeminiRamblerError: LocalizedError {
    case missingAPIKey
    case emptyAudio
    case invalidEndpoint
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Add your Gemini API key in RambleBoard Settings first."
        case .emptyAudio:
            return "No audio was captured. Try speaking a little longer."
        case .invalidEndpoint:
            return "Invalid Gemini model name or endpoint URL."
        case .httpError(let statusCode, let message):
            if statusCode == 400 {
                return "Gemini rejected the request (\(message)). Check your model ID in Settings."
            } else if statusCode == 401 || statusCode == 403 {
                return "Invalid Gemini API key. Check your key in Settings."
            } else if statusCode == 404 {
                return "Model not found (\(message)). Pick another model in Settings."
            } else if statusCode == 429 {
                return "Gemini rate limit reached. Wait a moment and try again."
            }
            return "Gemini API error (\(statusCode)): \(message)"
        case .emptyResponse:
            return "Gemini returned an empty response."
        case .decodingFailed:
            return "Could not read Gemini's response."
        }
    }
}

public struct GeminiRambleOutput: Sendable {
    public let action: RambleEditAction
    public let text: String
}

/// Direct REST client for Google's Gemini Developer API using native multimodal audio input.
public final class GeminiRamblerClient {
    public static let shared = GeminiRamblerClient()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: config)
    }

    // MARK: - Audio Ramble & Voice Edit

    /// Sends recorded audio plus optional existing text-field draft to Gemini and returns
    /// whether to insert new cleaned text or replace/delete the existing draft.
    public func processAudio(
        audioData: Data,
        mimeType: String = "audio/m4a",
        context: RambleRequestContext?,
        settings: RambleSettings
    ) async throws -> GeminiRambleOutput {
        let apiKey = settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { throw GeminiRamblerError.missingAPIKey }
        guard audioData.count > 256 else { throw GeminiRamblerError.emptyAudio }

        let tone = context?.tone ?? settings.defaultTone
        let mode = context?.mode ?? settings.dictationMode
        let existingDraft = context?.combinedExistingDraft.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let allowVoiceCommands = settings.voiceCommandsEnabled && mode == .rambler && !existingDraft.isEmpty

        let systemPrompt = buildSystemPrompt(
            tone: tone,
            mode: mode,
            allowVoiceCommands: allowVoiceCommands,
            languageHint: settings.languageHint,
            customInstructions: settings.customInstructions,
            customVocabulary: settings.customVocabulary
        )

        var userInstruction = "Process the attached audio recording and return the JSON object with `action` and `text`."
        if !existingDraft.isEmpty {
            userInstruction = """
            EXISTING_TEXT_IN_FIELD:
            \"\"\"
            \(existingDraft)
            \"\"\"

            Listen to the attached audio recording.
            - If the speaker is issuing an edit/rewrite/tone/emoji/translation/deletion command about EXISTING_TEXT_IN_FIELD, apply that change and return `action: "replace"` (or `"delete"` if asked to clear it) with the complete revised text.
            - Otherwise, if the speaker is dictating new content to continue or append after EXISTING_TEXT_IN_FIELD, return `action: "insert"` with ONLY the newly dictated cleaned text (do NOT repeat EXISTING_TEXT_IN_FIELD).
            - If the audio contains only silence, background noise, or nothing intelligible, return `action: "noop"` and `text: ""`.
            """
        } else {
            userInstruction = """
            The text field is currently empty. Listen to the attached audio recording and transform the speaker's spoken thoughts into clean written text.
            Return `action: "insert"` with the resulting text, or `action: "noop"` with `text: ""` if there is only silence/noise.
            """
        }

        let base64Audio = audioData.base64EncodedString()

        let requestBody: [String: Any] = [
            "system_instruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [
                        ["text": userInstruction],
                        [
                            "inline_data": [
                                "mime_type": mimeType,
                                "data": base64Audio
                            ]
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseSchema": [
                    "type": "OBJECT",
                    "properties": [
                        "action": [
                            "type": "STRING",
                            "enum": ["insert", "replace", "delete", "noop"]
                        ],
                        "text": [
                            "type": "STRING"
                        ]
                    ],
                    "required": ["action", "text"]
                ]
            ]
        ]

        let rawText = try await executeGenerateContent(
            modelID: settings.modelID,
            apiKey: apiKey,
            body: requestBody
        )
        return try parseStructuredOutput(rawText, allowReplace: !existingDraft.isEmpty)
    }

    // MARK: - Text-Only Polish / Tone Rewrite (Toolbar Sparkle Button)

    /// Polishes or restyles existing text directly without voice input.
    public func polishText(
        draft: String,
        tone: RambleTone,
        settings: RambleSettings
    ) async throws -> String {
        let apiKey = settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { throw GeminiRamblerError.missingAPIKey }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return draft }

        let systemPrompt = """
        You are RambleBoard, an AI writing assistant built into an iOS keyboard.
        Rewrite the user's draft cleanly: fix grammar, spelling, clarity, and punctuation while preserving their exact intent and language.
        Target style: \(tone.promptGuidance)
        \(settings.customInstructions.isEmpty ? "" : "Additional user preference: \(settings.customInstructions)")
        Return ONLY the rewritten text — no preamble, no quotes, no commentary.
        """

        let requestBody: [String: Any] = [
            "system_instruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": trimmed]]
                ]
            ]
        ]

        let result = try await executeGenerateContent(
            modelID: settings.modelID,
            apiKey: apiKey,
            body: requestBody
        )
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Connection Test

    /// Verifies that the configured API key and model respond properly.
    public func testConnection(apiKey: String, modelID: String) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw GeminiRamblerError.missingAPIKey }

        let requestBody: [String: Any] = [
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": "Reply with exactly: OK"]]
                ]
            ]
        ]
        let reply = try await executeGenerateContent(
            modelID: modelID,
            apiKey: trimmedKey,
            body: requestBody
        )
        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Prompt Builder

    private func buildSystemPrompt(
        tone: RambleTone,
        mode: RambleDictationMode,
        allowVoiceCommands: Bool,
        languageHint: String,
        customInstructions: String,
        customVocabulary: [String]
    ) -> String {
        var lines: [String] = []

        if mode == .rambler {
            lines.append("""
            You are Rambler, an intelligent voice-to-text engine inside a mobile keyboard (like Gboard Rambler on Pixel).
            Your job is to transform natural, messy spoken thoughts into clean, ready-to-send written text.
            Rules:
            1. Remove all verbal fillers ("um", "uh", "like", "you know", "I mean", "sort of", "actually wait", stutters, repeated false starts).
            2. Resolve self-corrections seamlessly: if the speaker says "let's meet at 2, no wait 3:30", output "Let's meet at 3:30."
            3. Add natural punctuation, capitalization, paragraph breaks, and formatting (dates, times, numbers, lists when enumerating items).
            4. Preserve the speaker's actual meaning, details, and language — do NOT invent facts or answer the speaker as an assistant. You are a dictation/rewriting engine, NOT a chatbot.
            5. Style guidance: \(tone.promptGuidance)
            """)
        } else {
            lines.append("""
            You are a high-accuracy speech-to-text engine inside a mobile keyboard.
            Transcribe the speaker's words faithfully with proper punctuation, capitalization, and light cleanup of stutters only.
            Do not rephrase or summarize their words, and do NOT reply to them as a chatbot.
            """)
        }

        if allowVoiceCommands {
            lines.append("""
            Voice-Command Editing:
            When EXISTING_TEXT_IN_FIELD is present, watch for conversational edit requests such as:
            - tone/style changes ("make it more professional", "sound friendlier", "make it shorter", "turn it into bullet points")
            - targeted edits ("change Tuesday to Thursday", "fix the grammar", "replace Sarah with Sara")
            - emojis ("add a smiley emoji", "add relevant emojis")
            - translations ("translate that to Spanish/Arabic/French")
            - deletion ("delete all of that", "clear it") -> return action: "delete", text: ""
            Only choose action: "replace" when the user is clearly instructing you to edit EXISTING_TEXT_IN_FIELD. If they are dictating a new sentence to add after it, choose action: "insert".
            """)
        }

        if !languageHint.isEmpty && languageHint != "Auto-detect" {
            lines.append("Primary language preference: \(languageHint) (still follow the language actually spoken unless asked to translate).")
        } else {
            lines.append("Language: Automatically match the language(s) spoken in the audio (including code-switching).")
        }

        let vocab = customVocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !vocab.isEmpty {
            lines.append("Custom vocabulary / preferred spellings: \(vocab.joined(separator: ", ")).")
        }

        let extra = customInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty {
            lines.append("User's custom formatting rules: \(extra)")
        }

        lines.append("Output ONLY valid JSON matching {\"action\": \"insert|replace|delete|noop\", \"text\": \"...\"}. Never include markdown fences or explanations.")

        return lines.joined(separator: "\n\n")
    }

    // MARK: - HTTP Transport

    private func executeGenerateContent(
        modelID: String,
        apiKey: String,
        body: [String: Any]
    ) async throws -> String {
        let cleanModel = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedModel = cleanModel.isEmpty ? AppConfig.defaultGeminiModel : cleanModel
        guard let encodedModel = resolvedModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(AppConfig.geminiBaseURL)/models/\(encodedModel):generateContent") else {
            throw GeminiRamblerError.invalidEndpoint
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiRamblerError.emptyResponse
        }

        if !(200...299).contains(http.statusCode) {
            let errMsg = extractAPIErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw GeminiRamblerError.httpError(statusCode: http.statusCode, message: errMsg)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw GeminiRamblerError.emptyResponse
        }

        let textParts = parts.compactMap { part -> String? in
            // Skip internal thinking parts if a reasoning model emits them
            if let isThought = part["thought"] as? Bool, isThought {
                return nil
            }
            return part["text"] as? String
        }

        let combined = textParts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !combined.isEmpty else {
            throw GeminiRamblerError.emptyResponse
        }
        return combined
    }

    private func parseStructuredOutput(_ raw: String, allowReplace: Bool) throws -> GeminiRambleOutput {
        // Strip optional ```json ... ``` wrappers if returned unexpectedly
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            let lines = cleaned.components(separatedBy: .newlines)
            let stripped = lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            cleaned = stripped.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let data = cleaned.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let actionRaw = obj["action"] as? String,
           let parsedAction = RambleEditAction(rawValue: actionRaw.lowercased()) {
            let text = (obj["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if parsedAction == .replace && !allowReplace {
                return GeminiRambleOutput(action: text.isEmpty ? .noop : .insert, text: text)
            }
            return GeminiRambleOutput(action: parsedAction, text: text)
        }

        // Graceful fallback if model returned plain text
        if cleaned.isEmpty {
            return GeminiRambleOutput(action: .noop, text: "")
        }
        return GeminiRambleOutput(action: .insert, text: cleaned)
    }

    private func extractAPIErrorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any],
              let message = error["message"] as? String else {
            return nil
        }
        return message
    }
}
