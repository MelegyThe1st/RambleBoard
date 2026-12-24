import SwiftUI
import UIKit

/// Modal sheet presented when the keyboard launches `rambleboard://record` (or via Action Button).
/// Starts recording immediately, displays a live waveform, runs Gemini cleanup, and prepares
/// the result for instant auto-insertion when the user returns to their host app.
struct QuickRecordSheet: View {
    @EnvironmentObject private var coordinator: RambleCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var keepSessionAlive: Bool = true
    @State private var copiedFeedback: Bool = false

    private let geminiGradient = LinearGradient(
        colors: [
            Color(red: 0.26, green: 0.52, blue: 0.96),
            Color(red: 0.61, green: 0.45, blue: 0.80),
            Color(red: 0.85, green: 0.40, blue: 0.44)
        ],
        startPoint: .leading,
        endPoint: .trailing
    )

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                statusHeader

                if coordinator.phase == .recording {
                    waveformBars
                } else if coordinator.phase == .processing {
                    processingView
                } else if let result = coordinator.lastQuickResult {
                    resultCard(result)
                }

                Spacer(minLength: 8)

                Toggle("Keep Ramble Session active for in-keyboard mic", isOn: $keepSessionAlive)
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                actionButtons
            }
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Ramble Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        if coordinator.phase == .recording {
                            coordinator.cancelCapture()
                        }
                        dismiss()
                    }
                }
            }
        }
    }

    private var statusHeader: some View {
        VStack(spacing: 6) {
            switch coordinator.phase {
            case .recording:
                Text("Speak naturally — ramble away")
                    .font(.title3.weight(.semibold))
                Text("No need to say punctuation or pause. Tap Done when finished.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            case .processing:
                Text("Polishing with Gemini...")
                    .font(.title3.weight(.semibold))
                Text("Removing fillers & formatting your thoughts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .completed:
                Text("Ready to Insert!")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.green)
                Text("Swipe back to your app — RambleBoard will insert this automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            case .error:
                Text("Something went wrong")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.red)
                if let msg = coordinator.statusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            case .idle:
                Text("Ready to Ramble")
                    .font(.title3.weight(.semibold))
            }
        }
    }

    private var waveformBars: some View {
        HStack(alignment: .center, spacing: 5) {
            ForEach(Array(coordinator.audioLevels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(geminiGradient)
                    .frame(width: 7, height: max(12, CGFloat(level) * 76))
                    .animation(.easeOut(duration: 0.08), value: level)
            }
        }
        .frame(height: 84)
        .padding(.vertical, 8)
    }

    private var processingView: some View {
        VStack(spacing: 14) {
            ProgressView()
                .scaleEffect(1.3)
                .tint(Color(red: 0.44, green: 0.48, blue: 0.88))
            Text("Transforming speech into clean text...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(height: 84)
    }

    private func resultCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                Text(text)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 140)

            HStack {
                Button {
                    UIPasteboard.general.string = text
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedFeedback = false
                    }
                } label: {
                    Label(copiedFeedback ? "Copied!" : "Copy Text", systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                Spacer()
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            if coordinator.phase == .recording {
                Button {
                    coordinator.cancelCapture()
                    dismiss()
                } label: {
                    Text("Cancel")
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(.tertiarySystemFill))
                        .foregroundStyle(.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)

                Button {
                    coordinator.stopCaptureAndProcess(keepSessionAfter: keepSessionAlive)
                } label: {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Done")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(geminiGradient)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    Task { await coordinator.beginQuickRecord() }
                } label: {
                    HStack {
                        Image(systemName: "mic.fill")
                        Text("Record Again")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(geminiGradient)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
