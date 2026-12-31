//
//  ServicesDetail.swift
//  ServicesManager
//

import SwiftUI

struct ServicesDetail: View {
    @Environment(ServicesStore.self) private var store
    @Environment(ServiceGroups.self) private var groups
    let sidebarSelection: Set<SidebarItem>

    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    @State private var selection: Set<ServiceItem.ID> = []
    @State private var sortOrder = [KeyPathComparator(\ServiceItem.source)]
    @State private var pendingConfirmation: Confirmation?
    @State private var trashError: String?

    var body: some View {
        let items = visibleItems
        ServicesTable(
            items: items,
            selection: $selection,
            sortOrder: $sortOrder,
            selectedGroups: selectedGroups,
            onTrash: { pendingConfirmation = .trash($0) }
        )
        .alternatingRowBackgrounds(items.isEmpty ? .disabled : .enabled)
        .overlay {
            if items.isEmpty {
                EmptyServicesView(searchText: searchText, isShowingGroup: !selectedGroups.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                StatusBar(total: items.count, active: items.count(where: \.inServicesMenu))
            }
        }
        .searchable(text: $searchText, prompt: "Search")
        .searchFocused($isSearchFocused)
        .focusedSceneValue(\.searchFocus, $isSearchFocused)
        .toolbar {
            ToolbarItem {
                Menu("Actions", systemImage: "ellipsis") {
                    Button("Turn On All Shown…") { pendingConfirmation = .turnOn(items) }
                    Button("Turn Off All Shown…") { pendingConfirmation = .turnOff(items) }
                    Divider()
                    Button("Restore Defaults for All Services…") { pendingConfirmation = .restoreAll }
                }
            }
        }
        .navigationTitle("Services Manager")
        .onChange(of: sidebarSelection) { selection = [] }
        .confirmationDialog(
            pendingConfirmation?.title ?? "",
            isPresented: Binding { pendingConfirmation != nil } set: { if !$0 { pendingConfirmation = nil } },
            presenting: pendingConfirmation
        ) { confirmation in
            Button(confirmation.buttonTitle, role: confirmation.isDestructive ? .destructive : nil) {
                perform(confirmation)
            }
        } message: { confirmation in
            Text(confirmation.message)
        }
        .alert(
            "Couldn’t Move to Trash",
            isPresented: Binding { trashError != nil } set: { if !$0 { trashError = nil } }
        ) {
        } message: {
            Text(trashError ?? "")
        }
    }

    private var selectedGroups: [ServiceGroup] {
        groups.groups.filter { sidebarSelection.contains(.group($0.id)) }
    }

    private var visibleItems: [ServiceItem] {
        let groupIDs = selectedGroups.reduce(into: Set()) { $0.formUnion($1.serviceIDs) }
        return store.services
            .filter { item in
                sidebarSelection.contains(.all)
                    || sidebarSelection.contains(.category(item.category))
                    || (item.isWorkflow && sidebarSelection.contains(.workflows))
                    || groupIDs.contains(item.id)
            }
            .filter { item in
                searchText.isEmpty
                    || item.title.localizedStandardContains(searchText)
                    || item.source.localizedStandardContains(searchText)
            }
            // Services that are equal in the chosen column stay alphabetical.
            .sorted(using: sortOrder + [KeyPathComparator(\.title, comparator: .localizedStandard)])
    }

    private func perform(_ confirmation: Confirmation) {
        switch confirmation {
        case .turnOn(let items):
            store.setInServicesMenu(true, for: Set(items.map(\.id)))
        case .turnOff(let items):
            store.setInServicesMenu(false, for: Set(items.map(\.id)))
        case .restoreAll:
            store.restoreDefaults(for: Set(store.services.map(\.id)))
        case .trash(let items):
            Task {
                do {
                    try await store.moveToTrash(items)
                } catch {
                    trashError = error.localizedDescription
                }
            }
        }
    }
}

/// Edit > Find, which moves the insertion point to the search field.
struct FindCommands: Commands {
    @FocusedValue(\.searchFocus) private var searchFocus

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("Find") { searchFocus?.wrappedValue = true }
                .keyboardShortcut("f")
                .disabled(searchFocus == nil)
        }
    }
}

private extension FocusedValues {
    @Entry var searchFocus: FocusState<Bool>.Binding?
}

private enum Confirmation {
    case turnOn([ServiceItem])
    case turnOff([ServiceItem])
    case restoreAll
    case trash([ServiceItem])

    var title: String {
        switch self {
        case .turnOn(let items): String(localized: "Turn on \(items.count) services?")
        case .turnOff(let items): String(localized: "Turn off \(items.count) services?")
        case .restoreAll: String(localized: "Restore the defaults for all services?")
        case .trash(let items):
            items.count == 1
                ? String(localized: "Move “\(items[0].title)” to the Trash?")
                : String(localized: "Move \(items.count) services to the Trash?")
        }
    }

    var message: String {
        switch self {
        case .turnOn: String(localized: "They’ll appear in the Services menu.")
        case .turnOff: String(localized: "They’ll be removed from the Services menu and context menus.")
        case .restoreAll: String(localized: "This resets which services are on and all of their keyboard shortcuts.")
        case .trash: String(localized: "The workflow files are moved to the Trash.")
        }
    }

    var buttonTitle: String {
        switch self {
        case .turnOn: String(localized: "Turn On")
        case .turnOff: String(localized: "Turn Off")
        case .restoreAll: String(localized: "Restore Defaults")
        case .trash: String(localized: "Move to Trash")
        }
    }

    var isDestructive: Bool {
        switch self {
        case .turnOn: false
        case .turnOff, .restoreAll, .trash: true
        }
    }
}

private struct EmptyServicesView: View {
    let searchText: String
    let isShowingGroup: Bool

    var body: some View {
        if !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else if isShowingGroup {
            ContentUnavailableView(
                "Empty Group",
                systemImage: "folder",
                description: Text("Drag services here from another list, or Control-click a service and choose Add to Group.")
            )
        } else {
            ContentUnavailableView("No Services", systemImage: "gearshape.2")
        }
    }
}

private struct StatusBar: View {
    let total: Int
    let active: Int

    @State private var limit = ContextMenuLimit.load()
    @State private var isShowingRestartNote = false
    @AppStorage("SuppressContextLimitNote") private var suppressesRestartNote = false

    var body: some View {
        HStack {
            Text("\(active) of \(total) on")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Picker("Number allowed in context menu:", selection: $limit) {
                Text("None").tag(0)
                ForEach(options, id: \.self) { Text($0, format: .number).tag($0) }
                Divider()
                Text("Unlimited").tag(ContextMenuLimit.unlimited)
            }
            .fixedSize()
            .help("The most services that appear directly in a context menu. When there are more, they move into a Services submenu.")
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .frame(height: 35) // 36 with the divider
        .background(.bar)
        .onChange(of: limit) {
            ContextMenuLimit.save(limit)
            isShowingRestartNote = !suppressesRestartNote
        }
        .alert("Running apps must be restarted for this change to take effect.", isPresented: $isShowingRestartNote) {
        } message: {
            Text("Newly opened apps use the new setting.")
        }
        .dialogSuppressionToggle(isSuppressed: $suppressesRestartNote)
    }

    /// Includes a value set outside the app, so the picker always has a matching tag.
    private var options: [Int] {
        let standard = Array(1...10)
        let isListed = limit == 0 || limit == ContextMenuLimit.unlimited || standard.contains(limit)
        return isListed ? standard : standard + [limit]
    }
}
