// Uses the real models, import services and the failure-injecting persistence above.
let goal = SavingsGoal(name: "Travel", targetAmount: Decimal(string: "5000.55")!, openingAmount: Decimal(string: "12.34")!)
let loan = Loan(name: "Car", initialAmount: Decimal(string: "9000.99")!, openingPaidAmount: Decimal(string: "20.02")!)
let series = RecurringSeries(amount: Decimal(string: "100.10")!, note: "Subscription", categoryID: "custom-costs", type: .expense, startDate: date, rule: .monthly, materializedThrough: date, currency: .azn)
let custom = TransactionCategory(id: "custom-costs", name: "Costs", icon: "tag", kind: .both, isCustom: true)
let receipt = Attachment(fileName: "shared-receipt.jpg", kind: .image, displayName: "Receipt")
let scheduled = Transaction(amount: Decimal(string: "100.10")!, note: "Scheduled", categoryID: custom.id, type: .expense, date: date, seriesID: series.id, isFeatured: true, attachments: [receipt], currency: .azn)
let contribution = Transaction(amount: Decimal(string: "5.05")!, note: "Contribution", categoryID: "savings", type: .expense, date: date, savingsGoalID: goal.id, currency: .azn)
let payment = Transaction(amount: Decimal(string: "20.02")!, note: "Loan payment", categoryID: "loan", type: .expense, date: date, loanID: loan.id, currency: .azn)
let reminder = PaymentReminder(title: "Pay costs", amount: Decimal(string: "10.01")!, categoryID: custom.id, fireDate: date)
let feedback = FeedbackNote(text: "Original feedback")
var backup = AppState(transactions: [scheduled, contribution, payment], recurringSeries: [series], paymentReminders: [reminder], customCategories: [custom], savingsGoals: [goal], loans: [loan], feedbackNotes: [feedback], settings: .default)
backup.importedCSVFingerprints = ["source-csv"]
let blank = AppState.default
let backupStore = CSVTestPersistence()
let merged = try BackupImportService.perform(current: blank, incoming: backup, mode: .newOnly, fingerprint: "backup-one", persistence: backupStore, calendar: calendar)
precondition(merged.addedTransactions == 3 && merged.state.transactions.map { $0.id } == backup.transactions.map { $0.id })
precondition(merged.state.savingsGoals.first?.id == goal.id && merged.state.loans.first?.id == loan.id && merged.state.recurringSeries.first?.id == series.id)
precondition(merged.state.importedCSVFingerprints.contains("source-csv") && merged.state.importedBackupFingerprints.contains("backup-one"))
let knownBackup = try BackupImportService.plan(current: merged.state, incoming: backup, fingerprint: "backup-one", calendar: calendar)
precondition(knownBackup.alreadyImported && !knownBackup.hasNewRecords)
let reformattedBackup = try BackupImportService.plan(current: merged.state, incoming: backup, fingerprint: "different-bytes", calendar: calendar)
precondition(!reformattedBackup.alreadyImported && !reformattedBackup.hasNewRecords && reformattedBackup.matchingTransactions == 3)
print("PASS JSON new-only preserves IDs/links and skips repeated or reformatted backups")

var local = merged.state
local.transactions[0].note = "Edited locally"
var newer = backup
let independent = Transaction(amount: scheduled.amount, note: scheduled.note, categoryID: scheduled.categoryID, type: scheduled.type, date: scheduled.date, currency: .azn)
let duplicateOccurrence = Transaction(amount: scheduled.amount, note: scheduled.note, categoryID: scheduled.categoryID, type: scheduled.type, date: scheduled.date, seriesID: series.id, currency: .azn)
newer.transactions += [independent, duplicateOccurrence]
let kept = try BackupImportService.perform(current: local, incoming: newer, mode: .newOnly, fingerprint: "updated-backup", persistence: backupStore, calendar: calendar)
precondition(kept.addedTransactions == 1 && kept.state.transactions.contains { $0.id == independent.id })
precondition(!kept.state.transactions.contains { $0.id == duplicateOccurrence.id })
precondition(kept.state.transactions.first { $0.id == local.transactions[0].id }?.note == "Edited locally")
print("PASS local edits stay; distinct normal IDs import; duplicate recurring occurrences skip")

