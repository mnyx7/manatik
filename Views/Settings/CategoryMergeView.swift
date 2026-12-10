import SwiftUI

struct CategoryMergeView: View {
    let viewModel: SettingsViewModel
    private let preselectedIDs: Set<String>

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selectedIDs: Set<String> = []
    @State private var isShowingDetails = false
    @State private var name = ""
    @State private var icon = CategoryVisuals.fallbackSymbol
    @State private var keepHistoricalNames = false
    @State private var isShowingConfirmation = false
    @State private var isShowingError = false

    init(viewModel: SettingsViewModel, preselectedIDs: Set<String> = []) {
        self.viewModel = viewModel
        self.preselectedIDs = preselectedIDs
        _selectedIDs = State(initialValue: preselectedIDs)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingCategories: [TransactionCategory] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return viewModel.allCategories.filter {
            query.isEmpty || $0.localizedName.localizedStandardContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            if preselectedIDs.isEmpty {
                selection
            } else {
                details
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }
                        }
                    }
            }
        }
    }

    private var selection: some View {
        Form {
            Section {
                ForEach(matchingCategories) { category in
                    categoryRow(category)
                }
            } header: {
                Text("Select at least two categories")
            }
        }
        .overlay {
            if matchingCategories.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search categories")
        .navigationTitle("Merge Categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Next") { isShowingDetails = true }
                    .disabled(selectedIDs.count < 2)
            }
        }
        .navigationDestination(isPresented: $isShowingDetails) {
            details
        }
    }

    private var details: some View {
        Form {
            if !preselectedIDs.isEmpty {
                Section("Selected categories") {
                    ForEach(viewModel.allCategories.filter { preselectedIDs.contains($0.id) }) { category in
                        Text(category.localizedName)
                    }
                }
            }

            Section("Name") {
                TextField("Merged category name", text: $name)
            }

            Section("Icon") {
                CategoryIconPicker(icon: $icon)
            }

            Section {
                Toggle("Keep original names in history", isOn: $keepHistoricalNames)
            } footer: {
                Text("Reports group all affected entries under the merged category.")
            }
        }
        .navigationTitle("Merge Categories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Merge") { isShowingConfirmation = true }
                    .disabled(selectedIDs.count < 2 || trimmedName.isEmpty)
            }
        }
        .alert("Merge categories?", isPresented: $isShowingConfirmation) {
            Button("Merge", action: merge)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("New entries will use “\(trimmedName)”. All existing entries will be kept.")
        }
        .alert("Couldn’t merge categories", isPresented: $isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Muna couldn’t save the merge. Your categories and entries are unchanged.")
        }
    }

    private func categoryRow(_ category: TransactionCategory) -> some View {
        let isSelected = selectedIDs.contains(category.id)
        return Button {
            if isSelected {
                selectedIDs.remove(category.id)
            } else {
                selectedIDs.insert(category.id)
            }
        } label: {
            HStack(spacing: 12) {
                CategoryIconView(category: category, size: .medium)
                Text(category.localizedName)
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: AppTheme.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func merge() {
        do {
            try viewModel.mergeCategories(ids: selectedIDs, name: trimmedName, icon: icon,
                                          keepHistoricalNames: keepHistoricalNames)
            dismiss()
        } catch {
            isShowingError = true
        }
    }
}
