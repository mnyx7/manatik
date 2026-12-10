import Foundation

struct BackupImportPlan {
    let newTransactions: Int
    let matchingTransactions: Int
    let newOtherRecords: Int
    let alreadyImported: Bool
    var hasNewRecords: Bool { newTransactions + newOtherRecords > 0 }
}
struct BackupImportResult {
    let state: AppState
    let addedTransactions: Int
    let addedOtherRecords: Int
    let snapshot: URL
}
enum BackupImportFailure: LocalizedError {
    case duplicateIDs, categoryCollision, nothingNew, currencyMismatch, invalidAttachment
    var errorDescription: String? {
        switch self {
        case .duplicateIDs: return AppLocalization.string("This backup contains duplicate record IDs and cannot be imported safely.", comment: "Backup error")
        case .categoryCollision: return AppLocalization.string("This backup has conflicting category IDs.", comment: "Backup error")
        case .invalidAttachment: return AppLocalization.string("This backup contains invalid receipt filenames.", comment: "Backup attachment error")
        case .currencyMismatch: return AppLocalization.string("Goals, loans or reminders in this backup use a different main currency. Choose Replace all data to preserve their amounts.", comment: "Backup currency warning")
        case .nothingNew: return AppLocalization.string("There are no new records to import.", comment: "Backup error")
        }
    }
}

