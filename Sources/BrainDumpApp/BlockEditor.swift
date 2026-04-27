import SwiftUI
import AppKit
import Combine

// MARK: - Model

enum BlockKind: Equatable, Hashable {
    case task(done: Bool)
    case bullet
    case project
    case h1, h2, h3
    case text
    case blank
}

struct Block: Identifiable, Hashable {
    let id: UUID
    var kind: BlockKind
    var text: String
    var indent: Int
}

/// `blocks` is intentionally NOT @Published. Structural mutations call
/// `objectWillChange.send()` explicitly; the typing path goes through
/// `updateText` which never invalidates SwiftUI — the NSTextView already
/// has the user's character on screen.
final class BlockDoc: ObservableObject {
    private(set) var blocks: [Block] = [Block(id: UUID(), kind: .text, text: "", indent: 0)]
    /// O(1) id → position lookup. Kept in sync with `blocks` on every
    /// structural mutation. Without this, every keystroke in a large doc
    /// would do an O(n) linear scan to find the block being edited.
    private var indexById: [UUID: Int] = [:]

    var onChange: ((String) -> Void)?
    private var lastSaved: String = ""
    private var saveWork: DispatchWorkItem?

    init() {
        rebuildIndex()
    }

    private func notify() { objectWillChange.send() }

    private func rebuildIndex() {
        indexById.removeAll(keepingCapacity: true)
        indexById.reserveCapacity(blocks.count)
        for (i, b) in blocks.enumerated() { indexById[b.id] = i }
    }

    func load(markdown: String) {
        saveWork?.cancel()
        saveWork = nil
        notify()
        let parsed = Self.parse(markdown)
        blocks = parsed.isEmpty ? [Block(id: UUID(), kind: .text, text: "", indent: 0)] : parsed
        rebuildIndex()
        lastSaved = markdown
    }

