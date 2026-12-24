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
                if model.screen == .library {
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

/// "1,012 themes" once the catalog has loaded.
private struct DiscoverCount: View {
    @ObservedObject var discover: DiscoverModel

    var body: some View {
        if discover.catalog != nil {
            let n = discover.visible.count
            Text("\(n.formatted()) theme\(n == 1 ? "" : "s")")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.muted)
        }
    }
}

/// Search, filters, rescan and settings, shown in the window toolbar's trailing slot.
struct HeaderControls: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            if model.screen == .library {
                search
                sortMenu
                filterMenu
            } else {
                DiscoverLinkField(discover: model.discover)
            }
            if let u = model.visibleUpdate { updateMenu(u) }
            Button { model.rescan() } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(model.scanning && !reduceMotion ? 360 : 0))
                    .animation(model.scanning && !reduceMotion ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default,
                               value: model.scanning)
            }
            .buttonStyle(IconButtonStyle())
            .accessibilityLabel(model.scanning ? "Rescanning library" : "Rescan library")
            .help("Rescan your Backgrounds folder for new themes (⌘R)")
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(IconButtonStyle())
                .accessibilityLabel("Settings")
                .help("Settings (⌘,)")
        }
        .fixedSize()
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
                Text(model.browse.sort.label)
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
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Palette.faint)
            TextField("Search themes", text: $model.query)
                .textFieldStyle(.plain).font(.system(size: 13.5))
                .focused(searchFocused)
            Text("/").font(.system(size: 11)).foregroundStyle(Palette.faint)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.line2))
                .opacity(model.query.isEmpty ? 1 : 0)
        }
        .padding(.horizontal, 11)
        .frame(width: 220, height: 30)
        .background(searchFocused.wrappedValue ? Color(hex: "#1f1f24") : Palette.panel2,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(searchFocused.wrappedValue ? Palette.line2 : Palette.line))
    }
}

/// Discover's link box: a themes.omarchy.org or GitHub link, for themes the grid doesn't list.
private struct DiscoverLinkField: View {
    let discover: DiscoverModel
    @State private var link = ""

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").font(.system(size: 12)).foregroundStyle(Palette.faint)
            TextField("Paste a GitHub link", text: $link)
                .textFieldStyle(.plain).font(.system(size: 13))
                .onSubmit { discover.openLink(link); link = "" }
        }
        .padding(.horizontal, 10)
        .frame(width: 220, height: 30)
        .background(Palette.panel2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
        .help("Paste a themes.omarchy.org or GitHub link to a theme")
    }
}
