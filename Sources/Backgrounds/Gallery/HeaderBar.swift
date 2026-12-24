import BackgroundsCore
import SwiftUI

/// Square dark icon button matching the segmented controls.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Palette.muted)
            .frame(width: 30, height: 30)
            .background(Palette.panel2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// Segmented control styled like the HTML's .seg.
struct Seg<V: Hashable>: View {
    let options: [(V, String)]
    @Binding var value: V

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let on = opt.0 == value
                Button { value = opt.0 } label: {
                    Text(opt.1).font(.system(size: 12.5))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .foregroundStyle(on ? Palette.text : Palette.muted)
                        .background(on ? Palette.control : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.panel2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
    }
}

/// Title + counts, shown in the window toolbar's leading slot.
struct HeaderTitle: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let list = model.filtered
        HStack(alignment: .center, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Backgrounds").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.text)
                if model.compactToolbar {
                    EmptyView()
                } else if model.screen == .library {
                    Text("\(list.count) theme\(list.count == 1 ? "" : "s") · \(list.reduce(0) { $0 + $1.wallpapers.count }) wallpapers")
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
                } else {
                    DiscoverCount(discover: model.discover)
                }
            }
            Seg(options: [(Screen.library, "Library"), (.discover, "Discover")],
                value: Binding(get: { model.screen }, set: {
                    model.screen = $0
                    if $0 == .discover { model.path.removeAll() } else { model.rescanIfChanged() }
                }))
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// "1,012 themes" once the catalog has loaded, counting only what the search and filters leave.
/// While a hex color is in the search box, a swatch of it sits beside the count.
private struct DiscoverCount: View {
    @ObservedObject var discover: DiscoverModel

    var body: some View {
        if discover.catalog != nil {
            let n = discover.visible.count
            HStack(alignment: .center, spacing: 6) {
                if let hex = ColorSearch.firstHex(in: discover.query) {
                    Circle().fill(Color(hex: hex)).frame(width: 9, height: 9)
                        .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                        .help("Closest to \(hex)")
                        .accessibilityLabel("Searching by color \(hex)")
                }
                Text("\(n.formatted()) theme\(n == 1 ? "" : "s")")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
            }
        }
    }
}

/// Search, sort, filters, rescan (Library) or refresh (Discover), and settings, shown in the window toolbar's trailing slot.
struct HeaderControls: View {
    @ObservedObject var model: AppModel
    var searchFocused: FocusState<Bool>.Binding

    /// Added to the toolbar's own margin so the last button sits as far from the window's right edge
    /// as the close button sits from its left edge (scripts/check_layout.sh measures both).
    static let trailingInset: CGFloat = 14

    var body: some View {
        HStack(spacing: 10) {
            if model.screen == .library {
                search
                sortMenu
                filterMenu
            } else {
                DiscoverControls(discover: model.discover, searchFocused: searchFocused, compact: model.compactToolbar)
            }
            if let u = model.visibleUpdate { updateMenu(u) }
            if model.screen == .library {
                Button { model.rescan() } label: { SpinningRefresh(spinning: model.scanning) }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel(model.scanning ? "Rescanning library" : "Rescan library")
                    .help("Rescan your Backgrounds folder for new themes (⌘R)")
            }
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Settings")
                .help("Settings (⌘,)")
        }
        .fixedSize()
        .padding(.trailing, Self.trailingInset)
    }

    private func updateMenu(_ u: AvailableUpdate) -> some View {
        Menu {
            Button("Download Version \(u.version)", systemImage: "arrow.down.circle") { model.openUpdate(download: true) }
            Button("What's New", systemImage: "doc.text") { model.openUpdate(download: false) }
            Divider()
            Button("Skip This Version") { model.skipUpdate() }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: "#8fd19e")).frame(width: 7, height: 7)
                Text("Update \(u.version)")
            }
        }
        .menuStyle(.button).buttonStyle(PanelButtonStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Backgrounds \(u.version) is available")
        .help("A new version of Backgrounds is available")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort By", selection: $model.browse.sort) {
                ForEach(ThemeSort.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 11)).foregroundStyle(Palette.muted)
                if !model.compactToolbar { Text(model.browse.sort.label) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
            }
        }
        .menuStyle(.button).buttonStyle(PanelButtonStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Sort by \(model.browse.sort.label)")
        .help("Sort themes")
    }

    private var filterMenu: some View {
        let b = $model.browse
        let count = model.browse.activeFilterCount
        return Menu {
            Toggle(isOn: b.favoritesOnly) { Label("Favorites", systemImage: "heart") }
            Toggle(isOn: b.inRotationOnly) { Label("In Rotation", systemImage: "arrow.clockwise") }
            Toggle(isOn: b.discoverOnly) { Label("Added from Discover", systemImage: "safari") }
            Divider()
            Picker("Appearance", selection: b.tone) {
                Text("Dark and Light").tag(Tone.all)
                Text("Dark").tag(Tone.dark)
                Text("Light").tag(Tone.light)
            }
            .pickerStyle(.inline)
            Divider()
            Section("Authors") {
                Toggle("All Authors", isOn: Binding(get: { model.browse.sources.isEmpty },
                                                    set: { if $0 { model.browse.sources = [] } }))
                ForEach(model.sources, id: \.self) { src in
                    Toggle(src, isOn: Binding(
                        get: { model.browse.sources.contains(src) },
                        set: { on in if on { model.browse.sources.insert(src) } else { model.browse.sources.remove(src) } }))
                }
            }
            if count > 0 {
                Divider()
                Button("Clear Filters") { model.browse.clearFilters() }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: count > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                    .font(.system(size: 12)).foregroundStyle(count > 0 ? Palette.text : Palette.muted)
                Text(count > 0 ? "Filters · \(count)" : "Filter").monospacedDigit()
            }
        }
        .menuStyle(.button).buttonStyle(PanelButtonStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(count > 0 ? "Filters, \(count) active" : "Filter")
        .help("Filter by favorites, rotation, appearance or author")
    }

    private var search: some View {
        SearchField(prompt: "Search themes", text: $model.query, focused: searchFocused,
                    width: model.compactToolbar ? 150 : 220)
    }
}

