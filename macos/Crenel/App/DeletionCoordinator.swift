import Foundation

/// The last thing deleted, while it can still be brought back.
struct PendingDeletion: Identifiable, Equatable {
    let id: UUID
    /// "Meeting deleted".
    let text: String
    /// Its name.
    let name: String
    /// Deleted in the notch, so Undo is offered there; otherwise in the window.
    let isInNotch: Bool
    let undo: @MainActor () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

/// Deleting hides at once and touches the disk only when the time to undo is over, so Undo
/// brings back exactly what was there. Quitting in between finishes the deletion.
@MainActor
final class DeletionCoordinator {
    static let undoWindow: TimeInterval = 6

    private let appState: AppState
    private let undoWindow: TimeInterval
    private var commit: (() async -> Void)?
    private var expiry: Task<Void, Never>?
    private var tail: Task<Void, Never>?
    private var running = 0

    init(appState: AppState, undoWindow: TimeInterval = DeletionCoordinator.undoWindow) {
        self.appState = appState
        self.undoWindow = undoWindow
    }

    var isBusy: Bool { commit != nil || running > 0 }

    /// What was deleted before this one can't be undone any more.
    func delete(_ text: String, name: String, inNotch: Bool, restore: @escaping @MainActor () -> Void,
                commit: @escaping @MainActor () async -> Void) {
        settle()
        let id = UUID()
        self.commit = commit
        appState.pendingDeletion = PendingDeletion(id: id, text: text, name: name, isInNotch: inNotch) { [weak self] in
            guard let self, self.appState.pendingDeletion?.id == id else { return }
            self.expiry?.cancel()
            self.commit = nil
            self.appState.pendingDeletion = nil
            restore()
        }
        expiry = Task { [weak self, undoWindow] in
            try? await Task.sleep(for: .seconds(undoWindow))
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    /// Ends the time to undo.
    func settle() {
        expiry?.cancel()
        guard let commit else { return }
        self.commit = nil
        appState.pendingDeletion = nil
        running += 1
        let previous = tail
        tail = Task {
            await previous?.value
            await commit()
            running -= 1
        }
    }

    /// Before quitting. A store that doesn't answer can't keep Crenel open.
    func finish(within limit: TimeInterval = 3) async {
        settle()
        let deadline = ContinuousClock.now + .seconds(limit)
        while running > 0, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
    }
}
