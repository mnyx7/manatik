import SwiftUI

struct DataRemovalView: View {
    @Bindable var viewModel: SettingsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection: DataRemovalScope?
    @State private var error: String?
    @State private var didRemove = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(DataRemovalScope.allCases) { scope in
                        Button(role: .destructive) { selection = scope } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(LocalizedStringKey(scope.title))
                                    .foregroundStyle(AppTheme.expenseAccent)
                                Text(LocalizedStringKey(scope.explanation))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: AppTheme.minimumTapTarget, alignment: .leading)
                            .contentShape(.rect)
                        }
                    }
                } footer: {
                    Text("A recovery backup is saved on this device before removal, including references to receipts. Use Restore removed data in Settings to recover it. This is not a permanent erase of recovery backups.")
                }
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(AppTheme.expenseAccent) }
                }
            }
            .navigationTitle("Remove data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .confirmationDialog("Remove selected data?", isPresented: Binding(
                get: { selection != nil }, set: { if !$0 { selection = nil } }
            ), presenting: selection) { scope in
                Button(LocalizedStringKey(scope.title), role: .destructive) {
                    do {
                        try viewModel.removeData(scope)
                        didRemove = true
                    } catch { self.error = error.localizedDescription }
                    selection = nil
                }
                Button("Cancel", role: .cancel) { selection = nil }
            } message: { scope in
                Text(LocalizedStringKey(scope.explanation))
            }
            .alert("Data removed", isPresented: $didRemove) {
                Button("Done") { dismiss() }
            } message: {
                Text("You can recover the previous data using Restore removed data in Settings.")
            }
        }
    }
}
