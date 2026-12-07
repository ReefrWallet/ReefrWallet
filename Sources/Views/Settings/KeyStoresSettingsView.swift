//
//  KeyStoresSettingsView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftData
import SwiftUI

// MARK: - SettingsKeyStoreEntry

/// A key store row in Settings.
struct SettingsKeyStoreEntry: Identifiable {
    let accountCount: Int
    let id: PersistentIdentifier
    let keyStore: KeyStore

    var canBackUp: Bool {
        keyStore.kind == .local
    }

    var isWatchOnly: Bool {
        keyStore.kind == .watchOnly
    }

    /// "On This Mac · 4 accounts", the iPhone row subtitle.
    var subtitle: String {
        "\(typeName) · \(String(localized: .settingsAccountCount(accountCount)))"
    }

    /// "On This Mac", "Hardware" or "Watch-only".
    var typeName: String {
        switch keyStore.kind {
        case .local:
            String(localized: isPhone ? .settingsKeyStoreOnThisIphone : isIOS ? .settingsKeyStoreOnThisIpad : .settingsKeyStoreOnThisMac)
        case .trezor:
            String(localized: .settingsKeyStoreHardware)
        case .watchOnly:
            String(localized: .settingsKeyStoreWatchOnly)
        }
    }

    /// Hardware, local, then watch-only if it has accounts, as in the sidebar; by name within a kind.
    static func entries(_ models: [KeyStoreModel]) -> [SettingsKeyStoreEntry] {
        models
            .compactMap { model -> SettingsKeyStoreEntry? in
                guard let keyStore = try? KeyStore(model: model),
                      keyStore.kind != .watchOnly || !model.accounts.isEmpty else {
                    return nil
                }

                return SettingsKeyStoreEntry(accountCount: model.accounts.count, id: model.persistentModelID, keyStore: keyStore)
            }
            .sorted {
                $0.keyStore.kind != $1.keyStore.kind
                    ? $0.keyStore.kind < $1.keyStore.kind
                    : $0.keyStore.name.localizedStandardCompare($1.keyStore.name) == .orderedAscending
            }
    }
}

// MARK: - KeyStoreBackup

/// An authenticated request to show a key store's recovery phrase.
struct KeyStoreBackup: Identifiable {
    let keyStore: KeyStore
    let phrase: String

    var id: Int {
        keyStore.hashValue
    }

    /// Authenticates as the sidebar's Back Up does; `nil` if that fails or is cancelled.
    static func authenticate(_ keyStore: KeyStore) async -> KeyStoreBackup? {
        do {
            return KeyStoreBackup(keyStore: keyStore, phrase: try await keyStore.backupPhrase())
        } catch {
            printError("\(keyStore.name): \(error)")
            return nil
        }
    }
}

// MARK: - KeyStoresSettingsView

/// Local, hardware and watch-only key stores: add, remove, rename and back up.
struct KeyStoresSettingsView {
    @Query private var keyStores: [KeyStoreModel]

    @State private var backup: KeyStoreBackup?
    @State private var deletingEntry: SettingsKeyStoreEntry?
    @State private var isAddKeyStorePresented = false
    @State private var renamingEntry: SettingsKeyStoreEntry?
    @State private var selection: PersistentIdentifier?

    #if os(iOS)
    @State private var editMode = EditMode.inactive
    #endif
}

// MARK: - View

extension KeyStoresSettingsView: View {
    var body: some View {
        Group {
            if isIOS {
                phoneBody
            } else {
                macBody
            }
        }
        .sheet(isPresented: $isAddKeyStorePresented) {
            AddKeyStoreView()
                .hardwareKeyPromptHost()
        }
        .sheet(item: $deletingEntry) { entry in
            DeleteKeyStoreView(keyStore: entry.keyStore) {
                delete(entry)
            }
        }
        .sheet(item: $renamingEntry) { entry in
            RenameKeyStoreSheet(entry: entry)
        }
        .sheet(item: $backup) { backup in
            BackupKeyStoreView(keyStore: backup.keyStore, phrase: backup.phrase)
        }
    }
}

// MARK: - Common

private extension KeyStoresSettingsView {
    var entries: [SettingsKeyStoreEntry] {
        SettingsKeyStoreEntry.entries(keyStores)
    }

    var selectedEntry: SettingsKeyStoreEntry? {
        entries.first { $0.id == selection }
    }

    func backUp(_ entry: SettingsKeyStoreEntry) {
        Task {
            backup = await KeyStoreBackup.authenticate(entry.keyStore)
        }
    }

    func delete(_ entry: SettingsKeyStoreEntry) {
        if selection == entry.id {
            selection = nil
        }

        Task {
            do {
                try await DI.injectOrFail(KeyStoreService.self).deleteKeyStore(entry.keyStore)
            } catch {
                printError("\(entry.keyStore.name): \(error)")
            }
        }
    }
}

// MARK: - iOS

