//
//  UpdateCommands.swift
//  ServicesManager
//

import SwiftUI

/// The update items in the app menu, below About.
struct UpdateCommands: Commands {
    let updater: Updater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            UpdateMenuItems(updater: updater)
        }
    }
}

private struct UpdateMenuItems: View {
    @Bindable var updater: Updater

    var body: some View {
        // Dimmed while Sparkle is already checking in the background.
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
        Menu("Automatic Updates") {
            Picker("Check for Updates", selection: $updater.automaticChecks) {
                Text("Never").tag(UpdateCheckInterval?.none)
                ForEach(UpdateCheckInterval.allCases) { interval in
                    Text(interval.title).tag(Optional(interval))
                }
            }
            .pickerStyle(.inline)
            Toggle("Download and Install Automatically", isOn: $updater.installsAutomatically)
                .disabled(updater.automaticChecks == nil)
        }
    }
}
