// Tests for the gallery filter, extra displays, the built-in palette and the update check. They never set a wallpaper or a color.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Tests {
    static func gallery() {
        let urls = ["Night city.jpg", "beach 10.png", "beach 2.png", "Şehir gece.jpg"].map { URL(fileURLWithPath: "/w/\($0)") }
        func show(_ query: String = "", favorites: Set<String> = [], only: Bool = false, sort: GallerySort = .newest) -> [URL] {
            Gallery.visible(urls, query: query, favorites: favorites, favoritesOnly: only, sort: sort)
        }
        check(show() == urls && show("  ") == urls, "an empty search shows everything in folder order")
        check(show("CITY night") == [urls[0]], "search ignores case and word order")
        check(show("sehir") == [urls[3]], "search ignores accents")
        check(show("beach", sort: .name) == [urls[2], urls[1]], "sorting by name puts 2 before 10")
        check(show(favorites: ["/w/beach 2.png"], only: true) == [urls[2]], "the favorites filter shows starred images only")
        check(show("city", favorites: ["/w/beach 2.png"], only: true).isEmpty, "search and favorites combine")
    }

    static func displays() {
        let all = ["main", "left", "right"]
        let pins = ["left": "/a", "away": "/z"]
        check(Pins.clearing(pins, connected: all) == ["away": "/z"], "choosing for all displays keeps the image of a disconnected one")
        check(Pins.holding(pins, connected: all, showing: ["main": "/m", "left": "/x", "right": "/m"]) == ["left": "/a", "away": "/z", "right": "/m"],
              "choosing for the main display holds the others where they are")
        check(Pins.outdated(["left": "/a", "right": "/b"], connected: all, showing: ["left": "/a", "right": "/m"]) == ["right": "/b"],
              "only displays that show something else are set again")
        check(Pins.outdated(["main": "/a"], connected: all, showing: ["main": "/m"]).isEmpty, "the main display never uses a pin")
    }

    /// An image made of vertical stripes of the given colors
    static func stripes(_ hexes: [String]) -> CGImage {
        let ctx = CGContext(data: nil, width: 240, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (i, hex) in hexes.enumerated() {
            ctx.setFillColor(NSColor(Color(hex: hex)!).cgColor)
            ctx.fill(CGRect(x: 240 * i / hexes.count, y: 0, width: 240 / hexes.count + 1, height: 100))
        }
        return ctx.makeImage()!
    }

    static func lab(_ hex: String) -> Lab {
        let v = UInt32(hex.dropFirst(), radix: 16)!
        return Lab(r: Double(v >> 16) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    static func paletteBuilder() {
        check(["#FF0000", "#12AB9C", "#808080", "#FFFFFF", "#000000"].allSatisfy { lab($0).hex == $0 }, "colors survive the trip through OKLab")
        check(abs(lab("#FFFFFF").contrast(lab("#000000")) - 21) < 0.01, "white on black has a contrast of 21")

        let images: [(String, [String])] = [
            ("colorful", ["#C0392B", "#27AE60", "#F1C40F", "#2980B9", "#8E44AD", "#16A085", "#101820", "#ECF0F1"]),
            ("two colors", ["#0B3D91", "#FC3D21"]), ("gray", ["#222222", "#777777", "#DDDDDD"]),
            ("black", ["#000000"]), ("white", ["#FFFFFF"]), ("dark blue", ["#020824", "#04103A"]),
        ]
        for (name, stripe) in images {
            for light in [false, true] {
                let hexes = PaletteBuilder.hexes(from: stripes(stripe), light: light)!
                let bg = lab(hexes[0]), colors = hexes[1...6].map(lab)
                let lowest = colors.map { $0.contrast(bg) }.min()!
                check(hexes.count == 16 && hexes.allSatisfy { Color(hex: $0) != nil } && lowest >= 4.4 && lab(hexes[7]).contrast(bg) >= 7,
                      "\(name), \(light ? "light" : "dark"): 16 colors, all readable (lowest contrast \(String(format: "%.1f", lowest)))")
                check((bg.l > 0.5) == light && Set(hexes[1...6]).count == 6, "\(name), \(light ? "light" : "dark"): right background, six different colors")
            }
        }
        let colorful = stripes(images[0].1)
        let hexes = PaletteBuilder.hexes(from: colorful, light: false)!
        check(PaletteBuilder.hexes(from: colorful, light: false)! == hexes, "the same image always gives the same palette")
        func near(_ i: Int, _ hue: Double) -> Bool { let d = abs(lab(hexes[i]).hue - hue).truncatingRemainder(dividingBy: 360); return min(d, 360 - d) < 45 }
        check(near(1, 29) && near(2, 142) && near(4, 264), "red, green and blue land on the terminal's red, green and blue")
        check(PaletteBuilder.isBright(stripes(["#EEEEEE"])) && !PaletteBuilder.isBright(stripes(["#222222"])), "auto style tells bright from dark")

        // Files
        let path = "/w/it's a \"test\".jpg"
        let files = Dictionary(uniqueKeysWithValues: try! PaletteFiles.files(hexes, wallpaper: path).map { ($0.name, $0.text) })
        let json = try! JSONSerialization.jsonObject(with: Data(files["colors.json"]!.utf8)) as! [String: Any]
        check(json["wallpaper"] as? String == path && (json["colors"] as? [String: String])?["color15"] == hexes[15], "colors.json has pywal's layout")
        let shell = try! Tools.runSync("/bin/sh", ["-c", files["colors.sh"]! + "printf '%s|%s' \"$wallpaper\" \"$color4\""])
        check(shell.output == "\(path)|\(hexes[4])", "colors.sh works with quotes in the file name")
        check(files["ghostty.conf"]!.contains("\npalette = 15=\(hexes[15])\n") && files["colors-kitty.conf"]!.contains("\ncolor15 \(hexes[15])\n"),
              "the terminal files list all 16 colors on their own lines")
        check(files["wal"] == path, "the wallpaper is recorded for the up-to-date check")
    }

    static func updates() {
        for (latest, current, expected) in [("1.2", "1.1", true), ("1.10", "1.9", true), ("2.0", "1.9.3", true), ("1.1.1", "1.1", true),
                                            ("1.1", "1.1", false), ("1.1.0", "1.1", false), ("1.0", "1.1", false), ("nightly", "1.1", false), ("", "1.1", false)] {
            check(Updates.isNewer(latest, than: current) == expected, "\"\(latest)\" is \(expected ? "" : "not ")an update for \(current)")
        }
        check((try? Updates.version(from: Data(#"{"tag_name": "v1.2", "name": "Fandeck 1.2"}"#.utf8))) == "1.2", "the version comes from the release tag")
        check((try? Updates.version(from: Data(#"{"message": "Not Found"}"#.utf8))) == nil, "an answer without a release is an error")
    }

    static func palettePreview(in dir: URL) {
        try? FileManager.default.removeItem(at: dir)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let image = dir.appendingPathComponent("a.png")
        writeImage(image, width: 300, height: 200, gray: 0.9)
        check(PalettePreview.cached(image, theme: .dark) == nil, "nothing is worked out before it is asked for")
        let dark = PalettePreview.hexes(image, theme: .dark)
        check(dark != nil && dark == (try? Engine.colors(of: image, theme: .dark).hexes), "the preview shows the colors that applying gives")
        check(PalettePreview.cached(image, theme: .dark) == dark && PalettePreview.cached(image, theme: .light) == nil, "previews are kept per palette style")
        check(PalettePreview.hexes(image, theme: .auto) == PalettePreview.hexes(image, theme: .light) && PalettePreview.hexes(image, theme: .light) != dark,
              "auto previews a bright image in light colors")
        writeImage(image, width: 320, height: 200, gray: 0.1)
        check(PalettePreview.cached(image, theme: .dark) == nil, "an edited image gets a new preview")
        try! "text".write(to: dir.appendingPathComponent("b.png"), atomically: true, encoding: .utf8)
        check(PalettePreview.hexes(dir.appendingPathComponent("b.png"), theme: .dark) == nil, "a damaged image has no preview")
    }

    static func accentChoice() {
        let hexes = ["#101010", "#C05050", "#50A060", "#FFC800", "#5070C0", "#A060B0", "#60A0A0", "#E0E0E0"] + Array(repeating: "#808080", count: 8)
        check(AccentChoice.index(in: hexes, choice: nil) == 3, "without a choice the most vivid color is the accent")
        check(AccentChoice.index(in: hexes, choice: "#5070C0") == 4, "a chosen color is the accent")
        check(AccentChoice.index(in: hexes, choice: "#3050A0") == 4, "in another palette of the image the closest color is the accent")
        check(AccentChoice.index(in: hexes, choice: "junk") == 3, "a choice that can't be read is ignored")

        let before = UserDefaults.standard.object(forKey: AccentChoice.defaultsKey)
        AccentChoice.save("#5070C0", for: "/w/a.png")
        AccentChoice.save("#C05050", for: "/w/x/../b.png")
        check(AccentChoice.saved(for: "/w/a.png") == "#5070C0" && AccentChoice.saved(for: "/w/b.png") == "#C05050", "every image keeps its own accent")
        AccentChoice.save(nil, for: "/w/a.png")
        check(AccentChoice.saved(for: "/w/a.png") == nil && AccentChoice.saved(for: "/w/b.png") != nil, "Auto forgets the choice of one image only")
        UserDefaults.standard.set(before, forKey: AccentChoice.defaultsKey)
    }

    static func appearance() {
        let a = URL(fileURLWithPath: "/w/a.png"), b = URL(fileURLWithPath: "/w/b.png")
        func step(_ last: Bool?, _ dark: Bool, _ image: URL?, _ theme: PaletteTheme = .dark) -> Appearance.Step {
            Appearance.step(from: last, to: dark, image: image, current: a, theme: theme)
        }
        check(step(false, true, b) == .apply(b) && step(true, false, b, .system) == .apply(b), "a mode change applies that mode's wallpaper")
        check(step(true, true, b, .system) == .nothing, "nothing happens while the mode stays the same")
        check(step(nil, true, b, .system) == .nothing, "the first launch only takes note of the mode")
        check(step(false, true, nil, .system) == .recolor && step(false, true, a, .system) == .recolor, "without a new wallpaper the System style still gets new colors")
        check(step(false, true, nil, .auto) == .nothing && step(false, true, nil, .light) == .nothing, "other styles ignore the mode")
        check(PaletteTheme.system.resolved(dark: true) == .dark && PaletteTheme.system.resolved(dark: false) == .light
              && PaletteTheme.auto.resolved(dark: true) == .auto && PaletteTheme.light.resolved(dark: true) == .light, "only System depends on the mode")
        var modes = ModeWallpapers()
        modes[dark: true] = "/w/a.png"
        check(modes.dark == "/w/a.png" && modes.light == nil && modes[dark: false] == nil, "each mode keeps its own wallpaper")
    }

    static func integrations() {
        let old = "#? Config file for btop\n\ncolor_theme = \"Default\"\ntheme_background = true\n"
        let new = BtopTheme.setting("fandeck", in: old)
        check(BtopTheme.current(in: old) == "Default" && BtopTheme.current(in: new) == "fandeck", "btop's theme is read and set")
        check(BtopTheme.setting("Default", in: new) == old, "the rest of btop.conf stays as it is")
        check(BtopTheme.setting("fandeck", in: "") == "color_theme = \"fandeck\"\n" && BtopTheme.current(in: "vim_keys = true") == nil, "a btop.conf without a theme gets one")
        for (version, expected) in [("btop version: \u{1B}[1m1.4.8\u{1B}[0m", true), ("btop version: 1.3.1", true), ("btop version: 1.3.0", false), ("", false)] {
            check(BtopTheme.handlesReloadSignal(version) == expected, "\"\(version.filter { $0.isASCII && $0 != "\u{1B}" })\" \(expected ? "gets" : "does not get") the reload signal")
        }

        for (lua, comment) in [(true, "--"), (false, "\"")] {
            let line = NvimColors.line(lua: lua), config = "a = 1\n"
            let linked = SetupModel.adding(line, to: config, atTop: false, comment: comment)
            check(linked.hasSuffix("\(comment) Fandeck: colors generated from the wallpaper\n\(line)\n") && SetupModel.links(linked, to: line, comment: comment),
                  "\(lua ? "init.lua" : "init.vim") gets a line with a comment of its own language")
            check(SetupModel.removing(line, from: linked, comment: comment) == config && !SetupModel.links("\(comment) \(line)", to: line, comment: comment),
                  "\(lua ? "init.lua" : "init.vim") goes back to what it was")
        }

        let hexes = PaletteBuilder.hexes(from: stripes(["#C0392B", "#27AE60", "#2980B9"]), light: false)!
        let files = Dictionary(uniqueKeysWithValues: try! PaletteFiles.files(hexes, wallpaper: "/w/a.png").map { ($0.name, $0.text) })
        check(files["btop.theme"]!.contains("theme[main_bg]=\"\(hexes[0])\"\n") && files["nvim.lua"]!.contains("  bg = \"\(hexes[0])\",\n"), "btop and Neovim get the palette's background")
        check(files["nvim.lua"]!.contains("background = \"dark\"") && NvimColors.text(hexes, light: true).contains("background = \"light\""), "Neovim knows a light palette from a dark one")
        check(mix("#000000", "#FFFFFF", 0.2) == "#333333" && mix("#102030", "#405060", 0) == "#102030", "colors are mixed by share")
    }

    static func lazygitAndCode() {
        let dark = PaletteBuilder.hexes(from: stripes(["#C0392B", "#27AE60", "#2980B9"]), light: false)!
        let light = PaletteBuilder.hexes(from: stripes(["#C0392B", "#27AE60", "#2980B9"]), light: true)!

        // lazygit
        for (name, old) in [("an empty config", ""), ("a config without gui", "git:\n  autoFetch: false\n"),
                            ("a config with gui", "gui:\n    # icons\n    nerdFontsVersion: \"3\"\ngit:\n    autoFetch: false\n")] {
            let linked = Lazygit.setting(dark, in: old)!
            check(Lazygit.isLinked(linked) && !Lazygit.isLinked(old) && Lazygit.removing(from: linked) == old, "lazygit: \(name) goes back to what it was")
            check(Lazygit.setting(light, in: linked) == Lazygit.setting(light, in: old), "lazygit: \(name) gets the new palette on the same line")
        }
        check(Lazygit.setting(dark, in: "gui:\n    border: single\n")!.contains("gui:\n    theme: {"), "lazygit: the line is indented like its neighbors")
        check(Lazygit.setting(dark, in: "gui:\n  theme:\n    activeBorderColor: [red]\n") == nil && Lazygit.setting(dark, in: "gui: { border: single }\n") == nil
              && Lazygit.setting(dark, in: "{}\n") == nil, "lazygit: a config with its own theme or another form is left alone")

        // VS Code
        for (name, old) in [("empty", ""), ("{}", "{}"), ("other settings", "// mine\n{\n    \"editor.fontSize\": 13\n}\n"),
                            ("a commented out theme", "{\n    // \"workbench.colorTheme\": \"Old\",\n    \"a\": 1\n}\n")] {
            let linked = VSCode.setting("Fandeck Dark", in: old)
            let options: JSONSerialization.ReadingOptions = .json5Allowed
            let parsed = (try? JSONSerialization.jsonObject(with: Data(linked.utf8), options: options)) as? [String: Any]
            check(parsed?["workbench.colorTheme"] as? String == "Fandeck Dark" && VSCode.isLinked(linked) && !VSCode.isLinked(old), "VS Code: the theme is added to settings with \(name)")
            if old.count > 2 { check(VSCode.removing(from: linked) == old, "VS Code: settings with \(name) go back to what they were") }
        }
        let settings = "{\n    \"workbench.colorTheme\": \"Dark+\"\n}"
        check(VSCode.setting("Dark+", in: VSCode.setting("Fandeck Light", in: settings)) == settings, "VS Code: the theme from before comes back")
        check(VSCode.followsSystem("{ \"window.autoDetectColorScheme\": true }") && !VSCode.followsSystem("{\n// \"window.autoDetectColorScheme\": true\n}"), "VS Code: following the system is noticed")
        let theme = try! JSONSerialization.jsonObject(with: VSCode.theme(light, light: true)) as! [String: Any]
        let colors = theme["colors"] as! [String: String]
        check(theme["type"] as? String == "light" && colors["editor.background"] == light[0] && colors["terminal.ansiBlue"] == light[4]
              && colors.values.allSatisfy { $0.range(of: "^#[0-9A-F]{6}([0-9A-F]{2})?$", options: .regularExpression) != nil }, "VS Code: the theme has valid colors from the palette")
        check(VSCode.isLight(light) && !VSCode.isLight(dark), "VS Code: a light palette uses the light theme")
    }

    static func duplicates() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("fandeck-copies-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        func file(_ path: String, _ text: String) -> URL {
            let url = dir.appendingPathComponent(path)
            try! fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try! text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        let deep = file("Set/a.png", "same"), top = file("b.png", "same"), other = file("c.png", "diff"), third = file("Set/d.png", "same")
        let all = [deep, top, other, third]
        check(Duplicates.removed(from: all, preferred: []) == [top, other], "of three copies the one in the top folder is shown")
        check(Duplicates.removed(from: all, preferred: [third.standardizedFileURL.path]) == [other, third], "a starred copy is shown instead, and the order stays")
        check(Duplicates.removed(from: [top, other], preferred: []) == [top, other], "different images of the same size both stay")
        try! "edit".write(to: top, atomically: true, encoding: .utf8)
        check(Duplicates.removed(from: [deep, top], preferred: []) == [deep, top], "a changed copy is an image of its own again")
        let gone = dir.appendingPathComponent("gone.png")
        check(Duplicates.removed(from: [gone, gone], preferred: []).count == 2 && all.allSatisfy { fm.fileExists(atPath: $0.path) }, "unreadable files stay in the list and no file is deleted")
    }

    static func templates() {
        let fm = FileManager.default
        let hexes = PaletteBuilder.hexes(from: stripes(["#C0392B", "#27AE60", "#2980B9"]), light: false)!
        let palette = Palette(background: Color(hex: hexes[0])!, foreground: Color(hex: hexes[7])!, colors: hexes.map { Color(hex: $0)! }, hexes: hexes, wallpaper: "/w/a.png", chosenAccent: hexes[4])
        let values = ["accent": "#0A10FF", "mode": "dark"]
        check((try? Templates.fill("{{accent}} {{ accent.hex }} rgb({{accent.rgb}}) {{mode}} { } {{ }}", values)) == "#0A10FF 0A10FF rgb(10, 16, 255) dark { } {{ }}", "placeholders are filled in, other braces stay")
        check((try? Templates.fill("{{colour1}}", values)) == nil && (try? Templates.fill("{{mode.rgb}}", values)) == nil && (try? Templates.fill("{{accent.hsl}}", values)) == nil, "unknown placeholders are errors")
        check(Templates.values(palette)["accent"] == hexes[4] && Templates.values(palette)["mode"] == "dark" && Templates.values(palette)["color15"] == hexes[15], "templates get the palette, the chosen accent and the mode")

        let css = Templates.parse("/* fandeck: ~/a b/c.css */\nx", name: "t.css")
        check(css.output.path == home.path + "/a b/c.css" && css.text == "/* Generated by Fandeck from t.css */\nx", "the first line gives the path, inside a comment")
        let plain = Templates.parse("x\n# fandeck: ~/a\n", name: "t.json")
        check(plain.output == walCache.appendingPathComponent("t.json") && plain.text == "x\n# fandeck: ~/a\n", "a template without that line goes to ~/.cache/wal")

        // In the home folder, because templates can't write anywhere else
        let dir = home.appendingPathComponent("Library/Caches/fandeck-test-\(UUID().uuidString)"), source = dir.appendingPathComponent("in")
        let before = UserDefaults.standard.object(forKey: "templateOutputs")
        defer {
            try? fm.removeItem(at: dir)
            UserDefaults.standard.set(before, forKey: "templateOutputs")
        }
        try! fm.createDirectory(at: source, withIntermediateDirectories: true)
        func text(_ name: String) -> String? { try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8) }
        func template(_ name: String, _ output: String, _ body: String = "{{color1}}") {
            try! "# fandeck: \(output)\n\(body)\n".write(to: source.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try! "mine".write(to: dir.appendingPathComponent("real.conf"), atomically: true, encoding: .utf8)
        try! fm.createSymbolicLink(at: dir.appendingPathComponent("link.conf"), withDestinationURL: dir.appendingPathComponent("real.conf"))
        template("1", dir.path + "/link.conf")
        template("2", dir.path + "/new/folder/x.conf")
        template("3", dir.path + "/bad.conf", "{{nope}}")
        template("4", "/etc/fandeck-test")
        template("5", "~/.cache/wal/colors.json")
        template("6", dir.path + "/in/7")
        template("8", dir.path + "/real.conf")
        let results = Templates.write(palette, from: source)
        check(results.map { $0.error == nil } == [true, true, false, false, false, false, false], "templates with a mistake, outside the home folder or over another file of Fandeck are skipped")
        check(text("real.conf") == "# Generated by Fandeck from 1\n\(hexes[1])\n" && text("new/folder/x.conf") != nil && text("bad.conf") == nil, "the others are written, through links and into new folders")
        check((try? fm.destinationOfSymbolicLink(atPath: dir.path + "/link.conf")) != nil && text("real.conf.fandeck-backup") == "mine", "a link stays a link and the user's own file is backed up")
        template("1", dir.path + "/link.conf", "{{color2}}")
        Templates.write(palette, from: source)
        check(text("real.conf")!.contains(hexes[2]) && text("real.conf.fandeck-backup") == "mine", "a new palette replaces the file and keeps the first backup")
        check((try? Templates.fill(Templates.example, Templates.values(palette)))?.contains("{{") == false, "the example has no mistakes")
    }

    static func cursor() {
        let hexes = PaletteBuilder.hexes(from: stripes(["#C0392B", "#27AE60", "#2980B9"]), light: false)!
        let path = "/w/cursor-\(UUID().uuidString).png", before = UserDefaults.standard.object(forKey: AccentChoice.defaultsKey)
        defer { UserDefaults.standard.set(before, forKey: AccentChoice.defaultsKey) }
        func files() -> [String: String] { Dictionary(uniqueKeysWithValues: try! PaletteFiles.files(hexes, wallpaper: path).map { ($0.name, $0.text) }) }
        let auto = hexes[AccentChoice.index(in: hexes, choice: nil)], other = hexes[1...6].first { $0 != auto }!
        check(files()["colors-kitty.conf"]!.contains("\ncursor \(auto)\ncursor_text_color \(hexes[0])\n") && files()["ghostty.conf"]!.contains("\ncursor-color = \(auto)\n"), "the text cursor has the accent color")
        AccentChoice.save(other, for: path)
        check(files()["colors-kitty.conf"]!.contains("\ncursor \(other)\n") && files()["ghostty.conf"]!.contains("\ncursor-color = \(other)\n") && files()["colors.json"]!.contains("\"cursor\" : \"\(other)\""), "and follows an accent picked by hand")
    }

    static func intents() {
        check(PaletteStyleOption.caseDisplayRepresentations.count == PaletteTheme.allCases.count && PaletteTheme.allCases.allSatisfy { PaletteStyleOption(rawValue: $0.rawValue)?.theme == $0 },
              "the palette style action has every style")
        for (name, type, expected) in [("a b.jpg", UTType.jpeg, "a b.jpg"), ("Photo", .heic, "Photo.heic"), ("../../x/evil.png", .png, "evil.png"), ("", .jpeg, "Image.jpeg"), (".hidden", nil, "Image.png")] as [(String, UTType?, String)] {
            check(SetWallpaperIntent.fileName(name, type: type) == expected, "an image called \"\(name)\" from a shortcut is saved as \(expected)")
        }
    }

    static func readable() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fandeck-readable-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let good = folder.appendingPathComponent("good.png"), text = folder.appendingPathComponent("text.jpg"), empty = folder.appendingPathComponent("empty.png")
        try? NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:])?.write(to: good)
        try? Data("not an image".utf8).write(to: text)
        try? Data().write(to: empty)
        check(ImageLoader.isReadable(good), "an image is readable")
        check(!ImageLoader.isReadable(text), "a text file named .jpg is not an image")
        check(!ImageLoader.isReadable(empty), "an empty file is not an image")
    }

    static func readyTemplates() {
        let fm = FileManager.default
        let hexes = PaletteBuilder.hexes(from: stripes(["#C0392B", "#27AE60", "#2980B9"]), light: false)!
        let palette = Palette(background: Color(hex: hexes[0])!, foreground: Color(hex: hexes[7])!, colors: hexes.map { Color(hex: $0)! }, hexes: hexes, wallpaper: "/w/a.png", chosenAccent: nil)
        for ready in ReadyTemplate.all {
            let (output, text) = Templates.parse(ready.text, name: ready.file)
            let filled = try? Templates.fill(text, Templates.values(palette))
            check(output.path.hasPrefix(home.path + "/.c") && filled?.contains(hexes[0]) == true && filled?.contains("{{") == false, "the \(ready.app) template has a place to go and no mistakes")
        }
        let bat = try! Templates.fill(Templates.parse(ReadyTemplate.bat.text, name: "x").text, Templates.values(palette))
        check((try? PropertyListSerialization.propertyList(from: Data(bat.utf8), format: nil)) is [String: Any], "the bat theme is a valid property list")

        for (old, line) in [("a blank line at the end stays\n\n", ReadyTemplate.tmuxLine), ("set -g mouse on\nrun '~/.tmux/plugins/tpm/tpm'\n", ReadyTemplate.tmuxLine), ("--theme=\"Nord\"\n", ReadyTemplate.batLine), ("alias a=b\n", ReadyTemplate.fzfLine)] {
            let linked = SetupModel.adding(line, to: old, atTop: false)
            check(linked.hasSuffix(line + "\n") && SetupModel.links(linked, to: line) && SetupModel.removing(line, from: linked) == old, "\(line.prefix(12))… is added at the end and removed again")
        }

        let dir = fm.temporaryDirectory.appendingPathComponent("fandeck-switch-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        func text(_ path: String) -> String? { try? String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8) }
        try! Templates.setOn("a", true, text: "ready", in: dir)
        check(text("a") == "ready", "turning a ready-made template on writes it")
        try! Templates.setOn("a", false, text: "ready", in: dir)
        check(text("a") == nil && text("Off/a") == nil, "turning it off removes an unchanged one")
        try! "edited".write(to: dir.appendingPathComponent("a"), atomically: true, encoding: .utf8)
        try! Templates.setOn("a", false, text: "ready", in: dir)
        check(text("a") == nil && text("Off/a") == "edited" && Templates.files(in: dir).isEmpty, "an edited one is put aside, where it isn't filled in")
        try! Templates.setOn("a", true, text: "ready", in: dir)
        check(text("a") == "edited" && text("Off/a") == nil, "and comes back with the edits")
        try! fm.createDirectory(at: dir.appendingPathComponent("Off"), withIntermediateDirectories: true)
        try! "older".write(to: dir.appendingPathComponent("Off/a"), atomically: true, encoding: .utf8)
        check((try? Templates.setOn("a", false, in: dir)) == nil && text("a") == "edited" && text("Off/a") == "older", "a template that was put aside earlier is not replaced")
    }

    static func engine() {
        check(Accent.nearest(to: Color(hex: "#FF0010")!) == 0 && Accent.nearest(to: Color(hex: "#0080FF")!) == 4
              && Accent.nearest(to: Color(hex: "#808080")!) == Accent.graphite, "accents match the closest system color")
        for (version, expected) in [("1.1.3", false), ("1.2.0", true), ("1.10.0", true), ("2.0", true), ("a1b2c3d", true)] {
            check(Engine.handlesReloadSignal(["CFBundleShortVersionString": version]) == expected, "Ghostty \(version) \(expected ? "gets" : "does not get") the reload signal")
        }
        check(!Engine.handlesReloadSignal(nil), "an unknown Ghostty does not get the reload signal")

        let old: [String: Any] = ["Other": 1, "Spaces": ["x": [String: Any]()], "Displays": ["d": ["Desktop": ["Content": ["EncodedOptionValues": Data("fit".utf8)]]]]]
        let data = try! PropertyListSerialization.data(fromPropertyList: old, format: .binary, options: 0)
        let new = try! PropertyListSerialization.propertyList(
            from: WallpaperStore.updated(data, wallpaper: URL(fileURLWithPath: "/w/a b.jpg"), now: Date()), format: nil) as! [String: Any]
        let everywhere = new["AllSpacesAndDisplays"] as! [String: Any]
        let content = (everywhere["Desktop"] as! [String: Any])["Content"] as! [String: Any]
        let config = try! PropertyListSerialization.propertyList(
            from: (content["Choices"] as! [[String: Any]])[0]["Configuration"] as! Data, format: nil) as! [String: Any]
        check((config["url"] as? [String: String])?["relative"] == "file:///w/a%20b.jpg", "the store gets the image as a file URL")
        check(content["EncodedOptionValues"] as? Data == Data("fit".utf8), "the fit option is kept")
        check((new["Spaces"] as! [String: Any]).isEmpty && (new["Displays"] as! [String: Any]).isEmpty && new["Other"] as? Int == 1,
              "separate wallpapers are cleared and everything else stays")
        check((try? WallpaperStore.updated(Data("junk".utf8), wallpaper: URL(fileURLWithPath: "/a"), now: Date())) == nil, "a store that can't be read is not replaced")
    }
}