private extension KeyStoresSettingsView {
    @ViewBuilder
    var phoneBody: some View {
        #if os(iOS)
        let entries = entries

        List {
            Section {
                ForEach(entries) { entry in
                    Group {
                        if editMode.isEditing {
                            SettingsKeyStoreRow(entry: entry)
                        } else {
                            NavigationLink(value: SettingsKeyStoreRoute(id: entry.id)) {
                                SettingsKeyStoreRow(entry: entry)
                            }
                        }
                    }
                    .deleteDisabled(entry.isWatchOnly)
                    .accessibilityIdentifier("settings-key-store-row")
                }
                .onDelete { offsets in
                    deletingEntry = offsets.first.map { entries[$0] }
                }
            }

            if editMode.isEditing {
                Section {
                    EditModeButton(kind: .add, accessibilityLabel: .sidebarAddKeyStore, title: .settingsAddKeyStoreRow) {
                        isAddKeyStorePresented = true
                    }
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("settings-add-key-store-button")
                }
            }
        }
        .listSectionSpacing(.compact)
        .environment(\.editMode, $editMode)
        .animation(.default, value: editMode)
        .navigationTitle(.sidebarKeyStores)
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: SettingsKeyStoreRoute.self) { route in
            KeyStoreSettingsDetailView(id: route.id)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if editMode.isEditing {
                    Button(.commonDone) { editMode = .inactive }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("settings-key-stores-edit-button")
                } else {
                    Button(.commonEdit) { editMode = .active }
                        .accessibilityIdentifier("settings-key-stores-edit-button")
                }
            }
        }
        #endif
    }
}

// MARK: - macOS

