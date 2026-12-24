import SwiftUI

struct RamblerToolbarView: View {
    @ObservedObject var viewModel: KeyboardViewModel

    private let geminiGradient = LinearGradient(
        colors: [
            Color(red: 0.26, green: 0.52, blue: 0.96),
            Color(red: 0.61, green: 0.45, blue: 0.80),
            Color(red: 0.85, green: 0.40, blue: 0.44)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private var chipBackground: Color {
        viewModel.isDarkAppearance
            ? Color.white.opacity(0.12)
            : Color.white.opacity(0.78)
    }

    private var primaryText: Color {
        viewModel.isDarkAppearance ? .white : Color(white: 0.12)
    }

    var body: some View {
        HStack(spacing: 6) {
            // Tone cycle pill
            Button {
                viewModel.cycleTone()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.selectedTone.sfSymbol)
                        .font(.system(size: 11, weight: .semibold))
                    Text(viewModel.selectedTone.displayName)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(primaryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(chipBackground)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            // One-tap inline AI Polish button (works silently without mic)
            Button {
                viewModel.onTapInlinePolish?()
            } label: {
                HStack(spacing: 4) {
                    if viewModel.isPolishingInline {
                        ProgressView()
                            .scaleEffect(0.65)
                    } else {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    Text("Polish")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(viewModel.hasExistingDraft ? primaryText : primaryText.opacity(0.42))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(chipBackground)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isPolishingInline)

            // One-tap Undo AI edit button
            if viewModel.canUndoAI {
                Button {
                    viewModel.onTapUndoAI?()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(primaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(chipBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
            }

            // Center status toast or spacer
            if let banner = viewModel.statusBanner {
                Text(banner)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(viewModel.isStatusError ? .red : primaryText.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 2)
            } else {
                Spacer(minLength: 4)
            }

            // Gboard-inspired Gemini Rambler Mic Pill
            ramblerMicButton
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
    }

    private var ramblerMicButton: some View {
        Button {
            if viewModel.phase == .recording {
                viewModel.onStopRamblerMic?()
            } else if viewModel.phase == .idle {
                viewModel.onTapRamblerMic?()
            }
        } label: {
            HStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: viewModel.phase == .recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)

                    // Small Gemini sparkle or live session indicator dot
                    Circle()
                        .fill(viewModel.isSessionLive ? Color.green : Color.white.opacity(0.75))
                        .frame(width: 6, height: 6)
                        .offset(x: 4, y: -3)
                }

                Text(micButtonLabel)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(viewModel.phase == .recording ? AnyShapeStyle(Color.red) : AnyShapeStyle(geminiGradient))
            )
            .shadow(
                color: Color(red: 0.35, green: 0.45, blue: 0.92).opacity(viewModel.isSessionLive ? 0.45 : 0.2),
                radius: viewModel.isSessionLive ? 6 : 2,
                x: 0,
                y: 1
            )
        }
        .buttonStyle(.plain)
        .disabled(viewModel.phase == .processing)
    }

    private var micButtonLabel: String {
        switch viewModel.phase {
        case .recording:
            return "Done"
        case .processing:
            return "..."
        default:
            return viewModel.hasExistingDraft ? "Voice Edit" : "Ramble"
        }
    }
}
