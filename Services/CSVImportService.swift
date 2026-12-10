import Foundation
import CryptoKit

enum CSVImportMode: String, CaseIterable, Identifiable {
    case newOnly, addAll, replaceAll
    var id: String { rawValue }
    var title: String {
        switch self {
        case .newOnly: return AppLocalization.string("Add only new entries", comment: "CSV mode")
        case .addAll: return AppLocalization.string("Add all entries", comment: "CSV mode")
        case .replaceAll: return AppLocalization.string("Replace all data", comment: "CSV mode")
        }
    }
    var explanation: String {
        switch self {
        case .newOnly: return AppLocalization.string("Keep your data and skip possible matches. Identical purchases are compared by count.", comment: "CSV mode explanation")
        case .addAll: return AppLocalization.string("Keep your data and add every row, including possible duplicates.", comment: "CSV mode explanation")
        case .replaceAll: return AppLocalization.string("Replace all budget data with this CSV. App settings stay unchanged. A backup must be saved first.", comment: "CSV mode explanation")
        }
    }
}

struct CSVImportPlan {
    let rows: [CSVImportRow]
    let matchingCount: Int
    let alreadyImported: Bool
}
struct CSVImportResult {
    let state: AppState
    let added: Int
    let skipped: Int
    let snapshot: URL
}
enum CSVImportFailure: LocalizedError {
    case unavailableStorage, incompleteFile, nothingNew
    var errorDescription: String? {
        switch self {
        case .unavailableStorage: return AppLocalization.string("Resolve the storage issue before importing.", comment: "CSV error")
        case .incompleteFile: return AppLocalization.string("This file has unreadable rows. Fix the file before replacing all data.", comment: "CSV error")
        case .nothingNew: return AppLocalization.string("There are no new entries to add.", comment: "CSV error")
        }
    }
}

/// Pure planning plus an atomic, snapshot-first commit shared with tests.
enum CSVImportService {
    static func fingerprint(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private static func canonical(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    private static func categoryMap(_ state: AppState, includeDeleted: Bool = false) -> [String: String] {
        var result: [String: String] = [:]
        // Matching needs historical category IDs to recognize old transactions.
        // Creation calls the default path, so deleted categories are not revived.
        for category in DefaultCategories.merged(with: state.customCategories, overrides: state.defaultCategoryOverrides)
            where includeDeleted || !state.deletedDefaultCategoryIDs.contains(category.id) {
            var names = [category.id, category.name, category.localizedName]
            if !category.isCustom {
                for language in ["en", "ru", "az"] {
                    if let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) {
                        names.append(bundle.localizedString(forKey: category.name, value: category.name, table: nil))
                    }
                }
            }
            for name in names { result[canonical(name)] = category.id }
        }
        return result
    }
    private struct Key: Hashable {
        let day: Date
        let amount: Decimal
        let type: TransactionType
        let currency: String
        let category: String
        let note: String
    }
    static func plan(state: AppState, preview: CSVImportPreview, calendar: Calendar = .current) -> CSVImportPlan {
        let imported = preview.fingerprint.map { state.importedCSVFingerprints.contains($0) } ?? false
        if imported { return CSVImportPlan(rows: [], matchingCount: preview.rows.count, alreadyImported: true) }
        let map = categoryMap(state, includeDeleted: true)
        var counts: [Key: Int] = [:]
        for item in state.transactions {
            let key = Key(day: calendar.startOfDay(for: item.date), amount: item.amount, type: item.type,
                          currency: (item.currency ?? state.settings.currency).rawValue, category: item.categoryID, note: canonical(item.note))
            counts[key, default: 0] += 1
        }
        var rows: [CSVImportRow] = []
        for row in preview.rows {
            let tag = canonical(row.tag)
            let sourceID = tag.isEmpty ? "other" : map[tag] ?? "new:" + tag
            let category = state.mergedCategoryTargets[sourceID] ?? sourceID
            let key = Key(day: calendar.startOfDay(for: row.date), amount: row.amount, type: row.type,
                          currency: (Currency(rawValue: row.currency) ?? state.settings.currency).rawValue,
                          category: category, note: canonical(row.note))
            if counts[key, default: 0] > 0 { counts[key, default: 0] -= 1 }
            else { rows.append(row) }
        }
        return CSVImportPlan(rows: rows, matchingCount: preview.rows.count - rows.count,
                             alreadyImported: preview.fingerprint.map { state.importedCSVFingerprints.contains($0) } ?? false)
    }
    static func perform(state: AppState, preview: CSVImportPreview, mode: CSVImportMode,
                        persistence: AppStatePersisting, calendar: Calendar = .current) throws -> CSVImportResult {
        if mode == .replaceAll && !preview.skippedLines.isEmpty { throw CSVImportFailure.incompleteFile }
        let plan = plan(state: state, preview: preview, calendar: calendar)
        let rows = mode == .newOnly ? plan.rows : preview.rows
        guard !rows.isEmpty else { throw CSVImportFailure.nothingNew }
        // A failed snapshot aborts all modes, especially destructive replacement.
        let snapshot = try persistence.writeSnapshot(state, tag: "before-csv-import")
        var candidate = mode == .replaceAll
            ? AppState(
                transactions: [],
                recurringSeries: [],
                defaultCategoryOverrides: state.defaultCategoryOverrides,
                deletedDefaultCategoryIDs: state.deletedDefaultCategoryIDs,
                feedbackNotes: state.feedbackNotes,
                settings: state.settings
            ) : state
        if mode == .replaceAll {
            candidate.snapshotAttachmentFileNames = state.snapshotAttachmentFileNames.union(state.transactions.flatMap { $0.attachments.map { $0.fileName } })
        }
        var names = categoryMap(candidate)
        let knownIDs = categoryMap(candidate, includeDeleted: true)
        for row in rows {
            let tag = canonical(row.tag)
            let categoryID: String
            if tag.isEmpty { categoryID = candidate.mergedCategoryTargets["other"] ?? "other" }
            else if let existing = names[tag] { categoryID = existing }
            else if let sourceID = knownIDs[tag], let targetID = candidate.mergedCategoryTargets[sourceID] {
                categoryID = targetID
            }
            else {
                let existingIDs = DefaultCategories.all.map(\.id) + candidate.customCategories.map(\.id)
                    + Array(candidate.mergedCategoryTargets.keys)
                let id = DefaultCategories.makeCustomID(from: row.tag, existing: existingIDs)
                let category = TransactionCategory(id: id, name: row.tag, icon: "tag.fill", kind: .both, isCustom: true)
                candidate.customCategories.append(category)
                names[tag] = id
                categoryID = id
            }
            candidate.transactions.append(Transaction(amount: row.amount, note: row.note, categoryID: categoryID,
                                                       type: row.type, date: row.date,
                                                       currency: Currency(rawValue: row.currency) ?? candidate.settings.currency))
        }
        if let fingerprint = preview.fingerprint { candidate.importedCSVFingerprints.insert(fingerprint) }
        candidate.transactions.sort { $0.date > $1.date }
        // Do not publish the candidate or import history if saving fails.
        try persistence.save(candidate)
        return CSVImportResult(state: candidate, added: rows.count, skipped: preview.rows.count - rows.count, snapshot: snapshot)
    }
}
