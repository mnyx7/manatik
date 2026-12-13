//
//  SettingsView.swift
//  muna
//
//  Created by Minaya Yagubova on 04.11.26.
//

import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @Environment(ReminderScheduler.self) private var reminderScheduler
    @AppStorage("showsRepeatInAddTransaction") private var showsRepeatInAddTransaction = true
    @State var viewModel: SettingsViewModel

    @FocusState private var isStartDayFocused: Bool
    @State private var isShowingCurrencyPicker = false
    private enum ImportSheet: Identifiable {
        case picker(BackupFilePicker.Operation)
        case removal
        case backup
        case csv

        var id: String {
            switch self {
            case .picker(let operation): "picker-" + operation.id
            case .removal: "data-removal"
            case .backup: "backup-preview"
            case .csv: "csv-preview"
            }
        }
    }

    @State private var importKind: SettingsViewModel.ImportKind?
    @State private var importSheet: ImportSheet?
    @State private var isPickingFile = false
    @State private var filePickerResult: BackupFilePicker.Selection?
    @State private var temporaryExportURL: URL?

    var body: some View {
        Form {
            homeStyleSection
            generalSection
            LanguageSettingsSection()
            PaymentRemindersSection(viewModel: viewModel)
            Section {
                NavigationLink {
                    ApplePaySetupView()
                } label: {
                    Label("Apple Pay Logging", systemImage: "wallet.bifold")
                }
            }
            organiseSection
            backupSection
            feedbackSection
            aboutSection
        }
        .contentMargins(.bottom, AppTheme.tabBarClearance, for: .scrollContent)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isStartDayFocused = false }
            }
        }
        .background {
            DocumentImportPresenter(kind: importKind) { selection in
                importKind = nil
                if case .imported(let kind, let result) = selection {
                    viewModel.handleImportResult(result, kind: kind)
                }
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $importSheet, onDismiss: finishImportSheet) { sheet in
            switch sheet {
            case .picker(let operation):
                BackupFilePicker(operation: operation) { selection in
                    filePickerResult = selection
                    importSheet = nil
                }
            case .removal:
                DataRemovalView(viewModel: viewModel)
            case .backup:
                BackupImportView(viewModel: viewModel)
            case .csv:
                CSVImportView(viewModel: viewModel)
            }
        }
        .onChange(of: viewModel.pendingImport != nil) { _, pending in
            if pending && importSheet == nil && !isPickingFile { importSheet = .backup }
            if !pending, importSheet?.id == "backup-preview" { importSheet = nil }
        }
        .onChange(of: viewModel.pendingCSV != nil) { _, pending in
            if pending && importSheet == nil && !isPickingFile { importSheet = .csv }
            if !pending, importSheet?.id == "csv-preview" { importSheet = nil }
        }
        .alert("Import failed", isPresented: Binding(
            get: { viewModel.errorMessage != nil && importSheet == nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task {
            await reminderScheduler.refreshAuthorizationStatus()
            #if DEBUG
            if QALaunch.isSeeding && QALaunch.route == "csv" {
                let data = Data("date,amount,currency,tags,note\n2026-11-26,-5,AZN,Cafe,Coffee\n2026-11-26,-20,USD,Transport,Taxi\n".utf8)
                if ProcessInfo.processInfo.arguments.contains("-qa-csv-repeated"),
                   let preview = try? CSVImporter.preview(data: data) {
                    _ = try? viewModel.store.importCSV(preview, mode: .newOnly)
                }
                try? viewModel.prepareCSVPreview(data: data)
            }
            #endif
        }
    }

    // MARK: - General

    private var generalSection: some View {
        Section {
            // Applied on selection; no confirmation step.
            Button {
                isShowingCurrencyPicker = true
            } label: {
                HStack {
                    Text("Main currency")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(viewModel.currency.symbol) \(viewModel.currency.rawValue)")
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .frame(minHeight: AppTheme.minimumTapTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(viewModel.currency.localizedName))
            .sheet(isPresented: $isShowingCurrencyPicker) {
                CurrencyPickerView(
                    title: "Main currency",
                    selection: viewModel.currency,
                    pinned: viewModel.store.pinnedCurrencies
                ) { viewModel.currency = $0 }
            }

            HStack {
                Text("Start date of the month")
                Spacer()
                TextField("1", text: $viewModel.monthStartDayInput)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 60)
                    .focused($isStartDayFocused)
                    .onChange(of: isStartDayFocused) { _, focused in
                        if !focused { viewModel.commitMonthStartDay() }
                    }
                    .onSubmit { viewModel.commitMonthStartDay() }
                    .accessibilityLabel(Text("Start day of the month"))
            }
            .frame(minHeight: AppTheme.minimumTapTarget)
            .contentShape(.rect)
            .onTapGesture { isStartDayFocused = true }

            if let error = viewModel.monthStartDayError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(AppTheme.expenseAccent)
            }

            Toggle("Show Repeat in Add Transaction", isOn: $showsRepeatInAddTransaction)
        } header: {
            Text("General")
        } footer: {
            Text("New entries start in the main currency, and you can pick another one on each entry. Totals add up entries in the main currency; amounts are never converted.\n\nType the day your budgeting month begins, from 1 to 28. Days after 28 are not allowed because they do not exist in February.")
        }
    }

    // MARK: - Home page

    /// Thumbnails in one row; tapping one applies it straight away.
    private var homeStyleSection: some View {
        Section {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(HomeStyle.allCases) { style in
                            HomeStyleThumbnail(
                                style: style,
                                isSelected: viewModel.homeStyle == style
                            ) {
                                withAnimation(.snappy) { viewModel.homeStyle = style }
                            }
                            .id(style)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollClipDisabled()
                // A chosen style further along the row would otherwise sit
                // off-screen with nothing showing which one is active.
                .onAppear { proxy.scrollTo(viewModel.homeStyle, anchor: .center) }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

            NavigationLink(value: RootDestination.quickAddSettings) {
                Label("Quick add", systemImage: "bolt")
                    .frame(minHeight: AppTheme.minimumTapTarget)
            }
        } header: {
            Text("Home page")
        }
    }

    // MARK: - Organise

    private var organiseSection: some View {
        Section {
            NavigationLink(value: RootDestination.categoryManager) {
                HStack {
                    Label("My categories", systemImage: "tag")
                    Spacer()
                    Text("\(viewModel.allCategories.count)")
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: AppTheme.minimumTapTarget)
            }

            if !viewModel.store.state.recurringSeries.isEmpty {
                NavigationLink(value: RootDestination.recurringSeries) {
                    HStack {
                        Label("Repeating entries", systemImage: "repeat")
                        Spacer()
                        Text("\(viewModel.store.state.recurringSeries.count)")
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: AppTheme.minimumTapTarget)
                }
            }
        } header: {
            Text("Organise")
        }
    }

    // MARK: - Backup

    private var backupSection: some View {
        Section {
            Button {
                clearBackupFeedback()
                if let url = viewModel.prepareExport() {
                    temporaryExportURL = url
                    isPickingFile = true
                    importSheet = .picker(.export(url))
                }
            } label: {
                Label("Export a backup", systemImage: "square.and.arrow.up")
                    .frame(minHeight: AppTheme.minimumTapTarget)
            }

            Button {
                openImport(.backup)
            } label: {
                Label("Import a backup", systemImage: "square.and.arrow.down")
                    .frame(minHeight: AppTheme.minimumTapTarget)
            }

            Button {
                openImport(.csv)
            } label: {
                Label("Import from another app (CSV)", systemImage: "tablecells")
                    .frame(minHeight: AppTheme.minimumTapTarget)
            }
            Button(role: .destructive) {
                clearBackupFeedback()
                importSheet = .removal
            } label: {
                Label("Remove data", systemImage: "trash")
                    .foregroundStyle(AppTheme.expenseAccent)
                    .frame(minHeight: AppTheme.minimumTapTarget)
            }
            if viewModel.lastRemovalSnapshotURL != nil {
                Button {
                    clearBackupFeedback()
                    viewModel.prepareRemovalUndo()
                } label: {
                    Label("Restore removed data", systemImage: "arrow.uturn.backward")
                        .frame(minHeight: AppTheme.minimumTapTarget)
                }
            }
            if viewModel.lastImportSnapshotURL != nil {
                Button {
                    clearBackupFeedback()
                    viewModel.prepareImportUndo()
                } label: {
                    Label("Undo import", systemImage: "arrow.uturn.backward")
                        .frame(minHeight: AppTheme.minimumTapTarget)
                }
            }
        } header: {
            Text("Backup")
        } footer: {
            if let error = viewModel.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            if let info = viewModel.infoMessage {
                Text(info)
            }
            Text(backupFooterText)
        }
    }

    private var backupFooterText: String {
        var text = viewModel.entryCountDescription(for: viewModel.store.state) + ". "
        text += AppLocalization.string(
            "For backups and CSV files, choose only new records, add all records or replace all data. A recovery backup is saved before importing.",
            comment: "Backup footer"
        )
        if viewModel.attachmentCount > 0 {
            text += " " + String(
                format: AppLocalization.string(
                    "Your %d bill photos and documents stay on this device: the backup file records that they existed but does not contain them.",
                    comment: "Backup footer"
                ),
                viewModel.attachmentCount
            )
        }
        return text
    }

    // MARK: - Feedback

    private var feedbackSection: some View {
        Section {
            Button {
                FeedbackMailer.shared.compose()
            } label: {
                Label("Send feedback", systemImage: "envelope")
                    .frame(minHeight: AppTheme.minimumTapTarget)
            }
        } header: {
            Text("Feedback")
        } footer: {
            Text("Or shake your phone on any screen to report a problem with a screenshot of it.")
        }
    }

    private var aboutSection: some View {
        Section {
            NavigationLink(value: RootDestination.about) {
                Label("About us", systemImage: "info.circle")
                    .frame(minHeight: AppTheme.minimumTapTarget)
            }
        } footer: {
            Text(viewModel.appVersionText)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - Helpers

    private func syncReminders() async {
        await reminderScheduler.sync(
            reminders: viewModel.store.state.paymentReminders,
            currency: viewModel.currentCurrency
        )
    }


    private func clearBackupFeedback() {
        viewModel.infoMessage = nil
        viewModel.errorMessage = nil
    }

    private func openImport(_ kind: SettingsViewModel.ImportKind) {
        clearBackupFeedback()
        importKind = kind
    }

    private func finishImportSheet() {
        guard isPickingFile else {
            viewModel.cancelImport()
            viewModel.pendingCSV = nil
            viewModel.finishBackupPresentation()
            viewModel.finishCSVPresentation()
            Task { await syncReminders() }
            return
        }
        // Present the preview only once the document picker has fully dismissed.
        // One sheet presenter owns both stages, so they cannot compete.
        defer {
            isPickingFile = false
            if viewModel.pendingImport != nil { importSheet = .backup }
            else if viewModel.pendingCSV != nil { importSheet = .csv }
        }
        let result = filePickerResult
        filePickerResult = nil
        if let url = temporaryExportURL {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
            temporaryExportURL = nil
        }

        switch result {
        case .imported(let kind, let data):
            viewModel.handleImportResult(data, kind: kind)
        case .exported(let url):
            viewModel.handleExportResult(url: url)
        case nil:
            break
        }
    }
}

// Files is presented directly from Settings. Deliver the selection only after
// its dismissal completes, before SwiftUI presents the import review sheet.
private struct DocumentImportPresenter: UIViewControllerRepresentable {
    let kind: SettingsViewModel.ImportKind?
    let onSelection: (BackupFilePicker.Selection?) -> Void

    func makeUIViewController(context: Context) -> Host {
        Host()
    }

    func updateUIViewController(_ controller: Host, context: Context) {
        controller.kind = kind
        controller.onSelection = onSelection
        controller.presentPickerIfNeeded()
    }

    final class Host: UIViewController, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        var kind: SettingsViewModel.ImportKind?
        var onSelection: ((BackupFilePicker.Selection?) -> Void)?
        private var activePicker: UIDocumentPickerViewController?
        private var activeKind: SettingsViewModel.ImportKind?
        private var completed = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            presentPickerIfNeeded()
        }

        func presentPickerIfNeeded() {
            guard let kind else { completed = false; return }
            guard !completed, activePicker == nil, viewIfLoaded?.window != nil else { return }
            let types: [UTType] = kind == .csv
                ? [.commaSeparatedText, .tabSeparatedText, .plainText]
                : [.json]
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.delegate = self
            activeKind = kind
            activePicker = picker
            present(picker, animated: true)
            picker.presentationController?.delegate = self
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish(controller, selection: nil)
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            guard !completed else { return }
            completed = true
            activePicker = nil
            activeKind = nil
            onSelection?(nil)
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first, let kind = activeKind else {
                finish(controller, selection: nil)
                return
            }
            let data = Result {
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                return try Data(contentsOf: url)
            }
            finish(controller, selection: .imported(kind, data))
        }

        private func finish(_ controller: UIDocumentPickerViewController, selection: BackupFilePicker.Selection?) {
            guard !completed else { return }
            completed = true
            let deliver = onSelection
            controller.dismiss(animated: true) { [weak self] in
                self?.activePicker = nil
                self?.activeKind = nil
                deliver?(selection)
            }
        }
    }
}

private struct BackupFilePicker: UIViewControllerRepresentable {
    enum Operation: Identifiable {
        case importFile(SettingsViewModel.ImportKind)
        case export(URL)

        var id: String {
            switch self {
            case .importFile(.backup): "backup"
            case .importFile(.csv): "csv"
            case .export(let url): url.absoluteString
            }
        }
    }

    enum Selection {
        case imported(SettingsViewModel.ImportKind, Result<Data, Error>)
        case exported(URL)
    }

    let operation: Operation
    let onSelection: (Selection?) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller: UIDocumentPickerViewController
        switch operation {
        case .importFile(let kind):
            let types: [UTType] = kind == .csv
                ? [.commaSeparatedText, .tabSeparatedText, .plainText]
                : [.json]
            controller = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        case .export(let url):
            controller = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        }
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(operation: operation, onSelection: onSelection)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let operation: Operation
        let onSelection: (Selection?) -> Void

        init(operation: Operation, onSelection: @escaping (Selection?) -> Void) {
            self.operation = operation
            self.onSelection = onSelection
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onSelection(nil)
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onSelection(nil)
                return
            }

            switch operation {
            case .importFile(let kind):
                // Read while the document picker still grants access to this URL.
                let data = Result {
                    let didAccess = url.startAccessingSecurityScopedResource()
                    defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                    return try Data(contentsOf: url)
                }
                onSelection(.imported(kind, data))
            case .export:
                onSelection(.exported(url))
            }
        }
    }
}

struct QuickAddSettingsView: View {
    let store: AppStore

    var body: some View {
        List {
            Section {
                ForEach(store.categories) { category in
                    Toggle(isOn: Binding(
                        get: { store.state.settings.quickAddCategoryIDs.contains(category.id) },
                        set: { store.setQuickAddCategory(category.id, isEnabled: $0) }
                    )) {
                        HStack {
                            CategoryIconView(category: category, size: .medium)
                            Text(category.localizedName)
                        }
                    }
                }
            } footer: {
                Text("Choose which categories appear in Quick add on the home page.")
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, AppTheme.tabBarClearance, for: .scrollContent)
        .navigationTitle("Quick add")
    }
}

/// Every category in one place: reorder, hide, edit, delete, add.
struct CategoryManagerView: View {
    @Bindable var viewModel: SettingsViewModel
    @State private var editMode: EditMode = .inactive
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var mergeIDs: Set<String> = []
    @State private var pendingDeletion: Set<String> = []
    @State private var isShowingMerge = false
    @State private var search = ""

    private var searchQuery: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingCategories: [TransactionCategory] {
        viewModel.managedCategories.filter {
            searchQuery.isEmpty || $0.localizedName.localizedStandardContains(searchQuery)
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Type", selection: $viewModel.managedType) {
                    Text("Expense").tag(TransactionType.expense)
                    Text("Income").tag(TransactionType.income)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            } footer: {
                Text(viewModel.managedType == .expense
                     ? "These are the categories you can pick when adding an expense."
                     : "These are the categories you can pick when adding income.")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { viewModel.showsRecentsFirst },
                    set: { viewModel.showsRecentsFirst = $0 }
                )) {
                    Label("Show recent first", systemImage: "clock.arrow.circlepath")
                }
            } footer: {
                Text(viewModel.showsRecentsFirst
                     ? "The entry form starts with the five you used most recently, then follows the order below. Turn this off to use only your order."
                     : "The entry form shows categories exactly in the order below.")
            }

            if editMode.isEditing || isSelecting {
                Section {
                    if isSelecting {
                        Button {
                            viewModel.hideCategories(ids: selectedIDs)
                            selectedIDs.removeAll()
                        } label: {
                            Label("Hide", systemImage: "eye.slash")
                        }
                        .disabled(selectedIDs.isEmpty)

                        Button {
                            mergeIDs = selectedIDs
                            isShowingMerge = true
                        } label: {
                            Label("Merge Categories", systemImage: "arrow.triangle.merge")
                        }
                        .disabled(selectedIDs.count < 2)

                        Button(role: .destructive) {
                            pendingDeletion = selectedIDs
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .disabled(selectedIDs.isEmpty)
                    } else {
                        Button("Select categories") {
                            editMode = .inactive
                            isSelecting = true
                        }
                    }
                } header: {
                    if isSelecting {
                        Text("Selected categories: \(selectedIDs.count)")
                    }
                }
            }

            Section {
                if !searchQuery.isEmpty && matchingCategories.isEmpty {
                    ContentUnavailableView.search(text: searchQuery)
                }
                ForEach(matchingCategories) { category in
                    row(category)
                        .moveDisabled(isSelecting || !searchQuery.isEmpty)
                }
                .onMove { source, destination in
                    guard !isSelecting, searchQuery.isEmpty else { return }
                    viewModel.moveManagedCategories(from: source, to: destination)
                }
            } header: {
                Text(viewModel.managedType == .expense ? "Expense order" : "Income order")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tap Edit, then drag to reorder. Categories marked “both” appear in Expense and Income. Hidden categories stay out of the pickers but keep the entries already filed under them.")
                    Text("Deleted Categories").font(.headline).padding(.top, 8)
                    Text("Saved entries stay in history and reports. Deleted built-in categories keep their names. Deleted custom categories appear as Other in reports and in history unless the entry has a saved original name.")
                }
            }

            if !isSelecting && !editMode.isEditing {
                Section {
                    Button {
                        viewModel.editingCategory = nil
                        viewModel.isShowingCategoryEditor = true
                    } label: {
                        Label("Add a category", systemImage: "plus.circle")
                            .frame(minHeight: AppTheme.minimumTapTarget)
                    }

                    Button {
                        mergeIDs = []
                        isShowingMerge = true
                    } label: {
                        Label("Merge Categories", systemImage: "arrow.triangle.merge")
                            .frame(minHeight: AppTheme.minimumTapTarget)
                    }
                    .disabled(viewModel.allCategories.count < 2)

                    Button {
                        viewModel.resetCategoryOrder()
                    } label: {
                        Label("Reset to the original order", systemImage: "arrow.uturn.backward")
                            .frame(minHeight: AppTheme.minimumTapTarget)
                    }
                }
            }
        }
        .environment(\.editMode, $editMode)
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, AppTheme.tabBarClearance, for: .scrollContent)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search categories")
        .navigationTitle("My Categories")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editMode.isEditing || isSelecting ? "Done" : "Edit") {
                    withAnimation {
                        if isSelecting {
                            isSelecting = false
                            selectedIDs.removeAll()
                        } else {
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                    }
                }
            }
        }
        .alert(
            pendingDeletion.count > 1 ? "Delete categories?" : "Delete category?",
            isPresented: Binding(
                get: { !pendingDeletion.isEmpty },
                set: { if !$0 { pendingDeletion.removeAll() } }
            ),
            presenting: pendingDeletion
        ) { ids in
            Button("Delete", role: .destructive) {
                viewModel.deleteCategories(ids: ids)
                selectedIDs.subtract(ids)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Existing entries will be kept.")
        }
        .onChange(of: viewModel.allCategories.map(\.id)) { _, ids in
            selectedIDs.formIntersection(ids)
        }
        .sheet(isPresented: $isShowingMerge) {
            CategoryMergeView(viewModel: viewModel, preselectedIDs: mergeIDs)
        }
        .sheet(isPresented: $viewModel.isShowingCategoryEditor) {
            CategoryEditorView(
                suggestedKind: .expense,
                editing: viewModel.editingCategory
            ) { name, icon, kind in
                if let editing = viewModel.editingCategory {
                    viewModel.saveCategoryEdit(id: editing.id, name: name, icon: icon, kind: kind)
                } else {
                    viewModel.createCategory(name: name, icon: icon, kind: kind)
                }
                viewModel.editingCategory = nil
            }
        }
    }

    @ViewBuilder
    private func row(_ category: TransactionCategory) -> some View {
        if isSelecting {
            let selected = selectedIDs.contains(category.id)
            Button {
                if selected {
                    selectedIDs.remove(category.id)
                } else {
                    selectedIDs.insert(category.id)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    categoryLabel(category)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            let hidden = viewModel.isHidden(category)
            categoryLabel(category)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    editButton(for: category)
                    visibilityButton(for: category, hidden: hidden)
                    deleteButton(for: category)
                }
                .contextMenu {
                    editButton(for: category)
                    visibilityButton(for: category, hidden: hidden)
                    deleteButton(for: category)
                }
        }
    }

    private func categoryLabel(_ category: TransactionCategory) -> some View {
        let hidden = viewModel.isHidden(category)
        let uses = viewModel.usageCount(for: category)

        return HStack(spacing: 12) {
            CategoryIconView(category: category, size: .medium)
                .opacity(hidden ? 0.4 : 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(category.localizedName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(hidden ? .secondary : .primary)

                    if category.isCustom {
                        Text("Mine")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(AppTheme.savingsSurface, in: Capsule())
                            .foregroundStyle(AppTheme.savingsAccent)
                    }

                    if category.kind == .both {
                        Text("both")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                            .foregroundStyle(.secondary)
                    }

                    if hidden {
                        Image(systemName: "eye.slash")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }

                Text(uses == 1
                     ? AppLocalization.string("1 entry", comment: "Count")
                     : String(format: AppLocalization.string("%d entries", comment: "Count"), uses))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .frame(minHeight: AppTheme.minimumTapTarget)
        .accessibilityElement(children: .combine)
        .accessibilityValue(
            hidden
                ? AppLocalization.string("hidden", comment: "Accessibility")
                : AppLocalization.string("shown", comment: "Accessibility")
        )

    }

    private func editButton(for category: TransactionCategory) -> some View {
        Button {
            viewModel.editingCategory = category
            viewModel.isShowingCategoryEditor = true
        } label: {
            Label("Edit", systemImage: "pencil")
        }
        .tint(.accentColor)
    }

    private func visibilityButton(for category: TransactionCategory, hidden: Bool) -> some View {
        Button {
            viewModel.setHidden(category, hidden: !hidden)
        } label: {
            Label(hidden ? "Show" : "Hide", systemImage: hidden ? "eye" : "eye.slash")
        }
        .tint(.secondary)
    }

    private func deleteButton(for category: TransactionCategory) -> some View {
        Button(role: .destructive) {
            pendingDeletion = [category.id]
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

/// Lets the user end, pause or remove a repeating entry without hunting for one
/// of its rows in the ledger.
struct RecurringSeriesListView: View {
    let store: AppStore

    var body: some View {
        List {
            ForEach(store.state.recurringSeries) { series in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        CategoryIconView(
                            category: store.category(for: series.categoryID),
                            size: .small
                        )
                        Text(series.note.isEmpty
                             ? store.category(for: series.categoryID).localizedName
                             : series.note)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text(
                            CurrencyFormatting.formatSigned(
                                amount: series.amount,
                                type: series.type,
                                currency: series.currency ?? store.mainCurrency
                            )
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.accent(for: series.type))
                    }

                    Text(detail(for: series))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 14) {
                        Button(series.isPaused ? "Resume" : "Pause") {
                            store.setSeriesPaused(series.id, paused: !series.isPaused)
                        }
                        .font(.footnote.weight(.semibold))

                        Button("End today") {
                            store.setSeriesEndDate(series.id, endDate: Date())
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    .frame(minHeight: AppTheme.minimumTapTarget)
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.bottom, AppTheme.tabBarClearance, for: .scrollContent)
        .navigationTitle("Repeating Entries")
    }

    private func detail(for series: RecurringSeries) -> String {
        var parts = [series.rule.localizedTitle]
        parts.append(
            String(
                format: AppLocalization.string("from %@", comment: "Series detail"),
                DateFormatting.dayMonthYear(series.startDate)
            )
        )
        if let end = series.endDate {
            parts.append(
                String(
                    format: AppLocalization.string("until %@", comment: "Series detail"),
                    DateFormatting.dayMonthYear(end)
                )
            )
        }
        if series.isPaused {
            parts.append(AppLocalization.string("paused", comment: "Series detail"))
        }
        return parts.joined(separator: " \u{00B7} ")
    }
}
