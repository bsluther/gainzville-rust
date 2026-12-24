import SwiftUI

/// Auth gate. Shows LoginView until the user signs in, then AppNavigation.
///
/// Also where a failed write is shown: this is the one view above every
/// screen, so a failure is visible wherever the write came from.
struct RootView: View {
    @AppStorage("gv.isAuthenticated") private var isAuthenticated = false
    @Environment(\.gvClient) private var gv

    var body: some View {
        Group {
            if isAuthenticated {
                AppNavigation()
            } else {
                LoginView()
            }
        }
        .overlay(alignment: .top) {
            if let failure = gv?.failures.current {
                WriteFailureBanner(failure: failure) {
                    gv?.failures.dismiss(failure)
                }
                .padding(.horizontal, GvSpacing.lg)
                .padding(.top, GvSpacing.md)
                .transition(.move(edge: .top).combined(with: .opacity))
                // A new failure replaces the banner instead of editing it in
                // place, so its dismissal timer starts again.
                .id(failure.id)
            }
        }
        .animation(.snappy, value: gv?.failures.current)
    }
}

// MARK: - Write failure banner

/// Tells the user a change wasn't saved. A refusal dismisses itself after a
/// few seconds: the user's input is the thing to fix and the screen already
/// shows the stored value. A fault stays until dismissed, since it's a bug
/// report the user may want to read or copy.
private struct WriteFailureBanner: View {
    let failure: GvWriteFailure
    let dismiss: () -> Void

    private var title: String {
        switch failure.kind {
        case .rejected: "Not saved"
        case .fault: "Something went wrong. Your change wasn't saved."
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: GvSpacing.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.red)
            VStack(alignment: .leading, spacing: GvSpacing.sm) {
                Text(title)
                    .font(.gvCallout.weight(.semibold))
                    .foregroundStyle(Color.gvTextBright)
                Text(failure.message)
                    .font(.gvFootnote)
                    .foregroundStyle(Color.gvTextPrimary)
                    .lineLimit(failure.kind == .fault ? 6 : 3)
                    .textSelection(.enabled)
            }
            // One element for the message; Dismiss stays its own button.
            .accessibilityElement(children: .combine)
            Spacer(minLength: GvSpacing.md)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.gvFootnote.weight(.semibold))
                    .foregroundStyle(Color.gvTextSecondary)
                    .padding(GvSpacing.sm)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(GvSpacing.lg)
        .frame(maxWidth: 480, alignment: .leading)
        .background(
            Color.entryScalarBackground,
            in: RoundedRectangle(cornerRadius: GvSpacing.entryCornerRadius)
        )
        .overlay(
            RoundedRectangle(cornerRadius: GvSpacing.entryCornerRadius)
                .strokeBorder(Color.red.opacity(0.6), lineWidth: GvSpacing.entryScalarBorderWidth)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .task {
            AccessibilityNotification.Announcement("\(title). \(failure.message)").post()
            guard failure.kind == .rejected else { return }
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }
}

#Preview {
    RootView().gvPreview()
}
