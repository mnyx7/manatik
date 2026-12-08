import Foundation

final class CSVTestPersistence: AppStatePersisting {
    enum Failure: Error { case snapshot, save }
    var failSnapshot = false
    var failSave = false
    var snapshots: [AppState] = []
    var saved: AppState?
    func load() -> StateLoadOutcome { .fresh }
    func save(_ state: AppState) throws { if failSave { throw Failure.save }; saved = state }
    func writeSnapshot(_ state: AppState, tag: String) throws -> URL {
        if failSnapshot { throw Failure.snapshot }
        snapshots.append(state)
        return URL(fileURLWithPath: "/tmp/" + UUID().uuidString + ".json")
    }
    func exportData(from state: AppState) throws -> Data { try JSONEncoder().encode(state) }
    func decodeState(from data: Data) throws -> AppState { try JSONDecoder().decode(AppState.self, from: data) }
}
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 0)!
let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 26))!
func row(_ amount: Decimal = 5, currency: String = "AZN", tag: String = "Cafe", note: String = "Coffee", offset: TimeInterval = 0, type: TransactionType = .expense) -> CSVImportRow {
    CSVImportRow(date: date.addingTimeInterval(offset), amount: amount, type: type, note: note, tag: tag, currency: currency)
}
func preview(_ rows: [CSVImportRow], fingerprint: String? = nil, skipped: [Int] = []) -> CSVImportPreview {
    CSVImportPreview(rows: rows, skippedLines: skipped, fingerprint: fingerprint)
}
let existing = Transaction(amount: 5, note: "Coffee", categoryID: "cafe", type: .expense, date: date.addingTimeInterval(3600), currency: .azn)
var original = AppState(transactions: [existing], recurringSeries: [], settings: .default)
let persistence = CSVTestPersistence()
let file = preview([row(), row(), row(20, tag: "New category")], fingerprint: "file-one")
let plan = CSVImportService.plan(state: original, preview: file, calendar: calendar)
precondition(plan.rows.count == 2 && plan.matchingCount == 1 && !plan.alreadyImported)
let first = try CSVImportService.perform(state: original, preview: file, mode: .newOnly, persistence: persistence, calendar: calendar)
precondition(first.added == 2 && first.skipped == 1 && first.state.transactions.count == 3)
precondition(first.state.transactions.filter { $0.amount == 5 }.count == 2)
precondition(first.state.customCategories.count == 1 && first.state.importedCSVFingerprints.contains("file-one"))
precondition(persistence.snapshots == [original] && persistence.saved == first.state)
print("PASS new-only preserves two legitimate identical purchases by count")
let repeated = CSVImportService.plan(state: first.state, preview: file, calendar: calendar)
precondition(repeated.alreadyImported && repeated.rows.isEmpty && repeated.matchingCount == 3)
let editedCSV = preview([row(), row(), row(20, tag: "New category"), row(30, tag: "New category")], fingerprint: "changed-file")
precondition(CSVImportService.plan(state: first.state, preview: editedCSV, calendar: calendar).rows.count == 1)
print("PASS same-file warning and overlapping changed exports")
let all = try CSVImportService.perform(state: first.state, preview: file, mode: .addAll, persistence: persistence, calendar: calendar)
precondition(all.added == 3 && all.skipped == 0 && all.state.transactions.count == 6 && all.state.customCategories.count == 1)
print("PASS Add all explicitly permits duplicates without duplicating categories")
for different in [row(6), row(currency: "USD"), row(tag: "Transport"), row(note: "Another coffee"), row(offset: 86400), row(type: .income)] {
    precondition(CSVImportService.plan(state: original, preview: preview([different]), calendar: calendar).rows.count == 1)
}
precondition(CSVImportService.plan(state: original, preview: preview([row(note: " coffee ")]), calendar: calendar).matchingCount == 1)
print("PASS matching uses date, amount, direction, currency, category and normalized note")

