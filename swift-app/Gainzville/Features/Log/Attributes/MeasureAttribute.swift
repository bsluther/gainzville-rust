import SwiftUI

// Editor for measure attributes: mass and length today. A value is a single
// measurement in a single unit; the pill renders in `displayUnit` (the stored
// value's unit, else the attribute's default). Empty fields render as empty
// placeholders, not "0", per the user-facing spec.
//
// One editor serves every measure. What differs between them (the units, their
// labels, and how the generated value type is taken apart and put together) is
// stated once per measure at the bottom of this file. To add a measure, add a
// section there and a case in `AttributesSection` (EntryView.swift).
//
// Unit switching: the bar's Units menu re-expresses the current value via
// core's conversion (see docs/attributes-design.md "Unit selection /
// conversion for measures").
//
// Range editing: the pill switches between one exact input and a min–max pair
// via the action bar's Range toggle. Both endpoints share the value's unit.
// Mode is derived from the stored value with a local override covering the gap
// between toggling and the first commit.
struct MeasureAttribute<Pair: MeasurePair>: View {
    typealias Value = Pair.Value
    typealias Unit = Pair.Value.Unit

    let entry: Entry
    let pair: Pair
    @Environment(\.gvClient) private var gv

    @State private var minValue: String = ""
    @State private var maxValue: String = ""
    // Range/exact presentation override while the stored value disagrees.
    // nil = follow stored.
    @State private var modeOverride: Bool?
    // Unit picked from the bar while no stored value carries it yet (the unit
    // lives on the value, so an empty field has nowhere durable to put the
    // choice). The next committed value adopts it; abandoning the edit session
    // drops it back to the stored/default unit. nil = follow stored.
    @State private var unitOverride: Unit?
    @State private var debounceTask: Task<Void, Never>?
    @FocusState private var focusedField: RangeEndpoint?
    // Set by Remove so the focus-loss handler skips flushNow() — flushing
    // would dispatch an update against the just-deleted row.
    @State private var pendingRemoval = false

    // Same attribute can be attached to multiple visible entries, so the focus
    // owner token needs both ids.
    private var focusToken: String { "\(entry.id)/\(pair.attrId)" }

    private var storedIsRange: Bool {
        if case .range = pair.value?.magnitudes { return true }
        return false
    }

    private var isRangeMode: Bool { modeOverride ?? storedIsRange }

    /// Mirrors `MassAttributePair::display_unit()` (and its length twin) from
    /// core — the value's unit, else the config default — with the session's
    /// picked-but-uncommitted unit layered on top.
    private var displayUnit: Unit {
        unitOverride ?? pair.value?.unit ?? pair.defaultUnit
    }

    // The bar actions for this attribute, defined once and rendered identically
    // by both surfaces (iOS keyboard bar via AttributeBarPublisher, macOS popover).
    private var barActions: [AttributeBarAction] {
        .measure(
            units: Unit.pickerCases.map { unit in
                UnitOption(
                    label: unit.menuLabel,
                    isSelected: unit == displayUnit,
                    select: { selectUnit(unit) }
                )
            },
            range: (active: isRangeMode, toggle: toggleRange),
            remove: {
                pendingRemoval = true
                gv?.removeAttribute(entryId: entry.id, attributeId: pair.attrId)
                focusedField = nil
            }
        )
    }

    var body: some View {
        AttributeRow(label: pair.name) {
            field
        }
        .onAppear {
            syncEditState()
            #if os(macOS)
            AttributePopoverClicks.install()
            #endif
        }
        .onChange(of: pair.value) { _, _ in
            // Skip mid-edit to avoid clobbering keystrokes.
            guard focusedField == nil else { return }
            modeOverride = nil
            unitOverride = nil
            syncEditState()
        }
        .onChange(of: minValue) { _, _ in scheduleDebounce() }
        .onChange(of: maxValue) { _, _ in scheduleDebounce() }
        .attributeBarActions(
            token: focusToken,
            isFocused: focusedField != nil,
            actions: barActions
        )
        .onChange(of: focusedField) { _, focused in
            if focused == nil {
                if pendingRemoval {
                    pendingRemoval = false
                    debounceTask?.cancel()
                    debounceTask = nil
                } else if !flushNow(isBlur: true) {
                    // Nothing committed (nothing to write, or the write
                    // failed): abandon any in-flight range entry and resync.
                    // (When a write committed, its refresh resyncs instead —
                    // resyncing here would flash the stale stored value until
                    // the refresh lands.)
                    modeOverride = nil
                    unitOverride = nil
                    syncEditState()
                }
            }
        }
    }

