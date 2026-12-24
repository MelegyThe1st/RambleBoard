import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var coordinator: RambleCoordinator

    @State private var draftSettings: RambleSettings = SharedStore.shared.loadSettings()
    @State private var customModelText: String = ""
    @State private var useCustomModel: Bool = false
    @State private var newVocabWord: String = ""
    @State private var isTestingAPI: Bool = false
    @State private var apiTestResult: String?
    @State private var apiTestSucceeded: Bool = false

    private let languageOptions = [
        "Auto-detect",
        "English",
        "Arabic",
        "Spanish",
        "French",
        "German",
        "Hindi",
        "Japanese",
        "Chinese",
        "Portuguese"
    ]

    private let timeoutOptions = [5, 15, 30, 60]

    var body: some View {
        NavigationStack {
            Form {
                geminiAPISection
                ramblerBehaviorSection
                vocabularySection
                sessionAndKeyboardSection
                diagnosticsSection
            }
            .navigationTitle("Settings")
            .onAppear {
                draftSettings = coordinator.settings
                let isPreset = AppConfig.geminiModelPresets.contains { $0.id == draftSettings.modelID }
                useCustomModel = !isPreset
                if !isPreset {
                    customModelText = draftSettings.modelID
                }
            }
            .onChange(of: draftSettings.geminiAPIKey) { _, _ in save() }
            .onChange(of: draftSettings.modelID) { _, _ in save() }
            .onChange(of: draftSettings.defaultTone) { _, _ in save() }
            .onChange(of: draftSettings.dictationMode) { _, _ in save() }
            .onChange(of: draftSettings.voiceCommandsEnabled) { _, _ in save() }
            .onChange(of: draftSettings.languageHint) { _, _ in save() }
            .onChange(of: draftSettings.customInstructions) { _, _ in save() }
            .onChange(of: draftSettings.sessionTimeoutMinutes) { _, _ in save() }
            .onChange(of: draftSettings.hapticsEnabled) { _, _ in save() }
            .onChange(of: draftSettings.saveHistory) { _, _ in save() }
        }
    }

    // MARK: - Sections

    private var geminiAPISection: some View {
        Section {
            SecureField("Paste Gemini API Key (AIza...)", text: $draftSettings.geminiAPIKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Link(destination: URL(string: "https://aistudio.google.com/apikey")!) {
                Label("Get a Gemini API Key in Google AI Studio", systemImage: "arrow.up.right.square")
                    .font(.subheadline)
            }

            Picker("Gemini Model", selection: Binding(
                get: { useCustomModel ? "__custom__" : draftSettings.modelID },
                set: { selected in
                    if selected == "__custom__" {
                        useCustomModel = true
                        if !customModelText.isEmpty {
                            draftSettings.modelID = customModelText
                        }
                    } else {
                        useCustomModel = false
                        draftSettings.modelID = selected
                    }
                }
            )) {
                ForEach(AppConfig.geminiModelPresets) { option in
                    Text(option.name).tag(option.id)
                }
                Text("Custom Model ID...").tag("__custom__")
            }

            if useCustomModel {
                TextField("e.g. gemini-3.5-flash-lite", text: $customModelText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: customModelText) { _, newValue in
                        draftSettings.modelID = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
            }

            Button {
                runConnectionTest()
            } label: {
                HStack {
                    if isTestingAPI {
                        ProgressView()
                            .padding(.trailing, 4)
                    }
                    Text(isTestingAPI ? "Testing Gemini Connection..." : "Test Gemini Connection")
                }
            }
            .disabled(isTestingAPI || draftSettings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let apiTestResult {
                Label(apiTestResult, systemImage: apiTestSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(apiTestSucceeded ? .green : .red)
            }
        } header: {
            Text("Google Gemini Engine")
        } footer: {
            Text("Audio is sent directly from your iPhone to Google's Gemini API using your own key — no middleman server.")
        }
    }

    private var ramblerBehaviorSection: some View {
        Section {
            Picker("Dictation Mode", selection: $draftSettings.dictationMode) {
                ForEach(RambleDictationMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            Picker("Default Style", selection: $draftSettings.defaultTone) {
                ForEach(RambleTone.allCases) { tone in
                    Label(tone.displayName, systemImage: tone.sfSymbol).tag(tone)
                }
            }

            Toggle("Conversational Voice Editing", isOn: $draftSettings.voiceCommandsEnabled)

            Picker("Language Hint", selection: $draftSettings.languageHint) {
                ForEach(languageOptions, id: \.self) { lang in
                    Text(lang).tag(lang)
                }
            }

            TextField("Optional custom rules (e.g. always use Oxford commas)", text: $draftSettings.customInstructions, axis: .vertical)
                .lineLimit(2...4)
        } header: {
            Text("Rambler Intelligence")
        } footer: {
            Text("When Conversational Voice Editing is ON, tapping the mic with existing text in the box lets you say things like \"make it shorter\", \"change Tuesday to Friday\", or \"add a friendly emoji\".")
        }
    }

    private var vocabularySection: some View {
        Section {
            HStack {
                TextField("Add name, acronym, or term...", text: $newVocabWord)
                    .autocorrectionDisabled()
                Button("Add") {
                    let word = newVocabWord.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !word.isEmpty, !draftSettings.customVocabulary.contains(word) else { return }
                    draftSettings.customVocabulary.append(word)
                    newVocabWord = ""
                    save()
                }
                .disabled(newVocabWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ForEach(draftSettings.customVocabulary, id: \.self) { word in
                Text(word)
            }
            .onDelete { offsets in
                draftSettings.customVocabulary.remove(atOffsets: offsets)
                save()
            }
        } header: {
            Text("Custom Vocabulary")
        } footer: {
            Text("Names, products, or technical words Gemini should spell accurately.")
        }
    }

    private var sessionAndKeyboardSection: some View {
        Section {
            Picker("Session Auto-Timeout", selection: $draftSettings.sessionTimeoutMinutes) {
                ForEach(timeoutOptions, id: \.self) { mins in
                    Text("\(mins) minutes").tag(mins)
                }
            }
            Toggle("Keyboard Haptic Feedback", isOn: $draftSettings.hapticsEnabled)
            Toggle("Save Local Ramble History", isOn: $draftSettings.saveHistory)
        } header: {
            Text("Session & Keyboard")
        }
    }

    private var diagnosticsSection: some View {
        Section {
            HStack {
                Text("App Group Sync")
                Spacer()
                if SharedStore.shared.isAppGroupAvailable {
                    Label("Connected", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Label("Fallback Mode", systemImage: "info.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }

            HStack {
                Text("App Group ID")
                Spacer()
                Text(AppConfig.appGroupID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        } header: {
            Text("System Diagnostics")
        } footer: {
            if SharedStore.shared.isAppGroupAvailable {
                Text("App Groups are active — in-keyboard Live Ramble Session and real-time waveforms are fully enabled.")
            } else {
                Text("App Groups are not enabled on this signing profile (common with free Personal Teams). RambleBoard automatically falls back to Quick Record handoff via clipboard.")
            }
        }
    }

    // MARK: - Helpers

    private func save() {
        coordinator.updateSettings(draftSettings)
    }

    private func runConnectionTest() {
        save()
        isTestingAPI = true
        apiTestResult = nil

        Task {
            do {
                _ = try await GeminiRamblerClient.shared.testConnection(
                    apiKey: draftSettings.geminiAPIKey,
                    modelID: draftSettings.modelID
                )
                apiTestSucceeded = true
                apiTestResult = "Connected to \(draftSettings.modelID)!"
            } catch {
                apiTestSucceeded = false
                apiTestResult = error.localizedDescription
            }
            isTestingAPI = false
        }
    }
}
