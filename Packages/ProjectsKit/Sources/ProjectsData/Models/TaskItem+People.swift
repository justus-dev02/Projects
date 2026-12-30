import Foundation
import SwiftData

/// The people involved in a task: one ``TaskPerson`` record per person, unique per task ignoring
/// case, in the order they were added (`createdAt`).
///
/// Records instead of one array attribute let iCloud merge concurrent changes: a person added on
/// one device and another person added on a second device are two inserts, and both survive. The
/// methods below only insert and delete the records that actually change. Does not save.
extension TaskItem {
    /// The people involved, in the order they were added.
    public var sortedPeople: [TaskPerson] {
        (people ?? []).sorted { ($0.createdAt, $0.name) < ($1.createdAt, $1.name) }
    }

    /// The names of the people involved, in the order they were added.
    public var personNames: [String] {
        sortedPeople.map(\.name)
    }

    /// Makes the people exactly `names` (validated, without duplicates): adds missing names in
    /// their order and removes people whose name is not in `names`. Unchanged people keep their
    /// records.
    func setPeople(_ names: [String], now: Date, in context: ModelContext) {
        let wanted = Set(names.map(Self.personKey))
        for person in sortedPeople where !wanted.contains(Self.personKey(person.name)) {
            delete(person, in: context)
        }
        for name in names {
            insertPerson(named: name, createdAt: now, in: context)
        }
    }

    /// Adds a validated name at the end unless the task already has it (ignoring case).
    /// - Returns: `true` when a person was added.
    @discardableResult
    func insertPerson(named name: String, createdAt: Date, in context: ModelContext) -> Bool {
        let key = Self.personKey(name)
        let existing = people ?? []
        guard !existing.contains(where: { Self.personKey($0.name) == key }) else { return false }
        // Keep the new person last even when the clock did not move since the previous one.
        let latest = existing.map(\.createdAt).max()
        let person = TaskPerson(name: name, createdAt: latest.map { max(createdAt, $0.addingTimeInterval(0.001)) } ?? createdAt)
        context.insert(person)
        person.task = self
        return true
    }

    /// Removes every person with this name (ignoring case).
    /// - Returns: `true` when a person was removed.
    @discardableResult
    func removePeople(named name: String, in context: ModelContext) -> Bool {
        let key = Self.personKey(name)
        let matching = (people ?? []).filter { Self.personKey($0.name) == key }
        for person in matching {
            delete(person, in: context)
        }
        return !matching.isEmpty
    }

    /// Moves names stored before schema version 3 into records and merges people that two devices
    /// added at the same time (same name ignoring case; the earliest record stays).
    /// - Returns: `true` when anything changed.
    func normalizePeople(in context: ModelContext) -> Bool {
        var didChange = false
        if !involvedPeople.isEmpty {
            let legacy = involvedPeople
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for name in legacy {
                insertPerson(named: name, createdAt: createdAt, in: context)
            }
            involvedPeople = []
            didChange = true
        }
        var seen = Set<String>()
        for person in sortedPeople where !seen.insert(Self.personKey(person.name)).inserted {
            delete(person, in: context)
            didChange = true
        }
        return didChange
    }

    private func delete(_ person: TaskPerson, in context: ModelContext) {
        people = (people ?? []).filter { $0.id != person.id }
        context.delete(person)
    }

    /// Names are compared ignoring case ("Anna" and "anna" are the same person).
    private static func personKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive], locale: nil)
    }
}