    func markChanged() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushSave() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: work)
    }

    func flushSave() {
        let md = serialize()
        if md != lastSaved {
            lastSaved = md
            onChange?(md)
        }
    }

    func serialize() -> String {
        blocks.map { b -> String in
            let pad = String(repeating: "  ", count: b.indent)
            switch b.kind {
            case .task(let d): return "\(pad)- [\(d ? "x" : " ")] \(b.text)"
            case .bullet:      return "\(pad)- \(b.text)"
            case .project:     return "#\(b.text)"
            case .h1:          return "# \(b.text)"
            case .h2:          return "## \(b.text)"
            case .h3:          return "### \(b.text)"
            case .text:        return "\(pad)\(b.text)"
            case .blank:       return ""
            }
        }.joined(separator: "\n")
    }

    static func parse(_ md: String) -> [Block] {
        md.components(separatedBy: "\n").map(parseLine)
    }

    /// Parse a single line into a Block. Used by both whole-document parse and
    /// per-line paste parsing.
    static func parseLine(_ line: String) -> Block {
        let leading = line.prefix(while: { $0 == " " }).count
        let indent = leading / 2
        let s = String(line.drop(while: { $0 == " " }))
        if s.isEmpty { return Block(id: UUID(), kind: .blank, text: "", indent: 0) }
        if s.hasPrefix("# ")   { return Block(id: UUID(), kind: .h1, text: String(s.dropFirst(2)), indent: 0) }
        if s.hasPrefix("## ")  { return Block(id: UUID(), kind: .h2, text: String(s.dropFirst(3)), indent: 0) }
        if s.hasPrefix("### ") { return Block(id: UUID(), kind: .h3, text: String(s.dropFirst(4)), indent: 0) }
        if s.hasPrefix("#"), s.count > 1, let c = s.dropFirst().first,
           c.isLetter || c.isNumber, !s.contains(" ") {
            return Block(id: UUID(), kind: .project, text: String(s.dropFirst()), indent: 0)
        }
        if s.hasPrefix("- [ ] ") { return Block(id: UUID(), kind: .task(done: false), text: String(s.dropFirst(6)), indent: indent) }
        if s.hasPrefix("- [x] ") || s.hasPrefix("- [X] ") { return Block(id: UUID(), kind: .task(done: true), text: String(s.dropFirst(6)), indent: indent) }
        if s.hasPrefix("- ")   { return Block(id: UUID(), kind: .bullet, text: String(s.dropFirst(2)), indent: indent) }
        if s.hasPrefix("* ")   { return Block(id: UUID(), kind: .bullet, text: String(s.dropFirst(2)), indent: indent) }
        return Block(id: UUID(), kind: .text, text: s, indent: indent)
    }

    // MARK: - Lookup (O(1))

    func index(of id: UUID) -> Int? { indexById[id] }
    func block(for id: UUID) -> Block? {
        guard let idx = indexById[id] else { return nil }
        return blocks[idx]
    }

    // MARK: - Silent text update (no SwiftUI invalidation)
    func updateText(_ id: UUID, _ text: String) {
        guard let idx = index(of: id) else { return }
        blocks[idx].text = text
        markChanged()
    }

    // MARK: - Structural mutations (each calls notify())

    @discardableResult
    func insertAfter(_ id: UUID, kind overrideKind: BlockKind? = nil, text: String = "") -> UUID {
        guard let idx = index(of: id) else { return id }
        let current = blocks[idx]
        let newKind: BlockKind = overrideKind ?? {
            switch current.kind {
            case .task: return .task(done: false)
            case .bullet: return .bullet
            default: return .text
            }
        }()
        let new = Block(id: UUID(), kind: newKind, text: text, indent: current.indent)
        notify()
        blocks.insert(new, at: idx + 1)
        rebuildIndex()
        markChanged()
        return new.id
    }

    @discardableResult
    func delete(_ id: UUID) -> UUID? {
        guard let idx = index(of: id) else { return nil }
        notify()
        if blocks.count <= 1 {
            let fresh = Block(id: UUID(), kind: .text, text: "", indent: 0)
            blocks[idx] = fresh
            indexById.removeValue(forKey: id)
            indexById[fresh.id] = idx
            markChanged()
            return fresh.id
        }
        blocks.remove(at: idx)
        rebuildIndex()
        markChanged()
        if idx > 0 { return blocks[idx - 1].id }
        return blocks.first?.id
    }

    func setKind(_ id: UUID, _ kind: BlockKind) {
        guard let idx = index(of: id) else { return }
        notify()
        blocks[idx].kind = kind
        markChanged()
    }

    func setKindAndText(_ id: UUID, kind: BlockKind, text: String) {
        guard let idx = index(of: id) else { return }
        notify()
        blocks[idx].kind = kind
        blocks[idx].text = text
        markChanged()
    }

    @discardableResult
    func mergeIntoPrevious(_ id: UUID) -> (prevId: UUID, junction: Int)? {
        guard let idx = index(of: id), idx > 0 else { return nil }
        let prev = blocks[idx - 1]
        let junction = prev.text.count
        notify()
        blocks[idx - 1].text = prev.text + blocks[idx].text
        blocks.remove(at: idx)
        rebuildIndex()
        markChanged()
        return (prev.id, junction)
    }

    @discardableResult
    func split(_ id: UUID, at cursor: Int, newKind: BlockKind? = nil) -> UUID? {
        guard let idx = index(of: id) else { return nil }
        let current = blocks[idx]
        let clamped = max(0, min(cursor, current.text.count))
        let splitAt = current.text.index(current.text.startIndex, offsetBy: clamped)
        let left = String(current.text[..<splitAt])
        let right = String(current.text[splitAt...])
        notify()
        blocks[idx].text = left
        let inherited: BlockKind = newKind ?? {
            switch current.kind {
            case .task: return .task(done: false)
            case .bullet: return .bullet
            default: return .text
            }
        }()
        let new = Block(id: UUID(), kind: inherited, text: right, indent: current.indent)
        blocks.insert(new, at: idx + 1)
        rebuildIndex()
        markChanged()
        return new.id
    }

    /// Multi-line paste at cursor. Splits the current block at `cursor`, inserts
    /// `lines[0]` into the pre-cursor portion, creates blocks for each subsequent
    /// line (parsing markdown prefixes), and appends the post-cursor portion to
    /// the final new block. Returns the id of the block that should receive the
    /// cursor after paste (end of the last inserted line).
    @discardableResult
    func pasteLines(at id: UUID, cursor: Int, lines: [String]) -> (id: UUID, cursor: Int)? {
        guard let idx = index(of: id), !lines.isEmpty else { return nil }
        let current = blocks[idx]
        let clamped = max(0, min(cursor, current.text.count))
        let splitAt = current.text.index(current.text.startIndex, offsetBy: clamped)
        let pre = String(current.text[..<splitAt])
        let post = String(current.text[splitAt...])

        // Single-line paste → simple insertion.
        if lines.count == 1 {
            notify()
            blocks[idx].text = pre + lines[0] + post
            markChanged()
            return (id, (pre + lines[0]).count)
        }

        notify()
        // First line merges into current block's pre-cursor text. Keep current kind.
        blocks[idx].text = pre + lines[0]

        // Remaining lines become new blocks, each parsed for markdown. Preserve
        // indent from current block when the line has no leading spaces.
        var newBlocks: [Block] = []
        newBlocks.reserveCapacity(lines.count - 1)
        let baseIndent = current.indent
        let lastIdx = lines.count - 1
        for i in 1...lastIdx {
            var line = lines[i]
            if i == lastIdx && !post.isEmpty {
                line = line + post
            }
            var parsed = Self.parseLine(line)
            // If the parsed line picked up no indent and it was a plain text
            // line, inherit from the source block.
            if parsed.indent == 0 && !line.hasPrefix(" ") && parsed.kind == .text {
                parsed = Block(id: UUID(), kind: .text, text: parsed.text, indent: baseIndent)
            }
            newBlocks.append(parsed)
        }
        blocks.insert(contentsOf: newBlocks, at: idx + 1)
        rebuildIndex()
        markChanged()

        let focusBlock = newBlocks.last!
        // Cursor lands at end of last inserted line (before the merged post).
        let lastText = lines[lastIdx]
        return (focusBlock.id, lastText.count)
    }

    func toggleTask(_ id: UUID) {
        guard let idx = index(of: id) else { return }
        if case .task(let d) = blocks[idx].kind {
            notify()
            blocks[idx].kind = .task(done: !d)
            markChanged()
        }
    }

    func indent(_ id: UUID, delta: Int) {
        guard let idx = index(of: id) else { return }
        let next = max(0, min(6, blocks[idx].indent + delta))
        if next == blocks[idx].indent { return }
        notify()
        blocks[idx].indent = next
        markChanged()
    }

    func toggleProject(_ id: UUID) {
        guard let idx = index(of: id) else { return }
        notify()
        if case .project = blocks[idx].kind {
            blocks[idx].kind = .text
        } else {
            let clean = blocks[idx].text.replacingOccurrences(of: " ", with: "-")
            blocks[idx].kind = .project
            blocks[idx].text = clean.isEmpty ? "project" : clean
        }
        markChanged()
    }
}

