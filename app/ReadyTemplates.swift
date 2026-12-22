import Foundation

/// Templates that come with Fandeck. Turning one on puts it into the templates folder and makes the app load the result.
struct ReadyTemplate: Identifiable {
    var app: String
    var file: String
    var offer: String
    var text: String
    var id: String { file }

    static let tmux = ReadyTemplate(app: "tmux", file: "fandeck-tmux.conf", offer: "Adds a line to the end of the tmux config and keeps a backup", text: """
    # fandeck: ~/.cache/wal/fandeck-tmux.conf
    set -g status-style "bg={{background}},fg={{foreground}}"
    set -g window-status-style "fg={{color8}}"
    set -g window-status-current-style "bg={{accent}},fg={{background}},bold"
    set -g pane-border-style "fg={{border}}"
    set -g pane-active-border-style "fg={{accent}}"
    set -g message-style "bg={{accent}},fg={{background}}"
    set -g mode-style "bg={{selection}},fg={{foreground}}"

    """)

    static let fzf = ReadyTemplate(app: "fzf", file: "fandeck-fzf", offer: "Makes your shell start fzf with the palette", text: """
    # fandeck: ~/.cache/wal/fandeck-fzf
    --color={{mode}}
    --color=fg:{{foreground}},bg:{{background}},hl:{{color4}}
    --color=fg+:{{foreground}},bg+:{{selection}},hl+:{{accent}}
    --color=border:{{border}},gutter:{{background}},header:{{color8}},info:{{color8}}
    --color=prompt:{{accent}},pointer:{{accent}},marker:{{color2}},spinner:{{color3}}

    """)

    static let bat = ReadyTemplate(app: "bat", file: "fandeck-bat.tmTheme", offer: "Adds a theme, selects it in the bat config and keeps a backup", text: """
    <!-- fandeck: ~/.config/bat/themes/fandeck.tmTheme -->
    <plist version="1.0">
    <dict>
      <key>name</key><string>fandeck</string>
      <key>settings</key>
      <array>
        <dict><key>settings</key><dict>
          <key>background</key><string>{{background}}</string>
          <key>foreground</key><string>{{foreground}}</string>
          <key>caret</key><string>{{cursor}}</string>
          <key>selection</key><string>{{selection}}</string>
          <key>lineHighlight</key><string>{{selection}}</string>
          <key>gutterForeground</key><string>{{color8}}</string>
        </dict></dict>

    """ + [("comment", "color8"), ("string, markup.raw", "color2"), ("constant.numeric, constant.language, variable.language", "color5"),
           ("keyword, storage, entity.name.tag, markup.deleted", "color1"), ("keyword.operator, constant.character.escape, entity.other.attribute-name", "color6"),
           ("entity.name.function, support.function, markup.heading, markup.underline.link", "color4"),
           ("entity.name.type, entity.name.class, support.type, support.class, markup.changed", "color3"), ("markup.inserted", "color2")].map {
        "    <dict><key>scope</key><string>\($0)</string><key>settings</key><dict><key>foreground</key><string>{{\($1)}}</string></dict></dict>\n"
    }.joined() + """
      </array>
    </dict>
    </plist>

    """)

    static let all = [tmux, fzf, bat]

    var isInstalled: Bool { Tools.find(app) != nil }
    var isOn: Bool { FileManager.default.fileExists(atPath: Templates.folder.appendingPathComponent(file).path) }

    // MARK: Loading the colors

    static let tmuxLine = "source-file -q ~/.cache/wal/fandeck-tmux.conf"
    static let batLine = "--theme=\"fandeck\""
    static let fzfLine = "[ -f ~/.cache/wal/fandeck-fzf ] && export FZF_DEFAULT_OPTS_FILE=~/.cache/wal/fandeck-fzf"
    /// fish loads this file by itself. A function instead of a variable, because the fzf.fish plugin drops its own layout when the variable is set.
    static let fzfFish = """
    # Fandeck: colors generated from the wallpaper
    function fzf --wraps fzf --description "fzf with the colors of the wallpaper"
        if set -q FZF_DEFAULT_OPTS_FILE; or not test -f ~/.cache/wal/fandeck-fzf
            command fzf $argv
        else
            FZF_DEFAULT_OPTS_FILE=$HOME/.cache/wal/fandeck-fzf command fzf $argv
        end
    end

    """
    static let fishFile = home.appendingPathComponent(".config/fish/conf.d/fandeck-fzf.fish")
    static let batConf = home.appendingPathComponent(".config/bat/config")

    static var tmuxConf: URL {
        let files = [".tmux.conf", ".config/tmux/tmux.conf"].map(home.appendingPathComponent)
        return files.first { FileManager.default.fileExists(atPath: $0.path) } ?? files[0]
    }

    static var shell: String { getpwuid(getuid()).map { (String(cString: $0.pointee.pw_shell) as NSString).lastPathComponent } ?? "zsh" }

    static func shellConf(_ shell: String) -> URL? {
        switch shell {
        case "zsh": home.appendingPathComponent(".zshrc")
        case "bash": home.appendingPathComponent(FileManager.default.fileExists(atPath: home.path + "/.bashrc") ? ".bashrc" : ".bash_profile")
        default: nil
        }
    }

