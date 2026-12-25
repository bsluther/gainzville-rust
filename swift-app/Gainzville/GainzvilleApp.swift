//
//  GainzvilleApp.swift
//  Gainzville
//
//  Created by Brian Luther on 4/9/26.
//

import SwiftUI

@main
struct GainzvilleApp: App {
    let gvClient: GvClient
    let entryExpansion: EntryExpansion
    let logDayStore: LogDayStore
    let dragState: DragState
    let attributeFocus: AttributeFocusModel
    let autocomplete: AutocompleteCoordinator

    init() {
        // Live queries (GvKit). Registers the batch listener, so it must exist
        // before any @GvQuery subscribes.
        let gv = Self.makeClient()

        // Debug seeds — uncomment once on a fresh DB, then re-comment.
//         try? gv.core.devSeedStdLib()                       // creates Reps, Load, Outcome, YDS Grade attrs
//          try? gv.core.devCreateArbitraryEntries(count: 20)  // requires at least one activity to exist
//          try? gv.core.devCreateArbitraryValues(count: 40)   // requires at least one entry and one attribute
        // Debug: uncomment to auto-create an activity every 10 s for testing.
        // gv.core.startBackgroundTicker()
        gvClient = gv
        entryExpansion = EntryExpansion()
        logDayStore = LogDayStore()
        dragState = DragState()
        attributeFocus = AttributeFocusModel()
        autocomplete = AutocompleteCoordinator()
    }

    /// The app's client. The `-previewData` launch argument swaps in the preview
    /// fixture (a throwaway database with sample data, see GvPreview.swift), so
    /// the app can be tried out without touching real data.
    ///
    /// Honoured in every configuration, on purpose: a launch that asks for
    /// sample data must never fall through to the real database. (It was
    /// debug-only at first, and a build made with `CONFIGURATION=Debug` — which
    /// sets the output folder but not the DEBUG flag — opened the real one.)
    ///
    /// Xcode Previews get the fixture too. To render any `#Preview`, Xcode
    /// starts this app and runs `init`, and on macOS (no sandbox) the real
    /// database is the user's own `~/Documents/gainzville.sqlite`, which a
    /// preview of work-in-progress code shouldn't open. No preview reads this
    /// client: each takes its own from `.gvPreview()`, the same instance.
    private static func makeClient() -> GvClient {
        let inXcodePreview =
            ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        if inXcodePreview || CommandLine.arguments.contains("-previewData") {
            return GvPreview.client
        }
        return GvClient(core: try! makeCore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.gvClient, gvClient)
                .environment(entryExpansion)
                .environmentObject(logDayStore)
                .environmentObject(dragState)
                .environmentObject(attributeFocus)
                .environmentObject(autocomplete)
                .gvAppearance()
                #if os(macOS)
                // The per-view `.background(Color.gvBackground)` modifiers paint
                // the sidebar and detail correctly, but the bare window region
                // around the toolbar isn't covered by any view and falls through
                // to the (black) NSWindow content background. This fills that
                // surface so the whole window reads as gvBackground. (The toolbar
                // material still lightens it slightly — native macOS behavior.)
                .containerBackground(Color.gvBackground, for: .window)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 700)
        #endif
    }
}
