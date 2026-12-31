//
//  Sidebar.swift
//  ServicesManager
//

import SwiftUI

enum SidebarItem: Hashable {
    case all
    case workflows
    case category(String)
    case group(ServiceGroup.ID)
}

struct Sidebar: View {
    @Environment(ServicesStore.self) private var store
    @Environment(ServiceGroups.self) private var groups
    @Binding var selection: Set<SidebarItem>
    @State private var groupPendingDeletion: ServiceGroup?
    @FocusState private var editedGroup: ServiceGroup.ID?

    var body: some View {
        @Bindable var groups = groups
        ScrollViewReader { proxy in
            List(selection: $selection) {
                Section("Library") {
                    Label("All Services", systemImage: "gearshape.2")
                        .tag(SidebarItem.all)
                    Label("Workflows", systemImage: "flowchart")
                        .tag(SidebarItem.workflows)
                }
                Section("Categories") {
                    ForEach(store.categories, id: \.self) { category in
                        Label(category, systemImage: Self.symbol(forCategory: category))
                            .tag(SidebarItem.category(category))
                    }
                }
                Section("Groups") {
                    ForEach($groups.groups) { $group in
                        GroupRow(group: $group, editedGroup: $editedGroup) { groupPendingDeletion = group }
                            .tag(SidebarItem.group(group.id))
                            .id(SidebarItem.group(group.id))
                    }
                }
            }
            // The list can do this by itself, but not for rows added since the window opened.
            .onKeyPress(.return) {
                // While a name is being edited, Return ends the editing instead.
                guard editedGroup == nil, selection.count == 1, case .group(let id) = selection.first
                else { return .ignored }
                editedGroup = id
                return .handled
            }
            .onChange(of: groups.groupAwaitingName) { _, id in
                guard let id else { return }
                selection = [.group(id)]
                // Its row has to be on screen before the name can be edited. Scrolling in the same
                // update as the selection change leaves the old row highlighted too.
                Task {
                    proxy.scrollTo(SidebarItem.group(id))
                    editedGroup = id
                    groups.groupAwaitingName = nil
                }
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Divider()
                Button("New Group", systemImage: "plus") {
                    groups.add()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .help("New Group")
                .padding(.horizontal, 6)
                .frame(height: 35) // Lines the divider up with the one above the status bar.
            }
        }
        .confirmationDialog(
            "Delete the group “\(groupPendingDeletion?.title ?? "")”?",
            isPresented: Binding { groupPendingDeletion != nil } set: { if !$0 { groupPendingDeletion = nil } },
            presenting: groupPendingDeletion
        ) { group in
            Button("Delete Group", role: .destructive) {
                selection.remove(.group(group.id))
                if selection.isEmpty { selection = [.all] }
                groups.delete(group.id)
            }
        } message: { _ in
            Text("The services in it aren’t changed.")
        }
    }

    /// Category titles come from AppKit already localized, so unknown ones get a generic symbol.
    private static func symbol(forCategory category: String) -> String {
        switch category {
        case "Pictures": "photo"
        case "Internet": "globe"
        case "Files and Folders": "folder"
        case "Messaging": "envelope"
        case "Searching": "magnifyingglass"
        case "Text": "textformat"
        case "Development": "hammer"
        case "Shortcuts": "square.2.layers.3d"
        default: "square.grid.2x2"
        }
    }
}

private struct GroupRow: View {
    @Environment(ServiceGroups.self) private var groups
    @Binding var group: ServiceGroup
    let editedGroup: FocusState<ServiceGroup.ID?>.Binding
    let onDelete: () -> Void

    @State private var titleBeforeEditing = ""
    private var isTitleFocused: Bool { editedGroup.wrappedValue == group.id }

    var body: some View {
        HStack {
            GroupCheckbox(group: group)
            TextField("Group Name", text: $group.title)
                .labelsHidden()
                .focused(editedGroup, equals: group.id)
                .onChange(of: isTitleFocused) {
                    if isTitleFocused {
                        titleBeforeEditing = group.title
                    } else if group.title.allSatisfy(\.isWhitespace) {
                        group.title = titleBeforeEditing
                    }
                }
                .overlay {
                    // Catches clicks until the name is being edited, so only a double-click starts it.
                    // Turning off hit testing on the field instead would also break Return.
                    if !isTitleFocused {
                        Color.clear
                            .contentShape(.rect)
                            .simultaneousGesture(TapGesture(count: 2).onEnded { editedGroup.wrappedValue = group.id })
                    }
                }
        }
        .contentShape(.rect)
        .dropDestination(for: ServiceReference.self) { references, _ in
            groups.insert(Set(references.map(\.id)), into: group.id)
        }
        .contextMenu {
            RenameButton()
            Button("Delete Group…", systemImage: "trash", role: .destructive, action: onDelete)
        }
        .renameAction { editedGroup.wrappedValue = group.id }
    }
}

/// On, off or mixed, depending on how many of the group's services are on.
struct GroupCheckbox: View {
    @Environment(ServicesStore.self) private var store
    let group: ServiceGroup

    var body: some View {
        let state = GroupState(group, services: store.services)
        // Two sources is what makes SwiftUI draw the mixed state.
        let sources = [
            Binding { state == .on || state == .mixed } set: { _ in },
            Binding { state == .on } set: { _ in store.toggle(group) },
        ]
        Toggle(sources: sources, isOn: \.self) {
            Text("Turn on \(group.title)")
        }
        .toggleStyle(.checkbox)
        .labelsHidden()
        .disabled(state == .empty)
    }
}
