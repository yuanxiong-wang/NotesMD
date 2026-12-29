import SwiftUI

struct QuickOpenView: View {
    @ObservedObject var state: AppState
    @ObservedObject var selection: PanelSelection
    @ObservedObject var reveal: RevealClock

    private var matches: [NoteHit] {
        let q = selection.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let source = state.noteIndex
        if q.isEmpty { return Array(source.prefix(40)) }
        return source.filter {
            $0.name.lowercased().contains(q) || $0.folder.lowercased().contains(q)
        }.prefix(50).map { $0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                CommandSearchField(
                    text: $selection.query,
                    placeholder: "Search notes and folders…  搜索笔记",
                    onMove: moveSelection,
                    onSubmit: openSelected,
                    onCancel: { state.hideQuickOpen() }
                )
                if state.isIndexing {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(matches.enumerated()), id: \.element.id) { index, hit in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hit.name).font(.body.weight(.medium)).lineLimit(1)
                                    if !hit.folder.isEmpty {
                                        Text(hit.folder).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(index == selection.selected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .id(hit.id)
                            .onTapGesture { state.openNote(hit) }
                            .staggeredReveal(index, clock: reveal)
                        }
                    }
                    .padding(8)
                }
                .onChange(of: selection.selected) { _, value in
                    if matches.indices.contains(value) {
                        proxy.scrollTo(matches[value].id, anchor: .center)
                    }
                }
            }
            if matches.isEmpty && !state.isIndexing {
                Text(state.noteIndex.isEmpty ? "No notes indexed yet" : "No matches")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            }
        }
        .frame(width: 480, height: 420)
        .background(GlassBackground(cornerRadius: 12))
        .onAppear {
            selection.selected = 0
            state.refreshNoteIndexIfNeeded()
        }
        .onChange(of: selection.query) { _, _ in reveal.begin() }
        .onPaletteKeys(enabled: state.quickOpenVisible) { key in
            switch key {
            case .up: moveSelection(-1)
            case .down: moveSelection(1)
            case .submit: openSelected()
            case .cancel: state.hideQuickOpen()
            }
        }
        .onChange(of: selection.query) { _, _ in selection.selected = 0 }
        .onChange(of: matches.count) { _, _ in
            if selection.selected >= matches.count {
                selection.selected = max(0, matches.count - 1)
            }
        }
    }

    private func moveSelection(_ delta: Int) {
        guard !matches.isEmpty else { return }
        selection.selected = (selection.selected + delta + matches.count) % matches.count
    }

    private func openSelected() {
        guard matches.indices.contains(selection.selected) else { return }
        state.openNote(matches[selection.selected])
    }
}
