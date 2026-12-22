import AppKit
import SwiftUI

/// Sets the wallpaper and matches the colors to it.
enum Engine {
    /// Returns a line for the status, or an empty string when the colors already matched
    static func run(_ wallpaper: URL, setWallpaper: Bool = false, force: Bool = true) async throws -> String {
        let theme = (UserDefaults.standard.string(forKey: "theme").flatMap(PaletteTheme.init) ?? .dark)
            .resolved(dark: Appearance.isDark)
        return try await Task.detached { try match(wallpaper, setWallpaper, force, theme) }.value
    }

    private static func match(_ wallpaper: URL, _ setWallpaper: Bool, _ force: Bool, _ theme: PaletteTheme) throws -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: wallpaper.path) else { throw Tools.Failure("\(wallpaper.lastPathComponent) not found") }
        try fm.createDirectory(at: walCache, withIntermediateDirectories: true)
        // If two runs start at once, the second waits here and then finds the colors up to date
        let lock = open(walCache.appendingPathComponent("fandeck.lock").path, O_WRONLY | O_CREAT, 0o644)
        guard lock >= 0, flock(lock, LOCK_EX) == 0 else { throw Tools.Failure("Could not write to \(walCache.tildePath)") }
        defer { close(lock) }

        // Before the wallpaper changes, so an image that can't be read never ends up on the desktop
        let picked = setWallpaper ? try colors(of: wallpaper, theme: theme) : nil

        if setWallpaper {
            let store = try WallpaperStore.updated(Data(contentsOf: wallpaperIndex), wallpaper: wallpaper, now: Date())
            try store.write(to: wallpaperIndex)
            // WallpaperAgent keeps the store in memory; launchd restarts it and it reads the new one
            _ = try Tools.runSync("/usr/bin/killall", ["WallpaperAgent"])
        }

        let themeFile = walCache.appendingPathComponent("fandeck-theme")
        func text(_ url: URL) -> String? { (try? String(contentsOf: url, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) }
        let unchanged = text(walCache.appendingPathComponent("wal")) == wallpaper.path && text(themeFile) == theme.rawValue
        if unchanged && !force { return "" }

        let (hexes, light) = try picked ?? colors(of: wallpaper, theme: theme)
        try PaletteFiles.write(hexes, wallpaper: wallpaper.path, to: walCache)
        Lazygit.update(hexes)
        VSCode.update(hexes)
        try theme.rawValue.write(to: themeFile, atomically: true, encoding: .utf8)

        guard let palette = Palette.load() else { throw Tools.Failure("The palette could not be read") }
        let failed = Templates.write(palette).filter { $0.error != nil }
        let accent = Accent.nearest(to: palette.accent)
        try Accent.apply(accent, highlight: palette.accent)
        reloadTerminals()
        return "Matched the colors, accent: \(Accent.names[accent] ?? "")" + (light ? ", light palette" : "")
            + (failed.isEmpty ? "" : ". Template not written: " + failed.map { "\($0.name), \($0.error ?? "")" }.joined(separator: "; "))
    }

    /// The palette of an image. The gallery preview uses it too, so it shows exactly what applying gives.
    static func colors(of wallpaper: URL, theme: PaletteTheme) throws -> (hexes: [String], light: Bool) {
        guard let image = ImageLoader.load(wallpaper, maxPixel: 512) else { throw Tools.Failure("Could not read \(wallpaper.lastPathComponent)") }
        let light = theme == .light || (theme == .auto && PaletteBuilder.isBright(image))
        guard let hexes = PaletteBuilder.hexes(from: image, light: light) else { throw Tools.Failure("Could not find colors in \(wallpaper.lastPathComponent)") }
        return (hexes, light)
    }

    static func reloadTerminals() {
        // kitty reloads kitty.conf, including the colors it includes, on SIGUSR1
        _ = try? Tools.runSync("/usr/bin/pkill", ["-USR1", "-x", "kitty"])
        BtopTheme.reload()
        guard let found = try? Tools.runSync("/usr/bin/pgrep", ["-ix", "ghostty"]) else { return }
        for pid in found.output.split(separator: "\n").compactMap({ pid_t($0) }) {
            guard let path = try? Tools.runSync("/bin/ps", ["-o", "comm=", "-p", String(pid)]).output else { continue }
            let info = URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
            if handlesReloadSignal(NSDictionary(contentsOf: info)) { kill(pid, SIGUSR2) }
        }
    }

    /// Ghostty reloads on SIGUSR2 since 1.2; older versions don't handle the signal, so it would quit them.
    /// Development builds have no version number and count as new.
    static func handlesReloadSignal(_ info: NSDictionary?) -> Bool {
        guard let info else { return false }
        let parts = (info["CFBundleShortVersionString"] as? String ?? "").split(separator: ".").map { Int($0) }
        guard parts.count > 1, let major = parts[0], let minor = parts[1] else { return true }
        return (major, minor) >= (1, 2)
    }
}

