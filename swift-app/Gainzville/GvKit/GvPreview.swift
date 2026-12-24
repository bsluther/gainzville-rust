//
//  GvPreview.swift
//  GvKit
//
//  A real GvClient over a throwaway database holding fixture data, so SwiftUI
//  previews render what the app renders instead of every hook's default.
//
//      #Preview { NavigationStack { LogView() }.gvPreview() }
//      #Preview { PreviewEntry(activity: "Strength Workout").gvPreview() }
//      #Preview { PreviewEntryRows(GvPreview.boulderId) { TemporalAttribute(entry: $0.entry) }.gvPreview() }
//
//  It is the same Rust core as the app: hooks subscribe, writes commit and
//  batches follow, so a preview is live (edit a value, drag an entry). Launching
//  the app with `-previewData` runs it on this client too, leaving the real
//  database untouched (see GainzvilleApp).
//
//  Fixture: a fresh database already holds the standard library (attributes,
//  activities and their templates; seeded by Rust at init). `seed` adds today's
//  log on top. To show a new case, add an entry there.
//
//  The seed never reads back what it wrote (writes return at commit and answers
//  trail them), so entries it must refer to later get ids minted here, and
//  previews find the rest through hooks.
//
//  Not behind `#if DEBUG`: `#Preview` bodies are compiled in every
//  configuration, so what they call has to exist in all of them.
//

import Foundation
import SwiftUI

@MainActor
enum GvPreview {
    /// One per process, opened and seeded on first use.
    static let client: GvClient = makeClient()

    // Fixture entries created with ids of our own. Lowercase, as core emits ids.
    static let pullUpId = "00000000-0000-4000-9000-000000000001"
    static let boulderId = "00000000-0000-4000-9000-000000000002"
    /// A scalar entry carrying one attribute of every type, some as ranges and
    /// one left empty.
    static let everyAttributeTypeId = "00000000-0000-4000-9000-000000000003"
    /// The same attributes in the states `everyAttributeTypeId` doesn't show: a
    /// range where it has an exact value, an exact value where it has a range,
    /// and the select, multiselect and text ones left empty.
    static let rangesAndEmptiesId = "00000000-0000-4000-9000-000000000004"

    private static let filePrefix = "gv-preview-"

    private static func makeClient() -> GvClient {
        removeStaleDatabases()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(filePrefix)\(UUID().uuidString).sqlite")
        do {
            // `mode=rwc` creates the file (sqlx doesn't by default).
            let core = try GainzvilleCore(dbPath: "sqlite://\(url.path)?mode=rwc", actorId: SYSTEM_ACTOR_ID)
            let gv = GvClient(core: core)
            Seed(gv: gv).run()
            return gv
        } catch {
            fatalError("GvPreview: could not open \(url.path): \(error)")
        }
    }

