import Foundation

/// Colors for lazygit. It draws with the terminal's own colors already; this adds a calmer selection and matching borders.
/// They sit on one line of config.yml that Fandeck rewrites with every palette.
enum Lazygit {
    private static let mark = "# Fandeck"

    /// The config lazygit reads, or a new one in its default place when there is none
    static var conf: URL {
        let files = [".config/lazygit/config.yml", "Library/Application Support/lazygit/config.yml"].map(home.appendingPathComponent)
        return files.first { FileManager.default.fileExists(atPath: $0.path) } ?? files[1]
    }

    static func theme(_ hexes: [String]) -> String {
        let bg = hexes[0], fg = hexes[7]
        let fields = [("activeBorderColor", "\"\(hexes[4])\", bold"), ("inactiveBorderColor", "\"\(mix(bg, fg, 0.35))\""),
                      ("searchingActiveBorderColor", "\"\(hexes[3])\", bold"), ("optionsTextColor", "\"\(hexes[4])\""),
                      ("selectedLineBgColor", "\"\(mix(bg, fg, 0.2))\""), ("inactiveViewSelectedLineBgColor", "\"\(mix(bg, fg, 0.1))\""),
                      ("cherryPickedCommitFgColor", "\"\(bg)\""), ("cherryPickedCommitBgColor", "\"\(hexes[6])\""),
                      ("markedBaseCommitFgColor", "\"\(bg)\""), ("markedBaseCommitBgColor", "\"\(hexes[3])\""), ("unstagedChangesColor", "\"\(hexes[1])\"")]
        return "theme: { " + fields.map { "\($0): [\($1)]" }.joined(separator: ", ") + " } \(mark)"
    }

    private static func isOurs(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("theme:") && line.hasSuffix(mark)
    }

    private static func isIndented(_ line: String) -> Bool { line.first == " " || line.first == "\t" }

    private static func isContent(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        return !text.isEmpty && !text.hasPrefix("#")
    }

    static func isLinked(_ text: String) -> Bool { text.components(separatedBy: "\n").contains(where: isOurs) }

    /// The config with the colors of the palette. nil when it has a theme of its own or a form that one line can't be added to.
    static func setting(_ hexes: [String], in text: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        if let i = lines.firstIndex(where: isOurs) {
            lines[i] = lines[i].prefix(while: \.isWhitespace) + theme(hexes)
            return lines.joined(separator: "\n")
        }
        guard lines.first(where: isContent)?.hasPrefix("{") != true else { return nil }
        guard let gui = lines.firstIndex(where: { $0.hasPrefix("gui:") }) else {
            return text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + "gui:\n  \(theme(hexes))\n"
        }
        let rest = lines[gui].dropFirst(4).trimmingCharacters(in: .whitespaces)
        guard rest.isEmpty || rest.hasPrefix("#") else { return nil }
        let children = lines[(gui + 1)...].filter(isContent).prefix(while: isIndented)
        let indent = children.first.map { String($0.prefix(while: \.isWhitespace)) } ?? "  "
        guard !children.contains(where: { $0.hasPrefix(indent + "theme:") }) else { return nil }
        lines.insert(indent + theme(hexes), at: gui + 1)
        return lines.joined(separator: "\n")
    }

    static func removing(from text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: isOurs) else { return text }
        lines.remove(at: i)
        // A gui: that only held our line goes too
        if i > 0, lines[i - 1] == "gui:", lines[i...].first(where: isContent).map(isIndented) != true { lines.remove(at: i - 1) }
        return lines.joined(separator: "\n")
    }

    /// New colors for a connected lazygit. An open one loads them when its window gets the focus.
    static func update(_ hexes: [String]) {
        guard let text = try? String(contentsOf: conf, encoding: .utf8), isLinked(text), let new = setting(hexes, in: text), new != text else { return }
        try? new.write(to: conf, atomically: false, encoding: .utf8)
    }
}

extension SetupModel {
    func linkLazygit() {
        guard let palette = Palette.load() else { return log = "Generate the color palette first." }
        let conf = Lazygit.conf
        guard Lazygit.setting(palette.hexes, in: (try? String(contentsOf: conf, encoding: .utf8)) ?? "") != nil else {
            return log = "\(conf.tildePath) already has a theme. Remove it first to use Fandeck's colors."
        }
        edit(conf) { Lazygit.setting(palette.hexes, in: $0) ?? $0 }
    }

    func unlinkLazygit() { edit(Lazygit.conf) { Lazygit.removing(from: $0) } }
}
