import AppKit
import ServiceManagement
import SwiftUI

/// First-launch install: live in /Applications and open at login
@MainActor
enum Installer {
    static let target = URL(fileURLWithPath: "/Applications/Fandeck.app")

    static var inApplications: Bool { Bundle.main.bundleURL.standardizedFileURL == target }

    /// Moves the app to /Applications and relaunches it from there. Returns false if nothing was relaunched.
    static func moveToApplications() -> Bool {
        let source = Bundle.main.bundleURL
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != .current }
        others.forEach { $0.terminate() }
        do {
            try replace(target, with: source)
        } catch {
            return false
        }
        // A move, not a copy: don't leave a second app behind. Fails harmlessly on read-only volumes.
        try? FileManager.default.removeItem(at: source)
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: target, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return true
    }

    /// Copies `source` next to `target` first and swaps it in last, so a failed copy leaves the installed app in place
    nonisolated static func replace(_ target: URL, with source: URL) throws {
        let fm = FileManager.default
        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { try? fm.removeItem(at: staging) }
        let new = staging.appendingPathComponent(target.lastPathComponent)
        try fm.copyItem(at: source, to: new)
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: new, options: .usingNewMetadataOnly)
        } else {
            try fm.moveItem(at: new, to: target)
        }
    }

    /// Turns on open at login once; if the user turns it off later, it stays off
    static func enableLoginItemOnce() {
        guard inApplications, !UserDefaults.standard.bool(forKey: "loginItemSetUp") else { return }
        UserDefaults.standard.set(true, forKey: "loginItemSetUp")
        try? SMAppService.mainApp.register()
    }
}

@MainActor
final class SetupModel: ObservableObject {
    @Published var kittyFound = false
    @Published var kittyLinked = false
    @Published var ghosttyFound = false
    @Published var ghosttyLinked = false
    @Published var btopFound = false
    @Published var btopLinked = false
    @Published var nvimFound = false
    @Published var nvimLinked = false
    @Published var lazygitFound = false
    @Published var lazygitLinked = false
    @Published var codeFound = false
    @Published var codeLinked = false
    @Published var hasPalette = false
    @Published var loginStatus = SMAppService.mainApp.status
    @Published var running: String?
    @Published var log = ""

    static let kittyConf = home.appendingPathComponent(".config/kitty/kitty.conf")
    /// What the line that loads the palette contains, also when it was added by hand
    nonisolated static let kittyMarker = "colors-kitty.conf"
    nonisolated static let ghosttyMarker = ".cache/wal/ghostty.conf"
    static let ghosttyColors = walCache.appendingPathComponent("ghostty.conf")

