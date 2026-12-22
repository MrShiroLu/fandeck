import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case gallery = "Gallery", collage = "Collage", schedule = "Schedule", setup = "Setup"

    var id: Self { self }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var tab: Page { didSet { UserDefaults.standard.set(tab.rawValue, forKey: "page") } }
    @Published var current: URL?
    @Published var palette = Palette.load()
    @Published var wallpapers: [URL] = []
    @Published var scanning = false
    @Published var busy = false {
        didSet {
            guard !busy, refreshWaiting else { return }
            refreshWaiting = false
            refreshColors()
        }
    }
    /// The colors were asked for while something else was under way, for example by a new palette style
    private var refreshWaiting = false
    @Published var status = ""
    @Published var collage = CollageDraft()
    @Published var trashItems: [TrashItem] { didSet { try? Self.trashStore.save(trashItems) } }
    @Published var folders: [URL] {
        didSet {
            UserDefaults.standard.set(folders.map(\.path), forKey: "folders")
            watchFolders()
            scan()
        }
    }
    @Published var theme: PaletteTheme {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "theme")
            refreshColors()
        }
    }
    /// Whether macOS is in dark mode
    @Published var systemIsDark = Appearance.isDark
    @Published var modeWallpapers = ModeWallpapers.load() {
        didSet {
            guard modeWallpapers != oldValue else { return }
            modeWallpapers.save()
            let dark = Appearance.isDark
            // Only when this mode's image is new, so changing the other one leaves the wallpaper alone
            if modeWallpapers.enabled, !oldValue.enabled || modeWallpapers[dark: dark] != oldValue[dark: dark] { applyModeImage() }
        }
    }
    @Published var followSystem: Bool {
        didSet {
            UserDefaults.standard.set(followSystem, forKey: "followSystem")
            updateWatcher()
        }
    }
    /// Whether to look for a newer version once a day
    @Published var updateChecks: Bool {
        didSet {
            UserDefaults.standard.set(updateChecks, forKey: "updateChecks")
            if updateChecks { checkUpdates() } else { update = nil }
        }
    }
    /// The newer version, nil when this one is the latest
    @Published var update: String?
    /// How the last check went, nil before the first one
    @Published var updateStatus: String?
    @Published var checkingUpdates = false
    var nextUpdateCheck = Date.distantPast
    @Published var rules: [ScheduleRule] { didSet { saveSchedule() } }
    @Published var scheduleEnabled: Bool {
        didSet {
            saveSchedule()
            checkSchedule()
        }
    }
    /// Recently shown wallpapers, oldest first; the last entry is the current one
    @Published var history: [URL] { didSet { UserDefaults.standard.set(history.map(\.path), forKey: "history") } }
    @Published var shuffleEnabled: Bool {
        didSet {
            UserDefaults.standard.set(shuffleEnabled, forKey: "shuffleEnabled")
            if shuffleEnabled { lastChange = Date() }
        }
    }
    @Published var shuffleFavorites: Bool { didSet { UserDefaults.standard.set(shuffleFavorites, forKey: "shuffleFavorites") } }
    /// Paths of the starred images
    @Published var favorites: Set<String> { didSet { UserDefaults.standard.set(favorites.sorted(), forKey: "favorites") } }
    @Published var gallerySort: GallerySort { didSet { UserDefaults.standard.set(gallerySort.rawValue, forKey: "gallerySort") } }
    /// Connected displays, the main one first
    @Published var displays = AppModel.connectedDisplays()
    /// The display the gallery applies to, nil for all of them
    @Published var targetDisplay: String?
    /// Images that extra displays hold on to, by display
    @Published var pins: [String: String] { didSet { UserDefaults.standard.set(pins, forKey: "displayWallpapers") } }
    /// Until then a pinned display may briefly show another image because of our own changes
    var pinsSettle = Date.distantPast
    @Published var shuffleMinutes: Int { didSet { UserDefaults.standard.set(shuffleMinutes, forKey: "shuffleMinutes") } }
    @Published var shuffleShortcut: Shortcut? {
        didSet {
            Shortcut.save(shuffleShortcut, as: "shuffleShortcut")
            registerShortcuts()
        }
    }
    @Published var previousShortcut: Shortcut? {
        didSet {
            Shortcut.save(previousShortcut, as: "previousShortcut")
            registerShortcuts()
        }
    }
    /// SwiftUI keeps the views of a closed window, and they keep their images, so the page is taken out until it opens again
    @Published var windowOpen = true
    /// True while a shortcut is being recorded, so pressing the old one doesn't fire it
    @Published var shortcutsPaused = false { didSet { registerShortcuts() } }
    /// Shortcuts that macOS or another app already uses
    @Published var takenShortcuts: Set<String> = []
    /// When the wallpaper last changed; the shuffle countdown starts from here
    @Published var lastChange: Date {
        didSet { UserDefaults.standard.set(lastChange.timeIntervalSince1970, forKey: "lastWallpaperChange") }
    }

    private var watcher: FileWatcher?
    private var folderWatcher: FolderWatcher?
    private var timer: Timer?
    private var scanTask: Task<Void, Never>?

    /// The first folder: imported images and collages are saved here
    var library: URL { folders.first ?? defaultLibrary }

    var bg: Color { palette?.background ?? Color(nsColor: .windowBackgroundColor) }
    var fg: Color { palette?.foreground ?? .primary }
    var accent: Color { palette?.accent ?? .accentColor }

    private init() {
        let savedFolders = (UserDefaults.standard.stringArray(forKey: "folders") ?? [defaultLibrary.path]).map { URL(fileURLWithPath: $0) }
        folders = savedFolders
        followSystem = UserDefaults.standard.object(forKey: "followSystem") as? Bool ?? true
        updateChecks = UserDefaults.standard.object(forKey: "updateChecks") as? Bool ?? true
        trashItems = Self.trashStore.load(fallback: savedFolders.first ?? defaultLibrary)
        theme = UserDefaults.standard.string(forKey: "theme").flatMap(PaletteTheme.init) ?? .dark
        let savedSchedule = ScheduleState.load()
        let schedule = savedSchedule ?? ScheduleState()
        rules = schedule.rules
        scheduleEnabled = schedule.enabled
        history = (UserDefaults.standard.stringArray(forKey: "history") ?? []).map { URL(fileURLWithPath: $0) }
        shuffleEnabled = UserDefaults.standard.bool(forKey: "shuffleEnabled")
        shuffleMinutes = UserDefaults.standard.object(forKey: "shuffleMinutes") as? Int ?? 60
        shuffleFavorites = UserDefaults.standard.bool(forKey: "shuffleFavorites")
        favorites = Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? [])
        gallerySort = UserDefaults.standard.string(forKey: "gallerySort").flatMap(GallerySort.init) ?? .newest
        pins = UserDefaults.standard.dictionary(forKey: "displayWallpapers") as? [String: String] ?? [:]
        let changed = UserDefaults.standard.double(forKey: "lastWallpaperChange")
        lastChange = changed > 0 ? Date(timeIntervalSince1970: changed) : Date()
        shuffleShortcut = Shortcut.load("shuffleShortcut", default: .shuffle)
        previousShortcut = Shortcut.load("previousShortcut", default: .previous)
        tab = UserDefaults.standard.string(forKey: "page").flatMap(Page.init) ?? .gallery
        reload()
        updateWatcher()
        watchFolders()
        startTimer()
        registerShortcuts()
        watchDisplays()
        watchAppearance()
        restorePins()
        if savedSchedule == nil { status = "The schedule file could not be read. It was kept in \(supportDir.tildePath)." }
    }

    /// What the main display shows
    static var mainWallpaper: URL? { NSScreen.screens.first.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) } }

    func reload() {
        current = Self.mainWallpaper
        if let current { remember(current) }
        palette = Palette.load()
        scan()
    }

    /// Scans off the main thread: reading ~/Downloads can block on the macOS privacy prompt,
    /// and doing that on the main thread froze the whole app until the prompt was answered
    func scan() {
        let folders = self.folders
        // Of several copies, the gallery shows the one that is in use or starred
        let preferred = favorites.union(AccentChoice.all.keys).union([current?.standardizedFileURL.path].compactMap { $0 })
        scanTask?.cancel()
        scanning = true
        scanTask = Task {
            let found = await Task.detached(priority: .userInitiated) { Duplicates.removed(from: Self.listImages(in: folders), preferred: preferred) }.value
            if !Task.isCancelled {
                wallpapers = found
                scanning = false
                ImageLoader.prefetch(found, maxPixel: Thumbnail.standardPixels)
                checkShuffle()
            }
        }
    }

    private func watchFolders() {
        folderWatcher = FolderWatcher(folders: folders) { [weak self] in
            Task { @MainActor in self?.scan() }
        }
    }

    nonisolated static func listImages(in folders: [URL]) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        var seen = Set<String>()
        var files: [(url: URL, date: Date)] = []
        for folder in folders {
            guard let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in e where url.isImage && seen.insert(url.standardizedFileURL.path).inserted {
                let date = (try? url.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast
                files.append((url, date))
            }
        }
        return files.sorted { $0.date > $1.date }.map(\.url)
    }

    func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose folders to load wallpapers from"
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.filter { url in !folders.contains { $0.standardizedFileURL == url.standardizedFileURL } }
        if !new.isEmpty { folders += new }
    }

    func apply(_ source: URL) {
        guard !busy else { return }
        busy = true
        Task { try? await change(to: source) }
    }

    /// Set `busy` before calling this. Errors also end up in `status`.
    func change(to source: URL) async throws -> URL {
        status = "Applying…"
        defer {
            reload()
            busy = false
        }
        do {
            let url = try importIfNeeded(source)
            status = try await Engine.run(url, setWallpaper: true)
            restorePinsAfterRestart()
            return url
        } catch {
            status = "Error: \(error.localizedDescription)"
            throw error
        }
    }

    func applyRandom() {
        if let url = Shuffle.pick(from: shufflePool, current: current, history: history) { apply(url) }
    }

    /// Regenerate colors without touching the wallpaper
    func refreshColors() {
        guard !busy else {
            refreshWaiting = true
            return
        }
        guard let wallpaper = Self.mainWallpaper else { return }
        busy = true
        Task {
            do { status = try await Engine.run(wallpaper) } catch { status = "Error: \(error.localizedDescription)" }
            reload()
            busy = false
        }
    }

    /// Copy images from outside the watched folders into the library, so downloads and temp files don't vanish
    func importIfNeeded(_ url: URL) throws -> URL {
        if folders.contains(where: url.isInside) { return url }
        // Otherwise a damaged file would stay behind in the library
        guard ImageLoader.isReadable(url) else { throw Tools.Failure("Could not read \(url.lastPathComponent)") }
        return try Self.copyImage(url, to: library)
    }

    /// Returns the existing copy when the same image was imported before under the same name
    nonisolated static func copyImage(_ url: URL, to library: URL) throws -> URL {
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let base = url.deletingPathExtension().lastPathComponent
        var dest = library.appendingPathComponent(url.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            if FileManager.default.contentsEqual(atPath: url.path, andPath: dest.path) { return dest }
            dest = library.appendingPathComponent("\(base)-\(n).\(url.pathExtension)")
            n += 1
        }
        try FileManager.default.copyItem(at: url, to: dest)
        return dest
    }

    // MARK: Changes made in System Settings

    private func updateWatcher() {
        watcher = followSystem ? FileWatcher(url: wallpaperIndex) { [weak self] in
            Task { @MainActor in self?.syncFromSystem() }
        } : nil
    }

    private func syncFromSystem() {
        guard followSystem, !busy else { return }
        Task {
            adoptPins()
            // If we made the change ourselves, the engine sees the cached path and returns early
            if let wallpaper = Self.mainWallpaper { _ = try? await Engine.run(wallpaper, force: false) }
            reload()
        }
    }

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in AppModel.shared.tick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in AppModel.shared.tick() }
        }
        DispatchQueue.main.async { self.tick() }
    }

    /// Schedule rules go before the shuffle: when both are due, the rule wins and the shuffle countdown restarts
    private func tick() {
        purgeTrash()
        checkUpdatesIfDue()
        checkAppearance()
        checkSchedule()
        checkShuffle()
    }
}
