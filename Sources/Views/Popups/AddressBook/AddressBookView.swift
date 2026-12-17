//
//  AddressBookView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 22.02.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftData
import SwiftUI
import WalletKit

// MARK: - AddressBookEntry

/// A row of the address book: a saved record or one of the user's other accounts on the chain.
struct AddressBookEntry: Hashable, Identifiable {
    let address: String
    let comment: String
    let id: PersistentIdentifier
    let isSaved: Bool
    let title: String
}

// MARK: - AddressBookView

/// The address book of the account's blockchain. Saved records come first, then the user's other
/// accounts on that chain. With `onSelect`, choosing a row hands its address back and closes the sheet.
struct AddressBookView {
    private let account: Account
    private let onSelect: ((String) -> Void)?

    @State private var errorMessage: String?
    @State private var isAddPresented = false
    @State private var selection: PersistentIdentifier?

    #if os(iOS)
    @State private var editMode = EditMode.inactive
    #endif

    @Query private var accounts: [AccountModel]
    @Query private var savedAddresses: [SavedAddressModel]

    @Environment(\.dismiss) private var dismiss

    init(account: Account, onSelect: ((String) -> Void)? = nil) {
        self.account = account
        self.onSelect = onSelect

        let serializedBlockchain = (try? account.blockchain.asJSONString()) ?? ""

        _accounts = Query(filter: #Predicate<AccountModel> { $0.blockchain.serialized == serializedBlockchain })
        _savedAddresses = Query(
            filter: #Predicate<SavedAddressModel> { $0.blockchain?.serialized == serializedBlockchain },
            sort: [SortDescriptor(\.title), SortDescriptor(\.address)]
        )
    }
}

// MARK: - View

extension AddressBookView: View {
    var body: some View {
        Group {
            if isIOS {
                phoneBody
            } else {
                macBody
            }
        }
        .sheet(isPresented: $isAddPresented) {
            AddSavedAddressSheet(blockchain: account.blockchain)
        }
        .alert(
            .addressBookTitle,
            isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })
        ) {
            Button(.commonOk) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }
}

// MARK: - iOS

private extension AddressBookView {
    @ViewBuilder
    var phoneBody: some View {
        #if os(iOS)
        NavigationStack {
            List {
                ForEach(savedEntries) { entry in
                    phoneRow(entry)
                }
                .onDelete { offsets in
                    remove(Set(offsets.map { savedEntries[$0].id }))
                }

                ForEach(accountEntries) { entry in
                    phoneRow(entry)
                        .deleteDisabled(true)
                }

                if editMode.isEditing {
                    EditModeButton(
                        kind: .add,
                        accessibilityLabel: .addressBookAddNewAddress,
                        title: .addressBookAddNewAddressRow
                    ) {
                        isAddPresented = true
                    }
                    .deleteDisabled(true)
                    .accessibilityIdentifier("address-book-add-button")
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, $editMode)
            .animation(.default, value: editMode)
            .navigationTitle(.addressBookTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.addressBookClose) { dismiss() }
                        .accessibilityIdentifier("address-book-close-button")
                }

                ToolbarItem(placement: .primaryAction) {
                    if editMode.isEditing {
                        Button(.commonDone) { editMode = .inactive }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("address-book-edit-button")
                    } else {
                        Button(.commonEdit) { editMode = .active }
                            .accessibilityIdentifier("address-book-edit-button")
                    }
                }
            }
        }

        // An empty address book opens editing, where Add New Address is.
        .onAppear {
            if savedEntries.isEmpty {
                editMode = .active
            }
        }
        #endif
    }

    func phoneRow(_ entry: AddressBookEntry) -> some View {
        Button {
            use(entry)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.title)
                    .style(.largeSemibold, foreground: .phoneLabel)

                Text(verbatim: entry.address)
                    .style(.phoneMono, foreground: .phoneLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !entry.comment.isEmpty {
                    Text(verbatim: entry.comment)
                        .style(.caption, foreground: .phoneSecondaryLabel)
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onSelect == nil)
        .accessibilityIdentifier("address-book-row")
    }
}

// MARK: - macOS