let copied = try BackupImportService.perform(current: merged.state, incoming: backup, mode: .addAll, fingerprint: "backup-one", persistence: backupStore, calendar: calendar)
let originalIDs = Set(backup.transactions.map { $0.id })
let copies = copied.state.transactions.filter { !originalIDs.contains($0.id) }
precondition(copies.count == 3 && copied.state.transactions.count == 6)
let newGoal = copied.state.savingsGoals.first { $0.id != goal.id }!
let newLoan = copied.state.loans.first { $0.id != loan.id }!
let newSeries = copied.state.recurringSeries.first { $0.id != series.id }!
precondition(copies.first { $0.note == "Contribution" }?.savingsGoalID == newGoal.id)
precondition(copies.first { $0.note == "Loan payment" }?.loanID == newLoan.id)
precondition(copies.first { $0.note == "Scheduled" }?.seriesID == newSeries.id)
precondition(newGoal.targetAmount == goal.targetAmount && newLoan.initialAmount == loan.initialAmount && newSeries.amount == series.amount)
precondition(copies.first { $0.note == "Scheduled" }?.attachments.first?.id != receipt.id)
precondition(copies.first { $0.note == "Scheduled" }?.attachments.first?.fileName == receipt.fileName)
precondition(copied.state.paymentReminders.count == 2 && copied.state.feedbackNotes.count == 2 && copied.state.customCategories.count == 1)
print("PASS Add all clones the financial graph with exact money and remapped links")

var conflict = merged.state
conflict.customCategories = [.init(id: custom.id, name: "Local category", icon: "house", kind: .expense, isCustom: true)]
let changedCategory = try BackupImportService.perform(current: conflict, incoming: backup, mode: .addAll, fingerprint: "category-conflict", persistence: backupStore, calendar: calendar)
let importedCategory = changedCategory.state.customCategories.first { $0.id != custom.id }!
let importedSeries = changedCategory.state.recurringSeries.first { $0.id != series.id }!
precondition(importedSeries.categoryID == importedCategory.id && changedCategory.state.paymentReminders.last?.categoryID == importedCategory.id)
var orphaned = backup
orphaned.savingsGoals = []; orphaned.loans = []; orphaned.recurringSeries = []
let orphanCopy = try BackupImportService.perform(current: merged.state, incoming: orphaned, mode: .addAll, fingerprint: "orphan-links", persistence: backupStore, calendar: calendar)
precondition(orphanCopy.state.transactions.filter { !originalIDs.contains($0.id) }.allSatisfy { $0.savingsGoalID != goal.id && $0.loanID != loan.id && $0.seriesID != series.id })
print("PASS category conflicts and orphan references cannot attach copies to local balances")

var incomingEUR = backup
incomingEUR.settings.currency = .eur
precondition(BackupImportService.requiresReplacement(current: merged.state, incoming: incomingEUR))
for mode in [CSVImportMode.newOnly, .addAll] {
    do { _ = try BackupImportService.perform(current: merged.state, incoming: incomingEUR, mode: mode, fingerprint: "eur-goals", persistence: backupStore); fatalError("Must protect linked currencies") }
    catch {}
}
let restoredEUR = try BackupImportService.perform(current: merged.state, incoming: incomingEUR, mode: .replaceAll, fingerprint: "eur-goals", persistence: backupStore)
precondition(restoredEUR.state.settings.currency == .eur && restoredEUR.state.transactions.count == 3)
precondition(restoredEUR.state.snapshotAttachmentFileNames.contains(receipt.fileName))
var foreignOnly = AppState(transactions: [Transaction(amount: 10, note: "Foreign", categoryID: "cafe", type: .expense, date: date)], recurringSeries: [], settings: .default)
foreignOnly.settings.currency = .eur
let foreignMerge = try BackupImportService.perform(current: blank, incoming: foreignOnly, mode: .newOnly, fingerprint: "foreign-only", persistence: backupStore)
precondition(foreignMerge.state.settings.currency == .azn && foreignMerge.state.transactions.first?.currency == .eur)
print("PASS cross-currency transactions stay tagged; implicit linked amounts require full restore")

let emptyRestore = try BackupImportService.perform(current: merged.state, incoming: blank, mode: .replaceAll, fingerprint: "empty", persistence: backupStore)
precondition(emptyRestore.state.transactions.isEmpty && emptyRestore.state.savingsGoals.isEmpty && emptyRestore.state.loans.isEmpty)
precondition(emptyRestore.state.snapshotAttachmentFileNames.contains(receipt.fileName))
var invalid = backup; invalid.transactions.append(scheduled)
let beforeInvalid = backupStore.snapshots.count
do { _ = try BackupImportService.perform(current: blank, incoming: invalid, mode: .addAll, fingerprint: "bad-ids", persistence: backupStore); fatalError("Duplicate IDs must fail") }
catch { precondition(backupStore.snapshots.count == beforeInvalid) }
print("PASS empty replacement is explicit and invalid IDs fail before any backup/write")

