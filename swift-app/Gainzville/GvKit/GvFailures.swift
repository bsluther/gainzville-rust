//
//  GvFailures.swift
//  GvKit
//
//  Where a failed write becomes visible. Every write goes through
//  `GvClient.run`, which reports a failure here; the app root shows it
//  (see RootView). A view that needs to react itself, such as an editor that
//  must stop showing a value that wasn't saved, uses the result its write
//  helper returns.
//
//  This covers writes whose caller waits for the commit, which today is all
//  of them. A failure with no waiting caller (a background writer, a sync
//  rebase) can report here too when one exists.
//

import Foundation
import Observation

/// One failed write, as the app shows it.
struct GvWriteFailure: Identifiable, Equatable {
    enum Kind {
        /// Core refused the change. Nothing is broken; the user's input wasn't saved.
        case rejected
        /// The database failed or stored state is inconsistent: a bug.
        case fault
    }

    let id = UUID()
    let kind: Kind
    /// Core's own message. Written for developers today, shown as is.
    let message: String

    init(_ error: any Error) {
        switch error as? FfiError {
        case .Rejected(let message):
            kind = .rejected
            self.message = message
        case .Database(let message), .InvariantViolation(let message):
            kind = .fault
            self.message = message
        case nil:
            kind = .fault
            message = String(describing: error)
        }
    }
}

@MainActor
@Observable
final class GvFailures {
    /// The failure to show, if any.
    private(set) var current: GvWriteFailure?

    func report(_ error: any Error) {
        let failure = GvWriteFailure(error)
        // A fault stays until dismissed: a later refusal mustn't hide it.
        if current?.kind == .fault, failure.kind == .rejected { return }
        current = failure
    }

    /// Dismiss `failure` if it is still the one showing.
    func dismiss(_ failure: GvWriteFailure) {
        if current?.id == failure.id { current = nil }
    }
}