// MARK: - Accent color

enum Accent {
    static let graphite = -1
    static let names = [-1: "Graphite", 0: "Red", 1: "Orange", 2: "Yellow", 3: "Green", 4: "Blue", 5: "Purple", 6: "Pink"]
    /// AppleAccentColor value and its approximate hue in degrees
    private static let hues: [(value: Int, hue: Double)] = [(0, 0), (1, 30), (2, 52), (3, 120), (4, 210), (5, 280), (6, 330)]

    static func nearest(to color: Color) -> Int {
        guard let c = NSColor(color).usingColorSpace(.sRGB), c.saturationComponent >= 0.18, c.brightnessComponent >= 0.2 else { return graphite }
        let hue = Double(c.hueComponent) * 360
        func distance(_ h: Double) -> Double { min(abs(hue - h), 360 - abs(hue - h)) }
        return hues.min { distance($0.hue) < distance($1.hue) }!.value
    }

    static func apply(_ accent: Int, highlight color: Color) throws {
        // The highlight color can be any RGB; mix with white so selected text stays readable
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .gray
        let mixed = [c.redComponent, c.greenComponent, c.blueComponent].map { String(format: "%.6f", Double($0) * 0.6 + 0.4) }
        for args in [["AppleAccentColor", "-int", String(accent)], ["AppleHighlightColor", "-string", mixed.joined(separator: " ") + " Other"]] {
            let r = try Tools.runSync("/usr/bin/defaults", ["write", "-g"] + args)
            if r.status != 0 { throw Tools.Failure("Could not set the accent color") }
        }
        // Tell running apps that the colors changed
        for name in ["AppleColorPreferencesChangedNotification", "AppleAquaColorVariantChanged"] {
            DistributedNotificationCenter.default().postNotificationName(.init(name), object: nil, userInfo: nil, deliverImmediately: true)
        }
    }
}

// MARK: - Wallpaper store

enum WallpaperStore {
    /// The store with one wallpaper for every display and Space: the same record "Show on all Spaces" in System Settings writes.
    /// NSWorkspace only changes the active Space, so this goes through Index.plist directly.
    static func updated(_ data: Data, wallpaper: URL, now: Date) throws -> Data {
        guard var store = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw Tools.Failure("macOS's wallpaper settings have an unknown format")
        }
        let config = try PropertyListSerialization.data(
            fromPropertyList: ["type": "imageFile", "url": ["relative": URL(fileURLWithPath: wallpaper.path).absoluteString]] as [String: Any],
            format: .binary, options: 0)
        var content: [String: Any] = [
            "Choices": [["Configuration": config, "Files": [Any](), "Provider": "com.apple.wallpaper.choice.image"] as [String: Any]],
            "Shuffle": "$null",
        ]
        var everywhere = store["AllSpacesAndDisplays"] as? [String: Any] ?? [:]
        // Keep the existing fit option (fill, center, ...) from one of the current entries
        let displays = (store["Displays"] as? [String: Any] ?? [:]).values.compactMap { $0 as? [String: Any] }
        for entry in [everywhere] + displays {
            if let options = ((entry["Desktop"] as? [String: Any])?["Content"] as? [String: Any])?["EncodedOptionValues"] {
                content["EncodedOptionValues"] = options
                break
            }
        }
        everywhere["Desktop"] = ["Content": content, "LastSet": now, "LastUse": now] as [String: Any]
        everywhere["Type"] = "individual"
        store["AllSpacesAndDisplays"] = everywhere
        store["Displays"] = [String: Any]()
        store["Spaces"] = [String: Any]()
        return try PropertyListSerialization.data(fromPropertyList: store, format: .binary, options: 0)
    }
}

