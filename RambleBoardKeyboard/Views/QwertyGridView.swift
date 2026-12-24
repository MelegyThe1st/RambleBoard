import SwiftUI

struct QwertyGridView: View {
    @ObservedObject var viewModel: KeyboardViewModel

    @State private var backspaceTimer: Timer?
    @State private var isBackspaceHeld: Bool = false
    @State private var backspaceRepeatCount: Int = 0
    @State private var isSpaceDragging: Bool = false
    @State private var spaceDragRemainder: CGFloat = 0

    private let rowHeight: CGFloat = 43
    private let rowSpacing: CGFloat = 9
    private let keySpacing: CGFloat = 5

    private var keyFill: Color {
        viewModel.isDarkAppearance
            ? Color(red: 0.27, green: 0.27, blue: 0.29)
            : Color.white
    }

    private var specialKeyFill: Color {
        viewModel.isDarkAppearance
            ? Color(red: 0.19, green: 0.19, blue: 0.21)
            : Color(red: 0.67, green: 0.70, blue: 0.74)
    }

    private var activeShiftFill: Color {
        viewModel.isDarkAppearance ? Color.white : Color.white
    }

    private var keyText: Color {
        viewModel.isDarkAppearance ? .white : .black
    }

    private var keyShadow: Color {
        Color.black.opacity(viewModel.isDarkAppearance ? 0.45 : 0.24)
    }

    var body: some View {
        VStack(spacing: rowSpacing) {
            row1
            row2
            row3
            row4
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .onDisappear {
            stopBackspaceRepeat()
        }
    }

    // MARK: - Row 1

    private var row1: some View {
        let keys: [String] = {
            switch viewModel.page {
            case .letters: return KeyboardRows.lettersRow1
            case .numbers: return KeyboardRows.numbersRow1
            case .symbols: return KeyboardRows.symbolsRow1
            }
        }()

        return HStack(spacing: keySpacing) {
            ForEach(keys, id: \.self) { char in
                characterKey(char)
            }
        }
        .frame(height: rowHeight)
    }

    // MARK: - Row 2

    private var row2: some View {
        let keys: [String] = {
            switch viewModel.page {
            case .letters: return KeyboardRows.lettersRow2
            case .numbers: return KeyboardRows.numbersRow2
            case .symbols: return KeyboardRows.symbolsRow2
            }
        }()

        return HStack(spacing: keySpacing) {
            ForEach(keys, id: \.self) { char in
                characterKey(char)
            }
        }
        .padding(.horizontal, viewModel.page == .letters ? 16 : 0)
        .frame(height: rowHeight)
    }

    // MARK: - Row 3

    private var row3: some View {
        let keys: [String] = {
            switch viewModel.page {
            case .letters: return KeyboardRows.lettersRow3
            case .numbers: return KeyboardRows.numbersRow3
            case .symbols: return KeyboardRows.symbolsRow3
            }
        }()

        return HStack(spacing: keySpacing) {
            leftModifierKey
                .frame(width: 44)

            HStack(spacing: keySpacing) {
                ForEach(keys, id: \.self) { char in
                    characterKey(char)
                }
            }

            backspaceKey
                .frame(width: 44)
        }
        .frame(height: rowHeight)
    }

    // MARK: - Row 4

    private var row4: some View {
        HStack(spacing: keySpacing) {
            // 123 / ABC toggle
            Button {
                viewModel.triggerKeyHaptic()
                viewModel.page = (viewModel.page == .letters) ? .numbers : .letters
            } label: {
                Text(viewModel.page == .letters ? "123" : "ABC")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(keyText)
                    .frame(width: 48, height: rowHeight)
                    .background(specialKeyFill)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
            }
            .buttonStyle(KeyboardKeyButtonStyle())

            // Globe (Next Keyboard) key
            if viewModel.needsInputModeSwitchKey {
                Button {
                    viewModel.triggerKeyHaptic()
                    viewModel.onNextKeyboard?()
                } label: {
                    Image(systemName: "globe")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(keyText)
                        .frame(width: 42, height: rowHeight)
                        .background(specialKeyFill)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
                }
                .buttonStyle(KeyboardKeyButtonStyle())
            }

            // Spacebar with Trackpad Cursor Sliding
            spacebarKey

            // Return / Send / Search key
            Button {
                viewModel.triggerKeyHaptic()
                viewModel.onReturnTap?()
            } label: {
                Text(viewModel.returnKeyLabel)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isProminentReturn ? .white : keyText)
                    .frame(width: 84, height: rowHeight)
                    .background(isProminentReturn ? Color.accentColor : specialKeyFill)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
            }
            .buttonStyle(KeyboardKeyButtonStyle())
        }
        .frame(height: rowHeight)
    }

