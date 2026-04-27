import Foundation
import SwiftUI
import Combine

/// Central store for Glass notes on disk.
///
/// Files live under ~/glass/:
///   today.md
///   archive/YYYY-MM-DD.md
///   images/img-<uuid>.png
///   preferences.json
///
/// One-shot migration from the old ~/brain/ path happens on first launch
/// so existing content is preserved.
final class NoteStore: ObservableObject {
    @Published var content: String = ""
    @Published var todayDateString: String = ""

    private let fm = FileManager.default
    private var autosaveWork: DispatchWorkItem?
    private var externalWatcher: DispatchSourceFileSystemObject?
    private var lastOnDiskContent: String = ""
    private var rolloverTimer: Timer?

    // Background queue for disk I/O so we never block the editor.
    private let ioQueue = DispatchQueue(label: "com.glass.io", qos: .userInitiated)

    // MARK: Paths
    var rootDir: URL {
        fm.homeDirectoryForCurrentUser.appendingPathComponent("glass", isDirectory: true)
    }
    private var legacyRootDir: URL {
        fm.homeDirectoryForCurrentUser.appendingPathComponent("brain", isDirectory: true)
    }
    var archiveDir: URL { rootDir.appendingPathComponent("archive", isDirectory: true) }
    var imagesDir: URL  { rootDir.appendingPathComponent("images", isDirectory: true) }
    var todayURL: URL   { rootDir.appendingPathComponent("today.md") }

    init() {
        migrateLegacyIfNeeded()
        ensureDirectories()
        performRolloverIfNeeded()
        loadToday()
        watchTodayFile()
        scheduleMidnightRollover()
    }

    deinit {
        externalWatcher?.cancel()
        rolloverTimer?.invalidate()
    }

    // MARK: Migration (one-shot, ~/brain → ~/glass)
    private func migrateLegacyIfNeeded() {
        let legacyExists = fm.fileExists(atPath: legacyRootDir.path)
        let rootExists = fm.fileExists(atPath: rootDir.path)
        guard legacyExists, !rootExists else { return }
        do {
            try fm.moveItem(at: legacyRootDir, to: rootDir)
        } catch {
            // Fallback: copy, leaving the old folder in place.
            try? fm.copyItem(at: legacyRootDir, to: rootDir)
        }
    }

    // MARK: Directory setup
    private func ensureDirectories() {
        for dir in [rootDir, archiveDir, imagesDir] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
        if !fm.fileExists(atPath: todayURL.path) {
            try? Data().write(to: todayURL, options: .atomic)
        }
    }

    // MARK: Rollover
    private var todayFilename: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    private func performRolloverIfNeeded() {
        todayDateString = todayFilename
        guard fm.fileExists(atPath: todayURL.path) else { return }
        guard let attrs = try? fm.attributesOfItem(atPath: todayURL.path),
              let mod = attrs[.modificationDate] as? Date else { return }

        let cal = Calendar.current
        if !cal.isDateInToday(mod) {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            let archiveName = df.string(from: mod) + ".md"
            let dest = archiveDir.appendingPathComponent(archiveName)
            let oldContent = (try? String(contentsOf: todayURL, encoding: .utf8)) ?? ""
            if !oldContent.isEmpty {
                try? oldContent.data(using: .utf8)?.write(to: dest, options: .atomic)
            }
            var newContent = ""
            if Preferences.shared.carryOverUnchecked {
                newContent = Self.extractUncheckedCheckboxes(from: oldContent)
            }
            try? newContent.data(using: .utf8)?.write(to: todayURL, options: .atomic)
        }
    }

    private static func extractUncheckedCheckboxes(from md: String) -> String {
        let lines = md.components(separatedBy: "\n")
        let unchecked = lines.filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("- [ ]") || trimmed.hasPrefix("* [ ]")
        }
        return unchecked.joined(separator: "\n") + (unchecked.isEmpty ? "" : "\n")
    }

    private func scheduleMidnightRollover() {
        rolloverTimer?.invalidate()
        let cal = Calendar.current
        guard let nextMidnight = cal.nextDate(after: Date(),
                                              matching: DateComponents(hour: 0, minute: 0, second: 1),
                                              matchingPolicy: .nextTime) else { return }
        let interval = nextMidnight.timeIntervalSinceNow
        rolloverTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.performRolloverIfNeeded()
            self.loadToday()
            self.scheduleMidnightRollover()
        }
    }

    // MARK: Load / Save
    func loadToday() {
        // Synchronous at init so the editor paints with content immediately.
        let disk = (try? String(contentsOf: todayURL, encoding: .utf8)) ?? ""
        self.lastOnDiskContent = disk
        self.content = disk
        self.todayDateString = todayFilename
    }

    /// Called by the editor on every structural change. Debounced 300 ms;
    /// the actual write happens on a background queue.
    func scheduleAutosave(_ newContent: String) {
        self.content = newContent
        autosaveWork?.cancel()
        let snapshot = newContent
        let url = todayURL
        let work = DispatchWorkItem { [weak self] in
            self?.writeToDisk(snapshot, to: url)
        }
        autosaveWork = work
        ioQueue.asyncAfter(deadline: .now() + .milliseconds(300), execute: work)
    }

    private func writeToDisk(_ snapshot: String, to url: URL) {
        // Atomic write on the io queue; main thread never blocks on disk.
        let data = snapshot.data(using: .utf8) ?? Data()
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            // Last-ditch fallback — ignore error, data loss of a single save
            // is acceptable vs. hanging the UI.
        }
        DispatchQueue.main.async { [weak self] in
            self?.lastOnDiskContent = snapshot
        }
    }

    // MARK: External file watcher
    private func watchTodayFile() {
        externalWatcher?.cancel()
        let fd = open(todayURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .delete, .rename],
            queue: ioQueue
        )
        src.setEventHandler { [weak self] in
            guard let self = self else { return }
            let disk = (try? String(contentsOf: self.todayURL, encoding: .utf8)) ?? ""
            DispatchQueue.main.async {
                if disk != self.content && disk != self.lastOnDiskContent {
                    self.lastOnDiskContent = disk
                    self.content = disk
                }
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        externalWatcher = src
    }

    // MARK: Archive listing
    struct ArchiveEntry: Identifiable, Hashable {
        let id: String
        let url: URL
        let modified: Date
        var displayDate: String { id }
    }

    func listArchive() -> [ArchiveEntry] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = (try? fm.contentsOfDirectory(
            at: archiveDir,
            includingPropertiesForKeys: keys
        )) ?? []
        return files
            .filter { $0.pathExtension == "md" }
            .map { url in
                let mod = (try? url.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
                return ArchiveEntry(
                    id: url.deletingPathExtension().lastPathComponent,
                    url: url,
                    modified: mod
                )
            }
            .sorted { $0.id > $1.id }
    }

    func readArchive(_ entry: ArchiveEntry) -> String {
        (try? String(contentsOf: entry.url, encoding: .utf8)) ?? ""
    }

    // MARK: Images
    func saveDroppedImage(_ data: Data, ext: String) -> String? {
        let uuid = UUID().uuidString.prefix(8)
        let name = "img-\(uuid).\(ext)"
        let url = imagesDir.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            return "images/\(name)"
        } catch {
            return nil
        }
    }
}
