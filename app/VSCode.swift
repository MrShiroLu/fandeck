import Foundation

/// Colors for Visual Studio Code: a small theme extension whose files Fandeck rewrites with every palette
enum VSCode {
    static let settings = home.appendingPathComponent("Library/Application Support/Code/User/settings.json")
    static let id = "fandeck.fandeck-theme"
    static let version = "1.0.0"
    static let folder = home.appendingPathComponent(".vscode/extensions/\(id)-\(version)")

    /// Two themes, because VS Code takes every color a theme leaves out from its light or dark defaults
    static func themeName(light: Bool) -> String { light ? "Fandeck Light" : "Fandeck Dark" }
    private static func fileName(light: Bool) -> String { light ? "light.json" : "dark.json" }

    static var command: URL? {
        let bundled = URL(fileURLWithPath: "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code")
        return FileManager.default.isExecutableFile(atPath: bundled.path) ? bundled : Tools.find("code")
    }

    static func isLight(_ hexes: [String]) -> Bool { (Lab(hex: hexes[0])?.l ?? 0) > 0.5 }

    // MARK: Theme

    static func theme(_ hexes: [String], light: Bool) throws -> Data {
        let bg = hexes[0], fg = hexes[7], muted = hexes[8]
        let (red, green, yellow, blue, magenta, cyan) = (hexes[1], hexes[2], hexes[3], hexes[4], hexes[5], hexes[6])
        let surface = mix(bg, fg, 0.05), line = mix(bg, fg, 0.12), selection = mix(bg, fg, 0.2), border = mix(bg, fg, 0.35)
        var colors: [String: String] = ["focusBorder": blue + "80", "widget.shadow": "#00000040", "selection.background": selection, "badge.background": blue,
                                        "badge.foreground": bg, "progressBar.background": blue, "textLink.foreground": blue, "textLink.activeForeground": cyan,
                                        "errorForeground": red, "button.background": blue, "button.foreground": bg, "button.hoverBackground": mix(blue, fg, 0.2)]
        func set(_ color: String, _ keys: String) { for key in keys.split(separator: " ") { colors[String(key)] = color } }
        set(bg, "editor.background editorGutter.background terminal.background panel.background tab.activeBackground breadcrumb.background "
            + "titleBar.activeBackground titleBar.inactiveBackground activityBar.background")
        set(surface, "sideBar.background sideBarSectionHeader.background editorGroupHeader.tabsBackground tab.inactiveBackground statusBar.background "
            + "statusBar.noFolderBackground editorWidget.background editorHoverWidget.background editorSuggestWidget.background quickInput.background "
            + "menu.background dropdown.background input.background notifications.background editor.lineHighlightBackground")
        set(line, "sideBar.border panel.border tab.border editorGroup.border editorGroupHeader.tabsBorder statusBar.border activityBar.border titleBar.border "
            + "input.border dropdown.border editorWidget.border editorIndentGuide.background1 list.hoverBackground list.inactiveSelectionBackground")
        set(selection, "editor.selectionBackground list.activeSelectionBackground list.focusBackground editorSuggestWidget.selectedBackground "
            + "menu.selectionBackground quickInputList.focusBackground")
        set(border, "editorLineNumber.foreground editorWhitespace.foreground editorIndentGuide.activeBackground1 editorBracketMatch.border")
        set(fg, "foreground editor.foreground editorCursor.foreground terminal.foreground sideBar.foreground sideBarTitle.foreground sideBarSectionHeader.foreground "
            + "tab.activeForeground statusBar.foreground statusBar.noFolderForeground titleBar.activeForeground activityBar.foreground panelTitle.activeForeground "
            + "list.activeSelectionForeground list.focusForeground list.hoverForeground list.inactiveSelectionForeground input.foreground dropdown.foreground "
            + "menu.foreground menu.selectionForeground quickInputList.focusForeground editorWidget.foreground notifications.foreground")
        set(muted, "descriptionForeground tab.inactiveForeground titleBar.inactiveForeground activityBar.inactiveForeground panelTitle.inactiveForeground "
            + "input.placeholderForeground editorCodeLens.foreground breadcrumb.foreground gitDecoration.ignoredResourceForeground")
        set(blue, "activityBarBadge.background panelTitle.activeBorder tab.activeBorderTop list.highlightForeground editorInfo.foreground")
        set(bg, "activityBarBadge.foreground statusBarItem.remoteForeground statusBar.debuggingForeground")
        set(yellow, "editorLineNumber.activeForeground editorWarning.foreground gitDecoration.modifiedResourceForeground editorGutter.modifiedBackground")
        set(green, "gitDecoration.addedResourceForeground gitDecoration.untrackedResourceForeground editorGutter.addedBackground statusBarItem.remoteBackground")
        set(red, "editorError.foreground gitDecoration.deletedResourceForeground editorGutter.deletedBackground statusBar.debuggingBackground")
        set(yellow + "40", "editor.findMatchHighlightBackground")
        set(yellow + "80", "editor.findMatchBackground")
        set(border + "60", "editor.wordHighlightBackground editor.wordHighlightStrongBackground scrollbarSlider.background")
        set(border + "A0", "scrollbarSlider.hoverBackground scrollbarSlider.activeBackground")
        set(green + "26", "diffEditor.insertedTextBackground diffEditor.insertedLineBackground")
        set(red + "26", "diffEditor.removedTextBackground diffEditor.removedLineBackground")
        for (i, name) in ["Black", "Red", "Green", "Yellow", "Blue", "Magenta", "Cyan", "White"].enumerated() {
            colors["terminal.ansi\(name)"] = hexes[i]
            colors["terminal.ansiBright\(name)"] = hexes[i + 8]
        }
        for (i, color) in [blue, magenta, yellow, cyan, green, red].enumerated() { colors["editorBracketHighlight.foreground\(i + 1)"] = color }

        let tokens: [(String, String?, String)] = [
            (muted, "italic", "comment punctuation.definition.comment"), (green, nil, "string constant.character markup.inline.raw"),
            (magenta, nil, "constant.numeric constant.language variable.language support.constant"),
            (red, nil, "keyword storage storage.type storage.modifier entity.name.tag"), (cyan, nil, "keyword.operator constant.character.escape string.regexp entity.other.attribute-name"),
            (blue, nil, "entity.name.function support.function markup.underline.link"),
            (yellow, nil, "entity.name.type entity.name.class support.type support.class entity.other.inherited-class"),
            (cyan, nil, "variable.other.property variable.other.object.property support.type.property-name meta.object-literal.key"),
            (fg, nil, "variable punctuation meta.brace"), (blue, "bold", "markup.heading entity.name.section"), (fg, "bold", "markup.bold"), (fg, "italic", "markup.italic"),
            (green, nil, "markup.inserted"), (red, nil, "markup.deleted invalid"), (yellow, nil, "markup.changed"),
        ]
        return try json(["name": themeName(light: light), "type": light ? "light" : "dark", "semanticHighlighting": true, "colors": colors,
                         "tokenColors": tokens.map { color, style, scopes -> [String: Any] in
                             var settings = ["foreground": color]
                             settings["fontStyle"] = style
                             return ["scope": scopes.split(separator: " ").map(String.init), "settings": settings]
                         }])
    }

