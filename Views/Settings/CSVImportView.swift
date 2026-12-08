import SwiftUI

struct CSVImportView: View {
    @Bindable var viewModel: SettingsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsReplacement = false

    private var canImport: Bool {
        guard let preview = viewModel.pendingCSV else { return false }
        if viewModel.csvImportMode == .replaceAll { return preview.skippedLines.isEmpty }
        return viewModel.csvImportMode != .newOnly || !(viewModel.csvPlan?.rows.isEmpty ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let plan = viewModel.csvPlan {
                    if plan.alreadyImported {
                        Section {
                            Label("This file was already imported.", systemImage: "doc.badge.checkmark")
                                .foregroundStyle(.secondary)
                            Text("Only new entries is selected by default. You can still choose another import mode.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Section("Preview") {
                        Text(viewModel.csvSummary).font(.subheadline)
                        LabeledContent("New entries", value: "\(plan.rows.count)")
                        LabeledContent("Possible matches", value: "\(plan.matchingCount)")
                    }
                }
                Section("Import mode") {
                    ForEach(CSVImportMode.allCases) { mode in
                        Button {
                            viewModel.csvImportMode = mode
                            viewModel.csvErrorMessage = nil
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(mode.title).foregroundStyle(mode == .replaceAll ? AppTheme.expenseAccent : .primary)
                                    Text(mode.explanation).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: viewModel.csvImportMode == mode ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(viewModel.csvImportMode == mode ? AppTheme.savingsAccent : .secondary)
                            }
                            .frame(minHeight: AppTheme.minimumTapTarget)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(mode == .replaceAll && !(viewModel.pendingCSV?.skippedLines.isEmpty ?? false))
                        .accessibilityAddTraits(viewModel.csvImportMode == mode ? [.isSelected] : [])
                    }
                }
                if !(viewModel.pendingCSV?.skippedLines.isEmpty ?? true) {
                    Section { Text("This file has unreadable rows. Fix the file before replacing all data.").font(.footnote).foregroundStyle(.secondary) }
                }
                if viewModel.csvImportMode == .newOnly && (viewModel.csvPlan?.rows.isEmpty ?? true) {
                    Section { Text("There are no new entries to add.").foregroundStyle(.secondary) }
                }
                if let error = viewModel.csvErrorMessage {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(AppTheme.expenseAccent) }
                }
                Section {
                    Button(role: viewModel.csvImportMode == .replaceAll ? .destructive : nil) {
                        if viewModel.csvImportMode == .replaceAll { confirmsReplacement = true }
                        else { viewModel.confirmCSVImport() }
                    } label: {
                        Text(viewModel.csvImportMode == .replaceAll ? "Replace all data" : "Import entries")
                            .frame(maxWidth: .infinity, minHeight: AppTheme.minimumTapTarget)
                    }
                    .disabled(!canImport)
                }
            }
            .navigationTitle("Import CSV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Replace all data?", isPresented: $confirmsReplacement, titleVisibility: .visible) {
                Button("Replace everything", role: .destructive) { viewModel.confirmCSVImport() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All existing transactions, repeating entries, savings goals, loans, reminders and custom categories will be replaced by this CSV. App settings stay unchanged. A backup must be saved before continuing.")
            }
        }
    }
}
