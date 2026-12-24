import AppKit
import BackgroundsCore

/// The serial queue every library write goes through, reconciling the library with the catalog, and theme updates.
extension DiscoverModel {
    /// Runs `work` once every job queued before it has finished. Installs, adoption, commit records and updates
    /// all go through here, so only one of them writes to the library at a time.
    @discardableResult
    func serially<T: Sendable>(_ work: @escaping @MainActor () async -> T) -> Task<T, Never> {
        let previous = lastWrite
        let task = Task { @MainActor in
            await previous?.value
            return await work()
        }
        lastWrite = Task { _ = await task.value }
        return task
    }

    static func message(_ error: Error) -> String {
        (error as? UpdateError)?.message ?? (error as? InstallError)?.message ?? error.localizedDescription
    }

    // MARK: Updates

    /// The library was rescanned: tree fetches that failed may be tried again (a login item often starts before the
    /// network is up). Successful ones are kept for the catalog's lifetime.
    func libraryRescanned() {
        treeAttempts = treeAttempts.filter { $0.value != nil }
    }

    /// Relinks the library to the catalog and works out each updatable theme's status: adopts pre-release Discover
    /// themes, quietly records new commits whose wallpapers didn't change, and collects the updates to offer.
    /// Uses the catalog shown, else the one cached on disk, and does nothing without one; it never fetches a catalog.
    /// A call while one runs is folded into one more run once it ends.
    func reconcile() {
        guard !reconciling else { reconcileQueued = true; return }
        reconciling = true
        Task {
            await runReconcile()
            reconciling = false
            if reconcileQueued {
                reconcileQueued = false
                reconcile()
            }
        }
    }

    private func runReconcile() async {
        guard let app else { return }
        if catalog == nil { showCached(await app.catalogStore.cached()) }
        guard let catalog else { return }
        // Until a newly chosen folder has been scanned, the themes belong to the old one. Its scan reconciles.
        let root = app.root
        guard app.themesRoot == root else { return }
        let themes = app.themes
        let links = await Task.detached(priority: .utility) { LibraryLinks(themes: themes, catalog: catalog) }.value
        guard catalog == self.catalog, app.root == root else { reconcileQueued = true; return }
        setLinks(links)

        // Tree hashes only for updatable themes whose commit changed and that have records to compare,
        // at most once per repo and commit for this catalog. A failure counts as no hashes.
        var hashes: [String: [String: String]] = [:]
        for (theme, entry) in UpdateWork.stale(themes: themes, links: links, catalog: catalog)
        where UpdateWork.needsHashes(theme) {
            let id = "\(entry.repo.owner)/\(entry.repo.name)@\(entry.commit)".lowercased()
            let tree: [String: String]?
            if let tried = treeAttempts[id] {
                tree = tried
            } else {
                tree = try? await app.treeHashes.hashes(repo: entry.repo, commit: entry.commit)
                treeAttempts[id] = .some(tree)
            }
            if let tree { hashes[theme.key] = tree }
        }
        // The catalog or library changed while hashes were fetched: start over with the new one.
        guard catalog == self.catalog, themes == app.themes, app.root == root else { reconcileQueued = true; return }

        let work = UpdateWork(themes: themes, links: links, catalog: catalog, hashes: hashes)
        if work.available != updates { updates = work.available }
        updateTargets = work.targets
        // A failed update stays shown only while its update is still on offer.
        for (slug, job) in updateJobs where updates[slug] == nil { if case .failed = job { updateJobs[slug] = nil } }

        let byKey = Dictionary(themes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let writes: [(theme: Theme, entry: CatalogTheme, adopt: Bool)] =
            (work.adopt.map { ($0, true) } + work.recordCommit.map { ($0, false) }).compactMap { key, adopt in
                guard let theme = byKey[key], let slug = links.updatable[key], let entry = catalog.theme(slug: slug),
                      writeAttempts.insert("\(key)@\(entry.commit)").inserted else { return nil }
                return (theme, entry, adopt)
            }
        guard !writes.isEmpty else { return }
        let wrote = await serially {
            guard app.root == root else { return false }
            let updater = app.updater
            var any = false
            for w in writes {
                do {
                    if w.adopt { try await updater.adopt(theme: w.theme, entry: w.entry) }
                    else { try await updater.recordCommit(theme: w.theme, entry: w.entry) }
                    any = true
                } catch {
                    NSLog("Backgrounds: couldn't record \(w.theme.key) at \(w.entry.commit): \(error)")
                }
            }
            return any
        }.value
        // One rescan for all of them. The reconcile it triggers finds nothing left to write, so it stops there.
        if wrote { app.rescan() }
    }

    /// The library key an update applies to.
    func updateTarget(_ slug: String) -> String? { updateTargets[slug]?.key }

    /// True while an update of this theme is waiting or downloading.
    func isUpdating(_ slug: String) -> Bool {
        switch updateJobs[slug] {
        case .queued?, .downloading?: true
        default: false
        }
    }

    /// Updates the library theme linked to `slug`, after any other download or update. Rescans when done.
    func update(_ slug: String) {
        // The theme, entry and diff were worked out together; a catalog refreshed since then is not mixed in.
        guard let app, updates[slug] != nil, let planned = updateTargets[slug], !isUpdating(slug) else { return }
        let diff = planned.diff, entry = planned.entry
        updateJobs[slug] = .queued
        let root = app.root
        serially {
            // Dropped if the library folder changed while this waited.
            let updater = app.updater
            guard app.root == root, app.themesRoot == root,
                  let theme = app.themes.first(where: { $0.key == planned.key }) else {
                self.updateJobs[slug] = nil
                return
            }
            self.updateJobs[slug] = .downloading(done: 0, total: Set(diff.added + diff.changed).count)
            do {
                let summary = try await updater.apply(diff, theme: theme, entry: entry,
                                                      hashesKnown: planned.hashesKnown) { done, total in
                    Task { @MainActor in
                        guard case .downloading = self.updateJobs[slug] else { return }
                        self.updateJobs[slug] = .downloading(done: done, total: total)
                    }
                }
                self.updateJobs[slug] = nil
                self.updates[slug] = nil
                app.rescan()
                app.show(Toast(message: Self.updatedMessage(theme.name, summary)))
            } catch UpdateError.alreadyUpdating {
                // Another run of this update is under way; it reports for both.
                self.updateJobs[slug] = nil
            } catch {
                self.updateJobs[slug] = .failed(Self.message(error))
            }
        }
    }

    /// Updates every theme in the grid that has one, one at a time.
    func updateAll() {
        for t in visible where updates[t.slug] != nil { update(t.slug) }
    }

    /// True when some theme in the grid has an update that isn't already running.
    var canUpdateAll: Bool { visible.contains { updates[$0.slug] != nil && !isUpdating($0.slug) } }

    /// "3 new, 1 removed".
    static func diffText(_ diff: UpdateDiff) -> String {
        UpdateSummary(added: diff.added.count, changed: diff.changed.count, removed: diff.removed.count).message
    }

    static func updatedMessage(_ name: String, _ summary: UpdateSummary) -> String {
        summary.added + summary.changed + summary.removed == 0
            ? "\(name) is up to date" : "\(name) updated: \(summary.message)"
    }
}
