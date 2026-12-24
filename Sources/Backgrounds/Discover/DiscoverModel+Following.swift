import BackgroundsCore

/// Following artists: the Follow button, NEW badges, the Following view and the release-alert switch.
extension DiscoverModel {
    func isFollowing(_ login: String) -> Bool { follow.isFollowing(login) }

    /// True when the catalog shown (or cached) lists a theme by this login. Never fetches a catalog.
    func hasThemes(by login: String) -> Bool { authors.contains(login.lowercased()) }

    /// Follows (their current themes count as seen) or unfollows. Unfollowing the last artist turns alerts off,
    /// which also cancels the next scheduled check.
    func toggleFollow(_ login: String) {
        if follow.isFollowing(login) {
            follow.unfollow(login)
        } else if let catalog {
            follow.follow(login, catalog: catalog)
        }
    }

    /// Records a successful catalog load (the first one makes every listed theme known).
    func noteLoad(_ catalog: Catalog) {
        var f = follow
        f.noteLoad(catalog)
        if f != follow { follow = f }
    }

    /// The user has looked at these themes; only new themes from followed artists are recorded.
    func markSeen(_ slugs: Set<String>) {
        let seen = slugs.intersection(newFromFollowed)
        guard !seen.isEmpty else { return }
        follow.markSeen(seen)
    }

    /// The Following view was left: every new theme it showed is seen.
    func leaveFollowing() {
        let shown = followingVisit.end()
        markSeen(shown)
    }

    /// Discover left the screen (the Library was chosen or the window closed).
    func leftDiscover() {
        onScreen = false
        leaveFollowing()
    }

    // MARK: Release alerts

    /// Turning alerts on asks for notification permission; when it's refused the switch goes back off and
    /// `alertsDenied` explains why. Turning them off cancels any scheduled check.
    func setAlerts(_ on: Bool) async {
        guard on else {
            follow.alerts = false
            alertsDenied = false
            return
        }
        guard !follow.follows.isEmpty else { return }
        let granted = await ReleaseAlerts.requestPermission()
        alertsDenied = !granted
        // The last artist may have been unfollowed while the prompt was up.
        follow.alerts = granted && !follow.follows.isEmpty
    }

    /// Notices permission turned off in System Settings since alerts were turned on.
    func refreshAlertPermission() async {
        let denied = await ReleaseAlerts.permissionDenied()
        let show = denied && (follow.alerts || alertsDenied)
        if show != alertsDenied { alertsDenied = show }
    }
}
