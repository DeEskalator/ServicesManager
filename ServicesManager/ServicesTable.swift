//
//  ServicesTable.swift
//  ServicesManager
//

import SwiftUI
import UniformTypeIdentifiers

struct ServicesTable: View {
    @Environment(ServicesStore.self) private var store
    @Environment(ServiceGroups.self) private var groups
    let items: [ServiceItem]
    @Binding var selection: Set<ServiceItem.ID>
    @Binding var sortOrder: [KeyPathComparator<ServiceItem>]
    let selectedGroups: [ServiceGroup]
    let onTrash: ([ServiceItem]) -> Void

    @State private var recordingID: ServiceItem.ID?

    var body: some View {
        Table(of: ServiceItem.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Service", value: \.title) { item in
                Label {
                    Text(item.title)
                } icon: {
                    ServiceIcon(path: item.bundlePath, isShortcut: item.isShortcut)
                }
                .help(item.title)
            }
            .width(min: 160, ideal: 280)

            TableColumn("Source", value: \.source) { item in
                Text(item.source).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 120)

            TableColumn("Shortcut", value: \.shortcutName) { item in
                ShortcutCell(
                    displayName: item.shortcut?.displayName,
                    isRecording: Binding { recordingID == item.id } set: { isRecording in
                        if isRecording {
                            selection = [item.id]
                            recordingID = item.id
                        } else if recordingID == item.id {
                            recordingID = nil
                        }
                    }
                ) { key, modifiers in
                    store.setShortcut(keyEquivalent: key, modifiers: modifiers, for: item.id)
                }
            }
            .width(min: 90, ideal: 100)

            TableColumn("Active", value: \.activeSortKey) { item in
                Toggle("Active", isOn: Binding { item.inServicesMenu } set: {
                    store.setInServicesMenu($0, for: affectedIDs(by: item))
                })
                .toggleStyle(.checkbox)
                .labelsHidden()
            }
            .width(60)
            .alignment(.center)

            TableColumn("Context Menu", value: \.contextMenuSortKey) { item in
                Toggle("Context Menu", isOn: Binding { item.inContextMenu } set: {
                    let ids = affectedIDs(by: item)
                    let activeIDs = items.filter { ids.contains($0.id) && $0.inServicesMenu }.map(\.id)
                    store.setInContextMenu($0, for: Set(activeIDs))
                })
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(!item.inServicesMenu)
            }
            .width(105)
            .alignment(.center)
        } rows: {
            ForEach(items) { item in
                TableRow(item)
                    .draggable(ServiceReference(id: item.id))
            }
        }
        .contextMenu(forSelectionType: ServiceItem.ID.self) { ids in
            ServiceMenu(
                items: items.filter { ids.contains($0.id) },
                selectedGroups: selectedGroups,
                onRecord: { recordingID = $0 },
                onTrash: onTrash
            )
        }
        .onDeleteCommand(perform: selectedGroups.isEmpty || selection.isEmpty ? nil : {
            for group in selectedGroups { groups.remove(selection, from: group.id) }
        })
    }

    /// Clicking a checkbox in a selected row applies to the whole selection.
    private func affectedIDs(by item: ServiceItem) -> Set<ServiceItem.ID> {
        guard selection.contains(item.id) else { return [item.id] }
        return selection.intersection(items.map(\.id))
    }
}

private struct ServiceMenu: View {
    @Environment(ServicesStore.self) private var store
    @Environment(ServiceGroups.self) private var groups
    let items: [ServiceItem]
    let selectedGroups: [ServiceGroup]
    let onRecord: (ServiceItem.ID) -> Void
    let onTrash: ([ServiceItem]) -> Void

    var body: some View {
        if !items.isEmpty {
            let ids = Set(items.map(\.id))
            Button("Turn On") { store.setInServicesMenu(true, for: ids) }
                .disabled(items.allSatisfy(\.inServicesMenu))
            Button("Turn Off") { store.setInServicesMenu(false, for: ids) }
                .disabled(!items.contains(where: \.inServicesMenu))
            Button("Turn Off in Context Menu") {
                store.setInContextMenu(false, for: Set(items.filter(\.inContextMenu).map(\.id)))
            }
            .disabled(!items.contains(where: \.inContextMenu))
            Divider()
            if items.count == 1, let item = items.first {
                Button("Change Shortcut") { onRecord(item.id) }
                Button("Remove Shortcut") { store.setShortcut(keyEquivalent: nil, for: item.id) }
                    .disabled(item.shortcut == nil)
            }
            Button("Restore Defaults") { store.restoreDefaults(for: ids) }
            Divider()
            Menu("Add to Group") {
                ForEach(groups.groups) { group in
                    Button(group.title) { groups.insert(ids, into: group.id) }
                }
                if !groups.groups.isEmpty { Divider() }
                Button("New Group") { groups.add(containing: ids) }
            }
            if !selectedGroups.isEmpty {
                Button("Remove from Group") {
                    for group in selectedGroups { groups.remove(ids, from: group.id) }
                }
            }
            Divider()
            Button("Reveal in Finder") { store.revealInFinder(items) }
                .disabled(!items.contains { $0.fileURL != nil })
            if items.allSatisfy(\.isWorkflow) {
                Button("Move to Trash…", role: .destructive) { onTrash(items) }
            }
        }
    }
}

private struct ServiceIcon: View {
    let path: String?
    let isShortcut: Bool

    var body: some View {
        Image(nsImage: ServiceIconCache.icon(path: path, isShortcut: isShortcut))
            .resizable()
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
    }
}

private enum ServiceIconCache {
    private static var icons: [String: NSImage] = [:]

    static func icon(path: String?, isShortcut: Bool) -> NSImage {
        let workspace = NSWorkspace.shared
        let resolved = isShortcut
            ? workspace.urlForApplication(withBundleIdentifier: "com.apple.shortcuts")?.path(percentEncoded: false)
            : path
        guard let resolved else { return workspace.icon(for: .applicationBundle) }
        if let cached = icons[resolved] { return cached }
        let icon = workspace.icon(forFile: resolved)
        icons[resolved] = icon
        return icon
    }
}
