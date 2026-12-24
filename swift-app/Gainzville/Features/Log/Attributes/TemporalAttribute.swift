import SwiftUI

// MARK: - Future work
//
// Duration picker (long-term)
// - Replace the macOS stepper popover with an inline text field (e.g. "1h 30m" or
//   "1:30:00") backed by a custom NSFormatter. The stepper popover is good enough
//   for now; defer until the formatter approach is designed.
//
// Design / consistency
// - CalendarPickerMacOS and TimeFieldMacOS use NSViewRepresentable to clear system
//   backgrounds. Any new AppKit-backed pickers should follow the same pattern.
//
// Conflict resolution (nice-to-have)
// - After the user picks "Remove X" from the conflict alert, auto-open the picker
//   for the pending field instead of requiring a second tap.
//
// Root-entry anchor invariant
// - Root log entries require a start or end time (core rejects MoveEntry
//   otherwise; templates are exempt — duration only, never start/end). The UI
//   can't reach the duration-only state: core guarantees roots arrive with an
//   anchor (create/move both validate), and `canClear` refuses to clear the
//   last one.

// MARK: - TemporalAttribute

private enum TemporalField { case start, end, duration }

struct TemporalAttribute: View {
    let entry: Entry

    @Environment(\.gvClient) private var gv
    @State private var isExpanded = false
    @State private var editStart: Date?
    @State private var editEnd: Date?
    @State private var editDurationMs: UInt32?
    @State private var debounceTask: Task<Void, Never>?
    @State private var showConflictAlert = false
    @State private var pendingField: TemporalField?
    @Environment(\.entryContext) private var entryContext

    private var temporal: Temporal { entry.temporal }

    var body: some View {
        VStack(alignment: .leading, spacing: GvSpacing.lg) {
            temporalHeader
            if isExpanded {
                TemporalExpandedRows(
                    editStart: $editStart,
                    editEnd: $editEnd,
                    editDurationMs: $editDurationMs,
                    onBeforeEditStart: { gateEdit(for: .start) },
                    onBeforeEditEnd: { gateEdit(for: .end) },
                    onBeforeEditDuration: { gateEdit(for: .duration) },
                    canClearStart: canClear(.start),
                    canClearEnd: canClear(.end),
                    canClearDuration: canClear(.duration)
                )
            }
        }
        .onAppear { syncEditState() }
        .onChange(of: temporal) { _, _ in syncEditState() }
        .onChange(of: editStart)      { _, _ in scheduleDebounce() }
        .onChange(of: editEnd)        { _, _ in scheduleDebounce() }
        .onChange(of: editDurationMs) { _, _ in scheduleDebounce() }
        .onChange(of: isExpanded)     { _, newValue in if !newValue { flushNow() } }
        .alert("Too many values set", isPresented: $showConflictAlert) {
            if editStart != nil && pendingField != .start {
                Button("Remove Start") { editStart = nil; pendingField = nil }
            }
            if editEnd != nil && pendingField != .end {
                Button("Remove End") { editEnd = nil; pendingField = nil }
            }
            if editDurationMs != nil && pendingField != .duration {
                Button("Remove Duration") { editDurationMs = nil; pendingField = nil }
            }
            Button("Cancel", role: .cancel) { pendingField = nil }
        } message: {
            Text("Only 2 of 3 time values can be set. Which would you like to remove?")
        }
    }