/// Merges identities without serializing money through floating-point JSON.
enum BackupImportService {
    private struct Prepared { var state: AppState; let transactions: Int; let other: Int }
    private struct Occurrence: Hashable { let series: UUID; let day: Date }
    static func validate(_ source: AppState) throws {
        func unique<T: Identifiable>(_ values: [T]) -> Bool { Set(values.map { $0.id }).count == values.count }
        guard unique(source.transactions), unique(source.recurringSeries), unique(source.savingsGoals), unique(source.loans),
              unique(source.paymentReminders), unique(source.customCategories), unique(source.feedbackNotes),
              source.transactions.allSatisfy({ unique($0.attachments) }) else { throw BackupImportFailure.duplicateIDs }
        guard source.transactions.flatMap({ $0.attachments }).allSatisfy({
            !$0.fileName.isEmpty && $0.fileName != "." && $0.fileName != ".." && !$0.fileName.contains("/") && !$0.fileName.contains("\\")
        }) else { throw BackupImportFailure.invalidAttachment }
        let builtIns = Set(DefaultCategories.all.map { $0.id })
        guard source.customCategories.allSatisfy({ !builtIns.contains($0.id) }),
              source.defaultCategoryOverrides.allSatisfy({ key, category in
                  builtIns.contains(key) && category.id == key && !category.isCustom
              }) else { throw BackupImportFailure.categoryCollision }
    }
    static func otherCount(_ state: AppState) -> Int {
        state.recurringSeries.count + state.savingsGoals.count + state.loans.count + state.paymentReminders.count + state.customCategories.count + state.defaultCategoryOverrides.count + state.feedbackNotes.count
    }
    static func requiresReplacement(current: AppState, incoming: AppState) -> Bool {
        current.settings.currency != incoming.settings.currency &&
            (!incoming.savingsGoals.isEmpty || !incoming.loans.isEmpty || incoming.paymentReminders.contains { $0.amount != nil }
             || incoming.transactions.contains { $0.savingsGoalID != nil || $0.loanID != nil })
    }
    static func plan(current: AppState, incoming: AppState, fingerprint: String, calendar: Calendar = .current) throws -> BackupImportPlan {
        let prepared = try prepare(current: current, incoming: incoming, mode: .newOnly, fingerprint: fingerprint, calendar: calendar)
        return BackupImportPlan(newTransactions: prepared.transactions, matchingTransactions: incoming.transactions.count - prepared.transactions,
                                newOtherRecords: prepared.other, alreadyImported: current.importedBackupFingerprints.contains(fingerprint))
    }
    private static func appendNew<T: Identifiable>(_ incoming: [T], to target: inout [T]) {
        var known = Set(target.map { $0.id })
        target += incoming.filter { known.insert($0.id).inserted }
    }
    private static func prepare(current: AppState, incoming raw: AppState, mode: CSVImportMode, fingerprint: String, calendar: Calendar) throws -> Prepared {
        try validate(raw)
        var source = raw
        source.pinUntaggedEntriesToMainCurrency()
        if mode == .replaceAll { return Prepared(state: source, transactions: source.transactions.count, other: otherCount(source)) }
        if mode == .newOnly && current.importedBackupFingerprints.contains(fingerprint) { return Prepared(state: current, transactions: 0, other: 0) }
        var candidate = current
        candidate.defaultCategoryOverrides.merge(source.defaultCategoryOverrides) { local, _ in local }
        if mode == .newOnly {
            appendNew(source.customCategories, to: &candidate.customCategories)
            appendNew(source.savingsGoals, to: &candidate.savingsGoals)
            appendNew(source.loans, to: &candidate.loans)
            appendNew(source.recurringSeries, to: &candidate.recurringSeries)
            appendNew(source.paymentReminders, to: &candidate.paymentReminders)
            appendNew(source.feedbackNotes, to: &candidate.feedbackNotes)
            var known = Set(current.transactions.map { $0.id })
            var occurrences = Set(current.transactions.compactMap { tx in tx.seriesID.map { Occurrence(series: $0, day: calendar.startOfDay(for: tx.date)) } })
            for tx in source.transactions {
                guard !known.contains(tx.id) else { continue }
                if let id = tx.seriesID, !occurrences.insert(Occurrence(series: id, day: calendar.startOfDay(for: tx.date))).inserted { continue }
                candidate.transactions.append(tx)
                known.insert(tx.id)
            }
        } else {
            // Fresh identities for the entire financial graph, including orphan
            // references, so copied rows cannot attach to unrelated local goals.
            func ids(_ values: [UUID]) -> [UUID: UUID] {
                Dictionary(uniqueKeysWithValues: Set(values).map { ($0, UUID()) })
            }
            let series = ids(source.recurringSeries.map { $0.id } + source.transactions.compactMap { $0.seriesID })
            let goals = ids(source.savingsGoals.map { $0.id } + source.transactions.compactMap { $0.savingsGoalID })
            let loans = ids(source.loans.map { $0.id } + source.transactions.compactMap { $0.loanID })
            var categories: [String: String] = [:]
            var used = DefaultCategories.all.map { $0.id } + current.customCategories.map { $0.id }
            for category in source.customCategories {
                if let existing = current.customCategories.first(where: { $0.id == category.id }) {
                    if existing == category { categories[category.id] = category.id; continue }
                    let id = DefaultCategories.makeCustomID(from: category.name, existing: used)
                    categories[category.id] = id
                    used.append(id)
                    candidate.customCategories.append(TransactionCategory(id: id, name: category.name, icon: category.icon, kind: category.kind, isCustom: true))
                } else {
                    categories[category.id] = category.id
                    used.append(category.id)
                    candidate.customCategories.append(category)
                }
            }
            func category(_ id: String) -> String { categories[id] ?? id }
            candidate.savingsGoals += source.savingsGoals.map {
                SavingsGoal(id: goals[$0.id]!, name: $0.name, targetAmount: $0.targetAmount, openingAmount: $0.openingAmount,
                            dueDate: $0.dueDate, note: $0.note, completedAt: $0.completedAt, createdAt: $0.createdAt, updatedAt: $0.updatedAt)
            }
            candidate.loans += source.loans.map {
                Loan(id: loans[$0.id]!, name: $0.name, initialAmount: $0.initialAmount, openingPaidAmount: $0.openingPaidAmount,
                     monthlyPayment: $0.monthlyPayment, startDate: $0.startDate, dueDate: $0.dueDate, note: $0.note,
                     closedAt: $0.closedAt, createdAt: $0.createdAt, updatedAt: $0.updatedAt)
            }
            candidate.recurringSeries += source.recurringSeries.map {
                RecurringSeries(id: series[$0.id]!, amount: $0.amount, note: $0.note, categoryID: category($0.categoryID), type: $0.type,
                                startDate: $0.startDate, rule: $0.rule, endDate: $0.endDate, isPaused: $0.isPaused,
                                skippedDays: $0.skippedDays, materializedThrough: $0.materializedThrough,
                                createdAt: $0.createdAt, updatedAt: $0.updatedAt, currency: $0.currency)
            }
            candidate.transactions += source.transactions.map {
                Transaction(amount: $0.amount, note: $0.note, categoryID: category($0.categoryID), type: $0.type, date: $0.date,
                            createdAt: $0.createdAt, updatedAt: $0.updatedAt, seriesID: $0.seriesID.flatMap { series[$0] },
                            isFeatured: $0.isFeatured,
                            attachments: $0.attachments.map { Attachment(fileName: $0.fileName, kind: $0.kind, displayName: $0.displayName, createdAt: $0.createdAt) },
                            savingsGoalID: $0.savingsGoalID.flatMap { goals[$0] }, loanID: $0.loanID.flatMap { loans[$0] }, currency: $0.currency,
                            historicalCategoryName: $0.historicalCategoryName)
            }
            candidate.paymentReminders += source.paymentReminders.map {
                PaymentReminder(title: $0.title, amount: $0.amount, categoryID: $0.categoryID.map { category($0) }, fireDate: $0.fireDate,
                                repeatRule: $0.repeatRule, isEnabled: $0.isEnabled, createdAt: $0.createdAt, updatedAt: $0.updatedAt)
            }
            candidate.feedbackNotes += source.feedbackNotes.map { FeedbackNote(text: $0.text, appVersion: $0.appVersion, createdAt: $0.createdAt) }
        }
        candidate.importedCSVFingerprints.formUnion(source.importedCSVFingerprints)
        candidate.importedBackupFingerprints.formUnion(source.importedBackupFingerprints)
        candidate.snapshotAttachmentFileNames.formUnion(source.snapshotAttachmentFileNames)
        return Prepared(state: candidate, transactions: candidate.transactions.count - current.transactions.count,
                        other: otherCount(candidate) - otherCount(current))
    }
    static func perform(current: AppState, incoming: AppState, mode: CSVImportMode, fingerprint: String,
                        persistence: AppStatePersisting, calendar: Calendar = .current) throws -> BackupImportResult {
        guard mode == .replaceAll || !requiresReplacement(current: current, incoming: incoming) else { throw BackupImportFailure.currencyMismatch }
        var prepared = try prepare(current: current, incoming: incoming, mode: mode, fingerprint: fingerprint, calendar: calendar)
        guard mode == .replaceAll || prepared.transactions + prepared.other > 0 else { throw BackupImportFailure.nothingNew }
        let snapshot = try persistence.writeSnapshot(current, tag: "before-backup-import")
        prepared.state.importedBackupFingerprints.insert(fingerprint)
        prepared.state.snapshotAttachmentFileNames.formUnion(current.snapshotAttachmentFileNames)
        prepared.state.snapshotAttachmentFileNames.formUnion(current.transactions.flatMap { $0.attachments.map { $0.fileName } })
        prepared.state.transactions.sort { $0.date > $1.date }
        try persistence.save(prepared.state)
        return BackupImportResult(state: prepared.state, addedTransactions: prepared.transactions, addedOtherRecords: prepared.other, snapshot: snapshot)
    }
}
