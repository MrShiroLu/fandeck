import SwiftUI

/// The accent color picked by hand for an image. Without one, Fandeck takes the most vivid color of the palette.
enum AccentChoice {
    static let defaultsKey = "accentChoices"

    /// Colors by image path. The color is kept rather than its place, because a light palette orders them differently.
    static var all: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    private static func key(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }

    static func saved(for path: String) -> String? { all[key(path)] }

    static func save(_ hex: String?, for path: String) { all[key(path)] = hex }

    /// The palette color used as accent, 1 to 6: the one closest to the choice, or the most vivid one
    static func index(in hexes: [String], choice: String?) -> Int {
        if let choice = choice.flatMap(Lab.init(hex:)) {
            func distance(_ i: Int) -> Double { Lab(hex: hexes[i])?.distance(choice) ?? .infinity }
            return (1...6).min { distance($0) < distance($1) }!
        }
        func vividness(_ i: Int) -> CGFloat { Color(hex: hexes[i])?.vividness ?? 0 }
        return (1...6).max { vividness($0) < vividness($1) }!
    }
}

extension AppModel {
    /// Uses one of the palette's colors as accent for the current image, nil to let Fandeck pick. The rest of the palette stays.
    func chooseAccent(_ index: Int?) {
        guard !busy, var palette, let wallpaper = palette.wallpaper else { return }
        palette.chosenAccent = index.map { palette.hexes[$0] }
        AccentChoice.save(palette.chosenAccent, for: wallpaper)
        self.palette = palette
        busy = true
        let chosen = palette, color = palette.accent, accent = Accent.nearest(to: color)
        Task {
            do {
                try await Task.detached {
                    // The text cursor has the accent color
                    try PaletteFiles.write(chosen.hexes, wallpaper: wallpaper, to: walCache)
                    Engine.reloadTerminals()
                    Templates.write(chosen)
                    try Accent.apply(accent, highlight: color)
                }.value
                status = "Accent: \(Accent.names[accent] ?? "")"
            } catch {
                status = "Error: \(error.localizedDescription)"
            }
            busy = false
        }
    }
}

/// The six palette colors as dots; the ring marks the accent in use
struct AccentPicker: View {
    @EnvironmentObject var model: AppModel
    let palette: Palette

    var body: some View {
        HStack(spacing: 8) {
            Text("Accent").font(.caption).opacity(0.5)
            ForEach(1...6, id: \.self) { i in
                let used = i == palette.accentIndex
                let name = Accent.names[Accent.nearest(to: palette.colors[i])] ?? ""
                Button { model.chooseAccent(i) } label: {
                    Circle().fill(palette.colors[i])
                        .frame(width: 14, height: 14)
                        .padding(3)
                        .overlay(Circle().strokeBorder(used ? model.fg : .clear, lineWidth: 1.5))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Use as accent for this image, \(name) in macOS")
                .accessibilityLabel("Accent \(name), \(palette.hexes[i])")
                .accessibilityAddTraits(used ? .isSelected : [])
            }
            if palette.chosenAccent != nil {
                Button("Auto") { model.chooseAccent(nil) }
                    .controlSize(.small).help("Let Fandeck pick the accent again")
            }
        }
        .frame(height: 20)
    }
}