    private var temporalHeader: some View {
        Button { isExpanded.toggle() } label: {
            HStack(spacing: 0) {
                Text("Time")
                    .font(.attrLabel)
                    .foregroundStyle(Color.gvTextSecondary)
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundStyle(Color.gvTextSecondary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .padding(.leading, GvSpacing.entrySpacing)
                Spacer()
                Text(temporalSummary(temporal))
                    .font(.attrLabel.italic())
                    .foregroundStyle(Color.gvTextSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .contentShape(Rectangle())
            .frame(minHeight: GvSpacing.minAttributeHeight)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Conflict gate

    /// Called before a pill opens its editor. Returns true if the edit is allowed,
    /// false if a conflict alert has been raised instead.
    private func gateEdit(for field: TemporalField) -> Bool {
        // Editing an already-set field is always allowed.
        switch field {
        case .start: if editStart != nil { return true }
        case .end:   if editEnd   != nil { return true }
        case .duration: if editDurationMs != nil { return true }
        }
        // Setting a new field when 2 are already set would over-specify the temporal.
        let setCount = [editStart != nil, editEnd != nil, editDurationMs != nil]
            .filter { $0 }.count
        if setCount >= 2 {
            pendingField = field
            showConflictAlert = true
            return false
        }
        return true
    }

    // MARK: - Clear gate

    /// A root log entry (on the timeline, not a template) must keep a start or
    /// end time — core rejects `MoveEntry` otherwise. Child entries and
    /// templates have no such requirement.
    private var isRootLogEntry: Bool {
        !entryContext.isTemplate && entry.position == nil
    }

    /// Whether the field's Clear button should be offered: the field must be set,
    /// and clearing it must not leave a root log entry with neither start nor end.
    private func canClear(_ field: TemporalField) -> Bool {
        let isSet: Bool
        switch field {
        case .start:    isSet = editStart != nil
        case .end:      isSet = editEnd != nil
        case .duration: isSet = editDurationMs != nil
        }
        guard isSet else { return false }
        guard isRootLogEntry else { return true }
        let startRemains = field != .start && editStart != nil
        let endRemains = field != .end && editEnd != nil
        return startRemains || endRemains
    }

    // MARK: - Sync / persist

    private func syncEditState() {
        switch temporal {
        case .none:
            editStart = nil; editEnd = nil; editDurationMs = nil
        case .start(let ms):
            editStart = msToDate(ms); editEnd = nil; editDurationMs = nil
        case .end(let ms):
            editStart = nil; editEnd = msToDate(ms); editDurationMs = nil
        case .duration(let ms):
            editStart = nil; editEnd = nil; editDurationMs = ms
        case .startAndEnd(let s, let e):
            editStart = msToDate(s); editEnd = msToDate(e); editDurationMs = nil
        case .startAndDuration(let s, let d):
            editStart = msToDate(s); editEnd = nil; editDurationMs = d
        case .durationAndEnd(let d, let e):
            editStart = nil; editEnd = msToDate(e); editDurationMs = d
        }
    }

    private func buildTemporal() -> Temporal {
        switch (editStart, editEnd, editDurationMs) {
        case (nil, nil, nil):                       return .none
        case (.some(let s), nil, nil):              return .start(start: dateToMs(s))
        case (nil, .some(let e), nil):              return .end(end: dateToMs(e))
        case (nil, nil, .some(let d)):              return .duration(duration: d)
        case (.some(let s), .some(let e), nil):     return .startAndEnd(start: dateToMs(s), end: dateToMs(e))
        case (.some(let s), nil, .some(let d)):     return .startAndDuration(start: dateToMs(s), durationMs: d)
        case (nil, .some(let e), .some(let d)):     return .durationAndEnd(durationMs: d, end: dateToMs(e))
        case (.some(let s), .some(let e), .some):   return .startAndEnd(start: dateToMs(s), end: dateToMs(e))
        }
    }

    private func scheduleDebounce() {
        debounceTask?.cancel()
        debounceTask = nil
        // Skip write if the edit state matches what's already stored.
        guard buildTemporal() != entry.temporal else { return }
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                gv?.updateEntryTemporal(entry: entry, temporal: buildTemporal())
            }
        }
    }

    /// Runs when the row collapses, which ends the editing session. A write
    /// that fails then (GvKit has already reported it) puts the stored times
    /// back, so the row doesn't reopen on values that were never saved. A
    /// failed debounce write leaves the picks alone: the row is still open and
    /// the user can correct them.
    private func flushNow() {
        debounceTask?.cancel()
        debounceTask = nil
        let newTemporal = buildTemporal()
        guard newTemporal != entry.temporal else { return }
        if gv?.updateEntryTemporal(entry: entry, temporal: newTemporal) != true {
            syncEditState()
        }
    }
}

// MARK: - DurationAttribute

/// A flat, always-visible "Duration" row that edits only the duration component
/// of an entry's temporal. Used where the timeline is owned elsewhere or doesn't
/// apply: set members (the sequence owns start/end) and templates (no timeline).
///
/// It always writes a duration-only temporal — `.duration(d)` or `.none` — so it
/// can never over-determine (the 2-of-3 rule holds structurally) and needs none
/// of the conflict-alert machinery `TemporalAttribute` uses. For the rare entry
/// that already carries start+end, the row shows the *derived* duration and an
/// edit replaces start/end with the duration-only value — a deliberate clobber
/// (see docs/sets-design.md). Set members and templates are never root log
/// entries, so the root-anchor invariant never applies here and clearing is
/// always allowed.
struct DurationAttribute: View {
    let entry: Entry

    @Environment(\.gvClient) private var gv
    @State private var editDurationMs: UInt32?

    var body: some View {
        AttributeRow(label: "Duration") {
            DurationPickerPill(durationMs: $editDurationMs, canClear: editDurationMs != nil)
        }
        .onAppear { editDurationMs = displayDurationMs(of: entry.temporal) }
        .onChange(of: entry.temporal) { _, newValue in
            editDurationMs = displayDurationMs(of: newValue)
        }
        .onChange(of: editDurationMs) { _, newValue in
            // Skip the sync-induced change (which mirrors the stored/derived
            // value) so merely viewing a start+end entry never clobbers it;
            // only a genuine user edit differs from what's already shown.
            guard newValue != displayDurationMs(of: entry.temporal) else { return }
            let newTemporal: Temporal = newValue.map { .duration(duration: $0) } ?? .none
            // This row commits each pick directly, so a failed write (GvKit
            // has already reported it) goes straight back to what's stored.
            if gv?.updateEntryTemporal(entry: entry, temporal: newTemporal) != true {
                editDurationMs = displayDurationMs(of: entry.temporal)
            }
        }
    }
}

/// The duration to display in a duration-only row: the stored duration, or the
/// span inferred from start+end. nil when no duration is determinable
/// (none / start-only / end-only, or a non-positive start..end span).
private func displayDurationMs(of temporal: Temporal) -> UInt32? {
    let rawMs: Int64
    switch temporal {
    case .none, .start, .end:
        return nil
    case .duration(let ms):
        rawMs = Int64(ms)
    case .startAndDuration(_, let d):
        rawMs = Int64(d)
    case .durationAndEnd(let d, _):
        rawMs = Int64(d)
    case .startAndEnd(let s, let e):
        rawMs = Int64(e) - Int64(s)
    }
    // Floor to whole seconds — the duration picker's granularity — so opening and
    // closing the pill round-trips to the same value and never persists a no-op
    // edit (which, for a start+end entry, would clobber it). Floor and clamp in
    // Int64 so a very long start..end span can't overflow the UInt32 multiply.
    let flooredMs = (rawMs / 1000) * 1000
    return flooredMs > 0 ? UInt32(clamping: flooredMs) : nil
}

// MARK: - Expanded rows

private struct TemporalExpandedRows: View {
    @Binding var editStart: Date?
    @Binding var editEnd: Date?
    @Binding var editDurationMs: UInt32?
    var onBeforeEditStart: () -> Bool = { true }
    var onBeforeEditEnd: () -> Bool = { true }
    var onBeforeEditDuration: () -> Bool = { true }
    var canClearStart = false
    var canClearEnd = false
    var canClearDuration = false

    var body: some View {
        VStack(alignment: .leading, spacing: GvSpacing.lg) {
            // TemporalAttribute is only rendered for log entries (templates and
            // set members use the flat DurationAttribute instead), so Start/End
            // always apply here.
            AttributeRow(label: "Start", indent: GvSpacing.lg) {
                DatePickerPill(date: $editStart, components: .date, onBeforeEdit: onBeforeEditStart, canClear: canClearStart)
                DatePickerPill(date: $editStart, components: .hourAndMinute, onBeforeEdit: onBeforeEditStart, canClear: canClearStart)
            }
            AttributeRow(label: "End", indent: GvSpacing.lg) {
                DatePickerPill(date: $editEnd, components: .date, onBeforeEdit: onBeforeEditEnd, canClear: canClearEnd)
                DatePickerPill(date: $editEnd, components: .hourAndMinute, onBeforeEdit: onBeforeEditEnd, canClear: canClearEnd)
            }
            AttributeRow(label: "Duration", indent: GvSpacing.lg) {
                DurationPickerPill(durationMs: $editDurationMs, onBeforeEdit: onBeforeEditDuration, canClear: canClearDuration)
            }
        }
    }
}

// MARK: - Date / time picker pill

private struct DatePickerPill: View {
    @Binding var date: Date?
    let components: DatePickerComponents
    var onBeforeEdit: () -> Bool = { true }
    var canClear = false
    @State private var isPresenting = false
    @State private var isTimeFocused = false

    /// Clearing this field nils the shadow binding (and dismisses the editor);
    /// the parent's debounce then persists the recomputed temporal. nil when
    /// clearing isn't allowed, which hides the Clear button.
    private var clearAction: (() -> Void)? {
        guard canClear else { return nil }
        return {
            date = nil
            isPresenting = false
            #if os(macOS)
            isTimeFocused = false
            #endif
        }
    }

    private var barActions: [AttributeBarAction] { .temporal(clear: clearAction) }

    private var displayText: String {
        guard let date else { return "" }
        return components == .date ? formatDate(from: date) : formatTime(from: date)
    }

    // Non-optional binding for the picker; initialises to now when date is nil.
    private var pickerDate: Binding<Date> {
        Binding(
            get: { date ?? Date() },
            set: { date = $0 }
        )
    }

    var body: some View {
        #if os(macOS)
        if components == .hourAndMinute {
            if date != nil {
                TimeFieldMacOS(selection: pickerDate, isFocused: isTimeFocused, onFocusChange: { isTimeFocused = $0 })
                    .fixedSize()
                    // The bezel-less NSDatePicker cell reserves slack below the
                    // text, so centering its box leaves the glyphs a touch high.
                    .offset(y: 1)
                    .gvAttributePill()
                    .popover(isPresented: $isTimeFocused, arrowEdge: .top) {
                        AttributeSheetBar(title: "Time", actions: barActions, onDismiss: { isTimeFocused = false })
                            .frame(width: 280)
                    }
            } else {
                Button {
                    guard onBeforeEdit() else { return }
                    date = Date()
                } label: {
                    Text(gvEmptyPillText).gvAttributePill()
                }
                .buttonStyle(.plain)
            }
        } else {
            pillButton
        }
        #else
        pillButton
        #endif
    }

    private var pillButton: some View {
        Button {
            guard onBeforeEdit() else { return }
            if date == nil { date = Date() }
            isPresenting = true
        } label: {
            Text(displayText.isEmpty ? gvEmptyPillText : displayText)
                .gvAttributePill()
        }
        .buttonStyle(.plain)
        .platformPopover(isPresented: $isPresenting) {
            #if os(iOS)
            DatePickerIOS(date: pickerDate, components: components, actions: barActions)
            #else
            DatePickerMacOS(date: pickerDate, components: components, actions: barActions)
            #endif
        }
    }
}

// MARK: - Duration picker pill

private struct DurationPickerPill: View {
    @Binding var durationMs: UInt32?
    var onBeforeEdit: () -> Bool = { true }
    var canClear = false
    @State private var isPresenting = false
    @State private var editHours = 0
    @State private var editMinutes = 0
    @State private var editSeconds = 0

    /// Clear nils the binding and dismisses. It also zeroes the wheels so the
    /// commit-on-dismiss below re-derives `nil` rather than re-reading the still-
    /// loaded wheels and writing the old duration back over the cleared value.
    /// nil when clearing isn't allowed (hides Clear).
    private var clearAction: (() -> Void)? {
        guard canClear else { return nil }
        return {
            editHours = 0
            editMinutes = 0
            editSeconds = 0
            durationMs = nil
            isPresenting = false
        }
    }

    private var barActions: [AttributeBarAction] { .temporal(clear: clearAction) }

    private var displayText: String {
        durationMs.map(formatDuration) ?? ""
    }

    var body: some View {
        Button {
            guard onBeforeEdit() else { return }
            loadFromBinding()
            isPresenting = true
        } label: {
            Text(displayText.isEmpty ? gvEmptyPillText : displayText)
                .gvAttributePill()
        }
        .buttonStyle(.plain)
        .platformPopover(isPresented: $isPresenting) {
            #if os(iOS)
            DurationPickerIOS(
                hours: $editHours,
                minutes: $editMinutes,
                seconds: $editSeconds,
                onDone: { commitToBinding() },
                actions: barActions
            )
            #else
            DurationPickerMacOS(
                hours: $editHours,
                minutes: $editMinutes,
                seconds: $editSeconds,
                onDone: { commitToBinding(); isPresenting = false },
                actions: barActions
            )
            #endif
        }
        // Commit the wheels whenever the popover closes — via Done, clicking
        // outside (macOS), or swipe (iOS) — so an adjustment is never lost on
        // dismissal. Clear zeroes the wheels first, so this re-derives nil there.
        .onChange(of: isPresenting) { _, isOpen in
            if !isOpen { commitToBinding() }
        }
    }

    private func loadFromBinding() {
        let total = (durationMs ?? 0) / 1000
        editHours = Int(total / 3600)
        editMinutes = Int((total % 3600) / 60)
        editSeconds = Int(total % 60)
    }

    private func commitToBinding() {
        let total = UInt32(editHours * 3600 + editMinutes * 60 + editSeconds)
        durationMs = total == 0 ? nil : total * 1000
    }
}

// MARK: - iOS pickers

#if os(iOS)
private struct DatePickerIOS: View {
    @Binding var date: Date
    let components: DatePickerComponents
    var actions: [AttributeBarAction] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            AttributeSheetBar(title: components == .date ? "Date" : "Time", actions: actions, onDismiss: { dismiss() })
            Group {
                if components == .date {
                    DatePicker("", selection: $date, displayedComponents: components)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                } else {
                    DatePicker("", selection: $date, displayedComponents: components)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                }
            }
            .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // No content-fitting detent exists for iOS sheets, so the default height
        // is hard-coded: 0.7 is the smallest fraction the graphical date picker
        // fits in without clipping. `.large` lets it grow if needed.
        .presentationDetents([.fraction(0.7), .large])
        .gvSheetChrome()
    }
}

private struct DurationPickerIOS: View {
    @Binding var hours: Int
    @Binding var minutes: Int
    @Binding var seconds: Int
    let onDone: () -> Void
    var actions: [AttributeBarAction] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Title + action bar. No Cancel (editing is live); the bar's dismiss
            // commits + closes — "Done ≡ dismiss".
            AttributeSheetBar(title: "Duration", actions: actions, onDismiss: { onDone(); dismiss() })

            HStack(spacing: 0) {
                durationWheelColumn(range: 0..<24, label: "Hours", selection: $hours)
                durationWheelColumn(range: 0..<60, label: "Minutes", selection: $minutes)
                durationWheelColumn(range: 0..<60, label: "Seconds", selection: $seconds)
            }
            .padding(.top, GvSpacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.medium])
        .gvSheetChrome()
    }
}

