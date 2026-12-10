import SwiftUI

struct BackupImportView: View {
    @Bindable var viewModel: SettingsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsReplacement = false
    private var canImport: Bool {
        guard let pending = viewModel.pendingImport else { return false }
        if viewModel.backupRequiresReplacement && viewModel.backupImportMode != .replaceAll { return false }
        switch viewModel.backupImportMode {
        case .newOnly: return viewModel.backupPlan?.hasNewRecords == true
        case .addAll: return pending.state.transactions.count + BackupImportService.otherCount(pending.state) > 0
        case .replaceAll: return true
        }
    }
    private func explanation(_ mode: CSVImportMode) -> String {
        switch mode {
        case .newOnly: return AppLocalization.string("Add records with new IDs. Keep existing records and current app settings.", comment: "Backup mode")
        case .addAll: return AppLocalization.string("Create independent copies, including goals, loans, reminders and repeating entries. Repeating payments can also be duplicated.", comment: "Backup mode")
        case .replaceAll: return AppLocalization.string("Restore the entire backup, including its budget settings. Current data is saved in a recovery backup first.", comment: "Backup mode")
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                if let pending = viewModel.pendingImport, let plan = viewModel.backupPlan {
                    if plan.alreadyImported { Section { Label("This file was already imported.", systemImage: "checkmark.circle") } }
                    Section("Preview") {
                        Text(viewModel.entryCountDescription(for: pending.state))
                        LabeledContent("New entries", value: "\(plan.newTransactions)")
                        LabeledContent("Possible matches", value: "\(plan.matchingTransactions)")
                        LabeledContent("New goals, loans and other records", value: "\(plan.newOtherRecords)")
                        Text("New-only compares record IDs, not just amounts and dates.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if pending.state.transactions.contains(where: { !$0.attachments.isEmpty }) {
                            Text("JSON backups contain receipt references, not the photo or PDF files themselves.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if viewModel.backupRequiresReplacement {
                    Section { Text(BackupImportFailure.currencyMismatch.localizedDescription).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Import mode") {
                    ForEach(CSVImportMode.allCases) { mode in
                        Button { viewModel.backupImportMode = mode; viewModel.backupImportError = nil } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(mode.title).foregroundStyle(mode == .replaceAll ? AppTheme.expenseAccent : .primary)
                                    Text(explanation(mode)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: viewModel.backupImportMode == mode ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(viewModel.backupImportMode == mode ? AppTheme.savingsAccent : .secondary)
                            }.frame(minHeight: AppTheme.minimumTapTarget).contentShape(.rect)
                        }.buttonStyle(.plain)
                        .disabled(mode != .replaceAll && viewModel.backupRequiresReplacement)
                        .accessibilityAddTraits(viewModel.backupImportMode == mode ? [.isSelected] : [])
                    }
                }
                if viewModel.backupImportMode == .newOnly && viewModel.backupPlan?.hasNewRecords != true {
                    Section { Text("There are no new records to import.").foregroundStyle(.secondary) }
                }
                if let error = viewModel.backupImportError {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(AppTheme.expenseAccent) }
                }
                Section {
                    Button(role: viewModel.backupImportMode == .replaceAll ? .destructive : nil) {
                        if viewModel.backupImportMode == .replaceAll { confirmsReplacement = true }
                        else { viewModel.confirmImport() }
                    } label: {
                        Text(viewModel.backupImportMode == .replaceAll ? "Replace all data" : "Import entries")
                            .frame(maxWidth: .infinity, minHeight: AppTheme.minimumTapTarget)
                    }.disabled(!canImport)
                }
            }
            .navigationTitle("Import a backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Replace all data?", isPresented: $confirmsReplacement, titleVisibility: .visible) {
                Button("Replace everything", role: .destructive) { viewModel.confirmImport() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This replaces current transactions, goals, loans, reminders, categories and budget settings with the backup. A recovery backup must be saved first.")
            }
        }
    }
}