    @ViewBuilder
    private var field: some View {
        HStack(spacing: GvSpacing.sm) {
            RangePill(isRange: isRangeMode) {
                endpointField($minValue, .min)
            } maxInput: {
                endpointField($maxValue, .max)
            }
            Text(displayUnit.shortLabel)
                .font(.attrLabel)
                .foregroundStyle(Color.entryTextSecondary)
                .fixedSize(horizontal: true, vertical: false)
        }
        // macOS (GV-36): anchor the action-bar popover to the pill. Closing it
        // (click-away/Enter) ends editing.
        #if os(macOS)
        .popover(
            isPresented: Binding(
                get: { focusedField != nil },
                // Popover dismissal is the session boundary — but transient
                // popovers consume the dismissing click, so complete the
                // click's intent instead of tearing the session down when it
                // landed on a text field (see AttributePopoverClicks and the
                // numeric editor's dismissal handler for the full story).
                set: { shown in
                    guard !shown else { return }
                    guard let hit = AttributePopoverClicks.consumedTextFieldHit() else {
                        focusedField = nil
                        return
                    }
                    guard !AttributePopoverClicks.isFirstResponder(hit) else { return }
                    DispatchQueue.main.async {
                        let ok = hit.window?.makeFirstResponder(hit) ?? false
                        if !ok { focusedField = nil }
                    }
                }
            ),
            arrowEdge: .top
        ) {
            AttributeSheetBar(
                title: pair.name,
                actions: barActions,
                onDismiss: { focusedField = nil }
            )
            .frame(width: 280)
        }
        #endif
    }

    private func endpointField(_ text: Binding<String>, _ endpoint: RangeEndpoint) -> some View {
        TextField("", text: text)
            .textFieldStyle(.plain)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .multilineTextAlignment(.center)
            .focused($focusedField, equals: endpoint)
            .frame(minWidth: GvSpacing.minAttributeInputWidth)
            .gvSelectAllOnFocus(isFocused: focusedField == endpoint)
            .onSubmit {
                // Hardware-keyboard nicety: Enter in min advances to max.
                focusedField = (endpoint == .min && isRangeMode) ? .max : nil
            }
    }

    // MARK: - Range toggle

    private func toggleRange() {
        if isRangeMode {
            debounceTask?.cancel()
            debounceTask = nil
            modeOverride = false
            // Collapse to min: the live min field where it parses, else the
            // stored range min. Nothing to write when the range was never
            // committed.
            if let stored = pair.value, case .range(let lo, _) = stored.magnitudes {
                let collapsed = parse(minValue) ?? lo
                minValue = format(collapsed)
                write(Value(unit: stored.unit, magnitudes: .exact(collapsed)))
            }
            maxValue = ""
            if focusedField == .max { focusedField = .min }
        } else {
            modeOverride = true
            // The min field keeps the exact value already in it; the max field
            // starts empty — prefilling it too would let the debounce
            // auto-commit a degenerate "x – x" the user never typed. Entering
            // the max is the natural next action, so move focus there
            // (keyboard focus moves don't dismiss the macOS popover).
            maxValue = ""
            if focusedField != nil { focusedField = .max }
        }
    }

    // MARK: - Unit selection

    /// Switch the editor (and any current value) to `unit`. The value being
    /// re-united is whatever the user sees: a parseable pending edit when one
    /// exists, else the stored value. Conversion happens in core (the value
    /// type's `converted_to` via FFI), rounded to the 2-decimal cap.
    private func selectUnit(_ unit: Unit) {
        guard unit != displayUnit else { return }
        debounceTask?.cancel()
        debounceTask = nil
        let current: Value?
        switch pendingCommit(isBlur: true) {
        case .set(let value): current = value
        // An emptied field has nothing to convert; the clear itself still
        // dispatches on blur via the normal flush path.
        case .clear: current = nil
        case nil: current = pair.value
        }
        unitOverride = unit
        guard let current else { return }
        let converted = current.converted(to: unit)
        // Reflect the converted magnitudes immediately — the mid-edit guard
        // skips the write's refresh sync while a field is focused. The
        // debounce these writes schedule is benign: when it fires, the
        // dispatch below has already made it a no-op (or an identical write).
        show(converted.magnitudes)
        write(converted)
    }

    // MARK: - Sync cache → shadow

    private func syncEditState() {
        show(pair.value?.magnitudes)
    }

