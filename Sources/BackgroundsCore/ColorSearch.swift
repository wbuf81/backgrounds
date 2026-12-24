import Foundation

/// Reads colors out of Discover search words and measures how close two colors look.
public enum ColorSearch {
    public static let hues = ["red", "orange", "yellow", "green", "teal", "blue", "purple", "pink", "gray"]
    /// OKLab distance beyond which a theme's accent no longer counts as a match.
    public static let cutoff = 0.25

    private static let synonyms: [String: String] = [
        "cyan": "teal", "aqua": "teal", "turquoise": "teal",
        "violet": "purple", "magenta": "purple", "lavender": "purple",
        "grey": "gray", "silver": "gray", "black": "gray", "white": "gray",
        "rose": "pink", "amber": "yellow", "gold": "yellow",
        "crimson": "red", "scarlet": "red", "lime": "green", "olive": "green",
        "navy": "blue", "indigo": "blue",
    ]

    /// "#ff8800" or "#f80" → "#ff8800". A bare word counts only when it is exactly six hex
    /// characters with at least one digit ("facade" is a word; "ff8800" is a color). Else nil.
    public static func hex(_ word: String) -> String? {
        var digits = word.lowercased()
        let hashed = digits.hasPrefix("#")
        if hashed { digits.removeFirst() }
        guard digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        switch digits.count {
        case 6 where hashed || digits.contains(where: \.isNumber):
            return "#" + digits
        case 3 where hashed:
            return "#" + digits.map { "\($0)\($0)" }.joined()
        default:
            return nil
        }
    }

    /// The first word of a search that is a hex color (the one Discover ranks by), else nil.
    public static func firstHex(in query: String) -> String? {
        query.split(whereSeparator: \.isWhitespace).lazy.compactMap { hex(String($0)) }.first
    }

    /// A hue for a color name: the nine hues plus synonyms. Else nil.
    public static func hue(_ word: String) -> String? {
        let w = word.lowercased()
        return hues.contains(w) ? w : synonyms[w]
    }

    /// Distance between two "#rrggbb" colors in OKLab; nil if either is malformed.
    public static func distance(_ a: String, _ b: String) -> Double? {
        guard let x = oklab(a), let y = oklab(b) else { return nil }
        let (dl, da, db) = (x.0 - y.0, x.1 - y.1, x.2 - y.2)
        return (dl * dl + da * da + db * db).squareRoot()
    }

    /// Björn Ottosson's OKLab, from sRGB.
    private static func oklab(_ hex: String) -> (Double, Double, Double)? {
        guard hex.count == 7, hex.hasPrefix("#"), let n = Int(hex.dropFirst(), radix: 16) else { return nil }
        func linear(_ v: Int) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let (r, g, b) = (linear(n >> 16 & 0xff), linear(n >> 8 & 0xff), linear(n & 0xff))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
}