    /// Ghostty reads any of these; edit the one that exists, or start the XDG one that every version reads
    static var ghosttyConf: URL {
        let candidates = [".config/ghostty/config.ghostty", ".config/ghostty/config",
                          "Library/Application Support/com.mitchellh.ghostty/config.ghostty",
                          "Library/Application Support/com.mitchellh.ghostty/config"].map(home.appendingPathComponent)
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) } ?? candidates[1]
    }
    var inApplications: Bool { Installer.inApplications }

    init() { refresh() }

    func refresh() {
        let conf = (try? String(contentsOf: Self.kittyConf, encoding: .utf8)) ?? ""
        kittyLinked = Self.links(conf, to: Self.kittyMarker)
        kittyFound = kittyLinked || FileManager.default.fileExists(atPath: "/Applications/kitty.app")
            || Tools.find("kitty") != nil || FileManager.default.fileExists(atPath: Self.kittyConf.path)
        let ghostty = (try? String(contentsOf: Self.ghosttyConf, encoding: .utf8)) ?? ""
        ghosttyLinked = Self.links(ghostty, to: Self.ghosttyMarker)
        ghosttyFound = ghosttyLinked || FileManager.default.fileExists(atPath: "/Applications/Ghostty.app")
            || Tools.find("ghostty") != nil || FileManager.default.fileExists(atPath: Self.ghosttyConf.path)
        let btop = (try? String(contentsOf: BtopTheme.conf, encoding: .utf8)) ?? ""
        btopLinked = BtopTheme.current(in: btop) == BtopTheme.name
        btopFound = btopLinked || Tools.find("btop") != nil
        let nvim = (try? String(contentsOf: NvimColors.conf, encoding: .utf8)) ?? ""
        let lua = NvimColors.conf.pathExtension == "lua"
        nvimLinked = Self.links(nvim, to: NvimColors.line(lua: lua), comment: lua ? "--" : "\"")
        nvimFound = nvimLinked || Tools.find("nvim") != nil
        lazygitLinked = Lazygit.isLinked((try? String(contentsOf: Lazygit.conf, encoding: .utf8)) ?? "")
        lazygitFound = lazygitLinked || Tools.find("lazygit") != nil
        codeLinked = VSCode.isLinked((try? String(contentsOf: VSCode.settings, encoding: .utf8)) ?? "")
        codeFound = codeLinked || VSCode.command != nil
        hasPalette = FileManager.default.fileExists(atPath: walCache.appendingPathComponent("colors.json").path)
        loginStatus = SMAppService.mainApp.status
    }

    func generatePalette() {
        running = "palette"
        Task {
            do {
                guard let wallpaper = AppModel.mainWallpaper else { throw Tools.Failure("macOS did not report a wallpaper") }
                log = try await Engine.run(wallpaper)
            } catch {
                log = error.localizedDescription
            }
            AppModel.shared.reload()
            running = nil
            refresh()
        }
    }

    func linkKitty() {
        // First, so the user's own settings such as opacity still override it
        addToConfig(Self.kittyConf, "include ~/.cache/wal/colors-kitty.conf", atTop: true)
    }

    func linkGhostty() {
        // Ghostty loads config-file after the rest of the file, so its place doesn't matter. The ? skips it if missing.
        addToConfig(Self.ghosttyConf, "config-file = ?\(Self.ghosttyColors.path)", atTop: false)
    }

    private nonisolated static func note(_ comment: String) -> String { "\(comment) Fandeck: colors generated from the wallpaper" }

    /// Lines that are commented out don't count
    private nonisolated static func loads(_ line: String, _ marker: String, _ comment: String) -> Bool {
        line.contains(marker) && !line.trimmingCharacters(in: .whitespaces).hasPrefix(comment)
    }

    nonisolated static func links(_ text: String, to marker: String, comment: String = "#") -> Bool {
        text.components(separatedBy: "\n").contains { loads($0, marker, comment) }
    }

    /// The config text without the lines that load the palette, Fandeck's comment and the blank line that came with them
    nonisolated static func removing(_ marker: String, from text: String, comment: String = "#") -> String {
        var lines = text.components(separatedBy: "\n")
        while let i = lines.firstIndex(where: { loads($0, marker, comment) }) {
            let start = i > 0 && lines[i - 1] == note(comment) ? i - 1 : i
            lines.removeSubrange(start...i)
            if start < lines.count, lines[start].isEmpty, start == 0 || lines[start - 1].isEmpty { lines.remove(at: start) }
        }
        return lines.joined(separator: "\n")
    }

    /// The config text with Fandeck's commented line added, separated from the rest by a blank line
    nonisolated static func adding(_ line: String, to old: String, atTop: Bool, comment: String = "#") -> String {
        let block = "\(note(comment))\n\(line)\n"
        if atTop { return block + "\n" + old }
        let gap = old.isEmpty ? "" : old.hasSuffix("\n") ? "\n" : "\n\n"
        return old + gap + block
    }

    func unlinkKitty() {
        edit(Self.kittyConf, note: "Restart kitty to get your own colors back.") { Self.removing(Self.kittyMarker, from: $0) }
    }

    func unlinkGhostty() {
        edit(Self.ghosttyConf, note: "Restart Ghostty to get your own colors back.") { Self.removing(Self.ghosttyMarker, from: $0) }
    }

    private func addToConfig(_ conf: URL, _ line: String, atTop: Bool) {
        edit(conf) { Self.adding(line, to: $0, atTop: atTop) }
    }

    /// Changes a config and keeps a backup of the old file
    func edit(_ conf: URL, note: String = "", _ change: (String) -> String) {
        let name = conf.lastPathComponent
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: conf.deletingLastPathComponent(), withIntermediateDirectories: true)
            var old = ""
            if fm.fileExists(atPath: conf.path) {
                old = try String(contentsOf: conf, encoding: .utf8)
                let backup = conf.appendingPathExtension("fandeck-backup")
                try? fm.removeItem(at: backup)
                // The file behind a link, not the link itself
                try fm.copyItem(at: conf.resolvingSymlinksInPath(), to: backup)
            }
            // Not atomic, so a dotfiles symlink stays a symlink
            try change(old).write(to: conf, atomically: false, encoding: .utf8)
            log = "Updated \(conf.tildePath)." + (old.isEmpty ? "" : " The old file is saved as \(name).fandeck-backup.")
                + (note.isEmpty ? "" : " \(note)")
        } catch {
            log = "Could not write \(name): \(error.localizedDescription)"
        }
        refresh()
    }

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log = "Login item: \(error.localizedDescription)"
        }
        loginStatus = SMAppService.mainApp.status
    }

    func installToApplications() {
        running = "apps"
        if !Installer.moveToApplications() {
            log = "Could not copy the app to /Applications"
            running = nil
        }
    }
}

