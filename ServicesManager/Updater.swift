//
//  Updater.swift
//  ServicesManager
//

import Foundation
import Observation
import Sparkle

/// Mirrors Sparkle's updater for SwiftUI. Sparkle stores the preferences itself and can change them too,
/// such as when it asks whether to check automatically.
@Observable
final class Updater {
    private(set) var canCheckForUpdates = false
    private var checksAutomatically = false
    private var checkInterval = UpdateCheckInterval.daily
    private var downloadsAutomatically = false

    @ObservationIgnored private let controller = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init() {
        observe(\.canCheckForUpdates) { $0.canCheckForUpdates = $1 }
        observe(\.automaticallyChecksForUpdates) { $0.checksAutomatically = $1 }
        observe(\.updateCheckInterval) { $0.checkInterval = UpdateCheckInterval(closestTo: $1) }
        observe(\.automaticallyDownloadsUpdates) { $0.downloadsAutomatically = $1 }
    }

    /// How often to check, or nil to never check automatically.
    var automaticChecks: UpdateCheckInterval? {
        get { checksAutomatically ? checkInterval : nil }
        set {
            if let newValue { controller.updater.updateCheckInterval = newValue.rawValue }
            controller.updater.automaticallyChecksForUpdates = newValue != nil
        }
    }

    var installsAutomatically: Bool {
        get { downloadsAutomatically }
        set { controller.updater.automaticallyDownloadsUpdates = newValue }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// Calls `update` with the current value, then with every new one. Sparkle changes these on the main thread.
    private func observe<Value>(
        _ keyPath: KeyPath<SPUUpdater, Value>,
        update: @escaping @MainActor (Updater, Value) -> Void
    ) {
        observations.append(controller.updater.observe(keyPath, options: .initial) { [weak self] sparkle, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                update(self, sparkle[keyPath: keyPath])
            }
        })
    }
}

/// The intervals the app menu offers for Sparkle's `updateCheckInterval`, in seconds.
enum UpdateCheckInterval: TimeInterval, CaseIterable, Identifiable {
    case daily = 86_400
    case weekly = 604_800
    case monthly = 2_592_000

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        }
    }

    init(closestTo seconds: TimeInterval) {
        self = Self.allCases.min { abs($0.rawValue - seconds) < abs($1.rawValue - seconds) } ?? .daily
    }
}