@ViewBuilder
private func durationWheelColumn(range: Range<Int>, label: String, selection: Binding<Int>) -> some View {
    VStack(spacing: GvSpacing.sm) {
        Picker(label, selection: selection) {
            ForEach(range, id: \.self) { n in
                Text("\(n)").tag(n)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        Text(label)
            .font(.gvCaption)
            .foregroundStyle(Color.gvTextSecondary)
    }
}
#endif

// MARK: - macOS pickers

#if os(macOS)
/// macOS time field backed by NSDatePicker with transparent background,
/// so custom pill styling can be applied without a double-box appearance.
// NSDatePicker is AppKit, so there's no @FocusState; this subclass reports
// first-responder changes so SwiftUI can drive a focus popover (GV-36).
private final class FocusReportingDatePicker: NSDatePicker {
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { DispatchQueue.main.async { [weak self] in self?.onFocusChange?(true) } }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { DispatchQueue.main.async { [weak self] in self?.onFocusChange?(false) } }
        return resigned
    }
}

private struct TimeFieldMacOS: NSViewRepresentable {
    @Binding var selection: Date
    // SwiftUI's desired focus state. When it goes false (e.g. the popover was
    // dismissed by clicking away) we resign the picker so editing actually ends.
    var isFocused: Bool = false
    var onFocusChange: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> FocusReportingDatePicker {
        let picker = FocusReportingDatePicker()
        picker.datePickerStyle = .textField
        picker.datePickerElements = .hourMinuteSecond
        picker.isBezeled = false
        picker.drawsBackground = false
        picker.textColor = NSColor(Color.entryTextPrimary)
        picker.dateValue = selection
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.dateChanged(_:))
        picker.onFocusChange = onFocusChange
        return picker
    }

    func updateNSView(_ picker: FocusReportingDatePicker, context: Context) {
        if picker.dateValue != selection { picker.dateValue = selection }
        picker.onFocusChange = onFocusChange
        // SwiftUI ended focus (popover dismissed) but the field still holds first
        // responder — resign it so the keyboard edit session actually ends.
        if !isFocused, picker.window?.firstResponder === picker {
            picker.window?.makeFirstResponder(nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject {
        var parent: TimeFieldMacOS
        init(_ p: TimeFieldMacOS) { parent = p }
        @objc func dateChanged(_ sender: NSDatePicker) { parent.selection = sender.dateValue }
    }
}

private struct DatePickerMacOS: View {
    @Binding var date: Date
    let components: DatePickerComponents
    var actions: [AttributeBarAction] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            AttributeSheetBar(title: components == .date ? "Date" : "Time", actions: actions, onDismiss: { dismiss() })
            CalendarPickerMacOS(selection: $date, components: components)
                .padding(GvSpacing.md)
                // Extra top padding so the calendar isn't crammed against the
                // sheet bar's divider — gives it the same breathing room the
                // actions have above the divider.
                .padding(.top, GvSpacing.md)
        }
    }
}

private struct DurationPickerMacOS: View {
    @Binding var hours: Int
    @Binding var minutes: Int
    @Binding var seconds: Int
    let onDone: () -> Void
    var actions: [AttributeBarAction] = []

    var body: some View {
        VStack(spacing: GvSpacing.lg) {
            AttributeSheetBar(title: "Duration", actions: actions, onDismiss: { onDone() })
            HStack(spacing: GvSpacing.xl) {
                DurationStepperColumn(label: "Hours", value: $hours, range: 0...23)
                DurationStepperColumn(label: "Minutes", value: $minutes, range: 0...59)
                DurationStepperColumn(label: "Seconds", value: $seconds, range: 0...59)
            }
        }
        .padding(.bottom, GvSpacing.lg)
        .frame(minWidth: 240)
    }
}

private struct DurationStepperColumn: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        VStack(spacing: GvSpacing.sm) {
            TextField("", value: $value, format: .number)
                .font(.gvTitle)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(minWidth: 40)
            Stepper("", value: $value, in: range)
                .labelsHidden()
            Text(label)
                .font(.gvCaption)
                .foregroundStyle(Color.gvTextSecondary)
        }
    }
}
#endif