struct SetupView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var setup = SetupModel()

    var body: some View {
        Form {
            Section {
                SetupRow(state: setup.hasPalette ? .ok : .missing, title: "Color palette",
                         detail: setup.hasPalette ? "~/.cache/wal/colors.json" : "Generate the first palette from the current wallpaper") {
                    actionButton(setup.hasPalette ? "Regenerate" : "Generate", id: "palette") { setup.generatePalette() }
                }
                SetupRow(state: .none, title: "Palette style", detail: themeDetail) {
                    Picker("Palette style", selection: $model.theme) {
                        ForEach(PaletteTheme.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .disabled(model.busy)
                }
            } header: {
                Text("Colors")
            } footer: {
                Text("The palette is saved in ~/.cache/wal, where other apps that support pywal can read it.").font(.caption).opacity(0.55)
            }

            Section("Integrations") {
                integration("kitty", found: setup.kittyFound, linked: setup.kittyLinked, connected: "kitty.conf includes the palette",
                            offer: "Adds an include line to the top of kitty.conf and keeps a backup",
                            connect: setup.linkKitty, disconnect: setup.unlinkKitty)
                integration("Ghostty", found: setup.ghosttyFound, linked: setup.ghosttyLinked, connected: "Ghostty config loads the palette",
                            offer: "Adds a config-file line to the Ghostty config and keeps a backup",
                            connect: setup.linkGhostty, disconnect: setup.unlinkGhostty)
                integration("btop", found: setup.btopFound, linked: setup.btopLinked, connected: "btop uses the fandeck theme",
                            offer: "Adds a theme, selects it in btop.conf and keeps a backup",
                            connect: setup.linkBtop, disconnect: setup.unlinkBtop)
                integration("Neovim", found: setup.nvimFound, linked: setup.nvimLinked, connected: "Neovim uses the fandeck color scheme",
                            offer: "Adds a color scheme, a line at the end of \(NvimColors.conf.lastPathComponent) and keeps a backup",
                            connect: setup.linkNvim, disconnect: setup.unlinkNvim)
                integration("VS Code", found: setup.codeFound, linked: setup.codeLinked, connected: "VS Code uses the Fandeck theme",
                            offer: "Installs a theme extension, selects it in settings.json and keeps a backup",
                            connect: setup.linkCode, disconnect: setup.unlinkCode)
                integration("lazygit", found: setup.lazygitFound, linked: setup.lazygitLinked, connected: "lazygit's config.yml has the palette's colors",
                            offer: "Adds a theme line to config.yml and keeps a backup",
                            connect: setup.linkLazygit, disconnect: setup.unlinkLazygit)
                SetupRow(state: .ok, title: "macOS accent color", detail: accentDetail) { EmptyView() }
            }

            TemplatesSection(setup: setup)

            Section("App") {
                SetupRow(state: setup.inApplications ? .ok : .missing, title: "Applications folder",
                         detail: setup.inApplications ? "/Applications/Fandeck.app"
                            : "Running from \(Bundle.main.bundleURL.tildePath)") {
                    if !setup.inApplications {
                        actionButton("Install & Relaunch", id: "apps") { setup.installToApplications() }
                    }
                }
                SetupRow(state: setup.loginStatus == .enabled ? .ok : .optional, title: "Open at login",
                         detail: loginDetail) {
                    if setup.loginStatus == .requiresApproval {
                        Button("Open Settings") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    Toggle("", isOn: Binding { setup.loginStatus == .enabled } set: { setup.setLogin($0) })
                        .labelsHidden().toggleStyle(.switch)
                }
                SetupRow(state: model.followSystem ? .ok : .optional, title: "Follow System Settings",
                         detail: "Re-match colors when the wallpaper is changed outside the app") {
                    Toggle("", isOn: $model.followSystem).labelsHidden().toggleStyle(.switch)
                }
                UpdateRow()
            }

            Section {
                shortcutRow("Shuffle wallpaper", "shuffle", $model.shuffleShortcut, standard: .shuffle)
                shortcutRow("Previous wallpaper", "previous", $model.previousShortcut, standard: .previous)
            } header: {
                Text("Keyboard shortcuts")
            } footer: {
                Text("These work from any app. Click one and press new keys to change it, or Esc to cancel.")
                    .font(.caption).opacity(0.55)
            }

            Section("Wallpaper folders") {
                FolderList()
            }

            if !setup.log.isEmpty {
                Section("Output") {
                    ScrollView {
                        Text(setup.log).font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(.horizontal, -20) // the grouped form adds its own side insets
        .onAppear { setup.refresh() }
    }

    private func integration(_ name: String, found: Bool, linked: Bool, connected: String, offer: String,
                             connect: @escaping () -> Void, disconnect: @escaping () -> Void) -> some View {
        SetupRow(state: linked ? .ok : found ? .missing : .optional, title: name, detail: linked ? connected : found ? offer : "\(name) not found") {
            if linked {
                actionButton("Disconnect", id: name, action: disconnect).help("Undoes the change in the config and keeps a backup")
            } else if found {
                actionButton("Connect", id: name, action: connect)
            }
        }
    }

    private var themeDetail: String {
        switch model.theme {
        case .auto: "Light colors for bright wallpapers, dark colors for the rest"
        case .system: "Follows light and dark mode of macOS, now \(model.systemIsDark ? "dark" : "light")"
        case .dark: "Dark backgrounds in kitty, Ghostty and this window"
        case .light: "Light backgrounds in kitty, Ghostty and this window"
        }
    }

    private var loginDetail: String {
        switch setup.loginStatus {
        case .enabled: "Starts in the menu bar when you log in"
        case .requiresApproval: "Approve it in System Settings › Login Items"
        default: setup.inApplications ? "Keeps the schedule and System Settings sync running" : "Install to Applications first"
        }
    }

    /// Reads the current accent so the row reports a real value
    private var accentDetail: String {
        let value = UserDefaults.standard.object(forKey: "AppleAccentColor") as? Int
        let name = value.flatMap { Accent.names[$0] } ?? "Multicolor"
        return "Currently \(name), the system color closest to the wallpaper"
    }

    private func shortcutRow(_ title: String, _ id: String, _ shortcut: Binding<Shortcut?>, standard: Shortcut) -> some View {
        let taken = model.takenShortcuts.contains(id)
        return SetupRow(state: shortcut.wrappedValue == nil ? .optional : taken ? .missing : .ok, title: title,
                        detail: shortcut.wrappedValue == nil ? "Off" : taken ? "Already used by macOS or another app, pick another" : "On") {
            ShortcutRecorder(shortcut: shortcut, standard: standard)
        }
    }

    private func actionButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if setup.running == id { ProgressView().controlSize(.small) } else { Text(title) }
        }
        .disabled(setup.running != nil)
    }
}

enum SetupState { case ok, missing, optional, none }

struct SetupRow<Trailing: View>: View {
    @EnvironmentObject var model: AppModel
    var state: SetupState
    var title: String
    var detail: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        LabeledContent {
            HStack { trailing() }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle()
                    .fill(state == .ok ? Color.green : state == .missing ? Color.orange : state == .none ? Color.clear : model.fg.opacity(0.25))
                    .frame(width: 8, height: 8)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).opacity(0.55).lineLimit(2).truncationMode(.middle)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct FolderList: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(model.folders.enumerated()), id: \.element) { i, folder in
                HStack(spacing: 8) {
                    Image(systemName: "folder").opacity(0.7)
                    Text(folder.tildePath).lineLimit(1).truncationMode(.middle)
                    if i == 0 { Text("Primary").font(.caption).opacity(0.5) }
                    Spacer()
                    if i > 0 {
                        Button("Make Primary") { model.folders.move(fromOffsets: [i], toOffset: 0) }
                            .buttonStyle(.borderless).font(.caption)
                    }
                    Button { NSWorkspace.shared.open(folder) } label: { Image(systemName: "arrow.up.forward.app") }
                        .buttonStyle(.borderless).help("Show in Finder")
                    Button { model.folders.remove(at: i) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help("Remove from the list. The files stay on disk.")
                }
            }
            if model.folders.isEmpty { Text("No folders.").opacity(0.6) }
            HStack {
                Button { model.chooseFolders() } label: { Label("Add Folder…", systemImage: "plus") }
                Spacer()
            }
            Text("Subfolders are scanned too. Imported images and collages are saved to the primary folder.")
                .font(.caption).opacity(0.55)
        }
    }
}
