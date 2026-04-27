import SwiftUI
import Combine

/// Apple Notes-style side panel listing saved notes. Heavily cached so the
/// sidebar never re-reads files on every keystroke.
struct ArchiveView: View {
    @EnvironmentObject var store: NoteStore
    @StateObject private var model = ArchiveModel()
    @State private var selected: NoteStore.ArchiveEntry?
    @State private var query: String = ""
    @State private var committedQuery: String = ""
    @State private var searchDebounce: AnyCancellable?

    var onClose: () -> Void

    var filtered: [NoteStore.ArchiveEntry] {
        guard !committedQuery.isEmpty else { return model.entries }
        let q = committedQuery
        return model.entries.filter { e in
            if e.id.localizedCaseInsensitiveContains(q) { return true }
            return (model.content(for: e) ?? "").localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                Text("notes")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(Theme.t1)
                Text("\(model.entries.count)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundColor(Theme.tm)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Theme.t3)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.bgH))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 8)

            // Search
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.tm)
                TextField("search notes", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .rounded))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.bgH.opacity(0.55))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Theme.bdr, lineWidth: 0.6)
                    )
            )
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider().opacity(0.4)

            // List
            if filtered.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 20))
                        .foregroundColor(Theme.tm)
                    Text(committedQuery.isEmpty ? "no notes yet" : "no results")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundColor(Theme.tm)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filtered) { entry in
                            NoteRow(
                                entry: entry,
                                preview: model.preview(for: entry) ?? "…",
                                isExpanded: selected == entry,
                                content: selected == entry ? model.content(for: entry) : nil,
                                onSelect: {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                        selected = (selected == entry) ? nil : entry
                                    }
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(
            VisualEffectBackground(material: .sidebar, blendingMode: .behindWindow)
                .ignoresSafeArea(edges: .vertical)
        )
        .onAppear {
            model.refresh(from: store)
        }
        .onChange(of: query) { _, new in
            // Debounce to avoid re-filtering on every keystroke.
            searchDebounce?.cancel()
            searchDebounce = Just(new)
                .delay(for: .milliseconds(120), scheduler: RunLoop.main)
                .sink { v in committedQuery = v }
        }
    }
}

// MARK: - Archive model (cache)

/// Caches entries + file contents, keyed by modification date. A file's
/// content is read lazily on first use, then memoized.
final class ArchiveModel: ObservableObject {
    @Published var entries: [NoteStore.ArchiveEntry] = []

    private struct CacheEntry {
        let modified: Date
        let content: String
        let preview: String
    }
    private var cache: [URL: CacheEntry] = [:]
    private weak var store: NoteStore?

    func refresh(from store: NoteStore) {
        self.store = store
        entries = store.listArchive()
        // Prefetch previews asynchronously on a background queue so the
        // sidebar opens instantly and fills in as files load.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            for entry in self.entries {
                self.loadIfNeeded(entry)
            }
        }
    }

    func content(for entry: NoteStore.ArchiveEntry) -> String? {
        loadIfNeeded(entry)?.content
    }

    func preview(for entry: NoteStore.ArchiveEntry) -> String? {
        loadIfNeeded(entry)?.preview
    }

    @discardableResult
    private func loadIfNeeded(_ entry: NoteStore.ArchiveEntry) -> CacheEntry? {
        if let hit = cache[entry.url], hit.modified == entry.modified {
            return hit
        }
        guard let store else { return nil }
        let text = store.readArchive(entry)
        let prev = Self.preview(of: text)
        let ce = CacheEntry(modified: entry.modified, content: text, preview: prev)
        // Cache mutation happens off-main; the Archive row view re-reads
        // from cache next render. Trigger a repaint from main.
        cache[entry.url] = ce
        DispatchQueue.main.async { [weak self] in self?.objectWillChange.send() }
        return ce
    }

    static func preview(of md: String) -> String {
        for raw in md.components(separatedBy: "\n") {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            var s = t
            let strips = ["- [ ] ", "- [x] ", "- [X] ", "- ", "* ", "# ", "## ", "### "]
            for p in strips where s.hasPrefix(p) {
                s = String(s.dropFirst(p.count)); break
            }
            if s.hasPrefix("#"), let c = s.dropFirst().first, c.isLetter || c.isNumber {
                s = String(s.dropFirst())
            }
            return s.isEmpty ? "empty note" : s
        }
        return "empty note"
    }
}

