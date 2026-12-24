import SwiftUI

/// Glowing Gboard-Rambler-style voice capture & processing overlay inside the keyboard.
struct RamblerRecordingOverlay: View {
    @ObservedObject var viewModel: KeyboardViewModel
    @State private var glowPhase: Bool = false

    private let geminiGradient = LinearGradient(
        colors: [
            Color(red: 0.26, green: 0.52, blue: 0.96),
            Color(red: 0.61, green: 0.45, blue: 0.80),
            Color(red: 0.85, green: 0.40, blue: 0.44),
            Color(red: 0.20, green: 0.72, blue: 0.88)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private var cardBackground: Color {
        viewModel.isDarkAppearance
            ? Color(red: 0.16, green: 0.16, blue: 0.19)
            : Color.white.opacity(0.92)
    }

    private var primaryText: Color {
        viewModel.isDarkAppearance ? .white : Color(white: 0.10)
    }

    var body: some View {
        VStack(spacing: 14) {
            // Context badge
            HStack(spacing: 6) {
                Image(systemName: viewModel.hasExistingDraft ? "wand.and.stars" : "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                Text(headerTitle)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(
                viewModel.hasExistingDraft
                    ? Color(red: 0.61, green: 0.45, blue: 0.85)
                    : Color(red: 0.26, green: 0.52, blue: 0.96)
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        (viewModel.hasExistingDraft ? Color.purple : Color.blue)
                            .opacity(viewModel.isDarkAppearance ? 0.22 : 0.12)
                    )
            )

            // Center waveform or Gemini processing animation
            if viewModel.phase == .processing {
                VStack(spacing: 10) {
                    ProgressView()
                        .scaleEffect(1.25)
                        .tint(Color(red: 0.44, green: 0.48, blue: 0.88))
                    Text("Polishing your ramble with Gemini...")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(primaryText.opacity(0.8))
                }
                .frame(height: 68)
            } else {
                VStack(spacing: 6) {
                    HStack(alignment: .center, spacing: 5) {
                        ForEach(Array(viewModel.audioLevels.enumerated()), id: \.offset) { _, level in
                            Capsule()
                                .fill(geminiGradient)
                                .frame(width: 6, height: max(10, CGFloat(level) * 58))
                                .animation(.easeOut(duration: 0.08), value: level)
                        }
                    }
                    .frame(height: 60)

                    Text(viewModel.hasExistingDraft
                         ? "Speak a change (\"make it shorter\", \"add an emoji\") or continue dictating"
                         : "Speak naturally — fillers & punctuation are handled automatically")
                        .font(.system(size: 11))
                        .foregroundStyle(primaryText.opacity(0.62))
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }

            // Bottom action bar (Globe + Cancel + Done)
            HStack(spacing: 10) {
                if viewModel.needsInputModeSwitchKey {
                    Button {
                        viewModel.onNextKeyboard?()
                    } label: {
                        Image(systemName: "globe")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(primaryText)
                            .frame(width: 44, height: 42)
                            .background(primaryText.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    viewModel.onCancelRamblerMic?()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Cancel")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(primaryText.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)

                if viewModel.phase == .recording {
                    Button {
                        viewModel.onStopRamblerMic?()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 15, weight: .bold))
                            Text("Done")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(geminiGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(geminiGradient, lineWidth: glowPhase ? 2.5 : 1.4)
                .shadow(
                    color: Color(red: 0.36, green: 0.50, blue: 0.94).opacity(glowPhase ? 0.55 : 0.2),
                    radius: glowPhase ? 10 : 3
                )
        )
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                glowPhase = true
            }
        }
    }

    private var headerTitle: String {
        if viewModel.phase == .processing {
            return "Rambler • \(viewModel.selectedTone.displayName)"
        }
        if viewModel.hasExistingDraft {
            return "Voice Edit & Ramble • \(viewModel.selectedTone.displayName)"
        }
        return "Listening • \(viewModel.selectedTone.displayName)"
    }
}
