import BackgroundsCore
import SwiftUI

/// An artist's GitHub picture in a circle, or their initial when GitHub info is off or the picture doesn't load.
struct ArtistAvatar: View {
    let artist: Artist
    var size: CGFloat = 44
    @AppStorage(AppModel.showRepoInfoKey) private var showRepoInfo = true

    private var tint: Color { Color(hex: artist.themes.first?.accent ?? artist.themes.first?.background ?? "#2d2d33") }

    var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.55))
            Text(String(artist.login.prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white)
            if showRepoInfo, let url = ArtistInfoService.avatar(artist.account, size: 160) {
                RemoteImage(url: url, cacheKey: "avatar-\(artist.account.lowercased())-160", maxPixel: 160, placeholder: .clear)
                    .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(.white.opacity(0.14)))
        .accessibilityHidden(true)
    }
}

/// "5 themes · 1.2K installs · ★ 340"
func artistFacts(_ a: Artist, installs: Bool = true) -> String {
    var parts = ["\(a.themes.count) theme\(a.themes.count == 1 ? "" : "s")"]
    if installs && a.installs > 0 { parts.append("\(a.installs.formatted(.number.notation(.compactName))) installs") }
    if a.stars > 0 { parts.append("★ \(a.stars.formatted(.number.notation(.compactName)))") }
    return parts.joined(separator: " · ")
}

/// Discover's artists list: who you follow, who you might want to, and everyone else.
struct ArtistsView: View {
    @ObservedObject var discover: DiscoverModel
    @State private var query = ""
    @FocusState private var searching: Bool

    private static let suggestionCount = 12

    var body: some View {
        let following = Artists.matching(discover.followedArtists, query: query)
        let ranked = Artists.matching(discover.suggestedArtists, query: query)
        let searchingNow = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let suggested = searchingNow ? [] : Array(ranked.prefix(Self.suggestionCount))
        let personal = suggested.contains { discover.affinity($0) > 0 }
        let suggestedIDs = Set(suggested.map(\.id))
        let everyone = ranked.filter { !suggestedIDs.contains($0.id) }
            .sorted { $0.login.localizedStandardCompare($1.login) == .orderedAscending }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                header
                if !following.isEmpty || !searchingNow {
                    section("Following", count: following.count) {
                        if following.isEmpty {
                            Text("You don't follow anyone yet. Follow an artist to see their new themes marked in Discover.")
                                .font(.system(size: 13)).foregroundStyle(Palette.muted)
                        } else {
                            grid(following)
                        }
                    }
                }
                if !suggested.isEmpty {
                    section(personal ? "Suggested for you" : "Popular artists", count: nil,
                            hint: personal ? "Artists whose themes you already have or bookmarked come first" : nil) {
                        grid(suggested, showReason: true)
                    }
                }
                if !everyone.isEmpty {
                    section(searchingNow ? "Artists" : "Everyone else", count: everyone.count) { grid(everyone) }
                }
                if searchingNow && following.isEmpty && everyone.isEmpty {
                    Text("No artists match “\(query)”").font(.system(size: 14)).foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 60)
                }
            }
            .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 40)
            .frame(maxWidth: 1680).frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button { _ = discover.goBack() } label: { Label(discover.backTitle, systemImage: "chevron.left") }
                .buttonStyle(PanelButtonStyle())
                .help("Back (Esc)")
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Artists").font(.system(size: 40, weight: .bold)).tracking(-0.8).foregroundStyle(Palette.text)
                    Text("\(discover.artists.count.formatted()) artists in the marketplace · following \(discover.follow.follows.count)")
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.muted)
                }
                Spacer()
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Palette.faint)
                        .accessibilityHidden(true)
                    TextField("Find an artist", text: $query).textFieldStyle(.plain).font(.system(size: 13.5))
                        .focused($searching)
                }
                .padding(.horizontal, 11).frame(width: 220, height: 30)
                .background(Palette.panel2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(searching ? Palette.line2 : Palette.line))
            }
        }
    }

    private func section(_ title: String, count: Int?, hint: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title.uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(1.3).foregroundStyle(Palette.faint)
                if let count { Text("\(count)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Palette.faint) }
                if let hint { Text(hint).font(.system(size: 11.5)).foregroundStyle(Palette.faint) }
            }
            content()
        }
    }

    private func grid(_ artists: [Artist], showReason: Bool = false) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 18)], spacing: 18) {
            ForEach(artists) { a in
                ArtistCard(discover: discover, artist: a, reason: showReason ? reason(a) : nil)
            }
        }
    }

    private func reason(_ a: Artist) -> String? {
        let n = discover.affinity(a)
        return n > 0 ? "\(n) of their themes in your library or bookmarks" : nil
    }
}

