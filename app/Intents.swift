import AppIntents
import UniformTypeIdentifiers

// Actions for the Shortcuts app and Spotlight. build.sh collects their descriptions, because there is no Xcode project to do it.

struct ShuffleWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Shuffle Wallpaper"
    static let description = IntentDescription("Sets a random image from your Fandeck folders and matches the colors to it.")

    @Parameter(title: "Favorites Only", default: false)
    var favoritesOnly: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Shuffle the wallpaper") { \.$favoritesOnly }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await AppModel.shared.shuffleNow(favoritesOnly: favoritesOnly).lastPathComponent)
    }
}

struct PreviousWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous Wallpaper"
    static let description = IntentDescription("Goes back to the wallpaper before this one.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try await AppModel.shared.goBackNow().lastPathComponent)
    }
}

struct SetWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Wallpaper and Colors"
    static let description = IntentDescription("Sets an image as wallpaper and matches the colors to it. An image from outside your Fandeck folders is copied into the first one.")

    @Parameter(title: "Image", supportedTypeIdentifiers: ["public.image"])
    var image: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$image) as wallpaper")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let model = AppModel.shared
        // A picked file has a place on disk. The result of another action may only have contents.
        if let url = image.fileURL, model.folders.contains(where: url.isInside) {
            return .result(value: try await model.applyNow(url).lastPathComponent)
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fandeck-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(Self.fileName(image.filename, type: image.type))
        try image.data.write(to: file)
        // Before it is copied to the library and set
        guard ImageLoader.load(file, maxPixel: 64) != nil else { throw Tools.Failure("\(image.filename) is not an image Fandeck can read.") }
        return .result(value: try await model.applyNow(file).lastPathComponent)
    }

    /// Names from other actions may have no extension or contain a path
    static func fileName(_ name: String, type: UTType?) -> String {
        let last = (name as NSString).lastPathComponent
        let base = last.isEmpty || last == "/" || last.hasPrefix(".") ? "Image" : last
        if URL(fileURLWithPath: base).isImage { return base }
        return base + "." + (type?.preferredFilenameExtension ?? "png")
    }
}

enum PaletteStyleOption: String, AppEnum {
    case auto, system, dark, light

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Palette Style"
    static let caseDisplayRepresentations: [PaletteStyleOption: DisplayRepresentation] = [
        .auto: "Auto", .system: "System", .dark: "Dark", .light: "Light",
    ]

    var theme: PaletteTheme { PaletteTheme(rawValue: rawValue) ?? .auto }
}

struct SetPaletteStyleIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Palette Style"
    static let description = IntentDescription("Chooses dark or light colors for the current wallpaper and the next ones.")

    @Parameter(title: "Style")
    var style: PaletteStyleOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set the palette style to \(\.$style)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await AppModel.shared.setThemeNow(style.theme)
        return .result()
    }
}

struct FandeckShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShuffleWallpaperIntent(), phrases: ["Shuffle wallpaper with \(.applicationName)"], shortTitle: "Shuffle Wallpaper", systemImageName: "shuffle")
        AppShortcut(intent: PreviousWallpaperIntent(), phrases: ["Previous wallpaper with \(.applicationName)"], shortTitle: "Previous Wallpaper", systemImageName: "arrow.uturn.backward")
    }
}

/// Like the buttons in the app, but these wait for the result, so a shortcut goes on or stops at the right moment
extension AppModel {
    func applyNow(_ source: URL) async throws -> URL {
        try await ready()
        busy = true
        return try await change(to: source)
    }

    func shuffleNow(favoritesOnly: Bool) async throws -> URL {
        try await ready(scanned: true)
        let pool = favoritesOnly ? wallpapers.filter(isFavorite) : shufflePool
        guard let url = Shuffle.pick(from: pool, current: current, history: history) else {
            throw Tools.Failure(favoritesOnly ? "There is no other favorite to choose from." : "There is no other image to choose from.")
        }
        return try await applyNow(url)
    }

    func goBackNow() async throws -> URL {
        try await ready()
        guard let target = recent.first else { throw Tools.Failure("There is no earlier wallpaper.") }
        while let last = history.last, last != target { history.removeLast() }
        return try await applyNow(target)
    }

    func setThemeNow(_ new: PaletteTheme) async throws {
        try await ready()
        theme = new // starts matching the colors
        try await ready()
        if status.hasPrefix("Error: ") { throw Tools.Failure(String(status.dropFirst("Error: ".count))) }
    }

    /// Waits for a change that is under way and, for a shortcut that has just opened Fandeck, for the first folder scan
    private func ready(scanned: Bool = false) async throws {
        for _ in 0..<150 {
            if !busy && !(scanned && scanning) { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw Tools.Failure("Fandeck is still busy. Try again in a moment.")
    }
}