// MARK: - Focus coordinator

final class EditorFocus: ObservableObject {
    @Published var focusedId: UUID? = nil
    var pendingCursor: [UUID: Int] = [:]

    func focus(_ id: UUID?, cursor: Int? = nil) {
        if let id, let cursor { pendingCursor[id] = cursor }
        focusedId = id
    }
}

// MARK: - Editor view

struct BlockEditorView: View {
    @ObservedObject var doc: BlockDoc
    @StateObject private var focus = EditorFocus()
    @Binding var lastFocusedId: UUID?
    var onToggleTask: () -> Void = {}

    @State private var collapsed: Set<String> = []

    var body: some View {
        let layout = computeLayout()
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(layout, id: \.id) { row in
                        BlockRowView(
                            block: row.block,
                            parentTint: row.tint,
                            isCollapsed: row.collapsed,
                            focus: focus,
                            onEnter: { cursor in handleEnter(id: row.id, cursor: cursor) },
                            onBackspaceAtStart: { handleBackspaceAtStart(id: row.id) },
                            onTab: { shift in doc.indent(row.id, delta: shift ? -1 : 1) },
                            onArrow: { dir in handleArrow(id: row.id, dir) },
                            onToggleTask: {
                                doc.toggleTask(row.id)
                                onToggleTask()
                            },
                            onToggleCollapse: { toggleCollapse(id: row.id) },
                            onTextChange: { new in
                                doc.updateText(row.id, new)
                                maybeAutoConvert(id: row.id, newText: new)
                            },
                            onPasteLines: { cursor, lines in
                                return handlePaste(id: row.id, cursor: cursor, lines: lines)
                            }
                        )
                        .id(row.id)
                    }
                    Color.clear.frame(height: 200)
                        .contentShape(Rectangle())
                        .onTapGesture { focusLast() }
                }
                .padding(.horizontal, 24)
                .padding(.top, 64)
                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .scrollIndicators(.hidden)
            .onChange(of: focus.focusedId) { _, new in
                if let id = new {
                    lastFocusedId = id
                    proxy.scrollTo(id, anchor: nil)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    if focus.focusedId == nil, let last = doc.blocks.last?.id {
                        focus.focus(last)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .glassInsertCheckbox)) { _ in
                promoteFocused(to: .task(done: false))
            }
            .onReceive(NotificationCenter.default.publisher(for: .glassInsertBullet)) { _ in
                promoteFocused(to: .bullet)
            }
            .onReceive(NotificationCenter.default.publisher(for: .glassInsertProject)) { _ in
                if let id = focus.focusedId ?? lastFocusedId { doc.toggleProject(id) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .glassHeading)) { n in
                let level = (n.object as? Int) ?? 1
                let k: BlockKind = level == 1 ? .h1 : (level == 2 ? .h2 : .h3)
                promoteFocused(to: k)
            }
        }
    }

    // MARK: - Layout
    struct RowLayout {
        let id: UUID
        let block: Block
        let tint: Color?
        let collapsed: Bool
    }

    private func computeLayout() -> [RowLayout] {
        var out: [RowLayout] = []
        out.reserveCapacity(doc.blocks.count)
        var hidingProject: String? = nil
        var currentProjectColor: Color? = nil
        for b in doc.blocks {
            switch b.kind {
            case .project:
                let hidden = collapsed.contains(b.text)
                currentProjectColor = Theme.projectColor(for: b.text).opacity(0.35)
                out.append(RowLayout(id: b.id, block: b, tint: nil, collapsed: hidden))
                hidingProject = hidden ? b.text : nil
            case .h1, .h2, .h3:
                currentProjectColor = nil
                hidingProject = nil
                out.append(RowLayout(id: b.id, block: b, tint: nil, collapsed: false))
            default:
                if hidingProject == nil {
                    out.append(RowLayout(id: b.id, block: b, tint: currentProjectColor, collapsed: false))
                }
            }
        }
        return out
    }

    private func toggleCollapse(id: UUID) {
        guard let b = doc.block(for: id), case .project = b.kind else { return }
        let name = b.text
        doc.objectWillChange.send()
        if collapsed.contains(name) { collapsed.remove(name) } else { collapsed.insert(name) }
    }

    // MARK: - Key handlers

    private func handleEnter(id: UUID, cursor: Int) {
        guard let b = doc.block(for: id) else { return }
        if b.text.isEmpty {
            switch b.kind {
            case .task, .bullet:
                doc.setKind(id, .text); return
            default:
                if doc.blocks.count <= 1 { return }
                let prev = doc.delete(id)
                focus.focus(prev); return
            }
        }
        let overrideKind: BlockKind? = {
            switch b.kind {
            case .h1, .h2, .h3, .project: return .text
            default: return nil
            }
        }()
        if let newId = doc.split(id, at: cursor, newKind: overrideKind) {
            focus.focus(newId, cursor: 0)
        }
    }

    private func handleBackspaceAtStart(id: UUID) {
        guard let b = doc.block(for: id) else { return }
        switch b.kind {
        case .task, .bullet, .project, .h1, .h2, .h3:
            doc.setKind(id, .text); return
        default: break
        }
        if b.indent > 0 { doc.indent(id, delta: -1); return }
        if let merge = doc.mergeIntoPrevious(id) {
            focus.focus(merge.prevId, cursor: merge.junction)
        }
    }

    private func handleArrow(id: UUID, _ dir: ArrowDir) {
        guard let idx = doc.index(of: id) else { return }
        switch dir {
        case .up:   if idx > 0 { focus.focus(doc.blocks[idx - 1].id) }
        case .down: if idx < doc.blocks.count - 1 { focus.focus(doc.blocks[idx + 1].id) }
        }
    }

    /// Multi-line paste: returns true when handled, false to let NSTextView paste inline.
    private func handlePaste(id: UUID, cursor: Int, lines: [String]) -> Bool {
        guard lines.count > 1 else { return false }
        if let target = doc.pasteLines(at: id, cursor: cursor, lines: lines) {
            focus.focus(target.id, cursor: target.cursor)
        }
        return true
    }

    private func maybeAutoConvert(id: UUID, newText: String) {
        guard let b = doc.block(for: id) else { return }
        switch b.kind {
        case .text, .blank:
            if newText == "- " || newText == "* " {
                doc.setKindAndText(id, kind: .bullet, text: "")
                focus.focus(id, cursor: 0); return
            }
            if newText == "- [ ] " || newText == "- [] " || newText == "[] " || newText == "[ ] " {
                doc.setKindAndText(id, kind: .task(done: false), text: "")
                focus.focus(id, cursor: 0); return
            }
            if newText == "- [x] " || newText == "- [X] " {
                doc.setKindAndText(id, kind: .task(done: true), text: "")
                focus.focus(id, cursor: 0); return
            }
            if newText == "### " { doc.setKindAndText(id, kind: .h3, text: ""); focus.focus(id, cursor: 0); return }
            if newText == "## "  { doc.setKindAndText(id, kind: .h2, text: ""); focus.focus(id, cursor: 0); return }
            if newText == "# "   { doc.setKindAndText(id, kind: .h1, text: ""); focus.focus(id, cursor: 0); return }

            if newText.hasPrefix("#"), newText.count >= 3, newText.hasSuffix(" "),
               !newText.dropFirst().dropLast().contains(" ") {
                let name = String(newText.dropFirst().dropLast())
                if let first = name.first, first.isLetter || first.isNumber {
                    doc.setKindAndText(id, kind: .project, text: name)
                    let newId = doc.insertAfter(id, kind: .text)
                    focus.focus(newId, cursor: 0)
                }
            }
        default:
            break
        }
    }

    private func promoteFocused(to kind: BlockKind) {
        guard let id = focus.focusedId ?? lastFocusedId else { return }
        doc.setKind(id, kind)
    }

    private func focusLast() {
        guard let last = doc.blocks.last else { return }
        if last.text.isEmpty && last.kind == .text {
            focus.focus(last.id)
        } else {
            let newId = doc.insertAfter(last.id, kind: .text)
            focus.focus(newId, cursor: 0)
        }
    }
}

