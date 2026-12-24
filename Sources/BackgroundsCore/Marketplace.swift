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
    /// The owner and name become a library folder and URL path parts, so only GitHub's own characters are allowed:
    /// an owner of letters, digits and inner hyphens; a name of letters, digits, ".", "_" and "-", never "." or "..".
    public static func parse(_ text: String) -> GitHubRepo? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "https://" + s }
        guard let u = URL(string: s), let host = u.host?.lowercased(), host == "github.com" || host == "www.github.com"
        else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        var name = parts[1]
        if name.hasSuffix(".git") { name.removeLast(4) }
        guard parts[0].wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9-]*/) != nil,
              name.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil, name != ".", name != ".." else { return nil }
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

/// themes.omarchy.org: recognizes theme page links.
public enum Marketplace {
    public static let home = URL(string: "https://themes.omarchy.org/")!
    static let host = "themes.omarchy.org"

    /// "lasthorizon" for https://themes.omarchy.org/themes/lasthorizon, else nil.
    public static func themeSlug(_ url: URL) -> String? {
        guard url.host?.lowercased() == host else { return nil }
        let parts = url.path.split(separator: "/")
        return parts.count == 2 && parts[0] == "themes" ? String(parts[1]) : nil
    }

    /// Where text pasted into Discover's link box leads.
    public enum LinkTarget: Equatable, Sendable {
        case empty
        /// A theme in the catalog: open its page.
        case theme(slug: String)
        /// A marketplace theme the catalog doesn't show.
        case browser(URL)
        /// A GitHub repo the catalog doesn't list: check it with the tree API.
        case github(GitHubRepo)
        case invalid
    }

    /// Classifies pasted text: a marketplace theme link or a GitHub repo, matched against `catalog` when there is one.
    public static func target(forLink text: String, in catalog: Catalog?) -> LinkTarget {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .empty }
        if let url = URL(string: t.contains("://") ? t : "https://" + t), let slug = themeSlug(url) {
            return catalog?.theme(slug: slug) != nil ? .theme(slug: slug) : .browser(url)
        }
        if let repo = GitHubRepo.parse(t) {
            if let listed = catalog?.theme(repo: repo) { return .theme(slug: listed.slug) }
            return .github(repo)
        }
        return .invalid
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
