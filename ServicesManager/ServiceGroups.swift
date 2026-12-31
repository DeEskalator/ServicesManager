//
//  ServiceGroups.swift
//  ServicesManager
//

import Foundation
import Observation

struct ServiceGroup: Identifiable, Hashable, Codable {
    var id = UUID()
    var title: String
    /// May contain services that aren't currently installed, so a group survives
    /// an app being removed and reinstalled.
    var serviceIDs: Set<ServiceItem.ID> = []
}

@Observable
final class ServiceGroups {
    var groups: [ServiceGroup] {
        didSet { save() }
    }

    /// A group that was just created. The sidebar starts editing its name and clears this.
    var groupAwaitingName: ServiceGroup.ID?

    private static let defaultsKey = "ServiceGroups"

    init() {
        let data = UserDefaults.standard.data(forKey: Self.defaultsKey)
        groups = data.flatMap { try? JSONDecoder().decode([ServiceGroup].self, from: $0) } ?? []
    }

    /// For previews. Nothing is saved until a group changes.
    init(groups: [ServiceGroup]) {
        self.groups = groups
    }

    func add(containing ids: Set<ServiceItem.ID> = []) {
        let group = ServiceGroup(title: String(localized: "New Service Group"), serviceIDs: ids)
        groups.append(group)
        groupAwaitingName = group.id
    }

    func delete(_ id: ServiceGroup.ID) {
        groups.removeAll { $0.id == id }
    }

    func insert(_ ids: Set<ServiceItem.ID>, into id: ServiceGroup.ID) {
        update(id) { $0.serviceIDs.formUnion(ids) }
    }

    func remove(_ ids: Set<ServiceItem.ID>, from id: ServiceGroup.ID) {
        update(id) { $0.serviceIDs.subtract(ids) }
    }

    private func update(_ id: ServiceGroup.ID, _ body: (inout ServiceGroup) -> Void) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        body(&groups[index])
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(groups) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }
}

enum GroupState {
    case empty, off, mixed, on

    init(_ group: ServiceGroup, services: [ServiceItem]) {
        let members = services.filter { group.serviceIDs.contains($0.id) }
        let active = members.count(where: \.inServicesMenu)
        self = if members.isEmpty {
            .empty
        } else if active == 0 {
            .off
        } else if active == members.count {
            .on
        } else {
            .mixed
        }
    }
}

extension ServicesStore {
    /// Turns the group off if all of it is on. Otherwise turns all of it on.
    func toggle(_ group: ServiceGroup) {
        setInServicesMenu(GroupState(group, services: services) != .on, for: group.serviceIDs)
    }
}
