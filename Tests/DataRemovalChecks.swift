// Real production removal service, using the linked graph from backup checks.
var removalSource = backup
removalSource.settings.quickAddCategoryIDs = [custom.id, "cafe"]
removalSource.hiddenCategoryIDs = [custom.id]
removalSource.categoryOrder = [custom.id, "cafe"]
removalSource.importedBackupFingerprints = ["old-backup"]
removalSource.importedCSVFingerprints = ["old-csv"]
let removalDisk = CSVTestPersistence()
let removedCategories = try DataRemovalService.perform(current: removalSource, scope: .customCategories, persistence: removalDisk)
precondition(removedCategories.state.customCategories.isEmpty)
precondition(removedCategories.state.transactions.map(\.id) == removalSource.transactions.map(\.id))
precondition(removedCategories.state.transactions.map(\.amount) == removalSource.transactions.map(\.amount))
precondition(removedCategories.state.transactions.first?.categoryID == "other")
precondition(removedCategories.state.recurringSeries.first?.categoryID == "other")
precondition(removedCategories.state.paymentReminders.first?.categoryID == "other")
precondition(removedCategories.state.settings.quickAddCategoryIDs == ["cafe"])
precondition(removedCategories.state.savingsGoals == removalSource.savingsGoals)
precondition(!removedCategories.state.hiddenCategoryIDs.contains(custom.id))
precondition(removedCategories.state.categoryOrder == ["cafe"])
print("PASS category removal remaps entries, schedules and reminders without changing money or linked IDs")
let removedEntries = try DataRemovalService.perform(current: removalSource, scope: .entries, persistence: removalDisk)
precondition(removedEntries.state.transactions.isEmpty && removedEntries.state.recurringSeries.isEmpty)
precondition(removedEntries.state.savingsGoals == removalSource.savingsGoals && removedEntries.state.loans == removalSource.loans)
precondition(removedEntries.state.customCategories == removalSource.customCategories && removedEntries.state.settings == removalSource.settings)
precondition(removedEntries.state.paymentReminders == removalSource.paymentReminders)
precondition(removedEntries.state.importedCSVFingerprints.isEmpty && removedEntries.state.importedBackupFingerprints.isEmpty)
precondition(removedEntries.state.snapshotAttachmentFileNames.contains(receipt.fileName))
print("PASS entries removal clears repeating entries and import history, preserves definitions and recovery receipts")
let removedAll = try DataRemovalService.perform(current: removalSource, scope: .all, persistence: removalDisk)
var expectedEmpty = AppState.default
expectedEmpty.snapshotAttachmentFileNames = Set(removalSource.transactions.flatMap { $0.attachments.map(\.fileName) }).union(removalSource.snapshotAttachmentFileNames)
precondition(removedAll.state == expectedEmpty)
precondition(removalDisk.snapshots.last == removalSource && removalDisk.saved == expectedEmpty)
print("PASS all-data removal resets budget data and saves the complete recovery state first")
for scope in DataRemovalScope.allCases {
    let failedRemovalDisk = CSVTestPersistence()
    failedRemovalDisk.failSnapshot = true
    do { _ = try DataRemovalService.perform(current: removalSource, scope: scope, persistence: failedRemovalDisk); fatalError("Expected snapshot failure") }
    catch { precondition(failedRemovalDisk.saved == nil) }
    failedRemovalDisk.failSnapshot = false
    failedRemovalDisk.failSave = true
    do { _ = try DataRemovalService.perform(current: removalSource, scope: scope, persistence: failedRemovalDisk); fatalError("Expected save failure") }
    catch { precondition(failedRemovalDisk.saved == nil && failedRemovalDisk.snapshots.last == removalSource) }
}
precondition(removalSource.transactions == backup.transactions)
print("PASS failed removal never publishes a new state, and failed writes retain a recovery snapshot")
