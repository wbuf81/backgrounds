import Foundation

/// A GitHub repository, e.g. HANCORE-linux/omarchy-lasthorizon-theme.
public struct GitHubRepo: Equatable, Hashable, Sendable {
    public let owner: String
    public let name: String

    public init(owner: String, name: String) {
        self.owner = owner
        self.name = name
    }

    public var url: URL { URL(string: "https://github.com/\(owner)/\(name)")! }

    /// Accepts "https://github.com/o/r", "github.com/o/r.git", ".../o/r/tree/main/x", with or without whitespace.
    public static func parse(_ text: String) -> GitHubRepo? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        guard let u = URL(string: s), let host = u.host?.lowercased(), host == "github.com" || host == "www.github.com"
        else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        var name = parts[1]
        if name.hasSuffix(".git") { name.removeLast(4) }
        guard !parts[0].isEmpty, !name.isEmpty else { return nil }
        return GitHubRepo(owner: parts[0], name: name)
    }
}

/// A theme to add: where it lives on GitHub and what to call it.
public struct ThemeListing: Equatable, Hashable, Sendable {
    public let repo: GitHubRepo
    public let name: String
    public let author: String
    /// The marketplace page it came from, and its one-line description.
    public let page: URL?
    public let blurb: String?

    public init(repo: GitHubRepo, name: String? = nil, author: String? = nil, page: URL? = nil, blurb: String? = nil) {
        self.repo = repo
        self.page = page
        self.blurb = blurb
        self.name = name ?? Self.name(fromRepo: repo.name)
        self.author = author ?? repo.owner
    }

    /// "omarchy-tokyo-night_theme" → "Tokyo Night".
    static func name(fromRepo repo: String) -> String {
        var s = repo
        if s.lowercased().hasPrefix("omarchy-") { s.removeFirst(8) }
        s = s.replacingOccurrences(of: #"[-_]theme$"#, with: "", options: [.regularExpression, .caseInsensitive])
        let words = s.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == " " })
        let titled = words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return titled.isEmpty ? repo : titled
    }
}

/// themes.omarchy.org: recognizes theme pages and reads the GitHub repo + title out of one.
public enum Marketplace {
    public static let home = URL(string: "https://themes.omarchy.org/")!
    static let host = "themes.omarchy.org"

    /// "lasthorizon" for https://themes.omarchy.org/themes/lasthorizon, else nil.
    public static func themeSlug(_ url: URL) -> String? {
        guard url.host?.lowercased() == host else { return nil }
        let parts = url.path.split(separator: "/")
        return parts.count == 2 && parts[0] == "themes" ? String(parts[1]) : nil
    }

    /// Reads the repo from the page's install command (or its first theme GitHub link) and the
    /// name/author from "<title>Name by Author - Omarchy Theme Marketplace</title>".
    public static func listing(fromHTML html: String, page: URL? = nil) -> ThemeListing? {
        var repo: GitHubRepo?
        if let m = html.firstMatch(of: /omarchy theme install (https:\/\/github\.com\/[^\s"<&]+)/) {
            repo = GitHubRepo.parse(String(m.1))
        }
        if repo == nil {
            for m in html.matches(of: /href="(https:\/\/github\.com\/[^"]+)"/) {
                if let r = GitHubRepo.parse(String(m.1)), !(r.owner == "omacom" || r.owner == "basecamp") { repo = r; break }
            }
        }
        guard let repo else { return nil }
        var name: String?, author: String?
        if let t = html.firstMatch(of: /<title>\s*(.+?) by (.+?) - Omarchy Theme Marketplace\s*<\/title>/) {
            name = decodeEntities(String(t.1))
            author = decodeEntities(String(t.2))
        }
        var blurb: String?
        if let d = html.firstMatch(of: /<meta name="description" content="([^"]*)"/) {
            let text = decodeEntities(String(d.1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty && !text.hasPrefix("Browse, preview, and install") { blurb = text }
        }
        return ThemeListing(repo: repo, name: name, author: author, page: page, blurb: blurb)
    }

    static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}

/// Palette + dark/light from an Omarchy theme's colors.toml.
public struct ThemeColors: Equatable, Sendable {
    public let colors: [String]
    public let isLight: Bool?

    public init(toml: String) {
        var values: [String: String] = [:]
        for line in toml.split(whereSeparator: \.isNewline) {
            guard let m = line.firstMatch(of: /^\s*([A-Za-z0-9_]+)\s*=\s*"([^"]*)"/) else { continue }
            values[String(m.1)] = String(m.2)
        }
        isLight = values["mode"].map { $0.lowercased() == "light" }
        // Prefer the ANSI palette (color1…); themes that only name their colors use accent + red/green/blue/….
        let ansi = ["color1", "color2", "color4", "color5", "color6"]
        let named = ["accent", "red", "green", "blue", "magenta", "cyan", "yellow", "orange"]
        let order = ansi.contains(where: { values[$0] != nil }) ? ansi + ["accent"] : named
        var picked: [String] = []
        for key in order {
            guard let v = values[key]?.lowercased(), v.wholeMatch(of: /#[0-9a-f]{6}/) != nil, !picked.contains(v) else { continue }
            picked.append(v)
            if picked.count == 5 { break }
        }
        colors = picked
    }
}
