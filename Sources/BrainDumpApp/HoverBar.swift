import SwiftUI
import AppKit

/// Always-visible glass toolbar. Each tool has its own tint for scannability.
struct HoverBar: View {
    @Binding var showArchive: Bool

    var body: some View {
        HStack(spacing: 3) {
            tool("checkmark.square.fill", "Task (⌘↩)", Theme.accent) {
                NotificationCenter.default.post(name: .glassInsertCheckbox, object: nil)
            }
            tool("list.bullet", "Bullet (⌘⇧U)", Theme.t2) {
                NotificationCenter.default.post(name: .glassInsertBullet, object: nil)
            }
            tool("number", "Project (⌘⇧P)", Theme.projectPalette[3]) {
                NotificationCenter.default.post(name: .glassInsertProject, object: nil)
            }
            sep
            tool("doc.on.doc", "Copy (⌘⇧E)", Theme.green) {
                NotificationCenter.default.post(name: .glassCopyToday, object: nil)
            }
            tool("sidebar.right", "Notes (⌘Y)", Theme.amber, active: showArchive) {
                NotificationCenter.default.post(name: .glassToggleArchive, object: nil)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Theme.bdr, lineWidth: 0.7)
                )
        )
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        .padding(.top, 12)
    }

    @ViewBuilder private var sep: some View {
        Rectangle().fill(Theme.bdr).frame(width: 1, height: 14).padding(.horizontal, 3)
    }

    @ViewBuilder
    private func tool(_ icon: String, _ help: String, _ tint: Color,
                      active: Bool = false,
                      action: @escaping () -> Void) -> some View {
        ToolButton(icon: icon, help: help, tint: tint, active: active, action: action)
    }
}

private struct ToolButton: View {
    let icon: String
    let help: String
    let tint: Color
    let active: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(active || hover ? tint : Theme.t2)
                .frame(width: 26, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hover
                              ? tint.opacity(0.14)
                              : (active ? tint.opacity(0.10) : Color.clear))
                )
                .scaleEffect(hover ? 1.04 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.75), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}