enum ArrowDir { case up, down }

// MARK: - Row

private struct BlockRowView: View {
    let block: Block
    let parentTint: Color?
    let isCollapsed: Bool
    @ObservedObject var focus: EditorFocus
    let onEnter: (Int) -> Void
    let onBackspaceAtStart: () -> Void
    let onTab: (Bool) -> Void
    let onArrow: (ArrowDir) -> Void
    let onToggleTask: () -> Void
    let onToggleCollapse: () -> Void
    let onTextChange: (String) -> Void
    let onPasteLines: (Int, [String]) -> Bool

    @State private var hovering = false

    private var projectColor: Color? {
        if case .project = block.kind { return Theme.projectColor(for: block.text) }
        return nil
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if block.indent > 0 || parentTint != nil {
                HStack(spacing: 0) {
                    if let tint = parentTint {
                        Rectangle()
                            .fill(tint)
                            .frame(width: 2)
                            .padding(.vertical, 1)
                    }
                    if block.indent > 0 {
                        Spacer().frame(width: CGFloat(block.indent) * 22)
                    }
                }
            }

            prefixView
                .frame(width: prefixWidth, alignment: .leading)
                .padding(.top, prefixTopPadding)

            BlockTextView(
                text: block.text,
                placeholder: placeholder,
                font: nsFont,
                textColor: nsTextColor,
                strikethrough: isDone,
                isFocused: focus.focusedId == block.id,
                blockId: block.id,
                focusCoordinator: focus,
                onEnter: onEnter,
                onBackspaceAtStart: onBackspaceAtStart,
                onTab: onTab,
                onArrow: onArrow,
                onTextChange: onTextChange,
                onPasteLines: onPasteLines
            )
            .frame(maxWidth: .infinity, minHeight: minRowHeight, alignment: .leading)
        }
        .padding(.vertical, verticalPadding)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(rowBackground)
        )
        .onHover { hovering = $0 }
        .simultaneousGesture(
            TapGesture().onEnded { focus.focus(block.id) }
        )
    }

    @ViewBuilder
    private var prefixView: some View {
        switch block.kind {
        case .task(let done):
            Button(action: onToggleTask) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(done ? Theme.accent : Color.clear)
                        .frame(width: 14, height: 14)
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(done ? Theme.accent : Theme.tm.opacity(0.7), lineWidth: 1.3)
                        .frame(width: 14, height: 14)
                    if done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundColor(.white)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        case .bullet:
            Text("•")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(Theme.t3)
        case .project:
            HStack(spacing: 4) {
                Button(action: onToggleCollapse) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor((projectColor ?? Theme.accent).opacity(0.85))
                        .frame(width: 10, height: 10)
                }
                .buttonStyle(.plain)
                Text("#")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(projectColor ?? Theme.accent)
            }
        default:
            EmptyView()
        }
    }

    private var rowBackground: Color {
        if case .project = block.kind {
            return (projectColor ?? Theme.accent).opacity(hovering ? 0.14 : 0.10)
        }
        return hovering ? Theme.bgH.opacity(0.4) : Color.clear
    }

    private var prefixWidth: CGFloat {
        switch block.kind {
        case .project: return 34
        case .task, .bullet: return 20
        default: return 0
        }
    }
    private var prefixTopPadding: CGFloat {
        switch block.kind {
        case .task:    return 4
        case .bullet:  return 0
        case .project: return 3
        default:       return 0
        }
    }
    private var verticalPadding: CGFloat {
        switch block.kind {
        case .h1: return 8
        case .h2: return 6
        case .h3: return 4
        case .project: return 5
        default: return 2
        }
    }
    private var minRowHeight: CGFloat {
        switch block.kind {
        case .h1: return 30
        case .h2: return 24
        case .h3: return 22
        default:  return 20
        }
    }
    private var placeholder: String {
        switch block.kind {
        case .task:    return "Task"
        case .bullet:  return "Bullet"
        case .project: return "project"
        case .h1, .h2, .h3: return "Heading"
        default: return ""
        }
    }
    private var nsFont: NSFont {
        switch block.kind {
        case .h1: return NSFont.systemFont(ofSize: 22, weight: .bold)
        case .h2: return NSFont.systemFont(ofSize: 17, weight: .semibold)
        case .h3: return NSFont.systemFont(ofSize: 15, weight: .semibold)
        case .project: return NSFont.systemFont(ofSize: 14, weight: .semibold)
        default:  return NSFont.systemFont(ofSize: 14.5, weight: .regular)
        }
    }
    private var isDone: Bool {
        if case .task(let d) = block.kind { return d }
        return false
    }
    private var nsTextColor: NSColor {
        if isDone { return NSColor(Theme.tm) }
        switch block.kind {
        case .project: return NSColor(projectColor ?? Theme.accent)
        case .h1, .h2: return NSColor(Theme.t1)
        case .h3:      return NSColor(Theme.t2)
        default:       return NSColor(Theme.t1)
        }
    }
}

