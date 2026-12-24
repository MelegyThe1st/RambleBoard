import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var coordinator: RambleCoordinator
    @State private var sandboxText: String = ""
    @FocusState private var isSandboxFocused: Bool

    private let geminiGradient = LinearGradient(
        colors: [
            Color(red: 0.26, green: 0.52, blue: 0.96),
            Color(red: 0.61, green: 0.45, blue: 0.80),
            Color(red: 0.85, green: 0.40, blue: 0.44)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    sessionHeroCard
                    setupChecklistCard
                    sandboxCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("RambleBoard")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        coordinator.showQuickRecordSheet = true
                        Task { await coordinator.beginQuickRecord() }
                    } label: {
                        Label("Quick Record", systemImage: "mic.fill")
                    }
                }
            }
        }
    }

    // MARK: - Live Session Hero Card

    private var sessionHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(coordinator.isSessionActive ? AnyShapeStyle(geminiGradient) : AnyShapeStyle(Color(.tertiarySystemFill)))
                        .frame(width: 48, height: 48)
                    Image(systemName: coordinator.isSessionActive ? "waveform" : "mic.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(coordinator.isSessionActive ? .white : .primary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(coordinator.isSessionActive ? "Ramble Session Live" : "In-Keyboard Ramble Session")
                            .font(.headline)
                        if coordinator.isSessionActive {
                            Circle()
                                .fill(.green)
                                .frame(width: 8, height: 8)
                        }
                    }

                    if coordinator.isSessionActive, let expiry = coordinator.sessionExpiresAt {
                        Text("Active until \(expiry, style: .time) — tap the mic on your keyboard in any app.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Arm the microphone session once, then dictate & voice-edit directly from the RambleBoard keyboard in Messages, Mail, WhatsApp, or Notes.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let status = coordinator.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(coordinator.phase == .error ? .red : .secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(coordinator.phase == .error ? Color.red.opacity(0.10) : Color(.tertiarySystemFill))
                    )
            }

            Button {
                Task { await coordinator.toggleLiveSession() }
            } label: {
                HStack {
                    Image(systemName: coordinator.isSessionActive ? "stop.circle.fill" : "sparkles")
                    Text(coordinator.isSessionActive ? "Stop Ramble Session" : "Start Ramble Session")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    Group {
                        if coordinator.isSessionActive {
                            Color.red.opacity(0.14)
                        } else {
                            geminiGradient
                        }
                    }
                )
                .foregroundStyle(coordinator.isSessionActive ? Color.red : Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    coordinator.isSessionActive ? AnyShapeStyle(geminiGradient) : AnyShapeStyle(Color.clear),
                    lineWidth: 1.5
                )
        )
    }

    // MARK: - Setup Checklist

    private var setupChecklistCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Setup Checklist")
                .font(.headline)

            checklistRow(
                done: !coordinator.settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                title: "1. Add Gemini API Key",
                subtitle: "Free key from Google AI Studio — powers ramble cleanup & voice edits",
                actionTitle: "Settings"
            ) {
                coordinator.selectedTab = 2
            }

            Divider()

            checklistRow(
                done: coordinator.hasMicPermission,
                title: "2. Allow Microphone",
                subtitle: "Required so RambleBoard can capture your voice",
                actionTitle: "Allow"
            ) {
                Task { await coordinator.requestMicrophoneAccess() }
            }

            Divider()

            checklistRow(
                done: coordinator.isKeyboardInstalled,
                title: "3. Enable RambleBoard Keyboard",
                subtitle: "iOS Settings -> Keyboards -> Add RambleBoard -> Turn ON Allow Full Access",
                actionTitle: "Open Settings"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func checklistRow(
        done: Bool,
        title: String,
        subtitle: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? .green : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !done {
                Button(actionTitle, action: action)
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
    }

    // MARK: - Live Test Sandbox

    private var sandboxCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Test RambleBoard Here")
                    .font(.headline)
                Spacer()
                if !sandboxText.isEmpty {
                    Button("Clear") {
                        sandboxText = ""
                    }
                    .font(.caption.weight(.medium))
                }
            }

            Text("Tap inside, switch to RambleBoard using the Globe key, tap the glowing mic, and ramble naturally. Then tap the mic again and say \"make it more professional\" or \"add an emoji\".")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $sandboxText)
                .focused($isSandboxFocused)
                .frame(minHeight: 130)
                .padding(8)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color(.separator), lineWidth: 0.5)
                )
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
