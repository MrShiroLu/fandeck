import SwiftUI

/// Light and dark mode of macOS: the System palette style follows it, and each mode can have its own wallpaper
enum Appearance {
    /// Read from the setting itself, because Fandeck's own window takes the look of the palette
    static var isDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    enum Step: Equatable { case nothing, recolor, apply(URL) }

    /// What to do when the mode is `dark` and was `last` before. Only a change does something, so a wallpaper
    /// chosen later by hand, by the shuffle or by the schedule stays until the next change.
    static func step(from last: Bool?, to dark: Bool, image: URL?, current: URL?, theme: PaletteTheme) -> Step {
        guard let last, last != dark else { return .nothing }
        if let image, image.standardizedFileURL != current?.standardizedFileURL { return .apply(image) }
        return theme == .system ? .recolor : .nothing
    }
}

/// The wallpapers for light and dark mode
struct ModeWallpapers: Codable, Equatable {
    var enabled = false
    var light: String?
    var dark: String?

    subscript(dark isDark: Bool) -> String? {
        get { isDark ? dark : light }
        set { if isDark { dark = newValue } else { light = newValue } }
    }

    static func load() -> ModeWallpapers {
        UserDefaults.standard.data(forKey: "modeWallpapers").flatMap { try? JSONDecoder().decode(ModeWallpapers.self, from: $0) } ?? ModeWallpapers()
    }

    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "modeWallpapers") }
}

extension AppModel {
    /// The palette style as it is right now, never .system
    var currentTheme: PaletteTheme { theme.resolved(dark: systemIsDark) }

    func watchAppearance() {
        DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { _ in
            Task { @MainActor in
                // The setting can arrive a moment after the notification
                try? await Task.sleep(for: .milliseconds(300))
                AppModel.shared.checkAppearance()
            }
        }
    }

    /// Runs on the notification and with the timer, which catches changes made while Fandeck was busy or not running
    func checkAppearance() {
        guard !busy else { return }
        let dark = Appearance.isDark
        if systemIsDark != dark { systemIsDark = dark }
        let last = UserDefaults.standard.object(forKey: "lastAppearanceDark") as? Bool
        guard last != dark else { return }
        UserDefaults.standard.set(dark, forKey: "lastAppearanceDark")
        switch Appearance.step(from: last, to: dark, image: modeImage(dark: dark), current: Self.mainWallpaper, theme: theme) {
        case .nothing: break
        case .recolor: refreshColors()
        case .apply(let url): apply(url)
        }
    }

    /// The wallpaper to use in a mode, nil when it is off, not chosen or gone
    private func modeImage(dark: Bool) -> URL? {
        guard modeWallpapers.enabled, let path = modeWallpapers[dark: dark] else { return nil }
        guard FileManager.default.fileExists(atPath: path) else {
            status = "\(dark ? "Dark" : "Light") mode: \(URL(fileURLWithPath: path).lastPathComponent) not found"
            return nil
        }
        return URL(fileURLWithPath: path)
    }

    /// Shows a new choice for the current mode right away
    func applyModeImage() {
        guard !busy else {
            // Another change is under way; try again when it is done
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                applyModeImage()
            }
            return
        }
        if let url = modeImage(dark: Appearance.isDark), url.standardizedFileURL != Self.mainWallpaper?.standardizedFileURL { apply(url) }
    }
}

// MARK: - Views

struct ModeRow: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "circle.lefthalf.filled").font(.title3).frame(width: 96).opacity(0.7)
            VStack(alignment: .leading, spacing: 4) {
                Text("Light and dark mode")
                Text("Changes the wallpaper when macOS switches between them.").font(.caption).opacity(0.55)
            }
            Spacer()
            ModeImage(title: "Light", dark: false)
            ModeImage(title: "Dark", dark: true)
            Toggle("", isOn: $model.modeWallpapers.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                .disabled(model.modeWallpapers.light == nil && model.modeWallpapers.dark == nil)
                .accessibilityLabel("Light and dark mode wallpapers")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(model.fg.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// One mode's image; click to choose it
struct ModeImage: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let dark: Bool
    @State private var picking = false

    var body: some View {
        let path = model.modeWallpapers[dark: dark]
        HStack(spacing: 8) {
            Text(title).font(.callout).opacity(0.6)
            Button { picking = true } label: {
                Group {
                    if let path {
                        Thumbnail(url: URL(fileURLWithPath: path)).id(path)
                    } else {
                        RoundedRectangle(cornerRadius: 6).strokeBorder(model.fg.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .overlay(Image(systemName: "plus").opacity(0.6))
                    }
                }
                .frame(width: 72, height: 45)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Choose an image")
            .accessibilityLabel("\(title) mode image")
            .contextMenu {
                if path != nil { Button("Remove") { choose(nil) } }
            }
            .popover(isPresented: $picking) {
                WallpaperPicker { url in
                    picking = false
                    do {
                        choose(try model.importIfNeeded(url).path)
                    } catch {
                        model.status = "Error: \(error.localizedDescription)"
                    }
                }
                .environmentObject(model)
            }
        }
    }

    private func choose(_ path: String?) {
        var modes = model.modeWallpapers
        // The first image turns the feature on, removing the last one turns it off
        if path != nil && modes.light == nil && modes.dark == nil { modes.enabled = true }
        modes[dark: dark] = path
        if modes.light == nil && modes.dark == nil { modes.enabled = false }
        model.modeWallpapers = modes
    }
}