// MARK: - NSTextView wrapper
//
// Uses NSTextView (not NSTextField) for:
//   • native multi-line editing and paste (newlines preserved)
//   • Paste overriding so multi-line clipboard becomes multiple blocks
//   • built-in undo per block
//   • TextKit layout — proper word wrap, auto-growing height
//   • richer key handling (Option-arrow word nav, etc.)

private struct BlockTextView: NSViewRepresentable {
    let text: String
    let placeholder: String
    let font: NSFont
    let textColor: NSColor
    let strikethrough: Bool
    let isFocused: Bool
    let blockId: UUID
    let focusCoordinator: EditorFocus
    let onEnter: (Int) -> Void
    let onBackspaceAtStart: () -> Void
    let onTab: (Bool) -> Void
    let onArrow: (ArrowDir) -> Void
    let onTextChange: (String) -> Void
    let onPasteLines: (Int, [String]) -> Bool

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: BlockTextView
        var lastKnownText: String = ""
        var lastFont: NSFont?
        var lastColor: NSColor?
        var lastStrikethrough: Bool = false

        init(parent: BlockTextView) {
            self.parent = parent
            self.lastKnownText = parent.text
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            let new = tv.string
            lastKnownText = new
            parent.onTextChange(new)
        }

        func textDidBeginEditing(_ notification: Notification) {
            if parent.focusCoordinator.focusedId != parent.blockId {
                DispatchQueue.main.async { [bid = parent.blockId] in
                    self.parent.focusCoordinator.focusedId = bid
                }
            }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                // Shift+Return still triggers insertNewline here; we treat
                // both as "new block". If you want soft line-breaks, detect
                // NSEvent.modifierFlags and call textView.insertNewline otherwise.
                let cursor = textView.selectedRange().location
                parent.onEnter(cursor)
                return true
            case #selector(NSResponder.deleteBackward(_:)):
                let r = textView.selectedRange()
                if r.location == 0 && r.length == 0 {
                    parent.onBackspaceAtStart()
                    return true
                }
                return false
            case #selector(NSResponder.insertTab(_:)):
                parent.onTab(false); return true
            case #selector(NSResponder.insertBacktab(_:)):
                parent.onTab(true); return true
            case #selector(NSResponder.moveUp(_:)):
                // Only intercept if the caret is on the first visual line.
                if isOnFirstLine(textView) { parent.onArrow(.up); return true }
                return false
            case #selector(NSResponder.moveDown(_:)):
                if isOnLastLine(textView) { parent.onArrow(.down); return true }
                return false
            default:
                return false
            }
        }

        private func isOnFirstLine(_ tv: NSTextView) -> Bool {
            guard let lm = tv.layoutManager, let tc = tv.textContainer else { return true }
            let loc = tv.selectedRange().location
            let rect = lm.boundingRect(forGlyphRange: NSRange(location: max(0, loc - 1), length: 1), in: tc)
            let firstRect = lm.boundingRect(forGlyphRange: NSRange(location: 0, length: 0), in: tc)
            return abs(rect.minY - firstRect.minY) < 0.5
        }

        private func isOnLastLine(_ tv: NSTextView) -> Bool {
            guard let lm = tv.layoutManager, let tc = tv.textContainer else { return true }
            let loc = tv.selectedRange().location
            let total = (tv.string as NSString).length
            let rect = lm.boundingRect(forGlyphRange: NSRange(location: loc, length: 0), in: tc)
            let lastRect = lm.boundingRect(forGlyphRange: NSRange(location: total, length: 0), in: tc)
            return abs(rect.maxY - lastRect.maxY) < 0.5
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> _BlockNSTextView {
        let tv = _BlockNSTextView()
        tv.delegate = context.coordinator
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isFieldEditor = false
        tv.drawsBackground = false
        tv.backgroundColor = .clear
        tv.focusRingType = .none
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.usesFindBar = false
        tv.importsGraphics = false
        tv.textContainerInset = NSSize(width: 0, height: 2)
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.font = font
        tv.textColor = textColor
        tv.string = text
        tv.placeholder = placeholder
        tv.placeholderFont = font
        tv.onPasteLines = { [weak tv] cursor, lines in
            guard tv != nil else { return false }
            return context.coordinator.parent.onPasteLines(cursor, lines)
        }
        context.coordinator.lastKnownText = text
        context.coordinator.lastFont = font
        context.coordinator.lastColor = textColor
        context.coordinator.lastStrikethrough = strikethrough
        return tv
    }

    func updateNSView(_ tv: _BlockNSTextView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        // Placeholder.
        if tv.placeholder != placeholder { tv.placeholder = placeholder }
        if coord.lastFont != font {
            tv.font = font
            tv.placeholderFont = font
            coord.lastFont = font
        }
        if coord.lastColor != textColor {
            tv.textColor = textColor
            coord.lastColor = textColor
        }

        // External text sync (only when text changed from somewhere other than
        // this NSTextView — e.g. markdown trigger, merge, load).
        if text != coord.lastKnownText {
            coord.lastKnownText = text
            if tv.string != text {
                let isEditing = (tv.window?.firstResponder === tv)
                let prev = tv.selectedRange().location
                // Use textStorage replace to preserve undo continuity.
                tv.string = text
                if isEditing {
                    let loc = min(prev, text.count)
                    tv.setSelectedRange(NSRange(location: loc, length: 0))
                }
                tv.invalidateIntrinsicContentSize()
                tv.needsDisplay = true
            }
        }

        // Strikethrough via attributed string (rebuild only when toggled).
        if strikethrough != coord.lastStrikethrough {
            coord.lastStrikethrough = strikethrough
            tv.applyStrikethrough(strikethrough)
        }

        // Focus.
        if isFocused, tv.window?.firstResponder !== tv {
            DispatchQueue.main.async {
                guard let window = tv.window else { return }
                window.makeFirstResponder(tv)
                let loc: Int
                if let c = focusCoordinator.pendingCursor[blockId] {
                    loc = max(0, min(c, tv.string.count))
                    focusCoordinator.pendingCursor.removeValue(forKey: blockId)
                } else {
                    loc = tv.string.count
                }
                tv.setSelectedRange(NSRange(location: loc, length: 0))
            }
        } else if isFocused, let c = focusCoordinator.pendingCursor[blockId] {
            let loc = max(0, min(c, tv.string.count))
            tv.setSelectedRange(NSRange(location: loc, length: 0))
            focusCoordinator.pendingCursor.removeValue(forKey: blockId)
        }
    }
}

