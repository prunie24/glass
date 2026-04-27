import SwiftUI
import AppKit

@main
struct GlassApp: App {
    @StateObject private var store = NoteStore()
    @StateObject private var prefs = Preferences.shared

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(prefs)
                .frame(minWidth: 560, minHeight: 400)
                .onAppear { Self.configureWindow() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .saveItem) { }

            CommandMenu("Glass") {
                Button("Insert Task") {
                    NotificationCenter.default.post(name: .glassInsertCheckbox, object: nil)
                }.keyboardShortcut(.return, modifiers: .command)
                Button("Insert Bullet") {
                    NotificationCenter.default.post(name: .glassInsertBullet, object: nil)
                }.keyboardShortcut("u", modifiers: [.command, .shift])
                Button("Insert Project (#)") {
                    NotificationCenter.default.post(name: .glassInsertProject, object: nil)
                }.keyboardShortcut("p", modifiers: [.command, .shift])

                Divider()

                Button("Toggle Notes Sidebar") {
                    NotificationCenter.default.post(name: .glassToggleArchive, object: nil)
                }.keyboardShortcut("y", modifiers: .command)
                Button("Copy Today to Clipboard") {
                    NotificationCenter.default.post(name: .glassCopyToday, object: nil)
                }.keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Shortcut Cheatsheet") {
                    NotificationCenter.default.post(name: .glassShowCheatsheet, object: nil)
                }.keyboardShortcut("/", modifiers: .command)
            }

            CommandGroup(replacing: .appSettings) {
                Button("Preferences…") {
                    NotificationCenter.default.post(name: .glassShowPrefs, object: nil)
                }.keyboardShortcut(",", modifiers: .command)
            }
        }
    }

    private static func configureWindow() {
        guard let win = NSApp.windows.first else { return }
        win.setContentSize(NSSize(width: 840, height: 600))
        win.center()
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = .clear
        win.isOpaque = false
        win.hasShadow = true
        NSApp.activate(ignoringOtherApps: true)
    }
}

extension Notification.Name {
    static let glassInsertCheckbox  = Notification.Name("glass.insertCheckbox")
    static let glassInsertBullet    = Notification.Name("glass.insertBullet")
    static let glassInsertProject   = Notification.Name("glass.insertProject")
    static let glassHeading         = Notification.Name("glass.heading")
    static let glassIndent          = Notification.Name("glass.indent")
    static let glassToggleArchive   = Notification.Name("glass.toggleArchive")
    static let glassCopyToday       = Notification.Name("glass.copyToday")
    static let glassShowCheatsheet  = Notification.Name("glass.showCheatsheet")
    static let glassShowPrefs       = Notification.Name("glass.showPrefs")
    static let glassCheckboxToggled = Notification.Name("glass.checkboxToggled")
}