    /// Makes open apps use a file that was just written
    static func reload(_ file: String) {
        switch file {
        case tmux.file:
            // Fails without a word when no tmux is running
            if let tmux = Tools.find("tmux") { _ = try? Tools.runSync(tmux.path, ["source-file", walCache.appendingPathComponent("fandeck-tmux.conf").path]) }
        case bat.file:
            rebuildBat()
        default: break // fzf reads its file every time it starts
        }
    }

    /// bat only knows themes from its cache
    static func rebuildBat() {
        guard let bat = Tools.find("bat") else { return }
        let custom = ["themes", "syntaxes"].contains { folder in
            let path = batConf.deletingLastPathComponent().appendingPathComponent(folder).path
            return !((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter { !$0.hasPrefix(".") }.isEmpty
        }
        _ = try? Tools.runSync(bat.path, ["cache", custom ? "--build" : "--clear"])
    }
}

extension Templates {
    /// Templates that are turned off wait here, so changes to them are kept
    static let offFolder = folder.appendingPathComponent("Off")

    static func setOn(_ name: String, _ on: Bool, text: String? = nil, in folder: URL = folder) throws {
        let fm = FileManager.default
        let active = folder.appendingPathComponent(name), off = folder.appendingPathComponent("Off").appendingPathComponent(name)
        if on {
            guard !fm.fileExists(atPath: active.path) else { return }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if fm.fileExists(atPath: off.path) {
                try fm.moveItem(at: off, to: active)
            } else if let text {
                try text.write(to: active, atomically: true, encoding: .utf8)
            }
        } else if fm.fileExists(atPath: active.path) {
            // An unchanged ready-made template can be written again any time
            if let text, (try? String(contentsOf: active, encoding: .utf8)) == text { return try fm.removeItem(at: active) }
            guard !fm.fileExists(atPath: off.path) else { throw Tools.Failure("\(name) is already in the Off folder. Rename one of them first.") }
            try fm.createDirectory(at: off.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: active, to: off)
        }
    }
}

extension SetupModel {
    /// Turns a template on or off. A ready-made one also changes the config of its app.
    func setTemplate(_ name: String, _ on: Bool) {
        let ready = ReadyTemplate.all.first { $0.file == name }
        do {
            log = ""
            if on, name == ReadyTemplate.fzf.file { try checkShell() }
            try Templates.setOn(name, on, text: ready?.text)
            switch name {
            case ReadyTemplate.tmux.file:
                hook(ReadyTemplate.tmuxConf, ReadyTemplate.tmuxLine, on, note: on ? "" : "Restart tmux to get your own colors back.")
                // Written again when it is turned back on, which also loads it into an open tmux
                if !on { try? FileManager.default.removeItem(at: walCache.appendingPathComponent(name)) }
            case ReadyTemplate.fzf.file:
                try hookShell(on)
            case ReadyTemplate.bat.file:
                hook(ReadyTemplate.batConf, ReadyTemplate.batLine, on)
                if !on {
                    try? FileManager.default.removeItem(at: home.appendingPathComponent(".config/bat/themes/fandeck.tmTheme"))
                    Task.detached { ReadyTemplate.rebuildBat() }
                }
            default: break
            }
        } catch {
            log = error.localizedDescription
        }
    }

    private func hook(_ conf: URL, _ line: String, _ on: Bool, note: String = "") {
        let linked = Self.links((try? String(contentsOf: conf, encoding: .utf8)) ?? "", to: line)
        guard linked != on else { return }
        // Last, so it wins over the colors set before it
        edit(conf, note: note) { on ? Self.adding(line, to: $0, atTop: false) : Self.removing(line, from: $0) }
    }

    private func checkShell() throws {
        let shell = ReadyTemplate.shell
        guard shell != "fish" else { return }
        guard let conf = ReadyTemplate.shellConf(shell) else { throw Tools.Failure("Fandeck can set up fzf for fish, zsh and bash, not for \(shell).") }
        let text = (try? String(contentsOf: conf, encoding: .utf8)) ?? ""
        guard !Self.links(Self.removing(ReadyTemplate.fzfLine, from: text), to: "FZF_DEFAULT_OPTS_FILE") else {
            throw Tools.Failure("\(conf.tildePath) already sets FZF_DEFAULT_OPTS_FILE. Remove it first to use Fandeck's colors.")
        }
    }

    private func hookShell(_ on: Bool) throws {
        let shell = ReadyTemplate.shell, fm = FileManager.default, fish = ReadyTemplate.fishFile
        if shell == "fish", on {
            try fm.createDirectory(at: fish.deletingLastPathComponent(), withIntermediateDirectories: true)
            try ReadyTemplate.fzfFish.write(to: fish, atomically: true, encoding: .utf8)
            log = "Wrote \(fish.tildePath). Open a new shell to see the colors in fzf."
        } else if let conf = ReadyTemplate.shellConf(shell) {
            hook(conf, ReadyTemplate.fzfLine, on, note: on ? "Open a new shell to see the colors in fzf." : "Open a new shell to get your own colors back.")
        }
        if !on, fm.fileExists(atPath: fish.path) {
            try fm.removeItem(at: fish)
            log = "Removed \(fish.tildePath). Open a new shell to get your own colors back."
        }
    }
}
