//
//  KeyStoreSettingsDetailView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import os
import SwiftData
import SwiftUI

// MARK: - KeyStoreSettingsDetailView

/// iPhone key store page: its name, account count and recovery phrase backup.
struct KeyStoreSettingsDetailView: View {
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
            entry.keyStore.icon
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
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
                Logger.accounts.error("\(entry.keyStore.name, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }

        dismiss()
    }
}
