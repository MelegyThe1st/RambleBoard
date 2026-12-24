import SwiftUI
import UIKit

struct HistoryView: View {
    @EnvironmentObject private var coordinator: RambleCoordinator
    @State private var searchText: String = ""
    @State private var copiedID: String?

    private var filteredHistory: [RambleHistoryItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return coordinator.history }
        return coordinator.history.filter {
            $0.text.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if coordinator.history.isEmpty {
                    ContentUnavailableView(
                        "No Rambles Yet",
                        systemImage: "waveform.and.mic",
                        description: Text("Your recent cleaned dictations and voice edits appear here so you never lose a thought.")
                    )
                } else {
                    List {
                        ForEach(filteredHistory) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Label(item.tone.displayName, systemImage: item.tone.sfSymbol)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor.opacity(0.14))
                                        .foregroundStyle(Color.accentColor)
                                        .clipShape(Capsule())

                                    if item.action == .replace {
                                        Text("Voice Edit")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.purple.opacity(0.14))
                                            .foregroundStyle(.purple)
                                            .clipShape(Capsule())
                                    }

                                    Spacer()

                                    Text(item.createdAt, style: .relative)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Text(item.text)
                                    .font(.body)
                                    .textSelection(.enabled)

                                HStack {
                                    Text(String(format: "%.1fs audio", item.durationSeconds))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                    Button {
                                        UIPasteboard.general.string = item.text
                                        copiedID = item.id
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                            if copiedID == item.id { copiedID = nil }
                                        }
                                    } label: {
                                        Label(copiedID == item.id ? "Copied" : "Copy", systemImage: copiedID == item.id ? "checkmark" : "doc.on.doc")
                                            .font(.caption.weight(.medium))
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                let item = filteredHistory[index]
                                coordinator.deleteHistoryItem(id: item.id)
                            }
                        }
                    }
                    .searchable(text: $searchText, prompt: "Search rambles")
                }
            }
            .navigationTitle("History")
            .toolbar {
                if !coordinator.history.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear All", role: .destructive) {
                            coordinator.clearAllHistory()
                        }
                    }
                }
            }
        }
    }
}
