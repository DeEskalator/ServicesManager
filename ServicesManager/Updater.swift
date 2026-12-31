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

    var checksAutomatically = false {
        didSet {
            guard let sparkle, sparkle.automaticallyChecksForUpdates != checksAutomatically else { return }
            sparkle.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    var downloadsAutomatically = false {
        didSet {
            guard let sparkle, sparkle.automaticallyDownloadsUpdates != downloadsAutomatically else { return }
            sparkle.automaticallyDownloadsUpdates = downloadsAutomatically
        }
    }

    var checkInterval = UpdateCheckInterval.daily {
        didSet {
            guard let sparkle, UpdateCheckInterval(closestTo: sparkle.updateCheckInterval) != checkInterval else { return }
            sparkle.updateCheckInterval = checkInterval.rawValue
        }
    }

    /// Not observable: Sparkle doesn't announce new check dates.
    var lastCheckDate: Date? { sparkle?.lastUpdateCheckDate }

    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    private var sparkle: SPUUpdater? { controller?.updater }

    init() {
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        observe(controller.updater, \.canCheckForUpdates) { $0.canCheckForUpdates = $1 }
        observe(controller.updater, \.automaticallyChecksForUpdates) { $0.checksAutomatically = $1 }
        observe(controller.updater, \.automaticallyDownloadsUpdates) { $0.downloadsAutomatically = $1 }
        observe(controller.updater, \.updateCheckInterval) { $0.checkInterval = UpdateCheckInterval(closestTo: $1) }
    }

    /// For Xcode Previews, which can't create Sparkle's updater.
    private init(previewChecksAutomatically: Bool) {
        controller = nil
        canCheckForUpdates = true
        checksAutomatically = previewChecksAutomatically
    }

    static var preview: Updater { Updater(previewChecksAutomatically: true) }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// Calls `update` with the current value, then with every new one. Sparkle changes these on the main thread.
    private func observe<Value>(
        _ sparkle: SPUUpdater,
        _ keyPath: KeyPath<SPUUpdater, Value>,
        update: @escaping @MainActor (Updater, Value) -> Void
    ) {
        observations.append(sparkle.observe(keyPath, options: .initial) { [weak self] sparkle, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                update(self, sparkle[keyPath: keyPath])
            }
        })
    }
}

/// The intervals Settings offers for Sparkle's `updateCheckInterval`, in seconds.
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
