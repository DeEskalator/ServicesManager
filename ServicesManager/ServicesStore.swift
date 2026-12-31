//
//  ServicesStore.swift
//  ServicesManager
//

import AppKit
import CoreTransferable
import Observation
import UniformTypeIdentifiers

struct ServiceItem: Identifiable, Hashable {
    let id: String
    let title: String
    let category: String
    let source: String
    let bundlePath: String?
    let isWorkflow: Bool
    let isShortcut: Bool
    var inServicesMenu: Bool
    var inContextMenu: Bool
    var shortcut: ServiceShortcut?

    var shortcutName: String { shortcut?.displayName ?? "" }

    /// `Bool` isn't `Comparable`. The first click on a column sorts ascending, so on comes first.
    var activeSortKey: Int { inServicesMenu ? 0 : 1 }
    var contextMenuSortKey: Int { inContextMenu ? 0 : 1 }

    /// Shortcuts have a placeholder path that doesn't exist on disk.
    var fileURL: URL? {
        guard let bundlePath, bundlePath.hasPrefix("/") else { return nil }
        return URL(filePath: bundlePath)
    }
}

/// Dragged from the services table onto a group.
struct ServiceReference: Codable, Transferable {
    let id: ServiceItem.ID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .serviceReference)
    }
}

extension UTType {
    nonisolated static let serviceReference = UTType(exportedAs: "net.dog-cow.servicesmanager.service-reference")
}

@Observable
final class ServicesStore {
    private(set) var services: [ServiceItem] = []
    private(set) var isUnsupported = false

    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private var entries: [ServiceItem.ID: any ServiceEntry] = [:]

    /// Services that were in context menus when they were turned off, so turning them
    /// back on restores that too.
    @ObservationIgnored private var restoresContextMenu: Set<ServiceItem.ID> {
        didSet { UserDefaults.standard.set(restoresContextMenu.sorted(), forKey: "RestoresContextMenu") }
    }

    init() {
        restoresContextMenu = Set(UserDefaults.standard.stringArray(forKey: "RestoresContextMenu") ?? [])
        reload()
    }

    var categories: [String] {
        Set(services.map(\.category)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: Loading

    func reload() {
        guard let loaded = PrivateServicesAPI.loadEntries() else {
            isUnsupported = true
            return
        }
        entries = [:]
        var items: [ServiceItem] = []
        for entry in loaded {
            guard let id = entry.serviceIdentifier, entries[id] == nil else { continue }
            entries[id] = entry
            items.append(Self.item(id: id, entry: entry))
        }
        services = items
    }

    /// Follows changes made elsewhere, such as in System Settings or by installing an app.
    func observeChanges() async {
        let name = Notification.Name("NSServicesChangedNotification")
        let changes = DistributedNotificationCenter.default().notifications(named: name).map { _ in }
        for await _ in changes {
            PrivateServicesAPI.log("services changed")
            reload()
        }
    }

    private static func item(id: String, entry: any ServiceEntry) -> ServiceItem {
        let source = if entry.isShortcut {
            String(localized: "Shortcuts")
        } else if entry.isWorkflow {
            String(localized: "Workflow")
        } else {
            entry.bundlePath.map { URL(filePath: $0).deletingPathExtension().lastPathComponent } ?? ""
        }
        return ServiceItem(
            id: id,
            title: entry.menuItemTitle ?? id,
            category: entry.localizedCategoryTitle ?? String(localized: "General"),
            source: source,
            bundlePath: entry.bundlePath,
            isWorkflow: entry.isWorkflow,
            isShortcut: entry.isShortcut,
            inServicesMenu: entry.isAvailableInServicesMenu,
            inContextMenu: entry.isAvailableInServicesMenu && entry.isAvailableInContextMenu,
            shortcut: PrivateServicesAPI.shortcut(of: entry)
        )
    }

    // MARK: Changing

    func setInServicesMenu(_ isOn: Bool, for ids: Set<ServiceItem.ID>) {
        let name = isOn ? String(localized: "Turn On Services") : String(localized: "Turn Off Services")
        change(ids.filter { entries[$0]?.isAvailableInServicesMenu != isOn }, actionName: name) { id, entry in
            if isOn {
                entry.isAvailableInServicesMenu = true
                if restoresContextMenu.remove(id) != nil { entry.isAvailableInContextMenu = true }
            } else {
                if entry.isAvailableInContextMenu { restoresContextMenu.insert(id) }
                // A service that is off can't be in context menus either.
                entry.isAvailableInServicesMenu = false
                entry.isAvailableInContextMenu = false
            }
        }
    }

    func setInContextMenu(_ isOn: Bool, for ids: Set<ServiceItem.ID>) {
        change(ids, actionName: String(localized: "Change Context Menu")) { _, entry in
            entry.isAvailableInContextMenu = isOn
        }
    }

    /// Passing nil removes the shortcut.
    func setShortcut(keyEquivalent: String?, modifiers: UInt = 0, for id: ServiceItem.ID) {
        change([id], actionName: String(localized: "Change Keyboard Shortcut")) { _, entry in
            PrivateServicesAPI.setShortcut(keyEquivalent: keyEquivalent, modifiers: modifiers, on: entry)
        }
    }

    func restoreDefaults(for ids: Set<ServiceItem.ID>) {
        change(ids, actionName: String(localized: "Restore Defaults")) { id, entry in
            restoresContextMenu.remove(id)
            entry.resetToDefaultKeyboardShortcut()
            entry.resetToDefaultAvailability()
        }
    }

    private func change(
        _ ids: Set<ServiceItem.ID>,
        actionName: String,
        _ body: (ServiceItem.ID, any ServiceEntry) -> Void
    ) {
        let before = services.filter { ids.contains($0.id) }
        guard !before.isEmpty else { return }
        for id in ids {
            if let entry = entries[id] { body(id, entry) }
        }
        commit(ids)
        registerUndo(restoring: before, actionName: actionName)
    }

    private func registerUndo(restoring items: [ServiceItem], actionName: String) {
        undoManager?.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.restore(items, actionName: actionName) }
        }
        undoManager?.setActionName(actionName)
    }

    private func restore(_ items: [ServiceItem], actionName: String) {
        change(Set(items.map(\.id)), actionName: actionName) { id, entry in
            guard let item = items.first(where: { $0.id == id }) else { return }
            entry.isAvailableInServicesMenu = item.inServicesMenu
            entry.isAvailableInContextMenu = item.inContextMenu
            if PrivateServicesAPI.shortcut(of: entry) != item.shortcut {
                PrivateServicesAPI.setShortcut(
                    keyEquivalent: item.shortcut?.keyEquivalent,
                    modifiers: item.shortcut?.modifiers ?? 0,
                    on: entry
                )
            }
        }
    }

    private func commit(_ ids: Set<ServiceItem.ID>) {
        var updated = services
        for index in updated.indices where ids.contains(updated[index].id) {
            let id = updated[index].id
            if let entry = entries[id] { updated[index] = Self.item(id: id, entry: entry) }
        }
        services = updated
        PrivateServicesAPI.save(ids.compactMap { entries[$0] })
    }

    // MARK: Files

    func revealInFinder(_ items: [ServiceItem]) {
        NSWorkspace.shared.activateFileViewerSelecting(items.compactMap(\.fileURL))
    }

    func moveToTrash(_ items: [ServiceItem]) async throws {
        let urls = items.filter(\.isWorkflow).compactMap(\.fileURL)
        defer {
            NSUpdateDynamicServices()
            reload()
        }
        _ = try await NSWorkspace.shared.recycle(urls)
    }
}