/// One artist in the list: a strip of their themes, who they are, and Follow.
struct ArtistCard: View {
    @ObservedObject var discover: DiscoverModel
    let artist: Artist
    var reason: String? = nil
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let following = discover.isFollowing(artist.login)
        let fresh = discover.newCount(artist)
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(artist.themes.prefix(3)) { t in
                    RemoteImage(url: t.thumb, cacheKey: "\(t.slug)-\(t.commit)-480.webp", maxPixel: 480,
                                placeholder: Color(hex: t.placeholder ?? t.background ?? "#151518"))
                        .frame(maxWidth: .infinity).frame(height: 84).clipped()
                }
            }
            .overlay(alignment: .topTrailing) {
                if fresh > 0 {
                    Text("\(fresh) NEW").font(.system(size: 10.5, weight: .bold)).tracking(0.8)
                        .padding(.horizontal, 8).padding(.vertical, 4).foregroundStyle(.black)
                        .background(Color(hex: "#8fd19e"), in: Capsule()).padding(8)
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 12) {
                    ArtistAvatar(artist: artist, size: 42)
                    Text(artist.login).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Palette.text).lineLimit(1)
                    Spacer(minLength: 6)
                    Button { discover.toggleFollow(artist.login) } label: {
                        Label(following ? "Following" : "Follow", systemImage: following ? "checkmark" : "plus")
                    }
                    .buttonStyle(PanelButtonStyle(primary: !following))
                    .help(following ? "Stop following \(artist.login)" : "Mark \(artist.login)'s new themes in Discover")
                    .accessibilityLabel(following ? "Following \(artist.login)" : "Follow \(artist.login)")
                }
                Text(artistFacts(artist)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1)
                if let reason {
                    Label(reason, systemImage: "sparkles").font(.system(size: 12)).monospacedDigit()
                        .foregroundStyle(Color(hex: "#8fd19e")).lineLimit(1)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .background(Palette.panel)
        .clipShape(RoundedRectangle(cornerRadius: Palette.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Palette.radius, style: .continuous)
            .strokeBorder(hovering ? Palette.line2 : Palette.line))
        .offset(y: hovering && !reduceMotion ? -2 : 0)
        .contentShape(Rectangle())
        .onTapGesture { discover.showArtist(artist.login) }
        .onHover { h in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { hovering = h } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(artist.login), \(artistFacts(artist))\(following ? ", following" : "")\(fresh > 0 ? ", \(fresh) new" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { discover.showArtist(artist.login) }
    }
}

/// One artist: who they are (from GitHub, when that's on) and every theme they have in the marketplace.
struct ArtistPage: View {
    @ObservedObject var discover: DiscoverModel
    let artist: Artist
    @EnvironmentObject private var model: AppModel
    @AppStorage(AppModel.showRepoInfoKey) private var showRepoInfo = true
    @State private var info: ArtistInfo?
    @State private var failed: String?

    private var profile: URL { info?.htmlURL ?? URL(string: "https://github.com/\(artist.account)") ?? Marketplace.home }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button { _ = discover.goBack() } label: { Label(discover.backTitle, systemImage: "chevron.left") }
                    .buttonStyle(PanelButtonStyle())
                    .help("Back (Esc)")
                    .padding(.bottom, 22)
                header.padding(.bottom, 30)
                Text("THEMES").font(.system(size: 10.5, weight: .bold)).tracking(1.3).foregroundStyle(Palette.faint)
                    .padding(.bottom, 12)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 22)], spacing: 22) {
                    ForEach(artist.themes) { t in
                        DiscoverCard(theme: t, inLibrary: discover.isInLibrary(t),
                                     hasUpdate: discover.updates[t.slug] != nil,
                                     bookmarked: discover.isBookmarked(t.slug),
                                     isNew: discover.newFromFollowed.contains(t.slug),
                                     onOpen: { discover.open(t.slug) },
                                     onBookmark: { discover.toggleBookmark(t.slug) })
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 40)
            .frame(maxWidth: 1680).frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .task(id: "\(artist.id)|\(showRepoInfo)") { await load() }
    }

    private func load() async {
        info = model.artistInfo.cached(for: artist.account)
        failed = nil
        guard showRepoInfo else { return }
        do { info = try await model.artistInfo.info(for: artist.account) } catch {
            failed = (error as? InstallError)?.message ?? error.localizedDescription
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 22) {
            ArtistAvatar(artist: artist, size: 96)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(info?.name ?? artist.login).font(.system(size: 36, weight: .bold)).tracking(-0.7)
                        .foregroundStyle(Palette.text).lineLimit(1)
                    if info?.name != nil {
                        Text(verbatim: "@\(artist.login)").font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                }
                if let bio = info?.bio {
                    Text(bio).font(.system(size: 14)).foregroundStyle(Palette.text.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 640, alignment: .leading)
                }
                FlowLayout(spacing: 14) {
                    fact("square.grid.2x2", "\(artist.themes.count) theme\(artist.themes.count == 1 ? "" : "s")")
                    fact("photo.on.rectangle", "\(artist.wallpapers) wallpaper\(artist.wallpapers == 1 ? "" : "s")")
                    if artist.installs > 0 { fact("arrow.down.circle", "\(artist.installs.formatted()) installs") }
                    if artist.stars > 0 { fact("star.fill", "\(artist.stars.formatted()) stars", Color(hex: "#f5c451")) }
                    if let n = info?.followers, n > 0 { fact("person.2", "\(n.formatted()) GitHub followers") }
                    if let place = info?.location { fact("mappin.and.ellipse", place) }
                    if let latest = artist.latest {
                        fact("clock", "Newest theme \(latest.formatted(.relative(presentation: .named)))")
                    }
                }
                if let failed, info == nil {
                    Label(failed, systemImage: "wifi.exclamationmark").font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                } else if !showRepoInfo && info == nil {
                    Text("GitHub info is off in Settings.").font(.system(size: 11.5)).foregroundStyle(Palette.faint)
                }
                HStack(spacing: 8) {
                    FollowButton(discover: discover, login: artist.login)
                    Link(destination: profile) { Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                        .buttonStyle(PanelButtonStyle())
                        .help(profile.absoluteString)
                    if let site = info?.website {
                        Link(destination: site) { Label("Website", systemImage: "globe") }
                            .buttonStyle(PanelButtonStyle())
                            .help(site.absoluteString)
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }

    private func fact(_ icon: String, _ text: String, _ tint: Color = Palette.muted) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint)
            Text(verbatim: text).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.muted).lineLimit(1)
        }
    }
}
