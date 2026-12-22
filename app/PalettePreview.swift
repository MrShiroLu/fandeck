import SwiftUI

/// The colors an image would give, worked out before it is applied
enum PalettePreview {
    private static let memory = NSCache<NSString, NSArray>()

    /// An edited image or another palette style gets new colors
    private static func key(_ url: URL, _ theme: PaletteTheme) -> NSString {
        "\(url.path)|\(ImageLoader.version(url))|\(theme.rawValue)" as NSString
    }

    static func cached(_ url: URL, theme: PaletteTheme) -> [String]? {
        memory.object(forKey: key(url, theme)) as? [String]
    }

    /// Decodes the image, so keep it off the main thread. nil when the image can't be read.
    static func hexes(_ url: URL, theme: PaletteTheme) -> [String]? {
        let key = key(url, theme)
        if let hit = memory.object(forKey: key) as? [String] { return hit }
        guard let hexes = try? Engine.colors(of: url, theme: theme).hexes else { return nil }
        memory.setObject(hexes as NSArray, forKey: key)
        return hexes
    }
}

extension AppModel {
    /// The colors follow the main display, so an image for an extra one doesn't change them
    var choosingChangesColors: Bool {
        guard let target = targetDisplay, let index = displays.firstIndex(where: { $0.id == target }) else { return true }
        return index == 0
    }
}

/// Background, the six colors and the text color, in the order of the palette strip. A dot marks the accent.
struct PalettePreviewStrip: View {
    let url: URL
    let theme: PaletteTheme
    @State private var hexes: [String]?

    init(url: URL, theme: PaletteTheme) {
        self.url = url
        self.theme = theme
        _hexes = State(initialValue: PalettePreview.cached(url, theme: theme))
    }

    var body: some View {
        HStack(spacing: 0) {
            let accent = hexes.map { AccentChoice.index(in: $0, choice: AccentChoice.saved(for: url.path)) }
            ForEach(Array((hexes ?? []).prefix(8).enumerated()), id: \.offset) { i, hex in
                Rectangle().fill(Color(hex: hex) ?? .clear)
                    .overlay {
                        if i == accent { Circle().fill((Lab(hex: hex)?.l ?? 0) > 0.6 ? .black : .white).frame(width: 5, height: 5) }
                    }
            }
        }
        .frame(height: 16)
        .opacity(hexes == nil ? 0 : 1)
        .animation(.easeOut(duration: 0.12), value: hexes)
        .accessibilityHidden(true)
        .task(id: theme) {
            if let hit = PalettePreview.cached(url, theme: theme) {
                hexes = hit
                return
            }
            // Moving the pointer across the gallery shouldn't decode every image on the way
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let (url, theme) = (url, theme)
            let found = await Task.detached(priority: .userInitiated) { PalettePreview.hexes(url, theme: theme) }.value
            if !Task.isCancelled { hexes = found }
        }
    }
}
