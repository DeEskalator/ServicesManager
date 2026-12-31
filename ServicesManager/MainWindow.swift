//
//  MainWindow.swift
//  ServicesManager
//

import SwiftUI

struct MainWindow: View {
    @Environment(ServicesStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    @State private var sidebarSelection: Set<SidebarItem> = [.all]

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $sidebarSelection)
                .navigationSplitViewColumnWidth(min: 225, ideal: 225, max: 400)
        } detail: {
            if store.isUnsupported {
                ContentUnavailableView(
                    "Services Can’t Be Managed",
                    systemImage: "exclamationmark.triangle",
                    description: Text("This version of macOS changed how services are stored. Use System Settings › Keyboard › Keyboard Shortcuts › Services instead.")
                )
            } else {
                ServicesDetail(sidebarSelection: sidebarSelection)
            }
        }
        .frame(minWidth: 760, minHeight: 400)
        .onChange(of: undoManager, initial: true) { store.undoManager = undoManager }
        .task { await store.observeChanges() }
    }
}

#Preview {
    let store = ServicesStore()
    MainWindow()
        .environment(store)
        .environment(ServiceGroups.preview(store: store))
        .frame(width: 950, height: 600)
}
