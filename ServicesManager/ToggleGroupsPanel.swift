//
//  ToggleGroupsPanel.swift
//  ServicesManager
//

import SwiftUI

/// The floating "Toggle Services" window, opened from any app through the Services menu.
///
/// It's a non-activating panel, so it can take keyboard input while the app you were
/// using stays in front.
final class ToggleGroupsPanel: NSPanel {
    init(store: ServicesStore, groups: ServiceGroups) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 260),
            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: true
        )
        title = String(localized: "Toggle Services")
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        contentView = NSHostingView(
            rootView: ToggleGroupsView()
                .environment(store)
                .environment(groups)
        )
        center()
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { close() }
}

private struct ToggleGroupsView: View {
    @Environment(ServicesStore.self) private var store
    @Environment(ServiceGroups.self) private var groups
    @State private var filter = ""
    @FocusState private var isFilterFocused: Bool

    var body: some View {
        let matches = groups.groups.filter { filter.isEmpty || $0.title.localizedStandardContains(filter) }
        VStack(spacing: 0) {
            TextField("Filter Groups", text: $filter)
                .textFieldStyle(.roundedBorder)
                .focused($isFilterFocused)
                .onSubmit {
                    if let first = matches.first { store.toggle(first) } else { NSSound.beep() }
                    isFilterFocused = true
                }
                .padding(10)
            List(matches) { group in
                HStack {
                    GroupCheckbox(group: group)
                    Text(group.title)
                }
            }
            .overlay {
                if matches.isEmpty {
                    ContentUnavailableView(
                        "No Groups",
                        systemImage: "folder",
                        description: Text("Create groups in Services Manager.")
                    )
                }
            }
            Text("Return toggles the first group.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
        }
        .frame(minWidth: 280, minHeight: 240)
        .onAppear { isFilterFocused = true }
    }
}

extension ServiceGroups {
    /// One group in each state: on, mixed, off and empty.
    static func preview(store: ServicesStore) -> ServiceGroups {
        let on = store.services.filter(\.inServicesMenu).prefix(2).map(\.id)
        let off = store.services.filter { !$0.inServicesMenu }.prefix(2).map(\.id)
        return ServiceGroups(groups: [
            ServiceGroup(title: "Writing", serviceIDs: Set(on)),
            ServiceGroup(title: "Development", serviceIDs: Set(on + off)),
            ServiceGroup(title: "Photos", serviceIDs: Set(off)),
            ServiceGroup(title: "Empty"),
        ])
    }
}

#Preview {
    let store = ServicesStore()
    ToggleGroupsView()
        .environment(store)
        .environment(ServiceGroups.preview(store: store))
        .frame(width: 300, height: 260)
}