/// The toolbar's search box, shared by the Library and Discover (each with its own text).
private struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var width: CGFloat = 220

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Palette.faint)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain).font(.system(size: 13.5))
                .focused(focused)
            Text("/").font(.system(size: 11)).foregroundStyle(Palette.faint)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.line2))
                .opacity(text.isEmpty ? 1 : 0)
        }
        .padding(.horizontal, 11)
        .frame(width: width, height: 30)
        .background(focused.wrappedValue ? Color(hex: "#1f1f24") : Palette.panel2,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(focused.wrappedValue ? Palette.line2 : Palette.line))
    }
}

/// The refresh arrow, turning while `spinning` (unless Reduce Motion is on).
private struct SpinningRefresh: View {
    let spinning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "arrow.clockwise")
            .rotationEffect(.degrees(spinning && !reduceMotion ? 360 : 0))
            .animation(spinning && !reduceMotion ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default,
                       value: spinning)
    }
}

/// Discover's search, sort, filters, link box and refresh.
private struct DiscoverControls: View {
    @ObservedObject var discover: DiscoverModel
    var searchFocused: FocusState<Bool>.Binding
    var compact = false
    @State private var showingLink = false

    var body: some View {
        HStack(spacing: 10) {
            SearchField(prompt: "Search themes or colors",
                        text: Binding(get: { discover.query }, set: { discover.edit(query: $0) }),
                        focused: searchFocused, width: compact ? 150 : 240)
            sortMenu
            filterMenu
            artistsButton
            linkButton
            Button { discover.refresh() } label: { SpinningRefresh(spinning: discover.loading) }
                .buttonStyle(IconButtonStyle())
                .disabled(discover.loading)
                .accessibilityLabel(discover.loading ? "Refreshing the marketplace" : "Refresh the marketplace")
                .help("Check the marketplace for new themes")
        }
    }

    private var sortMenu: some View {
        let sort = discover.options.effectiveSort(metrics: discover.metrics)
        return Menu {
            Picker("Sort By", selection: Binding(get: { sort }, set: { discover.options.sort = $0 })) {
                ForEach(DiscoverSort.offered(hasMetrics: !discover.metrics.isEmpty), id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 11)).foregroundStyle(Palette.muted)
                if !compact { Text(sort.label) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.muted)
            }
        }
        .menuStyle(.button).buttonStyle(PanelButtonStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Sort by \(sort.label)")
        .help("Sort themes (a color in the search sorts by closeness to it instead)")
    }