    private static func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: Extension

    /// VS Code only knows extensions that went through its installer, so this packs one and installs it. Takes a few seconds.
    static func install(_ hexes: [String]) throws {
        guard let command else { throw Tools.Failure("Visual Studio Code not found") }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("fandeck-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        let themes = work.appendingPathComponent("package/extension/themes")
        try fm.createDirectory(at: themes, withIntermediateDirectories: true)
        let parts = id.split(separator: ".").map(String.init)
        // _watch makes VS Code load the theme again when its file changes
        let list: [[String: Any]] = [false, true].map {
            ["label": themeName(light: $0), "uiTheme": $0 ? "vs" : "vs-dark", "path": "./themes/\(fileName(light: $0))", "_watch": true]
        }
        try json(["name": parts[1], "publisher": parts[0], "version": version, "displayName": "Fandeck", "description": "Colors from your wallpaper, kept up to date by Fandeck",
                  "engines": ["vscode": "^1.60.0"], "categories": ["Themes"], "contributes": ["themes": list]])
            .write(to: work.appendingPathComponent("package/extension/package.json"))
        for light in [false, true] { try theme(hexes, light: light).write(to: themes.appendingPathComponent(fileName(light: light))) }
        try """
        <?xml version="1.0" encoding="utf-8"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension=".json" ContentType="application/json"/><Default Extension=".vsixmanifest" ContentType="text/xml"/></Types>
        """.write(to: work.appendingPathComponent("package/[Content_Types].xml"), atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="utf-8"?>
        <PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
        <Metadata><Identity Language="en-US" Id="\(parts[1])" Version="\(version)" Publisher="\(parts[0])"/><DisplayName>Fandeck</DisplayName><Description>Colors from your wallpaper</Description></Metadata>
        <Installation><InstallationTarget Id="Microsoft.VisualStudio.Code"/></Installation><Dependencies/>
        <Assets><Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/></Assets>
        </PackageManifest>
        """.write(to: work.appendingPathComponent("package/extension.vsixmanifest"), atomically: true, encoding: .utf8)
        let vsix = work.appendingPathComponent("fandeck.vsix")
        let packed = try Tools.runSync("/usr/bin/ditto", ["-c", "-k", "--norsrc", work.appendingPathComponent("package").path, vsix.path])
        guard packed.status == 0 else { throw Tools.Failure("Could not pack the theme: \(packed.output)") }
        let result = try Tools.runSync(command.path, ["--install-extension", vsix.path, "--force"])
        guard result.status == 0, fm.fileExists(atPath: folder.path) else { throw Tools.Failure("VS Code did not install the theme: \(result.output)") }
    }

    static func uninstall() {
        if let command { _ = try? Tools.runSync(command.path, ["--uninstall-extension", id]) }
    }

    /// New colors for a connected VS Code. Open windows load them right away.
    static func update(_ hexes: [String]) {
        guard let text = try? String(contentsOf: settings, encoding: .utf8), isLinked(text) else { return }
        for light in [false, true] {
            try? theme(hexes, light: light).write(to: folder.appendingPathComponent("themes/\(fileName(light: light))"), options: .atomic)
        }
        let name = themeName(light: isLight(hexes))
        if current(in: text) != name { try? setting(name, in: text).write(to: settings, atomically: false, encoding: .utf8) }
    }

    // MARK: Settings

    static func isLinked(_ text: String) -> Bool { [false, true].map(themeName).contains(current(in: text)) }

    /// settings.json may have comments, so it is edited as text. Groups: 1 is the value.
    private static func themeSetting(in text: String) -> NSTextCheckingResult? {
        let pattern = try! NSRegularExpression(pattern: #"^(?!\s*//)[^\n]*?"workbench\.colorTheme"\s*:\s*"([^"\n]*)""#, options: .anchorsMatchLines)
        return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func current(in text: String) -> String? {
        themeSetting(in: text).flatMap { Range($0.range(at: 1), in: text) }.map { String(text[$0]) }
    }

    static func setting(_ name: String, in text: String) -> String {
        if let range = themeSetting(in: text).flatMap({ Range($0.range(at: 1), in: text) }) { return text.replacingCharacters(in: range, with: name) }
        let entry = "\n    \"workbench.colorTheme\": \"\(name)\""
        // The brace that opens the file, not one in a comment above it
        guard let brace = text.range(of: #"(?m)^\s*\{"#, options: .regularExpression) else { return "{\(entry)\n}\n" }
        let rest = text[brace.upperBound...]
        let empty = rest.first { !$0.isWhitespace } == "}"
        return text[..<brace.upperBound] + entry + (empty ? "\n" + rest.drop(while: \.isWhitespace) : "," + rest)
    }

    /// Takes the setting out again when there was none before
    static func removing(from text: String) -> String {
        text.replacingOccurrences(of: #"(?m)\n?^[ \t]*"workbench\.colorTheme"\s*:\s*"[^"\n]*",?"#, with: "", options: .regularExpression)
    }

    /// With this on, VS Code ignores the chosen theme
    static func followsSystem(_ text: String) -> Bool {
        text.range(of: #"(?m)^(?!\s*//)[^\n]*"window\.autoDetectColorScheme"\s*:\s*true"#, options: .regularExpression) != nil
    }
}

extension SetupModel {
    func linkCode() {
        guard let palette = Palette.load() else { return log = "Generate the color palette first." }
        running = "VS Code"
        Task {
            do {
                try await Task.detached { try VSCode.install(palette.hexes) }.value
                let text = (try? String(contentsOf: VSCode.settings, encoding: .utf8)) ?? ""
                UserDefaults.standard.set(VSCode.current(in: text), forKey: "codeTheme")
                edit(VSCode.settings, note: VSCode.followsSystem(text) ? "Turn off window.autoDetectColorScheme there, or VS Code ignores the theme." : "") {
                    VSCode.setting(VSCode.themeName(light: VSCode.isLight(palette.hexes)), in: $0)
                }
            } catch {
                log = error.localizedDescription
            }
            running = nil
        }
    }

    func unlinkCode() {
        let old = UserDefaults.standard.string(forKey: "codeTheme")
        edit(VSCode.settings) { text in
            old.map { VSCode.setting($0, in: text) } ?? VSCode.removing(from: text)
        }
        running = "VS Code"
        Task {
            await Task.detached { VSCode.uninstall() }.value
            running = nil
        }
    }
}