    private var isProminentReturn: Bool {
        let label = viewModel.returnKeyLabel.lowercased()
        return label == "send" || label == "search" || label == "go" || label == "done"
    }

    // MARK: - Key Builders

    private func characterKey(_ raw: String) -> some View {
        let display = (viewModel.page == .letters && viewModel.shiftState.isUppercased)
            ? raw.uppercased()
            : raw

        return Button {
            viewModel.handleCharacterTap(raw)
        } label: {
            Text(display)
                .font(.system(size: viewModel.page == .letters ? 22 : 20, weight: .regular))
                .foregroundStyle(keyText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(keyFill)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
        }
        .buttonStyle(KeyboardKeyButtonStyle())
    }

    @ViewBuilder
    private var leftModifierKey: some View {
        if viewModel.page == .letters {
            let isUpper = viewModel.shiftState.isUppercased
            let symbolName: String = {
                switch viewModel.shiftState {
                case .off: return "shift"
                case .shifted: return "shift.fill"
                case .capsLock: return "capslock.fill"
                }
            }()

            Button {
                viewModel.handleShiftTap()
            } label: {
                Image(systemName: symbolName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isUpper ? .black : keyText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(isUpper ? activeShiftFill : specialKeyFill)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
            }
            .buttonStyle(KeyboardKeyButtonStyle())
        } else {
            Button {
                viewModel.triggerKeyHaptic()
                viewModel.page = (viewModel.page == .numbers) ? .symbols : .numbers
            } label: {
                Text(viewModel.page == .numbers ? "#+=" : "123")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(keyText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(specialKeyFill)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
            }
            .buttonStyle(KeyboardKeyButtonStyle())
        }
    }

    private var backspaceKey: some View {
        Image(systemName: "delete.left")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(keyText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(specialKeyFill)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isBackspaceHeld {
                            isBackspaceHeld = true
                            viewModel.triggerKeyHaptic()
                            viewModel.onDeleteBackward?()
                            startBackspaceRepeat()
                        }
                    }
                    .onEnded { _ in
                        stopBackspaceRepeat()
                    }
            )
    }

    private var spacebarKey: some View {
        Text(isSpaceDragging ? "◄  move cursor  ►" : "space")
            .font(.system(size: isSpaceDragging ? 12 : 15, weight: .regular))
            .foregroundStyle(keyText.opacity(isSpaceDragging ? 0.65 : 0.9))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(keyFill)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: keyShadow, radius: 0, x: 0, y: 1)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let horizontal = value.translation.width
                        if !isSpaceDragging && abs(horizontal) > 12 {
                            isSpaceDragging = true
                            spaceDragRemainder = 0
                        }
                        if isSpaceDragging {
                            let step: CGFloat = 11
                            let delta = horizontal - spaceDragRemainder
                            let steps = Int(delta / step)
                            if steps != 0 {
                                spaceDragRemainder += CGFloat(steps) * step
                                viewModel.onMoveCursor?(steps)
                            }
                        }
                    }
                    .onEnded { _ in
                        if !isSpaceDragging {
                            viewModel.triggerKeyHaptic()
                            viewModel.onSpaceTap?()
                        }
                        isSpaceDragging = false
                        spaceDragRemainder = 0
                    }
            )
    }

    // MARK: - Repeating Backspace Timer

    private func startBackspaceRepeat() {
        backspaceTimer?.invalidate()
        backspaceRepeatCount = 0
        backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { _ in
            Task { @MainActor in
                guard isBackspaceHeld else { return }
                backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.085, repeats: true) { _ in
                    Task { @MainActor in
                        guard isBackspaceHeld else {
                            stopBackspaceRepeat()
                            return
                        }
                        backspaceRepeatCount += 1
                        if backspaceRepeatCount > 14 {
                            viewModel.onDeleteWord?()
                        } else {
                            viewModel.onDeleteBackward?()
                        }
                    }
                }
            }
        }
    }

    private func stopBackspaceRepeat() {
        isBackspaceHeld = false
        backspaceTimer?.invalidate()
        backspaceTimer = nil
        backspaceRepeatCount = 0
    }
}

private struct KeyboardKeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .opacity(configuration.isPressed ? 0.80 : 1.0)
            .animation(.easeOut(duration: 0.05), value: configuration.isPressed)
    }
}