// MARK: - Formatting helpers

private func dateToMs(_ date: Date) -> Int64 {
    Int64(date.timeIntervalSince1970 * 1000)
}

private func msToDate(_ ms: Int64) -> Date {
    Date(timeIntervalSince1970: Double(ms) / 1000)
}

private func formatTime(from date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

private func formatDate(from date: Date) -> String {
    date.formatted(.dateTime.month(.abbreviated).day())
}

private func formatDuration(_ ms: UInt32) -> String {
    let total = ms / 1000
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    var parts: [String] = []
    if h > 0 { parts.append("\(h)h") }
    if m > 0 { parts.append("\(m)m") }
    if s > 0 || parts.isEmpty { parts.append("\(s)s") }
    return parts.joined(separator: " ")
}

private func temporalSummary(_ temporal: Temporal) -> String {
    switch temporal {
    case .none: return ""
    case .start(let ms): return formatTime(from: msToDate(ms))
    case .end(let ms): return formatTime(from: msToDate(ms))
    case .duration(let ms): return formatDuration(ms)
    case .startAndEnd(let s, let e):
        return formatRange(startMs: s, endMs: e, durationMs: Int64(e) - Int64(s))
    case .startAndDuration(let s, let d):
        return formatRange(startMs: s, endMs: s + Int64(d), durationMs: Int64(d))
    case .durationAndEnd(let d, let e):
        return formatRange(startMs: e - Int64(d), endMs: e, durationMs: Int64(d))
    }
}

private func formatRange(startMs: Int64, endMs: Int64, durationMs: Int64) -> String {
    if durationMs < 60_000 {
        return formatTime(from: msToDate(startMs))
    }
    let start = msToDate(startMs)
    let end = msToDate(endMs)
    if Calendar.current.isDate(start, inSameDayAs: end) {
        return "\(formatTime(from: start)) – \(formatTime(from: end))"
    } else {
        return "\(formatDate(from: start)) – \(formatDate(from: end))"
    }
}

// Start only, start and duration, start and end.
#Preview {
    PreviewEntryRows(GvPreview.pullUpId, GvPreview.boulderId, GvPreview.everyAttributeTypeId) { join in
        TemporalAttribute(entry: join.entry)
    }
    .gvPreview()
}
