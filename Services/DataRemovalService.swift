import Foundation

enum DataRemovalScope: String, CaseIterable, Identifiable {
    case entries, customCategories, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .entries: "Remove entries only"
        case .customCategories: "Remove custom categories only"
        case .all: "Remove all data"
        }
    }
    var explanation: String {
        switch self {
        case .entries: "Remove all income, expenses, bills and repeating entries. Keep categories, goals, loans, reminders and settings. Goal and loan balances recalculate from their opening amounts."
        case .customCategories: "Remove categories you created. Keep entries and amounts; move affected entries, repeating entries and reminders to Other. Keep built-in categories and their edits."
        case .all: "Remove all entries, repeating entries, goals, loans, reminders, custom categories, category edits and import history. Reset budget settings. App language and voice preferences stay unchanged."
        }
    }
}

enum DataRemovalService {
    static func perform(current: AppState, scope: DataRemovalScope, persistence: AppStatePersisting) throws -> (state: AppState, snapshot: URL) {
        var candidate = current
        switch scope {
        case .all:
            candidate = .default
        case .entries:
            candidate.transactions = []
            candidate.recurringSeries = []
            // Allow records deliberately removed here to be imported again.
            candidate.importedCSVFingerprints = []
            candidate.importedBackupFingerprints = []
        case .customCategories:
            let removed = Set(current.customCategories.map(\.id))
            for index in candidate.transactions.indices where removed.contains(candidate.transactions[index].categoryID) {
                candidate.transactions[index].categoryID = "other"
            }
            for index in candidate.recurringSeries.indices where removed.contains(candidate.recurringSeries[index].categoryID) {
                candidate.recurringSeries[index].categoryID = "other"
            }
            for index in candidate.paymentReminders.indices {
                if let id = candidate.paymentReminders[index].categoryID, removed.contains(id) {
                    candidate.paymentReminders[index].categoryID = "other"
                }
            }
            candidate.customCategories = []
            candidate.mergedCategoryTargets = candidate.mergedCategoryTargets.filter { !removed.contains($0.value) }
            candidate.categoryOrder.removeAll { removed.contains($0) }
            candidate.hiddenCategoryIDs.subtract(removed)
            candidate.settings.quickAddCategoryIDs.removeAll { removed.contains($0) }
            if !removed.isEmpty {
                candidate.deletedDefaultCategoryIDs.remove("other")
                candidate.hiddenCategoryIDs.remove("other")
            }
            candidate.importedBackupFingerprints = []
        }
        // Publish nothing until both the recovery copy and new state are saved.
        let snapshot = try persistence.writeSnapshot(current, tag: "before-remove-" + scope.rawValue)
        candidate.snapshotAttachmentFileNames.formUnion(current.snapshotAttachmentFileNames)
        candidate.snapshotAttachmentFileNames.formUnion(current.transactions.flatMap { $0.attachments.map(\.fileName) })
        try persistence.save(candidate)
        return (candidate, snapshot)
    }
}