    private func show(_ magnitudes: MeasureMagnitudes?) {
        switch magnitudes {
        case nil:
            minValue = ""
            maxValue = ""
        case .exact(let value):
            minValue = format(value)
            maxValue = ""
        case .range(let lo, let hi):
            minValue = format(lo)
            maxValue = format(hi)
        }
    }

    // MARK: - Commit shadow → cache

    private func scheduleDebounce() {
        debounceTask?.cancel()
        debounceTask = nil
        guard pendingCommit(isBlur: false) != nil else { return }
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { flushNow(isBlur: false) }
        }
    }

    /// Commit the pending write, if any. Returns true when a write committed —
    /// the blur handler skips its abandon-resync then, since the write's
    /// refresh will resync the shadow (and clear the mode override) once it
    /// lands; resyncing eagerly would flash the stale stored value.
    ///
    /// False covers both "nothing to commit" and "the write failed" (GvKit
    /// has already reported it). Either way nothing was saved, so on blur the
    /// field goes back to the stored value. The debounce ignores the result:
    /// the user is still typing, and their text stays.
    @discardableResult
    private func flushNow(isBlur: Bool) -> Bool {
        debounceTask?.cancel()
        debounceTask = nil
        switch pendingCommit(isBlur: isBlur) {
        case nil:
            return false
        case .clear:
            return gv?.clearAttributeValue(entryId: entry.id, attributeId: pair.attrId) ?? false
        case .set(let value):
            return write(value)
        }
    }

    @discardableResult
    private func write(_ value: Value) -> Bool {
        gv?.updateAttributeValue(
            entryId: entry.id,
            attributeId: pair.attrId,
            value: value.attributeValue
        ) ?? false
    }

    /// The write a commit would dispatch right now, or nil when there's nothing
    /// to commit: input that doesn't parse (mid-typing), an unchanged value, an
    /// incomplete range, or — during the debounce window only — an inverted
    /// range (min > max), which blur repairs by swapping instead. An emptied
    /// exact field clears the stored value (it does not write 0).
    private func pendingCommit(isBlur: Bool) -> PendingWrite<Value>? {
        let magnitudes: MeasureMagnitudes
        if isRangeMode {
            guard var lo = parse(minValue), var hi = parse(maxValue) else { return nil }
            if lo > hi {
                guard isBlur else { return nil }
                swap(&lo, &hi)
            }
            magnitudes = .range(min: lo, max: hi)
        } else {
            if minValue.trimmingCharacters(in: .whitespaces).isEmpty {
                return pair.value == nil ? nil : .clear
            }
            guard let parsed = parse(minValue) else { return nil }
            magnitudes = .exact(parsed)
        }
        let new = Value(unit: displayUnit, magnitudes: magnitudes)
        return new == pair.value ? nil : .set(new)
    }

    private func parse(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        // The formatter reads "NaN" and "∞" as numbers; core would reject
        // them, so they count as non-parseable.
        guard !trimmed.isEmpty,
              let parsed = measureFormatter.number(from: trimmed)?.doubleValue,
              parsed.isFinite else {
            return nil
        }
        // Core rejects magnitudes beyond 2 decimal places, so round before
        // dispatch — a rejected write would fail silently.
        return (parsed * 100).rounded() / 100
    }

    private func format(_ v: Double) -> String {
        measureFormatter.string(from: v as NSNumber) ?? String(v)
    }
}

// A global rather than a static on the editor: a generic type can't hold a
// static stored property.
private let measureFormatter: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = 2
    f.usesGroupingSeparator = false
    return f
}()

// MARK: - What the editor needs from a measure

/// A measure value's numbers without its unit: one magnitude, or a min–max
/// pair. The editor works on this shape, so it never names a concrete value
/// type.
enum MeasureMagnitudes: Equatable {
    case exact(Double)
    case range(min: Double, max: Double)
}

protocol MeasureUnit: Hashable {
    /// The units offered in the Units menu, in menu order. Spelled out per
    /// measure: the generated enums aren't CaseIterable (conformance can't be
    /// synthesized outside the declaring file).
    static var pickerCases: [Self] { get }
    /// e.g. "Kilograms (kg)", for the Units menu.
    var menuLabel: String { get }
    /// e.g. "kg", shown beside the pill.
    var shortLabel: String { get }
}

/// A generated measure value type (`MassValue`, `LengthValue`), taken apart
/// into unit + magnitudes and put back together.
protocol MeasureValue: Equatable {
    associatedtype Unit: MeasureUnit
    var unit: Unit { get }
    var magnitudes: MeasureMagnitudes { get }
    init(unit: Unit, magnitudes: MeasureMagnitudes)
    /// Method-style sugar over the FFI free function (uniffi can't attach
    /// methods to data enums); the conversion itself runs in core.
    func converted(to unit: Unit) -> Self
    /// Wrapped for `UpdateAttributeValue`.
    var attributeValue: AttributeValue { get }
}

