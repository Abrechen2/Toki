import Foundation
import Observation
import TokiCore
import UIKit

/// Writes the full snapshot into a folder the owner picked once (e.g. iCloud Drive/Toki):
/// `Toki-Sicherung.json` plus one file per day, 30 days kept. The folder is remembered as a
/// security-scoped bookmark; failures are shown in the UI, never swallowed. Monthly statements of
/// the documentation mode go to `Nachweise/` in the same folder and are never rotated or deleted.
@MainActor
@Observable
final class AutoBackup {
    private(set) var folderName: String?
    private(set) var lastBackup: Date?
    private(set) var lastError: String?
    private(set) var isWriting = false
    /// Statement files written to `Nachweise/` (remembered across launches).
    private(set) var archivedNames: Set<String>
    /// Why a statement file could not be written, by file name.
    private(set) var archiveErrors: [String: String] = [:]
    @ObservationIgnored private var archiving: Set<String> = []

    @ObservationIgnored private let defaults: UserDefaults
    /// Newest snapshot that arrived while a write was running; written right after it.
    @ObservationIgnored private var pending: Snapshot?
    private static let bookmarkKey = "autoBackup.bookmark"
    private static let lastBackupKey = "autoBackup.last"
    private static let archivedKey = "autoBackup.archived"
    nonisolated static let archiveFolder = "Nachweise"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lastBackup = defaults.object(forKey: Self.lastBackupKey) as? Date
        archivedNames = Set(defaults.stringArray(forKey: Self.archivedKey) ?? [])
        folderName = (try? resolveFolder())?.lastPathComponent
    }

    var isEnabled: Bool { defaults.data(forKey: Self.bookmarkKey) != nil }

    /// Remembers the folder picked in the document picker and writes a first backup. Statements
    /// archived in an earlier folder are written into the new one too (an identical file there
    /// counts as written, so nothing is duplicated).
    func setFolder(_ url: URL, snapshot: Snapshot) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: Self.bookmarkKey)
            folderName = url.lastPathComponent
            lastError = nil
            archivedNames = []
            defaults.removeObject(forKey: Self.archivedKey)
        } catch {
            lastError = String(localized: "Ordner kann nicht gemerkt werden: \(error.localizedDescription)")
            return
        }
        backup(snapshot)
        archiveMissing(snapshot.settings)
    }

    func disable() {
        defaults.removeObject(forKey: Self.bookmarkKey)
        folderName = nil
        lastError = nil
    }

    /// Writes latest + today's file and removes daily files older than 30 days.
    func backup(_ snapshot: Snapshot) {
        guard isEnabled, BackupRotation.shouldWrite(snapshot) else { return }
        guard !isWriting else {
            pending = snapshot
            return
        }
        let folder: URL
        let data: Data
        do {
            folder = try resolveFolder()
            data = try snapshot.encoded()
        } catch {
            lastError = error.localizedDescription
            return
        }
        isWriting = true
        let today = LocalDate.today()
        // Lets the write finish when the app is just being sent to the background.
        let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Toki backup")
        Task.detached(priority: .utility) {
            let result = Result { try Self.write(data, to: folder, today: today) }
            await MainActor.run {
                self.isWriting = false
                UIApplication.shared.endBackgroundTask(backgroundTask)
                switch result {
                case .success:
                    let now = Date()
                    self.lastBackup = now
                    self.lastError = nil
                    self.defaults.set(now, forKey: Self.lastBackupKey)
                case .failure(let error):
                    self.lastError = error.localizedDescription
                }
                if let next = self.pending {
                    self.pending = nil
                    self.backup(next)
                }
            }
        }
    }

    // MARK: Statement archive

    /// Writes the PDF of `statement` to `Nachweise/` unless it is there already or archiving is off
    /// for it. Without a folder nothing is written; `archiveWarning` then says so.
    func archive(_ statement: MonthStatement, pdf: Data) {
        let name = statement.fileName(extension: "pdf")
        let fallback = statement.uniqueFileName(extension: "pdf")
        guard statement.rules.archiveStatements, isEnabled, !archivedNames.contains(name), !archiving.contains(name)
        else { return }
        let folder: URL
        do {
            folder = try resolveFolder()
        } catch {
            archiveErrors[name] = error.localizedDescription
            return
        }
        archiving.insert(name)
        let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Toki statement")
        Task.detached(priority: .utility) {
            let result = Result { try Self.writeStatement(pdf, name: name, fallback: fallback, to: folder) }
            await MainActor.run {
                self.archiving.remove(name)
                UIApplication.shared.endBackgroundTask(backgroundTask)
                switch result {
                case .success:
                    self.archivedNames.insert(name)
                    self.archiveErrors[name] = nil
                    self.defaults.set(self.archivedNames.sorted(), forKey: Self.archivedKey)
                case .failure(let error):
                    self.archiveErrors[name] = error.localizedDescription
                }
            }
        }
    }

    /// A withdrawn version leaves the archive too, and its name is free for the next version of that month.
    func forget(_ statement: MonthStatement) {
        let name = statement.fileName(extension: "pdf")
        archivedNames.remove(name)
        archiveErrors[name] = nil
        defaults.set(archivedNames.sorted(), forKey: Self.archivedKey)
        guard isEnabled, let folder = try? resolveFolder() else { return }
        Task.detached(priority: .utility) {
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(Self.archiveFolder).appendingPathComponent(name))
        }
    }

    /// Archives every stored revision that is not in the folder yet, e.g. after a folder was chosen.
    func archiveMissing(_ settings: Settings) {
        guard isEnabled else { return }
        for statement in settings.statements where statement.rules.archiveStatements
            && !archivedNames.contains(statement.fileName(extension: "pdf")) {
            archive(statement, pdf: StatementPDFExporter.render(statement, settings: settings))
        }
    }

    /// Shown on the close screen while `statement` is not in the backup folder; nil once it is, while
    /// it is being written, or when archiving is off for it.
    func archiveWarning(for statement: MonthStatement) -> String? {
        let name = statement.fileName(extension: "pdf")
        guard statement.rules.archiveStatements, !archivedNames.contains(name), !archiving.contains(name) else { return nil }
        let reason = !isEnabled ? String(localized: "kein Sicherungsordner gewählt (Mehr → Daten und Sicherung)")
            : archiveErrors[name] ?? String(localized: "noch nicht geschrieben")
        return String(localized: "Nicht im Sicherungsordner abgelegt: \(reason). Die Version bleibt in Toki gespeichert.")
    }

    /// Never replaces a file. When `name` is taken by a different file (another device, a restore),
    /// the PDF goes under `fallback`, which adds the creation time; an existing fallback file or
    /// identical content counts as written.
    nonisolated private static func writeStatement(_ data: Data, name: String, fallback: String, to folder: URL) throws {
        guard folder.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
        }
        defer { folder.stopAccessingSecurityScopedResource() }
        let directory = folder.appendingPathComponent(archiveFolder, isDirectory: true)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), !isDirectory.boolValue {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: directory.path])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var target = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: target.path) {
            if FileManager.default.contents(atPath: target.path) == data { return }
            target = directory.appendingPathComponent(fallback)
            // Revision and creation minute identify the statement: this one is archived already.
            if FileManager.default.fileExists(atPath: target.path) { return }
        }
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: [], error: &coordinationError) { url in
            do { try data.write(to: url, options: .withoutOverwriting) } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError { throw error }
    }

    private func resolveFolder() throws -> URL {
        guard let bookmark = defaults.data(forKey: Self.bookmarkKey) else {
            throw CocoaError(.fileNoSuchFile)
        }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        if stale {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                defaults.set(fresh, forKey: Self.bookmarkKey)
            }
        }
        return url
    }

    nonisolated private static func write(_ data: Data, to folder: URL, today: LocalDate) throws {
        guard folder.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
        }
        defer { folder.stopAccessingSecurityScopedResource() }
        let coordinator = NSFileCoordinator()
        for name in [BackupRotation.latestName, BackupRotation.dailyName(today)] {
            var coordinationError: NSError?
            var writeError: Error?
            coordinator.coordinate(writingItemAt: folder.appendingPathComponent(name), options: .forReplacing,
                                   error: &coordinationError) { url in
                do { try data.write(to: url, options: .atomic) } catch { writeError = error }
            }
            if let error = coordinationError ?? writeError { throw error }
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        for name in BackupRotation.namesToDelete(existing: names, today: today) {
            var coordinationError: NSError?
            coordinator.coordinate(writingItemAt: folder.appendingPathComponent(name), options: .forDeleting,
                                   error: &coordinationError) { url in
                try? FileManager.default.removeItem(at: url) // a leftover old file is harmless
            }
        }
    }
}
