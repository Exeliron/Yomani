import Foundation
import CoreServices

public enum VaultError: Error, LocalizedError, Sendable {
    case noVaultSelected
    case bookmarkResolutionFailed
    case fileCoordinationFailed(String)
    case mediaCopyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noVaultSelected: return "No journal vault folder is currently selected."
        case .bookmarkResolutionFailed: return "Could not restore access to your journal vault folder. Please re-select it."
        case .fileCoordinationFailed(let msg): return "File coordination error: \(msg)"
        case .mediaCopyFailed(let msg): return "Could not import attachment: \(msg)"
        }
    }
}

/// Manages all disk operations inside the user-selected Yomani vault (iCloud Drive, Google Drive, or local disk).
/// Uses NSFileCoordinator and atomic writes so cloud sync services never see partial files.
public final class VaultManager: @unchecked Sendable {
    private static let bookmarkDefaultsKey = "com.yomani.vaultSecurityScopedBookmark"
    private static let pathFallbackDefaultsKey = "com.yomani.vaultPathFallback"

    public private(set) var vaultURL: URL?
    private var isAccessingSecurityScopedResource = false
    private var eventStream: FSEventStreamRef?
    private var onWatchChange: (@Sendable () -> Void)?
    private let watcherQueue = DispatchQueue(label: "com.yomani.vaultWatcher", qos: .utility)

    public init() {}

    deinit {
        stopWatching()
        stopAccessingVault()
    }

    // MARK: - Vault Selection & Bookmarks (Sandboxed & Direct-Distribution Compatible)