private extension KeyStoresSettingsView {
    @ViewBuilder
    var macBody: some View {
        #if os(macOS)
        SettingsPageLayout {
            Text(.sidebarKeyStores)
                .style(.title, foreground: .primary)
        } content: {
            Form {
                Section {
                    keyStoresTable
                }

                if let entry = selectedEntry, entry.canBackUp {
                    Section(.settingsBackup) {
                        LabeledContent {
                            Button(.settingsBackUpRecoveryPhrase) {
                                backUp(entry)
                            }
                            .accessibilityIdentifier("settings-back-up-button")
                        } label: {
                            Text(.settingsRecoveryPhrase)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        #endif
    }

    @ViewBuilder
    var keyStoresTable: some View {
        #if os(macOS)
        let entries = entries

        VStack(spacing: 0) {
            Table(entries, selection: $selection) {
                TableColumn(.settingsName) { entry in
                    HStack(spacing: 8) {
                        KeyStoreKindIcon(kind: entry.keyStore.kind, model: entry.keyStore.model)
                            .foregroundStyle(.secondary)

                        Text(verbatim: entry.keyStore.name)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                }

                TableColumn(.settingsType) { entry in
                    Text(verbatim: entry.typeName)
                        .lineLimit(1)
                }

                TableColumn(.settingsAccounts) { entry in
                    Text(verbatim: "\(entry.accountCount)")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(80)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: false))
            .scrollDisabled(true)
            .frame(height: CGFloat(entries.count) * 30 + 32)
            .contextMenu(forSelectionType: PersistentIdentifier.self) { _ in
            } primaryAction: { ids in
                renamingEntry = entries.first { ids.contains($0.id) && !$0.isWatchOnly }
            }
            .onDeleteCommand {
                if let entry = selectedEntry, !entry.isWatchOnly {
                    deletingEntry = entry
                }
            }
            .accessibilityIdentifier("settings-key-stores-table")

            Divider()

            listButtons
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(.separator)
        }
        #endif
    }

    var listButtons: some View {
        let editableEntry = selectedEntry.flatMap { $0.isWatchOnly ? nil : $0 }

        return HStack(spacing: 0) {
            Button {
                isAddKeyStorePresented = true
            } label: {
                Image(systemName: "plus")
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .help(.sidebarAddKeyStore)
            .accessibilityIdentifier("settings-add-key-store-button")

            Divider()
                .frame(height: 14)

            Button {
                deletingEntry = editableEntry
            } label: {
                Image(systemName: "minus")
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .disabled(editableEntry == nil)
            .help(.commonRemove)
            .accessibilityIdentifier("settings-remove-key-store-button")

            Divider()
                .frame(height: 14)

            Spacer()

            Button(.settingsRename) {
                renamingEntry = editableEntry
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(editableEntry == nil)
            .padding(.trailing, 4)
            .accessibilityIdentifier("settings-rename-key-store-button")
        }
        .buttonStyle(.borderless)
        .frame(height: 26)
    }
}

// MARK: - SettingsKeyStoreRoute

/// iPhone navigation to a key store's details.
struct SettingsKeyStoreRoute: Hashable {
    let id: PersistentIdentifier
}

// MARK: - SettingsKeyStoreRow

/// iPhone row: kind glyph, name, and "On This iPhone · 4 accounts".
private struct SettingsKeyStoreRow: View {
    let entry: SettingsKeyStoreEntry

    var body: some View {
        HStack(spacing: 12) {
            KeyStoreKindIcon(kind: entry.keyStore.kind, model: entry.keyStore.model, size: 20)
                .foregroundStyle(Color.phoneSecondaryLabel)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.keyStore.name)
                    .style(.largeSemibold, foreground: .phoneLabel)
                    .lineLimit(1)

                Text(verbatim: entry.subtitle)
                    .style(.caption, foreground: .phoneSecondaryLabel)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - KeyStoreSettingsDetailView

/// iPhone key store page: its name, account count and recovery phrase backup.
private struct KeyStoreSettingsDetailView: View {
    let id: PersistentIdentifier

    @Query private var keyStores: [KeyStoreModel]

    @State private var backup: KeyStoreBackup?
    @State private var renamingEntry: SettingsKeyStoreEntry?

    var body: some View {
        if let entry {
            List {
                Section(.settingsKeyStore) {
                    Button {
                        renamingEntry = entry
                    } label: {
                        row(.settingsName, value: entry.keyStore.name, hasChevron: !entry.isWatchOnly)
                    }
                    .buttonStyle(.plain)
                    .disabled(entry.isWatchOnly)
                    .accessibilityIdentifier("settings-key-store-name-row")

                    row(.settingsAccounts, value: "\(entry.accountCount)", hasChevron: false)
                }

                if entry.canBackUp {
                    Section(.settingsBackup) {
                        Button {
                            Task {
                                backup = await KeyStoreBackup.authenticate(entry.keyStore)
                            }
                        } label: {
                            HStack {
                                Text(.settingsBackUpRecoveryPhrase)
                                    .foregroundStyle(Color.phoneLabel)

                                Spacer()

                                chevron
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings-back-up-button")
                    }
                }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    navigationHeader(entry)
                }
            }
            #endif
            .sheet(item: $renamingEntry) { entry in
                RenameKeyStoreSheet(entry: entry)
            }
            .sheet(item: $backup) { backup in
                BackupKeyStoreView(keyStore: backup.keyStore, phrase: backup.phrase)
            }
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .style(.smallIcon, foreground: .phoneSecondaryLabel)
    }

    /// Present until the key store is deleted.
    private var entry: SettingsKeyStoreEntry? {
        SettingsKeyStoreEntry.entries(keyStores.filter { $0.persistentModelID == id }).first
    }

    /// Glyph and name on one line, as on a blockchain's page.
    private func navigationHeader(_ entry: SettingsKeyStoreEntry) -> some View {
        HStack(spacing: 8) {
            KeyStoreKindIcon(kind: entry.keyStore.kind, model: entry.keyStore.model, size: 20)
                .foregroundStyle(Color.phoneSecondaryLabel)

            Text(verbatim: entry.keyStore.name)
                .style(.large, foreground: .phoneLabel)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ title: LocalizedStringResource, value: String, hasChevron: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .foregroundStyle(Color.phoneLabel)

            Spacer(minLength: 8)

            Text(verbatim: value)
                .foregroundStyle(Color.phoneSecondaryLabel)
                .lineLimit(1)

            if hasChevron {
                chevron
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - RenameKeyStoreSheet

/// Edits a key store's name; Save needs a non-blank name.
struct RenameKeyStoreSheet: View {
    let entry: SettingsKeyStoreEntry

    @State private var name: String

    @Environment(\.dismiss) private var dismiss

    init(entry: SettingsKeyStoreEntry) {
        self.entry = entry
        _name = State(initialValue: entry.keyStore.name)
    }

    var body: some View {
        if isIOS {
            Form {
                Section(.settingsName) {
                    field
                }
            }
            .phoneSheet(
                .settingsRenameKeyStore,
                onCancel: { dismiss() },
                confirmTitle: .commonSave,
                confirmId: "rename-key-store-save-button",
                isConfirmEnabled: !trimmedName.isEmpty,
                onConfirm: save
            )
            .presentationDetents([.medium])
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(.settingsRenameKeyStore)
                    .style(.largeHeader, foreground: .primary)

                Text(.settingsName)
                    .style(.smallHeader, foreground: .primary)
                    .padding(.top, 4)

                field
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Spacer()

                    Button(.commonCancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)

                    Button(.commonSave, action: save)
                        .keyboardShortcut(.defaultAction)
                        .disabled(trimmedName.isEmpty)
                        .accessibilityIdentifier("rename-key-store-save-button")
                }
                .padding(.top, 12)
            }
            .padding(20)
            .frame(width: 400)
        }
    }

    private var field: some View {
        TextField(String(localized: .settingsName), text: $name)
            .labelsHidden()
            .autocorrectionDisabled()
            .onSubmit(save)
            .accessibilityIdentifier("rename-key-store-field")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let name = trimmedName
        guard !name.isEmpty else {
            return
        }

        Task {
            do {
                try await DI.injectOrFail(DatabaseService.self).renameKeyStore(id: entry.id, name: name)
            } catch {
                printError("\(entry.keyStore.name): \(error)")
            }
        }

        dismiss()
    }
}
