import SwiftUI

struct KeyboardRootView: View {
    @ObservedObject var viewModel: KeyboardViewModel
    @Environment(\.openURL) private var openURL

    private var keyboardBackground: Color {
        viewModel.isDarkAppearance
            ? Color(red: 0.11, green: 0.11, blue: 0.12)
            : Color(red: 0.82, green: 0.84, blue: 0.87)
    }

    var body: some View {
        VStack(spacing: 0) {
            RamblerToolbarView(viewModel: viewModel)
                .frame(height: 44)

            if viewModel.phase == .recording || viewModel.phase == .processing {
                RamblerRecordingOverlay(viewModel: viewModel)
                    .frame(height: 224)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                QwertyGridView(viewModel: viewModel)
                    .frame(height: 224)
                    .transition(.opacity)
            }
        }
        .padding(.bottom, 6)
        .background(keyboardBackground)
        .animation(.easeInOut(duration: 0.16), value: viewModel.phase)
        .onChange(of: viewModel.pendingOpenURL) { _, url in
            guard let url else { return }
            viewModel.pendingOpenURL = nil
            openURL(url)
        }
    }
}
