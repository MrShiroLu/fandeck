import CoreGraphics
import Foundation

/// A color in OKLab, where equal distances look about equally different
struct Lab: Equatable {
    var l: Double, a: Double, b: Double

    var chroma: Double { (a * a + b * b).squareRoot() }
    var hue: Double { atan2(b, a) * 180 / .pi }

    func distance(_ o: Lab) -> Double { ((l - o.l) * (l - o.l) + (a - o.a) * (a - o.a) + (b - o.b) * (b - o.b)).squareRoot() }

    func with(l: Double, maxChroma: Double = .infinity) -> Lab {
        let k = chroma > maxChroma ? maxChroma / chroma : 1
        return Lab(l: l, a: a * k, b: b * k)
    }

    init(l: Double, a: Double, b: Double) { (self.l, self.a, self.b) = (l, a, b) }

    /// From sRGB components between 0 and 1
    init(r: Double, g: Double, b: Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (r, g, b) = (linear(r), linear(g), linear(b))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        self.init(l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    init?(hex: String) {
        let h = hex.hasPrefix("#") ? hex.dropFirst() : hex[...]
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(r: Double(v >> 16) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    /// Linear sRGB, outside 0...1 when the screen can't show the color
    private var linear: [Double] {
        let l3 = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m3 = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s3 = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
                -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
                -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3]
    }

    /// The closest color sRGB has with the same lightness and hue
    private var displayable: [Double] {
        var c = self
        for _ in 0..<40 where c.linear.contains(where: { $0 < -0.0005 || $0 > 1.0005 }) { c = c.with(l: l, maxChroma: c.chroma * 0.92) }
        return c.linear.map { min(1, max(0, $0)) }
    }

    var hex: String {
        "#" + displayable.map { c in
            let v = c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
            return String(format: "%02X", Int((v * 255).rounded()))
        }.joined()
    }

    /// WCAG relative luminance
    var luminance: Double { zip(displayable, [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + $1.0 * $1.1 } }

    func contrast(_ o: Lab) -> Double {
        let (x, y) = (luminance + 0.05, o.luminance + 0.05)
        return max(x, y) / min(x, y)
    }
}

/// Fandeck's own palette: the main colors of the image, adjusted until they read well as terminal text
enum PaletteBuilder {
    /// Lowest contrast between a text color and the background
    static let minContrast = 4.5

    struct Swatch { var color: Lab; var share: Double }

    /// 16 hex colors: 0 is the background, 7 the foreground, 1-6 come from the image
    static func hexes(from image: CGImage, light: Bool) -> [String]? {
        let found = swatches(of: image)
        return found.isEmpty ? nil : hexes(from: found, light: light)
    }

    static func hexes(from swatches: [Swatch], light: Bool) -> [String] {
        let byLightness = swatches.sorted { $0.color.l < $1.color.l }
        let dark = byLightness.first!.color, bright = byLightness.last!.color
        let background = light ? bright.with(l: 0.955, maxChroma: 0.018) : dark.with(l: min(0.24, max(0.17, dark.l)), maxChroma: 0.035)
        let foreground = light ? dark.with(l: 0.3, maxChroma: 0.03) : bright.with(l: 0.88, maxChroma: 0.025)
        let muted = background.with(l: light ? 0.62 : 0.52)

        var colors: [Lab] = []
        for color in pick(6, from: swatches) { colors.append(readable(color, on: background, light: light, apartFrom: colors)) }
        // An image with few colors: fill up with other shades of the ones it has
        let base = colors
        while colors.count < 6 { colors.append(readable(base[colors.count % base.count], on: background, light: light, apartFrom: colors)) }

        let accents = terminalOrder(colors).map(\.hex)
        return [background.hex] + accents + [foreground.hex, muted.hex] + accents + [foreground.hex]
    }

    /// Mean lightness, for the auto palette style
    static func isBright(_ image: CGImage) -> Bool {
        guard let pixels = pixels(of: image, side: 64) else { return false }
        var sum = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            sum += 0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])
        }
        return sum / Double(pixels.count / 4) / 255 > 0.5
    }

    /// The image's main colors by k-means. Nothing here is random: the same image always gives the same palette.
    static func swatches(of image: CGImage, count: Int = 14) -> [Swatch] {
        guard let pixels = pixels(of: image, side: 128) else { return [] }
        // Group similar pixels first, so the clustering runs over a few hundred colors and not every pixel
        var bins: [Int: (r: Int, g: Int, b: Int, n: Int)] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let (r, g, b) = (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
            var bin = bins[(r >> 3) << 10 | (g >> 3) << 5 | b >> 3] ?? (0, 0, 0, 0)
            bin = (bin.r + r, bin.g + g, bin.b + b, bin.n + 1)
            bins[(r >> 3) << 10 | (g >> 3) << 5 | b >> 3] = bin
        }
        let points = bins.sorted { $0.key < $1.key }.map { _, v in
            let n = Double(v.n) * 255
            return (color: Lab(r: Double(v.r) / n, g: Double(v.g) / n, b: Double(v.b) / n), weight: Double(v.n))
        }
        // Start from common colors that are far apart
        var centers = [points.max { $0.weight < $1.weight }!.color]
        while centers.count < min(count, points.count) {
            func score(_ p: (color: Lab, weight: Double)) -> Double {
                let d = centers.map { $0.distance(p.color) }.min()!
                return d * d * p.weight.squareRoot()
            }
            let next = points.max { score($0) < score($1) }!
            guard score(next) > 0.0001 else { break }
            centers.append(next.color)
        }
        var weights = [Double]()
        for _ in 0..<12 {
            var sums = centers.map { _ in (l: 0.0, a: 0.0, b: 0.0, w: 0.0) }
            for p in points {
                let i = centers.indices.min { centers[$0].distance(p.color) < centers[$1].distance(p.color) }!
                sums[i] = (sums[i].l + p.color.l * p.weight, sums[i].a + p.color.a * p.weight, sums[i].b + p.color.b * p.weight, sums[i].w + p.weight)
            }
            for (i, s) in sums.enumerated() where s.w > 0 { centers[i] = Lab(l: s.l / s.w, a: s.a / s.w, b: s.b / s.w) }
            weights = sums.map(\.w)
        }
        let total = weights.reduce(0, +)
        return zip(centers, weights).filter { $1 > 0 }.map { Swatch(color: $0, share: $1 / total) }
    }

    /// Prefers vivid and common colors, and different ones over more of the same
    private static func pick(_ n: Int, from swatches: [Swatch]) -> [Lab] {
        var left = swatches, picked: [Lab] = []
        while picked.count < n, !left.isEmpty {
            func score(_ s: Swatch) -> Double {
                let apart = picked.map { $0.distance(s.color) }.min() ?? 1
                return pow(s.share, 0.35) * (0.015 + s.color.chroma) * min(1, apart / 0.15)
            }
            let i = left.indices.max { score(left[$0]) < score(left[$1]) }!
            picked.append(left.remove(at: i).color)
        }
        return picked
    }

    /// Moves the lightness away from the background until the color is readable and differs from the ones before it
    private static func readable(_ color: Lab, on background: Lab, light: Bool, apartFrom others: [Lab]) -> Lab {
        let step = light ? -0.01 : 0.01, limit = light ? 0.2 : 0.93
        var c = color.with(l: light ? min(color.l, 0.7) : max(color.l, 0.4))
        while c.contrast(background) < minContrast, (limit - c.l) * step > 0 { c.l += step }
        func apart(_ c: Lab) -> Double { others.map { $0.distance(c) }.min() ?? 1 }
        if apart(c) >= 0.045 { return c }
        // Too close to an earlier color: take the readable shade that is farthest from all of them
        let shades = stride(from: light ? 0.7 : 0.4, through: limit, by: step).map { color.with(l: $0) }
        return shades.filter { $0.contrast(background) >= minContrast }.max { apart($0) < apart($1) } ?? c
    }

    /// Terminals use 1-6 as red, green, yellow, blue, magenta and cyan: put each color where its hue fits best
    private static func terminalOrder(_ colors: [Lab]) -> [Lab] {
        let hues = [29.0, 142, 110, 264, 328, 195]
        func cost(_ c: Lab, _ slot: Int) -> Double {
            let d = abs(c.hue - hues[slot]).truncatingRemainder(dividingBy: 360)
            return min(d, 360 - d) * c.chroma
        }
        var best: (cost: Double, order: [Int]) = (.infinity, Array(colors.indices))
        func search(_ order: [Int], _ sum: Double) {
            guard sum < best.cost else { return }
            if order.count == colors.count { best = (sum, order); return }
            for i in colors.indices where !order.contains(i) { search(order + [i], sum + cost(colors[i], order.count)) }
        }
        search([], 0)
        return best.order.map { colors[$0] }
    }

    private static func pixels(of image: CGImage, side: Int) -> [UInt8]? {
        var data = [UInt8](repeating: 0, count: side * side * 4)
        let ok = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? data : nil
    }
}
