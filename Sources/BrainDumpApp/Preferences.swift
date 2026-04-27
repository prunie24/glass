import Foundation
import SwiftUI

/// Minimal preferences — persists to ~/glass/preferences.json.
final class Preferences: ObservableObject {
    static let shared = Preferences()

    @Published var carryOverUnchecked: Bool { didSet { save() } }

    private struct Model: Codable {
        var carryOverUnchecked: Bool
    }

    private static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("glass/preferences.json")
    }

    init() {
        var m = Model(carryOverUnchecked: false)
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode(Model.self, from: data) {
            m = decoded
        }
        self.carryOverUnchecked = m.carryOverUnchecked
    }

    private func save() {
        let m = Model(carryOverUnchecked: carryOverUnchecked)
        if let data = try? JSONEncoder().encode(m) {
            let parent = Self.fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}
