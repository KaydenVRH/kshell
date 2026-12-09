import AppKit
import ImageIO

/// A colour in OKLab — a space where equal steps look equally different — and
/// its polar form, OKLCH: lightness, chroma (how colourful) and hue.
struct OKLab: Equatable {
    var L: Double
    var a: Double
    var b: Double

    var chroma: Double { (a * a + b * b).squareRoot() }
    /// Degrees, 0..<360.
    var hue: Double {
        let h = atan2(b, a) * 180 / .pi
        return h < 0 ? h + 360 : h
    }

    init(L: Double, a: Double, b: Double) {
        self.L = L
        self.a = a
        self.b = b
    }

    init(L: Double, C: Double, h: Double) {
        let r = h * .pi / 180
        self.init(L: L, a: C * cos(r), b: C * sin(r))
    }

    /// From 8-bit sRGB.
    init(r: UInt8, g: UInt8, b: UInt8) {
        self.init(linear: (OKLab.linear(Double(r) / 255), OKLab.linear(Double(g) / 255), OKLab.linear(Double(b) / 255)))
    }

    init(linear c: (Double, Double, Double)) {
        let l = cbrt(0.4122214708 * c.0 + 0.5363325363 * c.1 + 0.0514459929 * c.2)
        let m = cbrt(0.2119034982 * c.0 + 0.6806995451 * c.1 + 0.1073969566 * c.2)
        let s = cbrt(0.0883024619 * c.0 + 0.2817188376 * c.1 + 0.6299787005 * c.2)
        self.init(L: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    /// Linear sRGB; outside 0...1 when the colour is out of gamut.
    var linearRGB: (Double, Double, Double) {
        let l = pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
        return (4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    var inGamut: Bool {
        let c = linearRGB
        let ok: (Double) -> Bool = { $0 >= -0.0005 && $0 <= 1.0005 }
        return ok(c.0) && ok(c.1) && ok(c.2)
    }

    /// The same lightness and hue, with chroma pulled in until a screen can
    /// show it.
    var clipped: OKLab {
        guard !inGamut else { return self }
        var low = 0.0, high = chroma
        let h = hue
        for _ in 0..<24 {
            let mid = (low + high) / 2
            if OKLab(L: L, C: mid, h: h).inGamut { low = mid } else { high = mid }
        }
        return OKLab(L: L, C: low, h: h)
    }

    /// `#rrggbb`, lower case.
    var hex: String {
        let c = clipped.linearRGB
        func byte(_ v: Double) -> Int { Int((OKLab.gamma(min(max(v, 0), 1)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(c.0), byte(c.1), byte(c.2))
    }

    init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count >= 6, let value = UInt32(digits.prefix(6), radix: 16) else { return nil }
        self.init(r: UInt8(value >> 16 & 0xff), g: UInt8(value >> 8 & 0xff), b: UInt8(value & 0xff))
    }

    func distance(_ other: OKLab) -> Double {
        let dL = L - other.L, da = a - other.a, db = b - other.b
        return (dL * dL + da * da + db * db).squareRoot()
    }

    static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    static func gamma(_ c: Double) -> Double { c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055 }

    /// The signed way round from `from` to `to`, -180...180.
    static func hueStep(from: Double, to: Double) -> Double {
        var d = (to - from).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }
}

/// A whole colour scheme drawn out of one picture: the ground, the text, three
/// colours of its own for anything that moves, the syntax and the terminal's
/// sixteen. The same table `scripts/calm-themes.py` builds Dusk, Paper and
/// Moss from, so the same templates dress it.
public struct WallpaperPalette: Codable, Equatable {
    public var light: Bool
    public var bg, bgDark, bgLight, selection: String
    public var text, dim, comment, doc: String
    public var accent, highlight, mid: String
    public var type, typeB, keyword, function, string, stringB, number, numberB: String
    public var kind, property, label, boolean, escape, `operator`, punct, delim, special: String
    public var error, errorB: String
    /// The terminal's sixteen, black first.
    public var ansi: [String]

    enum CodingKeys: String, CodingKey {
        case light, bg, bgDark = "bg_dark", bgLight = "bg_light", selection
        case text, dim, comment, doc, accent, highlight, mid
        case type, typeB = "type_b", keyword, function = "func", string, stringB = "string_b"
        case number, numberB = "number_b", kind, property, label, boolean, escape, `operator`, punct, delim
        case special, error, errorB = "error_b", ansi
    }

    /// kshell's own `[theme]` background: the ground, a little see-through.
    public var glass: String { bg + (light ? "d9" : "aa") }
}

/// Reads a picture's colours and builds a scheme from them.
public enum WallpaperColours {
    /// One group of like pixels: where it sits and how much of the picture it is.
    struct Cluster {
        var colour: OKLab
        var weight: Double
    }

    /// The palette for the picture at `url`, or nil when it can't be read.
    public static func palette(for url: URL) -> WallpaperPalette? {
        guard let pixels = pixels(of: url), !pixels.isEmpty else { return nil }
        return palette(from: pixels)
    }

    public static func palette(for image: CGImage) -> WallpaperPalette? {
        let pixels = pixels(of: image)
        return pixels.isEmpty ? nil : palette(from: pixels)
    }

    // MARK: - reading the picture

    /// The picture shrunk to about 96 pixels across, as OKLab.
    static func pixels(of url: URL) -> [OKLab]? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 96,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return pixels(of: image)
    }

    static func pixels(of image: CGImage) -> [OKLab] {
        let scale = min(1, 96 / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var out: [OKLab] = []
        out.reserveCapacity(width * height)
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i + 3] > 200 {
            out.append(OKLab(r: bytes[i], g: bytes[i + 1], b: bytes[i + 2]))
        }
        return out
    }

    // MARK: - grouping

    /// k-means in OKLab, seeded the same way every time so one picture always
    /// gives one palette.
    static func clusters(of pixels: [OKLab], k: Int = 9) -> [Cluster] {
        var rng = SplitMix(seed: 0x5eed)
        var centres: [OKLab] = [pixels[pixels.count / 2]]
        // k-means++: each next centre far from the ones already picked
        var nearest = pixels.map { $0.distance(centres[0]) }
        while centres.count < min(k, pixels.count) {
            let total = nearest.reduce(0) { $0 + $1 * $1 }
            guard total > 0 else { break }
            var pick = rng.unit() * total
            var chosen = pixels.count - 1
            for (i, d) in nearest.enumerated() {
                pick -= d * d
                if pick <= 0 { chosen = i; break }
            }
            centres.append(pixels[chosen])
            for i in pixels.indices { nearest[i] = min(nearest[i], pixels[i].distance(centres[centres.count - 1])) }
        }

        var assignment = [Int](repeating: 0, count: pixels.count)
        for _ in 0..<14 {
            var sums = [(Double, Double, Double, Double)](repeating: (0, 0, 0, 0), count: centres.count)
            for (i, p) in pixels.enumerated() {
                var best = 0, bestD = Double.infinity
                for (j, c) in centres.enumerated() {
                    let d = p.distance(c)
                    if d < bestD { bestD = d; best = j }
                }
                assignment[i] = best
                sums[best].0 += p.L; sums[best].1 += p.a; sums[best].2 += p.b; sums[best].3 += 1
            }
            for j in centres.indices where sums[j].3 > 0 {
                centres[j] = OKLab(L: sums[j].0 / sums[j].3, a: sums[j].1 / sums[j].3, b: sums[j].2 / sums[j].3)
            }
        }
        var counts = [Double](repeating: 0, count: centres.count)
        for j in assignment { counts[j] += 1 }
        let n = Double(pixels.count)
        var out = zip(centres, counts).filter { $0.1 > 0 }.map { Cluster(colour: $0.0, weight: $0.1 / n) }
        // fold together groups that look the same
        var merged: [Cluster] = []
        out.sort { $0.weight > $1.weight }
        for c in out {
            if let i = merged.firstIndex(where: { $0.colour.distance(c.colour) < 0.035 }) {
                let w = merged[i].weight + c.weight
                let m = merged[i].colour, o = c.colour
                merged[i] = Cluster(colour: OKLab(L: (m.L * merged[i].weight + o.L * c.weight) / w,
                                                  a: (m.a * merged[i].weight + o.a * c.weight) / w,
                                                  b: (m.b * merged[i].weight + o.b * c.weight) / w), weight: w)
            } else {
                merged.append(c)
            }
        }
        return merged
    }

    // MARK: - the scheme

    static func palette(from pixels: [OKLab]) -> WallpaperPalette {
        let groups = clusters(of: pixels)
        let meanL = pixels.reduce(0) { $0 + $1.L } / Double(pixels.count)
        let light = meanL > 0.72

        // What catches the eye: colourful, a fair share of the picture, and
        // neither black nor blown out.
        func vividness(_ c: Cluster) -> Double {
            let L = c.colour.L
            let lit = max(0.08, 1 - pow(abs(L - 0.66) / 0.42, 2))
            return pow(c.colour.chroma, 1.4) * pow(c.weight, 0.42) * lit
        }
        // Photographs are mostly muted, and grouping the whole picture
        // averages a lake's teal or a sign's neon into grey. So the most
        // colourful fifth is grouped on its own too, each group weighed by
        // its share of the whole picture.
        let chromas = pixels.map(\.chroma).sorted()
        let cut = max(0.03, chromas[min(chromas.count - 1, Int(Double(chromas.count) * 0.8))])
        let vivid = pixels.filter { $0.chroma >= cut }
        let share = Double(vivid.count) / Double(pixels.count)
        let vividGroups = vivid.count >= 24
            ? clusters(of: vivid, k: 6).map { Cluster(colour: $0.colour, weight: $0.weight * share) } : []
        let colourful = (vividGroups + groups).filter { $0.colour.chroma >= 0.03 }.sorted { vividness($0) > vividness($1) }

        // the ground's hue: the largest group in the darker half, else the largest
        let darker = groups.filter { $0.colour.L < 0.6 }.max { $0.weight < $1.weight }
        let groundGroup = darker ?? groups.max { $0.weight < $1.weight }!
        let first = colourful.first

        var accentHue = first?.colour.hue ?? (groundGroup.colour.chroma > 0.015 ? groundGroup.colour.hue : 255)
        let accentChroma = first.map { min(max($0.colour.chroma, 0.09), 0.16) } ?? 0.035
        let groundHue = groundGroup.colour.chroma > 0.012 ? groundGroup.colour.hue : accentHue
        let groundChroma = min(max(groundGroup.colour.chroma * 0.55, 0.012), 0.042)
        if first == nil { accentHue = groundHue }

        // two more of the picture's own colours, each a clear step round from
        // the ones already taken; turned round from the accent when it has none
        func pick(awayFrom hues: [Double], by gap: Double, turn: Double) -> (hue: Double, chroma: Double) {
            let best = colourful.first { c in
                hues.allSatisfy { abs(OKLab.hueStep(from: $0, to: c.colour.hue)) >= gap }
                    && vividness(c) >= 0.18 * (first.map(vividness) ?? 0)
            }
            if let best { return (best.colour.hue, min(max(best.colour.chroma, 0.08), 0.16)) }
            return ((accentHue + turn + 360).truncatingRemainder(dividingBy: 360), accentChroma * 0.9)
        }
        let second = pick(awayFrom: [accentHue], by: 40, turn: 48)
        let third = pick(awayFrom: [accentHue, second.hue], by: 32, turn: -42)

        // the terminal's colours: their usual hues, leaning to the picture's
        // nearest when it has one close by, else a touch toward the accent
        func harmonised(_ base: Double) -> Double {
            let near = colourful.filter { $0.colour.chroma >= 0.045 && abs(OKLab.hueStep(from: base, to: $0.colour.hue)) <= 32 }
                .max { $0.weight * $0.colour.chroma < $1.weight * $1.colour.chroma }
            if let near { return base + 0.65 * OKLab.hueStep(from: base, to: near.colour.hue) }
            let lean = OKLab.hueStep(from: base, to: accentHue)
            return base + (abs(lean) < 120 ? max(-14, min(14, lean * 0.15)) : 0)
        }
        let hues = (red: harmonised(27), green: harmonised(148), yellow: harmonised(92),
                    blue: harmonised(258), magenta: harmonised(322), cyan: harmonised(198))

        func c(_ L: Double, _ C: Double, _ h: Double) -> String { OKLab(L: L, C: C, h: h).hex }

        if !light {
            let accentL = min(max(first?.colour.L ?? 0.8, 0.74), 0.85)
            let ansiN = [hues.red, hues.green, hues.yellow, hues.blue, hues.magenta, hues.cyan].map { c(0.76, 0.12, $0) }
            let ansiB = [hues.red, hues.green, hues.yellow, hues.blue, hues.magenta, hues.cyan].map { c(0.85, 0.085, $0) }
            let ansi = [c(0.18, groundChroma, groundHue)] + ansiN + [c(0.86, 0.02, groundHue),
                        c(0.42, groundChroma * 0.9, groundHue)] + ansiB + [c(0.965, 0.012, groundHue)]
            return WallpaperPalette(
                light: false,
                bg: c(0.18, groundChroma, groundHue), bgDark: c(0.155, groundChroma * 0.9, groundHue),
                bgLight: c(0.225, groundChroma * 1.05, groundHue),
                selection: c(0.31, min(groundChroma + 0.025, 0.07), groundHue + 0.3 * OKLab.hueStep(from: groundHue, to: accentHue)),
                text: c(0.92, 0.022, groundHue), dim: c(0.64, 0.04, groundHue),
                comment: c(0.54, 0.034, groundHue), doc: c(0.66, 0.036, groundHue),
                accent: c(accentL, accentChroma, accentHue),
                highlight: c(0.8, second.chroma, second.hue), mid: c(0.77, third.chroma, third.hue),
                type: c(0.95, 0.02, accentHue), typeB: c(0.84, 0.038, accentHue),
                keyword: c(accentL, accentChroma, accentHue), function: c(0.8, second.chroma, second.hue),
                string: ansiN[1], stringB: ansiB[1], number: ansiN[2], numberB: ansiB[2],
                kind: ansiN[3], property: c(0.77, third.chroma, third.hue), label: ansiN[3],
                boolean: c(0.75, 0.12, hues.red + 12), escape: c(0.8, 0.1, 62),
                operator: c(0.76, 0.026, groundHue), punct: c(0.68, 0.03, groundHue), delim: c(0.54, 0.034, groundHue),
                special: c(0.75, 0.12, 352), error: c(0.71, 0.15, hues.red), errorB: c(0.8, 0.11, hues.red),
                ansi: ansi
            )
        }

        let accentL = min(max((first?.colour.L ?? 0.55) - 0.1, 0.48), 0.58)
        let ink = min(groundChroma, 0.025)
        let ansiN = [hues.red, hues.green, hues.yellow, hues.blue, hues.magenta, hues.cyan].map { c(0.54, 0.13, $0) }
        let ansiB = [hues.red, hues.green, hues.yellow, hues.blue, hues.magenta, hues.cyan].map { c(0.62, 0.12, $0) }
        let ansi = [c(0.28, ink, groundHue)] + ansiN + [c(0.87, 0.03, groundHue),
                    c(0.58, ink, groundHue)] + ansiB + [c(0.985, 0.008, groundHue)]
        return WallpaperPalette(
            light: true,
            bg: c(0.965, 0.014, groundHue), bgDark: c(0.935, 0.018, groundHue), bgLight: c(0.945, 0.016, groundHue),
            selection: c(0.87, 0.035, groundHue + 0.3 * OKLab.hueStep(from: groundHue, to: accentHue)),
            text: c(0.28, ink, groundHue), dim: c(0.58, 0.025, groundHue),
            comment: c(0.62, 0.022, groundHue), doc: c(0.52, 0.025, groundHue),
            accent: c(accentL, accentChroma, accentHue),
            highlight: c(0.5, second.chroma, second.hue), mid: c(0.56, third.chroma, third.hue),
            type: c(0.22, ink, accentHue), typeB: c(0.38, 0.03, accentHue),
            keyword: c(accentL, accentChroma, accentHue), function: c(0.5, second.chroma, second.hue),
            string: ansiN[1], stringB: ansiB[1], number: ansiN[2], numberB: ansiB[2],
            kind: ansiN[3], property: c(0.56, third.chroma, third.hue), label: ansiN[3],
            boolean: c(0.53, 0.14, hues.red + 10), escape: c(0.58, 0.12, 62),
            operator: c(0.42, 0.02, groundHue), punct: c(0.5, 0.02, groundHue), delim: c(0.62, 0.022, groundHue),
            special: c(0.53, 0.14, 352), error: c(0.5, 0.16, hues.red), errorB: c(0.58, 0.14, hues.red),
            ansi: ansi
        )
    }
}

/// A small fixed-seed generator, so k-means starts the same way each time.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
