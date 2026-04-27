import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var prefs: Preferences

    @StateObject private var doc = BlockDoc()
    @State private var lastFocusedId: UUID? = nil
    @State private var showArchive: Bool = false
    @State private var showCheatsheet: Bool = false
    @State private var showPrefs: Bool = false
    @State private var hasLoaded = false

    private let archiveWidth: CGFloat = 300

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Translucent glass background.
            VisualEffectBackground(material: .underWindowBackground,
                                   blendingMode: .behindWindow)
                .ignoresSafeArea()

            // Editor + optional sidebar.
            HStack(spacing: 0) {
                BlockEditorView(
                    doc: doc,
                    lastFocusedId: $lastFocusedId,
                    onToggleTask: {}
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showArchive {
                    Rectangle()
                        .fill(Theme.bdr)
                        .frame(width: 1)
                    ArchiveView(onClose: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            showArchive = false
                        }
                    })
                    .frame(width: archiveWidth)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }

            // Date chip (top-right).
            VStack {
                HStack {
                    Spacer()
                    Text(store.todayDateString)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(Theme.tm)
                        .padding(.trailing, showArchive ? archiveWidth + 16 : 16)
                        .padding(.top, 16)
                }
                Spacer()
            }
            .allowsHitTesting(false)

            // HoverBar — centered top.
            VStack(spacing: 0) {
                HoverBar(showArchive: $showArchive)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.trailing, showArchive ? archiveWidth : 0)

            // Sheets.
            if showCheatsheet {
                sheet { ShortcutsSheet(onClose: { withAnimation(.snappy) { showCheatsheet = false } }) }
            }
            if showPrefs {
                sheet {
                    PreferencesSheet(onClose: { withAnimation(.snappy) { showPrefs = false } })
                        .environmentObject(prefs)
                }
            }
        }
        .onAppear {
            if !hasLoaded {
                hasLoaded = true
                doc.load(markdown: store.content)
                doc.onChange = { md in store.scheduleAutosave(md) }
            }
        }
        .onChange(of: store.content) { _, new in
            if new != doc.serialize() {
                doc.flushSave()
                doc.load(markdown: new)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .glassToggleArchive)) { _ in
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                showArchive.toggle()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .glassCopyToday)) { _ in
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(doc.serialize(), forType: .string)
        }
        .onReceive(NotificationCenter.default.publisher(for: .glassShowCheatsheet)) { _ in
            withAnimation(.snappy) { showCheatsheet.toggle() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .glassShowPrefs)) { _ in
            withAnimation(.snappy) { showPrefs.toggle() }
        }
    }

    @ViewBuilder
    private func sheet<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.18).ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.snappy) {
                        showCheatsheet = false
                        showPrefs = false
                    }
                }
            content()
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}