    /// Each process leaves its database (and `-wal`/`-shm`) behind in the
    /// temporary directory. Clear out old ones; recent ones may belong to a
    /// preview process that is still running.
    private static func removeStaleDatabases() {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        let files = (try? fm.contentsOfDirectory(
            at: fm.temporaryDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in files where url.lastPathComponent.hasPrefix(filePrefix) {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let modified, modified < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }
}

// MARK: - Fixture

/// Today's log. Standard-library items are looked up by name, so a rename there
/// fails loudly here (debug builds assert) instead of leaving a quiet gap.
@MainActor
private struct Seed {
    let gv: GvClient
    let day = LogDay.today
    let attributes: [String: Attribute]
    let activities: [String: Activity]

    init(gv: GvClient) {
        self.gv = gv
        attributes = Dictionary(gv.read(.allAttributes).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        activities = Dictionary(gv.read(.allActivities).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func run() {
        // A sequence of sets cards, each member carrying prescribed values.
        if let workout = activity("Strength Workout") {
            write(.createEntryFromActivity(CreateEntryFromActivity(
                actorId: SYSTEM_ACTOR_ID,
                activityId: workout.id,
                position: nil,
                temporal: .start(start: time(8, 00)),
                isTemplate: false
            )))
        }

        entry(
            GvPreview.pullUpId, activity: "Pull Up",
            temporal: .start(start: time(9, 30)),
            isComplete: true,
            values: [("Reps", .numeric(.exact(10)))]
        )

        let vGrades = options("V Grade")
        let outcomes = options("Outcome")
        let climbTags = options("Climb Tag")
        entry(
            GvPreview.boulderId, activity: "Boulder",
            temporal: .startAndDuration(start: time(10, 00), durationMs: 4 * 60_000),
            values: [
                ("V Grade", vGrades.dropFirst(4).first.map { .select(.exact($0)) }),
                ("Outcome", outcomes.first.map { .select(.exact($0)) }),
                ("Climb Tag", .multiselect(Array(climbTags.prefix(2)))),
                ("Location", .text("Climbing gym")),
            ]
        )

        let ydsGrades = options("YDS Grade")
        entry(
            GvPreview.everyAttributeTypeId, name: "Every attribute type",
            temporal: .startAndEnd(start: time(11, 00), end: time(11, 45)),
            values: [
                ("Reps", .numeric(.exact(8))),
                ("RPE", nil),  // attached, no value: the empty pill
                ("Load", .mass(.range(unit: .pound, min: 135, max: 155))),
                ("Distance", .length(.exact(LengthMeasurement(unit: .kilometer, value: 5)))),
                ("YDS Grade", ydsGrades.count > 5 ? .select(.range(min: ydsGrades[3], max: ydsGrades[5])) : nil),
                ("Climb Tag", .multiselect(Array(climbTags.prefix(3)))),
                ("Notes", .text("Felt strong on the first two sets.\nLeft shoulder tight on the last one.")),
                ("Location", .text("Home wall")),
            ]
        )

        entry(
            GvPreview.rangesAndEmptiesId, name: "Ranges and empties",
            temporal: .start(start: time(12, 30)),
            values: [
                ("Reps", .numeric(.range(min: 8, max: 12))),
                ("RPE", .numeric(.exact(7.5))),
                ("Load", .mass(.exact(MassMeasurement(unit: .kilogram, value: 20)))),
                ("Distance", nil),
                ("V Grade", nil),
                ("Climb Tag", nil),
                ("Notes", nil),
            ]
        )
    }

    /// A scalar root entry on `day` with `values` attached, in order. A `nil`
    /// value attaches the attribute and leaves it empty.
    private func entry(
        _ id: String,
        activity activityName: String? = nil,
        name: String? = nil,
        temporal: Temporal,
        isComplete: Bool = false,
        values: [(String, AttributeValue?)]
    ) {
        let activityId = activityName.flatMap { activity($0)?.id }
        if activityName != nil, activityId == nil { return }
        write(.createEntry(CreateEntry(
            actorId: SYSTEM_ACTOR_ID,
            entry: Entry(
                id: id,
                activityId: activityId,
                ownerId: SYSTEM_ACTOR_ID,
                name: name,
                position: nil,
                isTemplate: false,
                displayAsSets: false,
                isSequence: false,
                isComplete: false,
                temporal: temporal
            )
        )))
        for (attributeName, value) in values {
            guard let attribute = attribute(attributeName) else { continue }
            write(.attachValue(AttachValue(actorId: SYSTEM_ACTOR_ID, entryId: id, attributeId: attribute.id)))
            if let value {
                write(.updateAttributeValue(UpdateAttributeValue(
                    actorId: SYSTEM_ACTOR_ID, entryId: id, attributeId: attribute.id, value: value)))
            }
        }
        if isComplete {
            write(.updateEntryCompletion(UpdateEntryCompletion(
                actorId: SYSTEM_ACTOR_ID, entryId: id, isComplete: true)))
        }
    }

    /// Unlike `GvClient.run`, a rejected write stops a debug build: a fixture
    /// that silently lost an entry would show up as a confusing preview.
    private func write(_ action: Action) {
        do {
            try gv.core.runAction(action: action)
        } catch {
            assertionFailure("GvPreview: seed write rejected: \(error) for \(action)")
        }
    }

    private func activity(_ name: String) -> Activity? {
        let found = activities[name]
        assert(found != nil, "GvPreview: no standard-library activity named \(name)")
        return found
    }

    private func attribute(_ name: String) -> Attribute? {
        let found = attributes[name]
        assert(found != nil, "GvPreview: no standard-library attribute named \(name)")
        return found
    }

    private func options(_ attributeName: String) -> [String] {
        switch attribute(attributeName)?.config {
        case .select(let config): return config.options
        case .multiselect(let config): return config.options
        default: return []
        }
    }

    /// Local time on `day`, as Unix ms.
    private func time(_ hour: Int64, _ minute: Int64) -> UtcDateTime {
        day.fromMs + (hour * 60 + minute) * 60_000
    }
}

// MARK: - Preview environment

extension View {
    /// What the app injects at its root (see GainzvilleApp), with the fixture
    /// client in place of the real one. Apply once, outermost in a `#Preview`.
    func gvPreview() -> some View {
        modifier(GvPreviewEnvironment())
    }
}

private struct GvPreviewEnvironment: ViewModifier {
    @State private var entryExpansion = EntryExpansion()
    @StateObject private var logDayStore = LogDayStore()
    @StateObject private var dragState = DragState()
    @StateObject private var attributeFocus = AttributeFocusModel()
    @StateObject private var autocomplete = AutocompleteCoordinator()

    func body(content: Content) -> some View {
        content
            .environment(\.gvClient, GvPreview.client)
            .environment(entryExpansion)
            .environmentObject(logDayStore)
            .environmentObject(dragState)
            .environmentObject(attributeFocus)
            .environmentObject(autocomplete)
            .gvAppearance()
    }
}

// MARK: - Fixture lookups for previews

/// One of today's fixture roots as a log card, for previewing `EntryView` and
/// everything inside it (attribute editors, sets, children).
struct PreviewEntry: View {
    private let matches: (Entry, [Activity]) -> Bool
    private let expanded: Bool
    @GvQuery(.dayRoots(.today)) private var roots: [Entry]
    @GvQuery(.allActivities) private var activities: [Activity]

    /// A fixture entry with an id minted by the seed (`GvPreview.boulderId`, …).
    init(id: String, expanded: Bool = true) {
        matches = { entry, _ in entry.id == id }
        self.expanded = expanded
    }

    /// The fixture root instantiated from the named activity.
    init(activity name: String, expanded: Bool = true) {
        matches = { entry, activities in
            entry.activityId != nil && entry.activityId == activities.first { $0.name == name }?.id
        }
        self.expanded = expanded
    }

    var body: some View {
        ScrollView {
            if let entry = roots.first(where: { matches($0, activities) }) {
                PreviewEntryCard(entry: entry, expanded: expanded)
                    .padding(GvSpacing.lg)
                    .gvReadableWidth()
            } else {
                ContentUnavailableView("No such fixture entry", systemImage: "questionmark.square.dashed")
            }
        }
        .background(Color.gvBackground)
        .gvAttributeKeyboardBar()
    }
}

// Cards mount collapsed. `EntryExpansion` is how the app opens one as it
// mounts, so the preview uses the same door instead of a preview-only flag.
private struct PreviewEntryCard: View {
    let entry: Entry
    @State private var expansion: EntryExpansion

    init(entry: Entry, expanded: Bool) {
        self.entry = entry
        let expansion = EntryExpansion()
        if expanded { expansion.mark(entry.id) }
        _expansion = State(initialValue: expansion)
    }

    var body: some View {
        EntryView(entry: entry)
            .environment(expansion)
    }
}

/// A standard-library activity by name, for previewing views that take an
/// `Activity`.
struct PreviewActivity<Content: View>: View {
    private let name: String
    private let content: (Activity) -> Content
    @GvQuery(.allActivities) private var activities: [Activity]

    init(_ name: String, @ViewBuilder content: @escaping (Activity) -> Content) {
        self.name = name
        self.content = content
    }

    var body: some View {
        if let activity = activities.first(where: { $0.name == name }) {
            content(activity)
        } else {
            ContentUnavailableView("No activity named \(name)", systemImage: "questionmark.square.dashed")
        }
    }
}

/// A standard-library attribute by name, for previewing views that take an
/// `Attribute`.
struct PreviewAttribute<Content: View>: View {
    private let name: String
    private let content: (Attribute) -> Content
    @GvQuery(.allAttributes) private var attributes: [Attribute]

    init(_ name: String, @ViewBuilder content: @escaping (Attribute) -> Content) {
        self.name = name
        self.content = content
    }

    var body: some View {
        if let attribute = attributes.first(where: { $0.name == name }) {
            content(attribute)
        } else {
            ContentUnavailableView("No attribute named \(name)", systemImage: "questionmark.square.dashed")
        }
    }
}

/// A fixture entry with what `EntryView` reads for it (activity, attributes,
/// display name), for previewing views that take an `Entry` or its
/// `AttributePair`s.
struct PreviewEntryJoin<Content: View>: View {
    private let content: (EntryJoin) -> Content
    @GvQuery private var join: EntryJoin?

    /// A fixture entry with an id minted by the seed (`GvPreview.boulderId`, …).
    init(_ entryId: String, @ViewBuilder content: @escaping (EntryJoin) -> Content) {
        self.content = content
        _join = GvQuery(.entryJoin(entryId))
    }

    var body: some View {
        if let join {
            content(join)
        } else {
            ContentUnavailableView("No such fixture entry", systemImage: "questionmark.square.dashed")
        }
    }
}

/// Rows of an entry card on their own (an attribute editor, the time row),
/// without the rest of `EntryView`. One card per fixture entry, titled with
/// the entry's name; `rows` is called with each. The card surface and the
/// keyboard bar are what the log gives these rows.
struct PreviewEntryRows<Rows: View>: View {
    private let entryIds: [String]
    private let rows: (EntryJoin) -> Rows

    init(_ entryIds: String..., @ViewBuilder rows: @escaping (EntryJoin) -> Rows) {
        self.entryIds = entryIds
        self.rows = rows
    }

    var body: some View {
        ScrollView {
            VStack(spacing: GvSpacing.lg) {
                ForEach(entryIds, id: \.self) { id in
                    PreviewEntryJoin(id) { join in
                        VStack(alignment: .leading, spacing: GvSpacing.entrySpacing) {
                            Text(join.displayName)
                                .font(.gvBody)
                                .foregroundStyle(Color.entryTextPrimary)
                            VStack(alignment: .leading, spacing: GvSpacing.lg) {
                                rows(join)
                            }
                        }
                        .padding(GvSpacing.entrySpacing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .entryContainerStyle(isSequence: false)
                    }
                }
            }
            .padding(GvSpacing.lg)
            .gvReadableWidth()
        }
        .background(Color.gvBackground)
        .gvAttributeKeyboardBar()
    }
}