// MARK: - Row

private struct NoteRow: View {
    let entry: NoteStore.ArchiveEntry
    let preview: String
    let isExpanded: Bool
    let content: String?
    let onSelect: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onSelect) {
                HStack(spacing: 8) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(Theme.tm)
                        .frame(width: 10)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(relativeLabel(entry.id))
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundColor(Theme.t1)
                            Text(entry.id)
                                .font(.system(size: 10, design: .rounded))
                                .foregroundColor(Theme.tm)
                        }
                        Text(preview)
                            .font(.system(size: 11, design: .rounded))
                            .foregroundColor(Theme.t2)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isExpanded
                              ? Theme.accentG
                              : (hover ? Theme.bgH.opacity(0.6) : Color.clear))
                )
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }

            if isExpanded, let content = content {
                NotePreview(markdown: content)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Theme.bgH.opacity(0.35))
                    )
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }
        }
    }

    private func relativeLabel(_ id: String) -> String {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        guard let d = df.date(from: id) else { return id }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d),
                                       to: cal.startOfDay(for: Date())).day ?? 0
        switch days {
        case 0: return "today"
        case 1: return "yesterday"
        case 2...6: return "\(days) days ago"
        case 7...13: return "last week"
        default:
            let out = DateFormatter(); out.dateFormat = "MMM d"
            return out.string(from: d).lowercased()
        }
    }
}

/// Styled read-only preview of note markdown.
private struct NotePreview: View {
    let markdown: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(markdown.components(separatedBy: "\n").enumerated()), id: \.offset) { _, raw in
                lineView(raw)
            }
        }
    }
    @ViewBuilder
    private func lineView(_ line: String) -> some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            Spacer().frame(height: 4)
        } else if trimmed.hasPrefix("# ") {
            Text(String(trimmed.dropFirst(2)))
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(Theme.t1)
        } else if trimmed.hasPrefix("## ") {
            Text(String(trimmed.dropFirst(3)))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.t1)
        } else if trimmed.hasPrefix("### ") {
            Text(String(trimmed.dropFirst(4)))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.t2)
        } else if trimmed.hasPrefix("#"), let c = trimmed.dropFirst().first, c.isLetter || c.isNumber, !trimmed.contains(" ") {
            Text(trimmed)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundColor(Theme.accent)
        } else if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "checkmark.square.fill")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.accent)
                Text(String(trimmed.dropFirst(6)))
                    .strikethrough(color: Theme.tm)
                    .foregroundColor(Theme.tm)
                    .font(.system(size: 11.5, design: .rounded))
            }.padding(.leading, indentPad(line))
        } else if trimmed.hasPrefix("- [ ] ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "square")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.tm)
                Text(String(trimmed.dropFirst(6)))
                    .foregroundColor(Theme.t1)
                    .font(.system(size: 11.5, design: .rounded))
            }.padding(.leading, indentPad(line))
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").foregroundColor(Theme.t3)
                Text(String(trimmed.dropFirst(2)))
                    .foregroundColor(Theme.t1)
                    .font(.system(size: 11.5, design: .rounded))
            }.padding(.leading, indentPad(line))
        } else {
            Text(trimmed)
                .font(.system(size: 11.5, design: .rounded))
                .foregroundColor(Theme.t1)
                .padding(.leading, indentPad(line))
        }
    }
    private func indentPad(_ line: String) -> CGFloat {
        let spaces = line.prefix(while: { $0 == " " }).count
        return CGFloat(spaces / 2) * 14
    }
}
