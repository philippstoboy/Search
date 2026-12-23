import SwiftUI

// Settings › Tabs › Tidy tabs into groups: two small things the model built
// into macOS does with tabs, each only when asked for. Tidy Tabs sorts the
// loose tabs of the space on screen into named groups, and a group just made
// is offered a name for what it holds. Only titles, hosts and paths are read,
// never a page, and never a private tab.

/// A name for the group being named, offered to its field.
struct GroupNameOffer: Equatable {
    let group: UUID
    let name: String
}

@MainActor
enum TidyTabs {
    /// One at a time, whichever window asked: the Mac has one such model.
    static var working = false

    /// Whether the switch does anything here.
    static func offered(_ prefs: Preferences) -> Bool { prefs.tidiesTabs && prefs.usesTabGroups && SmallModel.available }

    static func row(_ tab: Tab) -> TabSorting.Row {
        TabSorting.Row(title: TidyTitles.plain(tab.title), place: TidyTitles.place(of: tab.pageAddress))
    }
}

extension Browser {
    /// The tabs Tidy Tabs may move: loose web pages of this space. A split
    /// stays as it was put together.
    private var tabsToTidy: [Tab] {
        tabs.filter { $0.pin == nil && !$0.shy && !$0.bench && $0.isWeb && group(of: $0) == nil && split(for: $0) == nil }
    }

    var canTidyTabs: Bool { TidyTabs.offered(prefs) && !TidyTabs.working && tabsToTidy.count > 1 }

    func tidyTabs() {
        guard canTidyTabs else { return }
        let asked = tabsToTidy.map { (id: $0.id, row: TidyTabs.row($0)) }
        let here = spaceID
        TidyTabs.working = true
        announce("Tidying tabs…")
        Task { [weak self] in
            let sorted = await TabSorting.groups(of: asked.map(\.row))
            TidyTabs.working = false
            // Another space on screen by now, or the switch turned off: let it go.
            guard let self, self.spaceID == here, TidyTabs.offered(self.prefs) else { return }
            guard let sorted else { return self.announce("Tabs couldn’t be tidied") }
            let made = self.group(sorted.map { group in (group.name, group.rows.map { asked[$0] }) })
            self.announce(made ? "Tabs tidied" : "Nothing to tidy")
        }
    }

    /// The groups the model found, made as one step for ⌘Z. The person went on
    /// browsing meanwhile: a tab closed, moved or gone to another page since
    /// is left as it is.
    private func group(_ sorted: [(name: String, tabs: [(id: Tab.ID, row: TabSorting.Row)])]) -> Bool {
        var made = false
        let naming = editingGroupID
        undoableMove {
            for (name, wanted) in sorted {
                let still = tabsToTidy
                let going = wanted.compactMap { one in
                    still.first { $0.id == one.id && TidyTabs.row($0).place == one.row.place }
                }
                guard going.count > 1 else { continue }
                // Tidied before, and more on the same subject since: one group
                // of that name, not two.
                let group = tabGroups.first { TabSorting.same($0.name, name) }?.id ?? {
                    let id = addTabGroup(containing: going[0])
                    renameTabGroup(id, to: name)
                    return id
                }()
                for tab in going { move(tab, toGroup: group) }
                made = true
            }
        }
        // Named already: no field opens, and one that was open stays so.
        if editingGroupID != naming { editingGroupID = naming }
        return made
    }

    /// A group just made by hand, its name being typed: a name for what it
    /// holds is offered to the field. Dropped with the field (editingGroupID).
    func offerGroupName(for id: UUID) {
        guard TidyTabs.offered(prefs) else { return }
        groupNaming = Task { [weak self] in
            // After this turn of the run loop: by then a group of several
            // has them all, and one made already named has no field.
            await Task.yield()
            guard !Task.isCancelled, let rows = self?.tabs(in: id).filter({ $0.isWeb && !$0.shy }).map(TidyTabs.row),
                  let name = await TabSorting.name(for: rows), !Task.isCancelled,
                  let self, self.editingGroupID == id else { return }
            self.groupNameOffer = GroupNameOffer(group: id, name: name)
        }
    }
}

/// A name field that takes the offer in place of the "Group 3" it opened
/// with, selected as that was, so typing still replaces it and Esc still
/// leaves the group as it is called. Not once anything has been typed.
struct TakesNameOffer: ViewModifier {
    @ObservedObject var browser: Browser
    let group: TabGroup
    @Binding var draft: String

    func body(content: Content) -> some View {
        content.onChange(of: browser.groupNameOffer) { _, offer in
            guard let offer, offer.group == group.id, draft == group.name else { return }
            let editor = browser.window?.firstResponder as? NSTextView ?? NSApp.keyWindow?.firstResponder as? NSTextView
            // Half a character in an input method isn't in the draft yet.
            guard editor?.hasMarkedText() != true else { return }
            draft = offer.name
            // Once the field has the new words; only its own editor.
            DispatchQueue.main.async {
                if let editor, editor.string == offer.name { editor.selectAll(nil) }
            }
        }
    }
}