    private var filterMenu: some View {
        let o = $discover.options
        let count = discover.options.activeFilterCount
        return Menu {
            Picker("Appearance", selection: o.tone) {
                Text("Dark and Light").tag(Tone.all)
                Text("Dark").tag(Tone.dark)
                Text("Light").tag(Tone.light)
            }
            .pickerStyle(.inline)
            Divider()
            Toggle(isOn: o.featuredOnly) { Label("Featured", systemImage: "star") }
            Toggle(isOn: o.newOnly) { Label("New", systemImage: "sparkles") }
            Toggle(isOn: o.updatesOnly) { Label("Updates Available", systemImage: "arrow.triangle.2.circlepath") }
            Toggle(isOn: o.bookmarkedOnly) { Label("Bookmarked", systemImage: "bookmark") }
            Toggle(isOn: o.followingOnly) {
                let n = discover.newFromFollowed.count
                Label(n > 0 ? "Following · \(n) new" : "Following", systemImage: "person.2")
            }
            Divider()
            Picker("Library", selection: o.presence) {
                Text("In Library or Not").tag(LibraryPresence.any)
                Text("In Library").tag(LibraryPresence.inLibrary)
                Text("Not in Library").tag(LibraryPresence.notInLibrary)
            }
            .pickerStyle(.inline)
            Divider()
            Picker(selection: o.hue) {
                Text("Any").tag("")
                Divider()
                ForEach(ColorSearch.hues, id: \.self) { Text($0.capitalized).tag($0) }
            } label: {
                Label("Color", systemImage: "paintpalette")
            }
            .pickerStyle(.menu)
            if count > 0 {
                Divider()
                Button("Clear Filters") { discover.options.clearFilters() }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: count > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                    .font(.system(size: 12)).foregroundStyle(count > 0 ? Palette.text : Palette.muted)
                Text(count > 0 ? "Filters · \(count)" : "Filter").monospacedDigit()
            }
        }
        .menuStyle(.button).buttonStyle(PanelButtonStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(count > 0 ? "Filters, \(count) active" : "Filter")
        .help("Filter by appearance, featured, new, bookmarks, artists you follow, library or color")
    }

    /// The artists list: who you follow and who you might want to.
    private var artistsButton: some View {
        let showing = discover.path.last == DiscoverModel.artistsRoute
        let n = discover.newFromFollowed.count
        return Button { if showing { discover.showGrid() } else { discover.showArtists() } } label: {
            Image(systemName: showing ? "person.2.fill" : "person.2")
        }
        .buttonStyle(IconButtonStyle())
        .overlay(alignment: .topTrailing) {
            if n > 0 { Circle().fill(Color(hex: "#8fd19e")).frame(width: 7, height: 7).offset(x: -3, y: 3) }
        }
        .accessibilityLabel(n > 0 ? "Artists, \(n) new themes from artists you follow" : "Artists")
        .help("Artists you follow, and artists you might like")
    }

    /// The link box, behind a button so the toolbar fits the narrowest window.
    private var linkButton: some View {
        Button { showingLink.toggle() } label: { Image(systemName: "link") }
            .buttonStyle(IconButtonStyle())
            .accessibilityLabel("Add from a link")
            .help("Paste a themes.omarchy.org or GitHub link to a theme")
            .popover(isPresented: $showingLink, arrowEdge: .bottom) {
                DiscoverLinkField(discover: discover) { showingLink = false }.padding(12)
            }
    }
}

/// Discover's link box: a themes.omarchy.org or GitHub link, for themes the grid doesn't list.
private struct DiscoverLinkField: View {
    let discover: DiscoverModel
    let onSubmit: () -> Void
    @State private var link = ""

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").font(.system(size: 12)).foregroundStyle(Palette.faint)
            TextField("Paste a GitHub link", text: $link)
                .textFieldStyle(.plain).font(.system(size: 13))
                .onSubmit { discover.openLink(link); link = ""; onSubmit() }
        }
        .padding(.horizontal, 10)
        .frame(width: 300, height: 30)
        .background(Palette.panel2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
    }
}
