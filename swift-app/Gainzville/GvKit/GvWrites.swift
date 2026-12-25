//
//  GvWrites.swift
//  GvKit
//
//  What views can do to the data, named in the domain's terms. Each helper is
//  one record-level action today; later intent-level writes replace the bodies,
//  not the call sites.
//
//  Writes return at commit, and hooks follow on a later batch: nothing here
//  reads its own write.
//
//  A write that fails changes nothing. It is logged and reported to
//  `failures`, which the app shows, so a caller doesn't have to handle it.
//  Every helper also returns whether its write committed, for the caller that
//  must react itself (an editor reverting a value that wasn't saved).
//

import Foundation
import os

private let log = Logger(subsystem: "com.gainzville", category: "GvKit")

extension GvClient {
    /// Run one action. Returns whether it committed.
    @discardableResult
    func run(_ action: Action) -> Bool {
        do {
            try core.runAction(action: action)
            return true
        } catch {
            log.error("write failed: \(String(describing: error), privacy: .public)")
            failures.report(error)
            return false
        }
    }

    // MARK: Entries

    @discardableResult
    func moveEntry(_ entry: Entry, to position: Position) -> Bool {
        return run(.moveEntry(MoveEntry(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entry.id,
            position: position,
            temporal: entry.temporal
        )))
    }

    @discardableResult
    func updateEntryTemporal(entry: Entry, temporal: Temporal) -> Bool {
        return run(.moveEntry(MoveEntry(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entry.id,
            position: entry.position,
            temporal: temporal
        )))
    }

    /// Move an entry to root on the given day with a chosen start time.
    /// Preserves duration if set; replaces any prior start and drops any prior end.
    @discardableResult
    func moveEntryToRoot(_ entry: Entry, startTime: Date) -> Bool {
        let ms = Int64(startTime.timeIntervalSince1970 * 1000)
        let newTemporal: Temporal = {
            switch entry.temporal {
            case .none, .start, .end, .startAndEnd:
                return .start(start: ms)
            case .duration(let d),
                 .startAndDuration(_, let d),
                 .durationAndEnd(let d, _):
                return .startAndDuration(start: ms, durationMs: d)
            }
        }()
        return run(.moveEntry(MoveEntry(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entry.id,
            position: nil,
            temporal: newTemporal
        )))
    }

    @discardableResult
    func createRootEntry(activityId: String?, name: String?, isSequence: Bool, for logDay: LogDay) -> Bool {
        let suggestedMs = read(.suggestedRootInsertionTime(on: logDay))
        // With an activity, instantiate its template (structure + default values);
        // the sheet's name/sequence are ignored since the template defines them.
        if let activityId {
            return run(.createEntryFromActivity(CreateEntryFromActivity(
                actorId: SYSTEM_ACTOR_ID,
                activityId: activityId,
                position: nil,
                temporal: .start(start: suggestedMs),
                isTemplate: false  // root entries created from the log are log entries
            )))
        }
        return run(.createEntry(CreateEntry(
            actorId: SYSTEM_ACTOR_ID,
            entry: Entry(
                id: UUID().uuidString,
                activityId: nil,
                ownerId: SYSTEM_ACTOR_ID,
                name: name,
                position: nil,
                isTemplate: false,
                displayAsSets: false,
                isSequence: isSequence,
                isComplete: false,
                temporal: .start(start: suggestedMs)
            )
        )))
    }

    /// Create a child of `parent` at `position` (from `.appendPosition(in:)`).
    @discardableResult
    func createChildEntry(in parent: Entry, at position: Position, activityId: String?, name: String?, isSequence: Bool) -> Bool {
        // With an activity, instantiate its template under this parent. The
        // instantiated subtree's kind matches the parent: composing into a
        // template yields template entries; into the log, log entries.
        if let activityId {
            return run(.createEntryFromActivity(CreateEntryFromActivity(
                actorId: SYSTEM_ACTOR_ID,
                activityId: activityId,
                position: position,
                temporal: .none,
                isTemplate: parent.isTemplate
            )))
        }
        return run(.createEntry(CreateEntry(
            actorId: SYSTEM_ACTOR_ID,
            entry: Entry(
                id: UUID().uuidString,
                activityId: nil,
                ownerId: SYSTEM_ACTOR_ID,
                name: name,
                position: position,
                // A child of a template is itself a template entry; a child of a
                // log entry is a log entry. Mismatched template/log nesting is
                // rejected by move_entry, so inherit the parent's flag.
                isTemplate: parent.isTemplate,
                displayAsSets: false,
                isSequence: isSequence,
                isComplete: false,
                temporal: .none
            )
        )))
    }

    @discardableResult
    func updateEntryCompletion(entry: Entry, isComplete: Bool) -> Bool {
        return run(.updateEntryCompletion(UpdateEntryCompletion(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entry.id,
            isComplete: isComplete
        )))
    }

