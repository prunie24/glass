import SwiftUI

struct ShortcutsSheet: View {
    var onClose: () -> Void

    private let items: [(String, String)] = [
        ("⌘ ↩", "Insert task"),
        ("⌘ ⇧ U", "Insert bullet"),
        ("⌘ ⇧ P", "Insert project (#)"),
        ("⇥ / ⇧ ⇥", "Indent / outdent"),
        ("⌘ Y", "Toggle archive"),
        ("⌘ ⇧ E", "Copy today to clipboard"),
        ("⌘ F", "Find in document"),
        ("⌘ ,", "Preferences"),
        ("⌘ /", "This cheatsheet"),
        ("⌘ W", "Hide window"),
        ("⌘ Q", "Quit"),
        ("⌘-click checkbox", "Toggle checked state"),
        ("Hover top edge", "Reveal toolbar")
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Shortcuts")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }.buttonStyle(.plain)
            }
            .padding(14)
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(items, id: \.0) { (shortcut, desc) in
                        HStack {
                            Text(shortcut)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                )
                            Spacer()
                            Text(desc).font(.system(size: 13))
                        }
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 360, height: 420)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
    }
}

struct PreferencesSheet: View {
    @EnvironmentObject var prefs: Preferences
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Preferences")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }.buttonStyle(.plain)
            }
            .padding(14)
            Divider()
            Form {
                Toggle("Carry unchecked tasks to the next day", isOn: $prefs.carryOverUnchecked)
            }
            .padding(16)
            Spacer()
        }
        .frame(width: 340, height: 160)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
    }
}
