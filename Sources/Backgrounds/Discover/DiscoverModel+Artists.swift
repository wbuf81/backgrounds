import BackgroundsCore

/// The artists list and artist pages. They live in `path` beside theme slugs, as "@artists" and "@artist:<login>"
/// (a slug never starts with "@"), so Back walks through them like any other page.
extension DiscoverModel {
    enum ArtistRoute: Equatable { case list, artist(String) }

    static let artistsRoute = "@artists"
    static func artistRoute(_ login: String) -> String { "@artist:" + login.lowercased() }

    /// What a path entry shows when it isn't a theme.
    static func route(_ entry: String) -> ArtistRoute? {
        if entry == artistsRoute { return .list }
        if entry.hasPrefix("@artist:") { return .artist(String(entry.dropFirst("@artist:".count))) }
        return nil
    }

    func artist(_ login: String) -> Artist? {
        let id = login.lowercased()
        return artists.first { $0.id == id }
    }

    /// The artists list, on its own (Back returns to the grid).
    func showArtists() {
        viewer = nil
        path = [Self.artistsRoute]
    }

    /// One artist's page, on top of whatever is showing. Going to a page already underneath returns to it.
    func showArtist(_ login: String) {
        viewer = nil
        let route = Self.artistRoute(login)
        if let i = path.firstIndex(of: route) {
            path = Array(path.prefix(through: i))
        } else {
            path.append(route)
        }
    }

    /// What the back button on a page should say: where Back goes.
    var backTitle: String {
        guard path.count >= 2 else { return "Discover" }
        let under = path[path.count - 2]
        switch Self.route(under) {
        case .list: return "Artists"
        case .artist(let login): return artist(login)?.login ?? "Artist"
        case nil: return catalog?.theme(slug: under)?.name ?? "Back"
        }
    }

    var followedArtists: [Artist] { Artists.following(artists, context: context) }
    var suggestedArtists: [Artist] { Artists.suggested(artists, context: context) }
    /// How many of this artist's themes haven't been seen yet (only for followed artists).
    func newCount(_ artist: Artist) -> Int { artist.themes.count { newFromFollowed.contains($0.slug) } }
    func affinity(_ artist: Artist) -> Int { Artists.affinity(artist, context: context) }
}
