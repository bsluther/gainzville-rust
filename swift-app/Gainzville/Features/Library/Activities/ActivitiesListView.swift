import SwiftUI

struct ActivitiesListView: View {
    let activities: [Activity]
    @Environment(\.gvClient) private var gv
    @State private var showingCreate = false
    // Opening a new activity waits for it to arrive in `activities` (a write
    // returns at commit, the list follows on a later batch), so the detail is
    // pushed with the stored value, the same one a row tap would push.
    @State private var awaitedActivityId: String?
    @State private var createdActivity: Activity?

    var body: some View {
        Group {
            if activities.isEmpty {
                ContentUnavailableView(
                    "No Activities",
                    systemImage: "figure.run",
                    description: Text("Tap + to create your first activity.")
                )
            } else {
                List(activities, id: \.id) { activity in
                    NavigationLink(value: LibraryDestination.activity(activity)) {
                        VStack(alignment: .leading, spacing: GvSpacing.sm) {
                            Text(activity.name)
                                .font(.gvBody)
                            if let desc = activity.description {
                                Text(desc)
                                    .font(.gvCaption)
                                    .foregroundStyle(Color.gvTextSecondary)
                            }
                        }
                        .padding(.vertical, GvSpacing.sm)
                    }
                    .listRowBackground(Color.gvBackground)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.gvBackground)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingCreate) {
            CreateActivityView { name, description in
                // Lowercased to match ids as core emits them.
                let id = UUID().uuidString.lowercased()
                if gv?.createActivity(id: id, name: name, description: description) == true {
                    awaitedActivityId = id
                }
            }
        }
        .onChange(of: activities) {
            guard let created = activities.first(where: { $0.id == awaitedActivityId }) else { return }
            awaitedActivityId = nil
            createdActivity = created
        }
        // Same stack and same detail view as the rows' `LibraryDestination`
        // links; an item binding is how a stack without a path pushes from code.
        .navigationDestination(item: $createdActivity) { activity in
            ActivityDetailView(activity: activity)
        }
    }
}

// MARK: - Create Activity sheet

private struct CreateActivityView: View {
    var onCreate: (String, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                }
                Section {
                    TextField("Description (optional)", text: $description, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("New Activity")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(name, description.isEmpty ? nil : description)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