let badDisk = CSVTestPersistence()
for mode in CSVImportMode.allCases {
    badDisk.failSnapshot = true; badDisk.failSave = false
    do { _ = try BackupImportService.perform(current: blank, incoming: backup, mode: mode, fingerprint: "failure", persistence: badDisk); fatalError("Snapshot failure") }
    catch { precondition(badDisk.saved == nil) }
    badDisk.failSnapshot = false; badDisk.failSave = true
    do { _ = try BackupImportService.perform(current: blank, incoming: backup, mode: mode, fingerprint: "failure", persistence: badDisk); fatalError("Save failure") }
    catch { precondition(badDisk.saved == nil) }
}
let jsonBytes = try disk.exportData(from: copied.state)
let restoredJSON = try disk.decodeState(from: jsonBytes)
precondition(restoredJSON.importedBackupFingerprints.contains("backup-one"))
var historicalJSON = try JSONSerialization.jsonObject(with: jsonBytes) as! [String: Any]
historicalJSON.removeValue(forKey: "importedBackupFingerprints")
let oldBackupState = try disk.decodeState(from: JSONSerialization.data(withJSONObject: historicalJSON))
precondition(oldBackupState.importedBackupFingerprints.isEmpty && oldBackupState.transactions.count == copied.state.transactions.count)
print("PASS backup history persists, old backups decode, and failed imports publish nothing")

var mixedEntries = backup
mixedEntries.transactions.append(Transaction(
    amount: scheduled.amount, note: "Next payment", categoryID: custom.id,
    type: .expense, date: date.addingTimeInterval(86_400), seriesID: series.id, currency: .azn
))
var ordinaryEntries = mixedEntries
ordinaryEntries.transactions = [contribution, payment]

let mixedExport = try disk.exportData(from: mixedEntries)
let ordinaryExport = try disk.exportData(from: ordinaryEntries)
for (state, data, expected) in [(mixedEntries, mixedExport, 2), (ordinaryEntries, ordinaryExport, 0)] {
    let file = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let entries = file["transactions"] as! [[String: Any]]
    precondition(entries.count == state.transactions.count)
    precondition(state.repeatingEntryCount == expected)
    precondition(state.repeatingEntryCount == entries.count { $0["seriesID"] is String })
}
print("PASS export summary: two entries from one schedule, zero with no materialized repeats")

for (data, expected) in [(mixedExport, 2), (ordinaryExport, 0)] {
    let incoming = try disk.decodeState(from: data)
    precondition(incoming.repeatingEntryCount == expected)
    let restored = try BackupImportService.perform(
        current: mixedEntries, incoming: incoming, mode: .replaceAll, fingerprint: "summary-check",
        persistence: backupStore, calendar: calendar
    )
    precondition(restored.state.repeatingEntryCount == expected)
}
print("PASS import summary uses the selected backup: two repeating entries or zero")

var invalidAttachment = backup
invalidAttachment.transactions[0].attachments[0].fileName = "../manatik-state.json"
do { try BackupImportService.validate(invalidAttachment); fatalError("Unsafe attachment path") }
catch {}
print("PASS invalid receipt paths are rejected")

let credits = TransactionCategory(id: "loan", name: "Loan", icon: "creditcard.fill", kind: .expense, displayName: "Credits")
var customizedBackup = blank
customizedBackup.defaultCategoryOverrides[credits.id] = credits
let customizedJSON = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(customizedBackup))
precondition(DefaultCategories.merged(with: customizedJSON.customCategories, overrides: customizedJSON.defaultCategoryOverrides).first { $0.id == "loan" }?.localizedName == "Credits")
precondition(oldBackupState.defaultCategoryOverrides.isEmpty)
let importedCustomization = try BackupImportService.perform(current: blank, incoming: customizedJSON, mode: .newOnly, fingerprint: "customized-categories", persistence: backupStore)
precondition(importedCustomization.state.defaultCategoryOverrides["loan"] == credits)
print("PASS built-in category overrides retain IDs and survive JSON backups")
