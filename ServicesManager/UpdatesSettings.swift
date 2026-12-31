//
//  UpdatesSettings.swift
//  ServicesManager
//

import SwiftUI

/// The Settings window: whether and how often to check for updates.
struct UpdatesSettings: View {
    @Bindable var updater: Updater

    var body: some View {
        Form {
            Section {
                Toggle("Automatically check for updates", isOn: $updater.checksAutomatically)
                Group {
                    Picker("Check", selection: $updater.checkInterval) {
                        ForEach(UpdateCheckInterval.allCases) { interval in
                            Text(interval.title)
                        }
                    }
                    Toggle("Automatically download and install updates", isOn: $updater.downloadsAutomatically)
                }
                .disabled(!updater.checksAutomatically)
            }
            Section {
                LabeledContent {
                    CheckForUpdatesButton("Check Now", updater: updater)
                } label: {
                    Text("Last checked")
                    // Reading the date again every minute also keeps the relative text current.
                    TimelineView(.everyMinute) { _ in
                        if let date = updater.lastCheckDate {
                            Text(date, format: .relative(presentation: .named))
                        } else {
                            Text("Never")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 450)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Dimmed while Sparkle is already checking in the background.
struct CheckForUpdatesButton: View {
    let title: LocalizedStringKey
    let updater: Updater

    init(_ title: LocalizedStringKey, updater: Updater) {
        self.title = title
        self.updater = updater
    }

    var body: some View {
        Button(title) { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
    }
}

#Preview {
    UpdatesSettings(updater: .preview)
}
