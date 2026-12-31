//
//  ServicesManagerApp.swift
//  ServicesManager
//

import SwiftUI

@main
struct ServicesManagerApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        Window("Services Manager", id: "main") {
            MainWindow()
                .environment(appDelegate.store)
                .environment(appDelegate.groups)
        }
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Group") { appDelegate.groups.add() }
                    .keyboardShortcut("n")
                Button("Toggle Groups…") { appDelegate.showTogglePanel() }
                    .keyboardShortcut("t")
            }
            FindCommands()
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton("Check for Updates…", updater: appDelegate.updater)
            }
        }

        Settings {
            UpdatesSettings(updater: appDelegate.updater)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = ServicesStore()
    let groups = ServiceGroups()
    let updater = Updater()
    private lazy var togglePanel = ToggleGroupsPanel(store: store, groups: groups)

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Undocumented AppKit default: handling our own service shouldn't bring the app forward.
        UserDefaults.standard.register(defaults: ["NSShouldActivateForServiceRequest": false])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        if !UserDefaults.standard.bool(forKey: "HasRunBefore") {
            UserDefaults.standard.set(true, forKey: "HasRunBefore")
            NSUpdateDynamicServices()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func showTogglePanel() {
        togglePanel.makeKeyAndOrderFront(nil)
    }

    /// Named by `NSMessage` in Info.plist.
    @objc func toggleServiceGroup(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        showTogglePanel()
    }
}