/// NSTextView subclass with:
///   • multi-line paste interception (routes to `onPasteLines`)
///   • placeholder drawing
///   • intrinsic content size tracking its text height for auto-growing rows
private final class _BlockNSTextView: NSTextView {
    var placeholder: String = ""
    var placeholderFont: NSFont?
    var onPasteLines: ((Int, [String]) -> Bool)?

    override var intrinsicContentSize: NSSize {
        guard let lm = layoutManager, let tc = textContainer else {
            return NSSize(width: NSView.noIntrinsicMetric, height: 20)
        }
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc)
        let h = max(ceil(used.height) + textContainerInset.height * 2, 20)
        return NSSize(width: NSView.noIntrinsicMetric, height: h)
    }

    override func didChangeText() {
        super.didChangeText()
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        invalidateIntrinsicContentSize()
    }

    // MARK: Paste
    override func paste(_ sender: Any?) {
        if handleMultilinePaste() { return }
        super.paste(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        if handleMultilinePaste() { return }
        super.pasteAsPlainText(sender)
    }

    private func handleMultilinePaste() -> Bool {
        guard let s = NSPasteboard.general.string(forType: .string) else { return false }
        // Normalize CRLF.
        let normalized = s.replacingOccurrences(of: "\r\n", with: "\n")
                          .replacingOccurrences(of: "\r", with: "\n")
        guard normalized.contains("\n") else { return false }
        let lines = normalized.components(separatedBy: "\n")
        // If the callback handles it, we're done. Otherwise fall through.
        return onPasteLines?(selectedRange().location, lines) ?? false
    }

    // MARK: Placeholder
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: placeholderFont ?? font ?? NSFont.systemFont(ofSize: 14),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        let origin = NSPoint(
            x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0),
            y: textContainerInset.height
        )
        (placeholder as NSString).draw(at: origin, withAttributes: attrs)
    }

    // Redraw placeholder when text is cleared.
    override func didChangeValue(forKey key: String) {
        super.didChangeValue(forKey: key)
        if key == "string" { needsDisplay = true }
    }

    // MARK: Strikethrough
    func applyStrikethrough(_ on: Bool) {
        guard let ts = textStorage else { return }
        let full = NSRange(location: 0, length: ts.length)
        if on {
            ts.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: full)
        } else {
            ts.removeAttribute(.strikethroughStyle, range: full)
        }
    }
}