    public func setVaultURL(_ url: URL, persistBookmark: Bool = true) throws {
        stopWatching()
        stopAccessingVault()

        self.vaultURL = url
        self.isAccessingSecurityScopedResource = url.startAccessingSecurityScopedResource()

        if persistBookmark {
            UserDefaults.standard.set(url.path, forKey: Self.pathFallbackDefaultsKey)
            if let scoped = try? url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                UserDefaults.standard.set(scoped, forKey: Self.bookmarkDefaultsKey)
            } else if let standard = try? url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                UserDefaults.standard.set(standard, forKey: Self.bookmarkDefaultsKey)
            }
        }

        try ensureVaultStructure()
    }

    public func restoreSavedVault() -> URL? {
        var resolvedURL: URL?
        var isStale = false

        if let data = UserDefaults.standard.data(forKey: Self.bookmarkDefaultsKey) {
            if let scoped = try? URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                resolvedURL = scoped
            } else if let standard = try? URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                resolvedURL = standard
            }
        }

        if resolvedURL == nil,
           let fallbackPath = UserDefaults.standard.string(forKey: Self.pathFallbackDefaultsKey),
           FileManager.default.fileExists(atPath: fallbackPath) {
            resolvedURL = URL(fileURLWithPath: fallbackPath, isDirectory: true)
        }

        guard let url = resolvedURL else { return nil }
        if isStale {
            _ = try? setVaultURL(url, persistBookmark: true)
            return url
        }
        self.vaultURL = url
        self.isAccessingSecurityScopedResource = url.startAccessingSecurityScopedResource()
        try? ensureVaultStructure()
        return url
    }

    public func clearSavedVault() {
        stopWatching()
        stopAccessingVault()
        vaultURL = nil
        UserDefaults.standard.removeObject(forKey: Self.bookmarkDefaultsKey)
        UserDefaults.standard.removeObject(forKey: Self.pathFallbackDefaultsKey)
    }

    private func stopAccessingVault() {
        if isAccessingSecurityScopedResource, let url = vaultURL {
            url.stopAccessingSecurityScopedResource()
        }
        isAccessingSecurityScopedResource = false
    }

    /// Suggested default iCloud Drive vault path (falls back to ~/Documents/Yomani).
    public static func suggestedDefaultVaultURL() -> URL {
        let fm = FileManager.default
        let icloudDrive = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Yomani", isDirectory: true)
        if fm.fileExists(atPath: icloudDrive.deletingLastPathComponent().path) {
            return icloudDrive
        }
        return fm.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Yomani", isDirectory: true)
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Yomani", isDirectory: true)
    }

    // MARK: - Vault Structure & Metadata Files

    public var metaDirectoryURL: URL? {
        vaultURL?.appendingPathComponent(".yomani", isDirectory: true)
    }

    public var templatesDirectoryURL: URL? {
        metaDirectoryURL?.appendingPathComponent("templates", isDirectory: true)
    }

    public var mediaRootURL: URL? {
        vaultURL?.appendingPathComponent("media", isDirectory: true)
    }

    public func ensureVaultStructure() throws {
        guard let root = vaultURL else { throw VaultError.noVaultSelected }
        let fm = FileManager.default
        let dirs = [
            root,
            root.appendingPathComponent(".yomani", isDirectory: true),
            root.appendingPathComponent(".yomani/templates", isDirectory: true),
            root.appendingPathComponent("media", isDirectory: true)
        ]
        for dir in dirs {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    // MARK: - Journals, Habits, Prompt State, Templates

    public func loadJournals() -> [JournalDefinition] {
        guard let url = metaDirectoryURL?.appendingPathComponent("journals.json"),
              let data = try? coordinatedRead(at: url),
              let decoded = try? JSONDecoder().decode([JournalDefinition].self, from: data),
              !decoded.isEmpty else {
            let defaults = JournalDefinition.defaultJournals
            try? saveJournals(defaults)
            return defaults
        }
        return decoded.sorted { $0.sortOrder < $1.sortOrder }
    }

    public func saveJournals(_ journals: [JournalDefinition]) throws {
        guard let root = vaultURL,
              let url = metaDirectoryURL?.appendingPathComponent("journals.json") else {
            throw VaultError.noVaultSelected
        }
        for journal in journals {
            let folder = root.appendingPathComponent(journal.folderName, isDirectory: true)
            if !FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(journals)
        try coordinatedWrite(data: data, to: url)
    }

    public func loadHabits() -> [HabitDefinition] {
        guard let url = metaDirectoryURL?.appendingPathComponent("habits.json"),
              let data = try? coordinatedRead(at: url),
              let decoded = try? JSONDecoder().decode([HabitDefinition].self, from: data) else {
            let starters = HabitDefinition.starterHabits
            try? saveHabits(starters)
            return starters
        }
        return decoded.sorted { $0.sortOrder < $1.sortOrder }
    }

    public func saveHabits(_ habits: [HabitDefinition]) throws {
        guard let url = metaDirectoryURL?.appendingPathComponent("habits.json") else {
            throw VaultError.noVaultSelected
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(habits)
        try coordinatedWrite(data: data, to: url)
    }

    public func loadPromptState() -> PromptUserState {
        guard let url = metaDirectoryURL?.appendingPathComponent("prompt_state.json"),
              let data = try? coordinatedRead(at: url),
              let decoded = try? JSONDecoder().decode(PromptUserState.self, from: data) else {
            return PromptUserState()
        }
        return decoded
    }

    public func savePromptState(_ state: PromptUserState) throws {
        guard let url = metaDirectoryURL?.appendingPathComponent("prompt_state.json") else {
            throw VaultError.noVaultSelected
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try coordinatedWrite(data: data, to: url)
    }

    public func loadTemplates() -> [JournalTemplate] {
        guard let dir = templatesDirectoryURL else { return JournalTemplate.starterTemplates }
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension.lowercased() == "md" } ?? []

        if files.isEmpty {
            for tpl in JournalTemplate.starterTemplates {
                try? saveTemplate(tpl)
            }
            return JournalTemplate.starterTemplates
        }

        let starterByID = Dictionary(uniqueKeysWithValues: JournalTemplate.starterTemplates.map { ($0.id, $0) })
        return files.compactMap { file -> JournalTemplate? in
            guard let data = try? coordinatedRead(at: file),
                  let content = String(data: data, encoding: .utf8) else { return nil }
            let id = file.deletingPathExtension().lastPathComponent
            if let starter = starterByID[id] {
                return JournalTemplate(id: id, name: starter.name, iconName: starter.iconName, body: content)
            }
            let name = id.replacingOccurrences(of: "_", with: " ").capitalized
            return JournalTemplate(id: id, name: name, body: content)
        }.sorted { $0.name < $1.name }
    }

    public func saveTemplate(_ template: JournalTemplate) throws {
        guard let dir = templatesDirectoryURL else { throw VaultError.noVaultSelected }
        let file = dir.appendingPathComponent("\(template.id).md")
        guard let data = template.body.data(using: .utf8) else { return }
        try coordinatedWrite(data: data, to: file)
    }

    // MARK: - Daily Entry Read / Write / Scan

    public func entryRelativePath(journal: JournalDefinition, day: LocalDay) -> String {
        "\(journal.folderName)/\(day.yearString)/\(day.monthString)/\(day.isoString).md"
    }

    public func entryURL(journal: JournalDefinition, day: LocalDay) throws -> URL {
        guard let root = vaultURL else { throw VaultError.noVaultSelected }
        return root.appendingPathComponent(entryRelativePath(journal: journal, day: day))
    }

    public func saveEntry(_ entry: JournalEntry, journal: JournalDefinition) throws -> JournalEntry {
        let fileURL = try entryURL(journal: journal, day: entry.day)
        let dir = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        var updated = entry
        updated.updatedAt = Date()
        updated.relativePath = entryRelativePath(journal: journal, day: entry.day)
        updated.wordCount = WordCountEngine.countWords(in: updated.body)
        updated.wordGoalMet = updated.wordCount >= updated.wordGoal

        let markdown = FrontmatterCodec.serialize(updated)
        guard let data = markdown.data(using: .utf8) else {
            throw VaultError.fileCoordinationFailed("UTF-8 encoding failed")
        }
        try coordinatedWrite(data: data, to: fileURL)
        return updated
    }

    public func loadEntry(at fileURL: URL, journal: JournalDefinition, defaultWordGoal: Int = 750) throws -> JournalEntry {
        guard let root = vaultURL else { throw VaultError.noVaultSelected }
        ensureDownloadedIfUbiquitous(fileURL)
        let data = try coordinatedRead(at: fileURL)
        let markdown = String(data: data, encoding: .utf8) ?? ""
        let fileName = fileURL.deletingPathExtension().lastPathComponent
        let day = LocalDay(isoString: fileName) ?? LocalDay(date: Date())
        let stdRoot = root.standardizedFileURL.path
        let stdFile = fileURL.standardizedFileURL.path
        let prefix = stdRoot.hasSuffix("/") ? stdRoot : stdRoot + "/"
        let rel = stdFile.hasPrefix(prefix) ? String(stdFile.dropFirst(prefix.count)) : fileURL.lastPathComponent
        return FrontmatterCodec.parse(
            markdown: markdown,
            fallbackDay: day,
            fallbackJournalID: journal.id,
            relativePath: rel,
            defaultWordGoal: defaultWordGoal
        )
    }

    /// Scans all journal folders inside the vault and parses every daily Markdown file,
    /// including triggering downloads for evicted iCloud `.icloud` placeholder files.
    public func scanAllEntries(journals: [JournalDefinition], defaultWordGoal: Int = 750) -> [JournalEntry] {
        guard let root = vaultURL else { return [] }
        let fm = FileManager.default
        var results: [JournalEntry] = []

        for journal in journals {
            let journalRoot = root.appendingPathComponent(journal.folderName, isDirectory: true)
            guard fm.fileExists(atPath: journalRoot.path),
                  let enumerator = fm.enumerator(
                      at: journalRoot,
                      includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                      options: []
                  ) else {
                continue
            }

            while let next = enumerator.nextObject() as? URL {
                let name = next.lastPathComponent
                // Evicted iCloud Drive placeholders appear as `.2026-12-27.md.icloud`.
                if name.hasPrefix(".") && name.lowercased().hasSuffix(".md.icloud") {
                    try? fm.startDownloadingUbiquitousItem(at: next)
                    continue
                }
                if name.hasPrefix(".") {
                    continue
                }
                guard next.pathExtension.lowercased() == "md" else { continue }
                if let entry = try? loadEntry(at: next, journal: journal, defaultWordGoal: defaultWordGoal) {
                    results.append(entry)
                }
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.day != rhs.day { return lhs.day > rhs.day }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    public func fileModificationDate(for relativePath: String) -> Date? {
        guard let root = vaultURL else { return nil }
        let url = root.appendingPathComponent(relativePath)
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    // MARK: - Media Import & Resolution

    /// Copies a dropped/pasted photo or file into `<VaultRoot>/media/YYYY/MM/` and returns the Markdown relative path.
    public func importMedia(from sourceURL: URL, for day: LocalDay) throws -> String {
        guard let mediaRoot = mediaRootURL else { throw VaultError.noVaultSelected }
        let targetDir = mediaRoot
            .appendingPathComponent(day.yearString, isDirectory: true)
            .appendingPathComponent(day.monthString, isDirectory: true)
        if !FileManager.default.fileExists(atPath: targetDir.path) {
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        }

        let ext = sourceURL.pathExtension.isEmpty ? "jpg" : sourceURL.pathExtension.lowercased()
        let shortID = UUID().uuidString.prefix(8).lowercased()
        let fileName = "\(day.isoString)_\(shortID).\(ext)"
        let destination = targetDir.appendingPathComponent(fileName)

        do {
            let data = try Data(contentsOf: sourceURL)
            try coordinatedWrite(data: data, to: destination)
        } catch {
            throw VaultError.mediaCopyFailed(error.localizedDescription)
        }

        return "../../../media/\(day.yearString)/\(day.monthString)/\(fileName)"
    }

    public func importMediaData(_ data: Data, fileExtension: String, for day: LocalDay) throws -> String {
        guard let mediaRoot = mediaRootURL else { throw VaultError.noVaultSelected }
        let targetDir = mediaRoot
            .appendingPathComponent(day.yearString, isDirectory: true)
            .appendingPathComponent(day.monthString, isDirectory: true)
        if !FileManager.default.fileExists(atPath: targetDir.path) {
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        }

        let shortID = UUID().uuidString.prefix(8).lowercased()
        let fileName = "\(day.isoString)_\(shortID).\(fileExtension.lowercased())"
        let destination = targetDir.appendingPathComponent(fileName)
        try coordinatedWrite(data: data, to: destination)
        return "../../../media/\(day.yearString)/\(day.monthString)/\(fileName)"
    }

    public func resolveMediaURL(relativePath: String, fromEntryRelativePath entryPath: String) -> URL? {
        guard let root = vaultURL else { return nil }
        let stdRoot = root.standardizedFileURL.path
        let rootPrefix = stdRoot.hasSuffix("/") ? stdRoot : stdRoot + "/"

        let entryDir = root.appendingPathComponent(entryPath).deletingLastPathComponent()
        let resolved = entryDir.appendingPathComponent(relativePath).standardizedFileURL
        if resolved.path.hasPrefix(rootPrefix), FileManager.default.fileExists(atPath: resolved.path) {
            return resolved
        }
        // Also try vault-root relative fallback (`media/YYYY/MM/...`) while blocking path traversal outside the vault.
        let cleaned = relativePath
            .components(separatedBy: "/")
            .filter { $0 != ".." && !$0.isEmpty }
            .joined(separator: "/")
        let direct = root.appendingPathComponent(cleaned).standardizedFileURL
        if direct.path.hasPrefix(rootPrefix), FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        return nil
    }

    // MARK: - Live Recursive External Watcher (FSEvents for iCloud Drive / Google Drive / External Editors)

    public func startWatching(onChange: @escaping @Sendable () -> Void) {
        stopWatching()
        guard let root = vaultURL else { return }
        onWatchChange = onChange

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let pathsToWatch = [root.path] as CFArray
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, _, _, _, _ in
            guard let info = clientCallBackInfo else { return }
            let manager = Unmanaged<VaultManager>.fromOpaque(info).takeUnretainedValue()
            manager.onWatchChange?()
        }

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            pathsToWatch,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.6,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, watcherQueue)
        FSEventStreamStart(stream)
        eventStream = stream
    }

    public func stopWatching() {
        if let stream = eventStream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            eventStream = nil
        }
        onWatchChange = nil
    }

    // MARK: - NSFileCoordinator Atomic I/O

    private func coordinatedRead(at url: URL) throws -> Data {
        var coordinatorError: NSError?
        var readResult: Result<Data, Error> = .failure(VaultError.fileCoordinationFailed("Unknown read error"))
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { actualURL in
            do {
                let data = try Data(contentsOf: actualURL)
                readResult = .success(data)
            } catch {
                readResult = .failure(error)
            }
        }
        if let coordinatorError {
            throw VaultError.fileCoordinationFailed(coordinatorError.localizedDescription)
        }
        return try readResult.get()
    }

    private func coordinatedWrite(data: Data, to url: URL) throws {
        var coordinatorError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { actualURL in
            do {
                try data.write(to: actualURL, options: [.atomic])
            } catch {
                writeError = error
            }
        }
        if let coordinatorError {
            throw VaultError.fileCoordinationFailed(coordinatorError.localizedDescription)
        }
        if let writeError {
            throw writeError
        }
    }

    private func ensureDownloadedIfUbiquitous(_ url: URL) {
        let fm = FileManager.default
        if fm.isUbiquitousItem(at: url) {
            try? fm.startDownloadingUbiquitousItem(at: url)
        }
    }
}