    @discardableResult
    func deleteEntry(entry: Entry) -> Bool {
        return run(.deleteEntryRecursive(DeleteEntryRecursive(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entry.id
        )))
    }

    /// Toggle an entry between sequence and scalar. Converting a sequence to a
    /// scalar deletes its children (enforced in core); the UI should eventually
    /// confirm this destructive action.
    @discardableResult
    func setIsSequence(entryId: String, isSequence: Bool) -> Bool {
        return run(.updateEntry(UpdateEntry(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entryId,
            change: .setIsSequence(isSequence)
        )))
    }

    /// Toggle the sets presentation. Setting it requires the sets shape
    /// (sequence, ≥1 member, members share one activity — enforced in core);
    /// clearing it ("break out") is always legal.
    @discardableResult
    func setDisplayAsSets(entryId: String, displayAsSets: Bool) -> Bool {
        return run(.updateEntry(UpdateEntry(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entryId,
            change: .setDisplayAsSets(displayAsSets)
        )))
    }

    /// Convert an entry into a sets sequence. The caller mints `sequenceId`
    /// (lowercased, to match ids as core emits them) so it can mark the
    /// replacement card expanded before it mounts.
    @discardableResult
    func convertToSets(entry: Entry, sequenceId: String) -> Bool {
        return run(.convertToSets(ConvertToSets(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entry.id,
            sequenceId: sequenceId
        )))
    }

    /// Deep-copy an entry's subtree (exact copy, fresh ids), inserted
    /// immediately after the source among its siblings.
    @discardableResult
    func duplicateEntry(entry: Entry) -> Bool {
        return run(.duplicateEntry(DuplicateEntry(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entry.id
        )))
    }

    // MARK: Attribute values

    /// Update an entry's value for a given attribute. The value row must exist:
    /// callers reach this from attribute pairs in an entry's join.
    @discardableResult
    func updateAttributeValue(
        entryId: String,
        attributeId: String,
        value: AttributeValue?
    ) -> Bool {
        return run(.updateAttributeValue(UpdateAttributeValue(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entryId,
            attributeId: attributeId,
            value: value
        )))
    }

    /// Empty a value while keeping the attribute attached —
    /// `UpdateAttributeValue` with a `nil` value.
    @discardableResult
    func clearAttributeValue(entryId: String, attributeId: String) -> Bool {
        return updateAttributeValue(entryId: entryId, attributeId: attributeId, value: nil)
    }

    /// Attach an attribute to an entry (creates its value row).
    @discardableResult
    func attachValue(entryId: String, attributeId: String) -> Bool {
        return run(.attachValue(AttachValue(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entryId,
            attributeId: attributeId
        )))
    }

    /// Detach an attribute from an entry (deletes its value row). Idempotent in core.
    @discardableResult
    func removeAttribute(entryId: String, attributeId: String) -> Bool {
        return run(.deleteAttributeValue(DeleteAttributeValue(
            actorId: SYSTEM_ACTOR_ID,
            entryId: entryId,
            attributeId: attributeId
        )))
    }

    // MARK: Library

    /// Create an activity with an empty template. The caller mints `id`
    /// (lowercase, as core emits ids) so it can recognise the new activity when
    /// it arrives on `.allActivities`.
    @discardableResult
    func createActivity(id activityId: String, name: String, description: String?) -> Bool {
        let activity = Activity(
            id: activityId,
            ownerId: SYSTEM_ACTOR_ID,
            sourceActivityId: nil,
            name: name,
            description: description
        )
        let template = Entry(
            id: UUID().uuidString,
            activityId: activityId,
            ownerId: SYSTEM_ACTOR_ID,
            name: nil,
            position: nil,
            isTemplate: true,
            displayAsSets: false,
            isSequence: false,
            isComplete: false,
            temporal: .none
        )
        return run(.createActivity(CreateActivity(
            actorId: SYSTEM_ACTOR_ID,
            activity: activity,
            template: [template]
        )))
    }

    /// Create a new attribute owned by the system actor. Core validates the
    /// config (see `create_attribute` in core/src/mutators.rs) and rejects an
    /// invalid one; the create UI keeps Create disabled until the draft is valid.
    @discardableResult
    func createAttribute(name: String, description: String?, config: AttributeConfig) -> Bool {
        let attribute = Attribute(
            id: UUID().uuidString,
            ownerId: SYSTEM_ACTOR_ID,
            name: name,
            description: description,
            config: config
        )
        return run(.createAttribute(CreateAttribute(
            actorId: SYSTEM_ACTOR_ID,
            attribute: attribute
        )))
    }

    @discardableResult
    func updateAttribute(attributeId: String, change: AttributeChange) -> Bool {
        return run(.updateAttribute(UpdateAttribute(
            actorId: SYSTEM_ACTOR_ID,
            attributeId: attributeId,
            change: change
        )))
    }
}
