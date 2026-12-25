import SwiftUI

struct ActivityDetailView: View {
    let activity: Activity

    @GvQuery private var templateRoot: Entry?
    @Environment(\.gvClient) private var gv

    init(activity: Activity) {
        self.activity = activity
        _templateRoot = GvQuery(.activityTemplateRoot(activity.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GvSpacing.xl) {
                GvDetailSection(title: "Name", actionIcon: "pencil", onAction: {}) {
                    Text(activity.name)
                        .font(.gvBody)
                        .foregroundStyle(Color.gvTextPrimary)
                }

                GvDetailSection(title: "Description", actionIcon: "pencil", onAction: {}) {
                    Text(activity.description ?? "No description")
                        .font(.gvBody)
                        .foregroundStyle(activity.description != nil ? Color.gvTextPrimary : Color.gvTextSecondary)
                }

                // The template is edited with the same EntryView used in the log
                // (duration-only temporal, no completion). Attaching/detaching
                // attribute values here configures the activity's defaults.
                GvDetailSection(title: "Template") {
                    if let root = templateRoot {
                        VStack(alignment: .leading, spacing: GvSpacing.md) {
                            TemplateCard(root: root)
                            // Toggle the template root between a single (scalar)
                            // entry and a sequence of child entries. Switching to
                            // scalar deletes any children.
                            HStack {
                                Text("Sequence")
                                    .font(.gvBody)
                                    .foregroundStyle(Color.gvTextSecondary)
                                Spacer()
                                GvCheckbox(checked: root.isSequence) {
                                    gv?.setIsSequence(entryId: root.id, isSequence: !root.isSequence)
                                }
                            }
                        }
                    } else {
                        Text("No template")
                            .font(.gvBody)
                            .foregroundStyle(Color.gvTextSecondary)
                    }
                }

                GvDetailSection(title: "Recent") {
                    Text("Coming soon")
                        .font(.gvBody)
                        .foregroundStyle(Color.gvTextSecondary)
                }

                GvDetailSection(title: "Categories") {
                    Text("Coming soon")
                        .font(.gvBody)
                        .foregroundStyle(Color.gvTextSecondary)
                }

                GvDetailSection(title: "Sub-Categories") {
                    Text("Coming soon")
                        .font(.gvBody)
                        .foregroundStyle(Color.gvTextSecondary)
                }

                // macOS never consults the last .onDrop registration in the tree.
                // Template drag/drop survives here only because sections follow the
                // card; this makes that independent of section order. See
                // DropRegistrationSink and docs/macos-drop-registration-bug.md.
                DropRegistrationSink()
            }
            .padding(GvSpacing.xl)
            .gvReadableWidth(alignment: .topLeading)
        }
        .background(Color.gvBackground)
        .navigationTitle(activity.name)
    }
}

// The template root's card, open when the screen appears. Cards mount
// collapsed and `EntryExpansion` is how one is opened as it mounts, so the root
// is marked in an expansion of this card's own, created before the card first
// appears. The cards and menus inside mark and consume in the same one.
private struct TemplateCard: View {
    let root: Entry
    @State private var expansion: EntryExpansion

    init(root: Entry) {
        self.root = root
        let expansion = EntryExpansion()
        expansion.mark(root.id)
        _expansion = State(initialValue: expansion)
    }

    var body: some View {
        EntryView(entry: root)
            .environment(\.entryContext, .template)
            .environment(expansion)
    }
}

#Preview {
    NavigationStack {
        PreviewActivity("Strength Workout") { ActivityDetailView(activity: $0) }
    }
    .gvPreview()
}