/// A generated measure pair (`MassAttributePair`, `LengthAttributePair`). The
/// generated structs already have the first three.
protocol MeasurePair {
    associatedtype Value: MeasureValue
    var attrId: Uuid { get }
    var name: String { get }
    var value: Value? { get }
    var defaultUnit: Value.Unit { get }
}

// MARK: - Mass

extension MassAttributePair: MeasurePair {
    var defaultUnit: MassUnit { config.defaultUnit }
}

extension MassValue: MeasureValue {
    var unit: MassUnit {
        switch self {
        case .exact(let m): return m.unit
        case .range(let unit, _, _): return unit
        }
    }

    var magnitudes: MeasureMagnitudes {
        switch self {
        case .exact(let m): return .exact(m.value)
        case .range(_, let lo, let hi): return .range(min: lo, max: hi)
        }
    }

    init(unit: MassUnit, magnitudes: MeasureMagnitudes) {
        switch magnitudes {
        case .exact(let value): self = .exact(MassMeasurement(unit: unit, value: value))
        case .range(let lo, let hi): self = .range(unit: unit, min: lo, max: hi)
        }
    }

    func converted(to unit: MassUnit) -> MassValue {
        massValueConvertedTo(value: self, unit: unit)
    }

    var attributeValue: AttributeValue { .mass(self) }
}

extension MassUnit: MeasureUnit {
    static let pickerCases: [MassUnit] = [.gram, .kilogram, .pound]

    var menuLabel: String {
        switch self {
        case .gram:     return "Grams (g)"
        case .kilogram: return "Kilograms (kg)"
        case .pound:    return "Pounds (lb)"
        }
    }

    var shortLabel: String {
        switch self {
        case .gram:     return "g"
        case .kilogram: return "kg"
        case .pound:    return "lb"
        }
    }
}

// MARK: - Length

extension LengthAttributePair: MeasurePair {
    var defaultUnit: LengthUnit { config.defaultUnit }
}

extension LengthValue: MeasureValue {
    var unit: LengthUnit {
        switch self {
        case .exact(let m): return m.unit
        case .range(let unit, _, _): return unit
        }
    }

    var magnitudes: MeasureMagnitudes {
        switch self {
        case .exact(let m): return .exact(m.value)
        case .range(_, let lo, let hi): return .range(min: lo, max: hi)
        }
    }

    init(unit: LengthUnit, magnitudes: MeasureMagnitudes) {
        switch magnitudes {
        case .exact(let value): self = .exact(LengthMeasurement(unit: unit, value: value))
        case .range(let lo, let hi): self = .range(unit: unit, min: lo, max: hi)
        }
    }

    func converted(to unit: LengthUnit) -> LengthValue {
        lengthValueConvertedTo(value: self, unit: unit)
    }

    var attributeValue: AttributeValue { .length(self) }
}

extension LengthUnit: MeasureUnit {
    // Metric ascending, then imperial ascending.
    static let pickerCases: [LengthUnit] = [
        .millimeter, .centimeter, .meter, .kilometer,
        .inch, .foot, .yard, .mile,
    ]

    var menuLabel: String {
        switch self {
        case .millimeter: return "Millimeters (mm)"
        case .centimeter: return "Centimeters (cm)"
        case .meter:      return "Meters (m)"
        case .kilometer:  return "Kilometers (km)"
        case .inch:       return "Inches (in)"
        case .foot:       return "Feet (ft)"
        case .yard:       return "Yards (yd)"
        case .mile:       return "Miles (mi)"
        }
    }

    var shortLabel: String {
        switch self {
        case .millimeter: return "mm"
        case .centimeter: return "cm"
        case .meter:      return "m"
        case .kilometer:  return "km"
        case .inch:       return "in"
        case .foot:       return "ft"
        case .yard:       return "yd"
        case .mile:       return "mi"
        }
    }
}

#Preview("Mass and length") {
    PreviewEntryRows(GvPreview.everyAttributeTypeId, GvPreview.rangesAndEmptiesId) { join in
        ForEach(join.attributes) { pair in
            switch pair {
            case .mass(let p):   MeasureAttribute(entry: join.entry, pair: p)
            case .length(let p): MeasureAttribute(entry: join.entry, pair: p)
            default:             EmptyView()
            }
        }
    }
    .gvPreview()
}
