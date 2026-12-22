import Foundation

enum GallerySort: String, CaseIterable, Identifiable {
    case newest = "Newest", name = "Name"

    var id: Self { self }
}

enum Gallery {
    /// The images the gallery shows. `wallpapers` comes newest first from the folder scan.
    static func visible(_ wallpapers: [URL], query: String, favorites: Set<String>, favoritesOnly: Bool, sort: GallerySort) -> [URL] {
        // Every word has to appear somewhere in the name, in any order
        let words = query.split(whereSeparator: \.isWhitespace)
        let found = wallpapers.filter { url in
            let name = url.lastPathComponent
            return (!favoritesOnly || favorites.contains(url.standardizedFileURL.path))
                && words.allSatisfy { name.localizedStandardContains($0) }
        }
        guard sort == .name else { return found }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}

extension AppModel {
    func isFavorite(_ url: URL) -> Bool { favorites.contains(url.standardizedFileURL.path) }

    func toggleFavorite(_ url: URL) {
        let path = url.standardizedFileURL.path
        if favorites.remove(path) == nil { favorites.insert(path) }
    }

    /// What shuffle picks from: the favorites when asked to and there are at least two, otherwise every image
    var shufflePool: [URL] {
        guard shuffleFavorites else { return wallpapers }
        let chosen = wallpapers.filter(isFavorite)
        return chosen.count > 1 ? chosen : wallpapers
    }
}