private extension AddressBookView {
    @ViewBuilder
    var macBody: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 16) {
            Text(.addressBookTitle)
                .style(.largeHeader, foreground: .primary)

            VStack(spacing: 0) {
                Table(entries, selection: $selection) {
                    TableColumn(.addressBookTitleField) { entry in
                        Text(verbatim: entry.title)
                            .lineLimit(1)
                    }
                    .width(min: 120, ideal: 178)

                    TableColumn(.addressBookAddress) { entry in
                        Text(verbatim: entry.address)
                            .style(.smallMono)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(entry.address)
                    }
                    .width(min: 160, ideal: 284, max: 320)

                    TableColumn(.addressBookComment) { entry in
                        Text(verbatim: entry.comment)
                            .lineLimit(1)
                    }
                    .width(min: 80, ideal: 118)
                }
                .contextMenu(forSelectionType: PersistentIdentifier.self) { _ in
                } primaryAction: { ids in
                    if let entry = entries.first(where: { ids.contains($0.id) }) {
                        use(entry)
                    }
                }
                .onDeleteCommand {
                    removeSelection()
                }
                .accessibilityIdentifier("address-book-table")

                Divider()

                listButtons
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(.separator)
            }

            HStack {
                Spacer()

                if onSelect == nil {
                    Button(.addressBookClose) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(.commonCancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)

                    Button(.addressBookUseAddress) {
                        if let selectedEntry {
                            use(selectedEntry)
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedEntry == nil)
                    .accessibilityIdentifier("address-book-use-button")
                }
            }
        }
        .padding(24)
        .frame(minWidth: 672, minHeight: 296)
        #endif
    }

    var listButtons: some View {
        HStack(spacing: 0) {
            Button {
                isAddPresented = true
            } label: {
                Image(systemName: "plus")
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .help(.addressBookAddNewAddress)
            .accessibilityIdentifier("address-book-add-button")

            Divider()
                .frame(height: 14)

            Button {
                removeSelection()
            } label: {
                Image(systemName: "minus")
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .disabled(selectedEntry?.isSaved != true)
            .help(.commonRemove)
            .accessibilityIdentifier("address-book-remove-button")

            Divider()
                .frame(height: 14)

            Spacer()
        }
        .buttonStyle(.borderless)
        .frame(height: 22)
    }
}

// MARK: - Logic

private extension AddressBookView {
    var accountEntries: [AddressBookEntry] {
        accounts
            .filter { $0.persistentModelID != account.id }
            .sorted()
            .compactMap { model in
                guard let other = try? Account(model: model) else {
                    return nil
                }

                return AddressBookEntry(
                    address: other.displayAddress,
                    comment: "",
                    id: model.persistentModelID,
                    isSaved: false,
                    title: "\(model.name) · \(model.keyStore.name)"
                )
            }
    }

    var entries: [AddressBookEntry] {
        savedEntries + accountEntries
    }

    var savedEntries: [AddressBookEntry] {
        savedAddresses.map { model in
            AddressBookEntry(
                address: model.address,
                comment: model.comment,
                id: model.persistentModelID,
                isSaved: true,
                title: model.title
            )
        }
    }

    var selectedEntry: AddressBookEntry? {
        entries.first { $0.id == selection }
    }

    func remove(_ ids: Set<PersistentIdentifier>) {
        Task {
            do {
                try await DI.injectOrFail(DatabaseService.self).deleteSavedAddresses(ids: ids)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func removeSelection() {
        guard let selectedEntry, selectedEntry.isSaved else {
            return
        }

        selection = nil
        remove([selectedEntry.id])
    }

    func use(_ entry: AddressBookEntry) {
        guard let onSelect else {
            return
        }

        onSelect(entry.address)
        dismiss()
    }
}

// MARK: - Preview

#Preview("Address Book") {
    // swiftlint:disable force_try
    let container = try! ModelContainer(
        for: AccountModel.self,
        SavedAddressModel.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )

    let context = ModelContext(container)
    let keyStore = KeyStoreModel(.watchOnly, name: "Trezor Safe 5")
    let blockchain = try! BlockchainModel(blockchain: .evm(.ethereum(.mainnet)))
    // swiftlint:enable force_try

    let sender = AccountModel(
        address: "0x71C7656EC7ab88b098defB751B7401B5f6d8976F",
        blockchain: blockchain,
        keyStore: keyStore,
        name: "Ethereum #2"
    )

    context.insert(sender)
    context.insert(AccountModel(
        address: "0x91461A8Cc7e1C2B79E223B4Ada16c4FFD2a7B18E",
        blockchain: blockchain,
        keyStore: keyStore,
        name: "Ethereum #1"
    ))
    context.insert(SavedAddressModel(
        address: "0x6c8308481c46386BA220a0d0d11cc75D8C91B24F",
        blockchain: blockchain,
        comment: "Shared expenses",
        title: "Alex Morgan"
    ))
    context.insert(SavedAddressModel(
        address: "0x2814D6c6A05C35F987D4e4A9A59062ab41EC5502",
        blockchain: blockchain,
        comment: "",
        title: "Treasury"
    ))

    try? context.save()

    var account = Account(
        address: sender.address,
        blockchain: .evm(.ethereum(.mainnet)),
        derivationPath: nil,
        keyStoreId: keyStore.persistentModelID,
        name: sender.name
    )

    account.id = sender.persistentModelID

    return AddressBookView(account: account) { _ in }
        .modelContainer(container)
}