// MARK: - Palette files

/// The palette in the file formats of pywal, which many terminals, editors and shell scripts already read
enum PaletteFiles {
    static func write(_ hexes: [String], wallpaper: String, to dir: URL) throws {
        for (name, text) in try files(hexes, wallpaper: wallpaper) {
            try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
    }

    static func files(_ hexes: [String], wallpaper: String) throws -> [(name: String, text: String)] {
        let bg = hexes[0], fg = hexes[7]
        // The text cursor takes the accent color, also one picked by hand
        let cursor = hexes[AccentChoice.index(in: hexes, choice: AccentChoice.saved(for: wallpaper))]
        func lines(_ line: (Int, String) -> String) -> String { hexes.enumerated().map { line($0.offset, $0.element) }.joined(separator: "\n") }
        let json = try JSONSerialization.data(withJSONObject: [
            "wallpaper": wallpaper, "alpha": "100",
            "special": ["background": bg, "foreground": fg, "cursor": cursor],
            "colors": Dictionary(uniqueKeysWithValues: hexes.enumerated().map { ("color\($0.offset)", $0.element) }),
        ] as [String: Any], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let quoted = "'" + wallpaper.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let css = wallpaper.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return [
            ("colors", lines { $1 } + "\n"),
            ("colors.json", String(decoding: json, as: UTF8.self) + "\n"),
            ("colors.sh", "# Generated by Fandeck\nwallpaper=\(quoted)\nbackground='\(bg)'\nforeground='\(fg)'\ncursor='\(cursor)'\n\n"
                + lines { "color\($0)='\($1)'" } + "\n"),
            ("colors.css", "/* Generated by Fandeck */\n:root {\n    --wallpaper: url(\"\(css)\");\n    --background: \(bg);\n    --foreground: \(fg);\n"
                + "    --cursor: \(cursor);\n" + lines { "    --color\($0): \($1);" } + "\n}\n"),
            ("colors-kitty.conf", """
            # Generated by Fandeck
            foreground \(fg)
            background \(bg)
            cursor \(cursor)
            cursor_text_color \(bg)
            active_tab_foreground \(bg)
            active_tab_background \(fg)
            inactive_tab_foreground \(fg)
            inactive_tab_background \(bg)
            active_border_color \(fg)
            inactive_border_color \(bg)
            bell_border_color \(hexes[1])

            """ + lines { "color\($0) \($1)" } + "\n"),
            ("ghostty.conf", """
            # Generated by Fandeck
            background = \(bg)
            foreground = \(fg)
            cursor-color = \(cursor)
            cursor-text = \(bg)
            selection-background = \(fg)
            selection-foreground = \(bg)

            """ + lines { "palette = \($0)=\($1)" } + "\n"),
            ("btop.theme", BtopTheme.text(hexes)),
            ("nvim.lua", NvimColors.text(hexes, light: Lab(hex: bg).map { $0.l > 0.5 } ?? false)),
            // Last: it marks the palette as up to date for this wallpaper
            ("wal", wallpaper),
        ]
    }
}