original.customCategories = [.init(id: "old-custom", name: "Old", icon: "tag", kind: .both, isCustom: true)]
original.categoryOrder = ["old-custom"]
original.hiddenCategoryIDs = ["old-custom"]
original.savingsGoals = [SavingsGoal(name: "Old goal", targetAmount: 500)]
original.loans = [Loan(name: "Old loan", initialAmount: 1000)]
original.paymentReminders = [PaymentReminder(title: "Old reminder", fireDate: date)]
original.recurringSeries = [RecurringSeries(amount: 10, note: "Old repeat", categoryID: "cafe", type: .expense, startDate: date, rule: .monthly, currency: .azn)]
original.transactions[0].attachments = [.init(fileName: "receipt.jpg", kind: .image, displayName: "Receipt")]
original.importedCSVFingerprints = ["old-file"]
let replacement = try CSVImportService.perform(state: original, preview: file, mode: .replaceAll, persistence: persistence, calendar: calendar)
precondition(replacement.state.transactions.count == 3 && replacement.state.recurringSeries.isEmpty && replacement.state.savingsGoals.isEmpty && replacement.state.loans.isEmpty && replacement.state.paymentReminders.isEmpty)
precondition(replacement.state.customCategories.count == 1 && replacement.state.categoryOrder.isEmpty && replacement.state.hiddenCategoryIDs.isEmpty)
precondition(replacement.state.settings == original.settings && replacement.state.importedCSVFingerprints == ["file-one"])
precondition(replacement.state.snapshotAttachmentFileNames.contains("receipt.jpg"))
precondition(persistence.snapshots.last == original)
print("PASS Replace clears budget data, keeps settings and protects snapshot receipts")

let failed = CSVTestPersistence(); failed.failSnapshot = true
for mode in CSVImportMode.allCases {
    do { _ = try CSVImportService.perform(state: original, preview: file, mode: mode, persistence: failed, calendar: calendar); fatalError("Snapshot failure should abort") }
    catch { precondition(failed.saved == nil) }
}
failed.failSnapshot = false; failed.failSave = true
for mode in CSVImportMode.allCases {
    do { _ = try CSVImportService.perform(state: original, preview: file, mode: mode, persistence: failed, calendar: calendar); fatalError("Save failure should abort") }
    catch { precondition(failed.saved == nil) }
}
print("PASS snapshot/save failures never publish imported data or history")
do { _ = try CSVImportService.perform(state: original, preview: preview([row()], skipped: [3]), mode: .replaceAll, persistence: persistence, calendar: calendar); fatalError("Partial replacement must be blocked") }
catch {}
print("PASS unreadable rows block destructive replacement")

let encoded = try JSONEncoder().encode(first.state)
let decodedState = try JSONDecoder().decode(AppState.self, from: encoded)
precondition(decodedState.importedCSVFingerprints == ["file-one"])
var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
legacy.removeValue(forKey: "importedCSVFingerprints"); legacy.removeValue(forKey: "snapshotAttachmentFileNames")
let oldData = try JSONSerialization.data(withJSONObject: legacy)
let old = try JSONDecoder().decode(AppState.self, from: oldData)
precondition(old.importedCSVFingerprints.isEmpty && old.snapshotAttachmentFileNames.isEmpty && old.transactions.count == first.state.transactions.count)
let disk = AppStatePersistence()
let exported = try disk.exportData(from: replacement.state)
let restored = try disk.decodeState(from: exported)
precondition(restored.importedCSVFingerprints == ["file-one"] && restored.snapshotAttachmentFileNames.contains("receipt.jpg"))
print("PASS history round-trips through backups and older files still decode")
let bytes = Data("date,amount,currency,tags,note\n2026-11-26,-5,AZN,Cafe,Coffee\n".utf8)
let parsed = try CSVImporter.preview(data: bytes)
precondition(parsed.rows.count == 1 && parsed.fingerprint == CSVImportService.fingerprint(bytes))
precondition(CSVImportService.fingerprint(bytes) != CSVImportService.fingerprint(bytes + Data("\n".utf8)))
print("PASS CSV parser fingerprints bytes independently of filename")

var oldStateFile = try JSONSerialization.jsonObject(with: exported) as! [String: Any]
oldStateFile.removeValue(forKey: "importedCSVFingerprints")
oldStateFile.removeValue(forKey: "snapshotAttachmentFileNames")
let legacyDisk = try disk.decodeState(from: JSONSerialization.data(withJSONObject: oldStateFile))
precondition(legacyDisk.importedCSVFingerprints.isEmpty && legacyDisk.snapshotAttachmentFileNames.isEmpty && legacyDisk.transactions.count == replacement.state.transactions.count)
var deletedCategory = original
 deletedCategory.deletedDefaultCategoryIDs = ["cafe"]
let newCategoryImport = try CSVImportService.perform(state: deletedCategory, preview: preview([row(7)]), mode: .newOnly, persistence: persistence, calendar: calendar)
precondition(newCategoryImport.state.deletedDefaultCategoryIDs.contains("cafe") && newCategoryImport.state.customCategories.contains { $0.name == "Cafe" })
precondition(CSVImportService.plan(state: deletedCategory, preview: preview([row()]), calendar: calendar).matchingCount == 1)
print("PASS older on-disk backups and deleted-category import compatibility")
