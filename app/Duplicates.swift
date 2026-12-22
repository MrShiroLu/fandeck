import CryptoKit
import Foundation

/// Finds copies of the same image, so the gallery shows each one once. The files themselves are left alone.
enum Duplicates {
    /// Checksums by path, size and date, so a rescan only reads files that are new or changed
    private static var checksums: [String: String] = [:]
    private static let lock = NSLock()

    /// `urls` without further copies, in the same order. `preferred` paths, such as favorites, stay before other copies;
    /// after that the copy closest to the top folder does.
    static func removed(from urls: [URL], preferred: Set<String>) -> [URL] {
        let sizes = urls.map { (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }
        // Copies have the same size, so most files don't have to be read
        let groups = Dictionary(grouping: urls.indices.filter { sizes[$0] != nil }) { sizes[$0]! }.values.filter { $0.count > 1 }
        let candidates = groups.flatMap { $0 }
        var sums = [String?](repeating: nil, count: candidates.count)
        sums.withUnsafeMutableBufferPointer { buffer in
            let out = UncheckedBuffer(buffer)
            DispatchQueue.concurrentPerform(iterations: candidates.count) { out.buffer[$0] = checksum(urls[candidates[$0]], size: sizes[candidates[$0]]!) }
        }
        func rank(_ i: Int) -> (Int, Int, Int) {
            (preferred.contains(urls[i].standardizedFileURL.path) ? 0 : 1, urls[i].pathComponents.count, i)
        }
        var hidden = Set<Int>()
        // A file that can't be read has no checksum and stays
        for (sum, copies) in Dictionary(grouping: candidates.indices, by: { sums[$0] }) where sum != nil && copies.count > 1 {
            let copies = copies.map { candidates[$0] }
            let kept = copies.min { rank($0) < rank($1) }
            hidden.formUnion(copies.filter { $0 != kept })
        }
        return urls.indices.filter { !hidden.contains($0) }.map { urls[$0] }
    }

    private struct UncheckedBuffer: @unchecked Sendable {
        let buffer: UnsafeMutableBufferPointer<String?>
        init(_ buffer: UnsafeMutableBufferPointer<String?>) { self.buffer = buffer }
    }

    private static func checksum(_ url: URL, size: Int) -> String? {
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let key = "\(url.path)|\(size)|\(date?.timeIntervalSince1970 ?? 0)"
        if let known = lock.withLock({ checksums[key] }) { return known }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let sum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        lock.withLock { checksums[key] = sum }
        return sum
    }
}
