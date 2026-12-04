//
//  AccountDiscoveryView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// The account discovery step (Penpot: Screens / Find Accounts). On Mac it
/// draws the whole sheet with its action bar; on iOS the host's navigation
/// bar carries Skip and this view adds the primary action as a fixed footer.
struct AccountDiscoveryView: View {
    @Bindable var model: AccountDiscoveryModel

    var body: some View {
        if isIOS {
            phoneBody
        } else {
            macBody
        }
    }
}

// MARK: - Buttons

extension AccountDiscoveryModel {
    var isPrimaryEnabled: Bool {
        switch phase {
        case .intro: true
        case .review: !isAdding
        case .scanning: false
        }
    }

    var primaryTitle: LocalizedStringResource {
        switch phase {
        case .intro:
            .accountDiscoveryFindAccounts
        case .review:
            selection.isEmpty ? .commonDone : .accountDiscoveryAddAccounts(selectedAccounts.count)
        case .scanning:
            .accountDiscoverySearching
        }
    }

    func primary() async {
        switch phase {
        case .intro: findAccounts()
        case .review: await addSelected()
        case .scanning: break
        }
    }
}

// MARK: - Sheet

private extension AccountDiscoveryView {
    var macBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            phaseContent
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, model.phase == .intro ? 8 : 16)

            VStack(spacing: 0) {
                Divider()

                HStack(spacing: 10) {
                    Spacer()

                    Button {
                        Task { await model.skip() }
                    } label: {
                        Text(.accountDiscoverySkip)
                    }
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.isAdding)

                    primaryButton
                }
                .controlSize(.large)
                .padding(.vertical, 16)
            }
            .padding(.horizontal, 24)
        }
        .frame(width: 640)
    }

    var phoneBody: some View {
        phaseContent
            .padding(.horizontal, 16)
            .padding(.top, 17)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.discoveryBackground)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()

                    primaryButton
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 16)
                }
                .background(Color.discoverySurface.ignoresSafeArea(edges: .bottom))
            }
    }

    var primaryButton: some View {
        Button {
            Task { await model.primary() }
        } label: {
            Text(model.primaryTitle)
                .style(isIOS ? .headline : nil)
                .frame(maxWidth: isIOS ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(isIOS ? .capsule : .automatic)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(!model.isPrimaryEnabled)
    }

    @ViewBuilder
    var phaseContent: some View {
        switch model.phase {
        case .intro:
            intro
        case .review:
            if model.isEmptyResult {
                noResults
            } else {
                review
            }

        case .scanning:
            scanning
        }
    }
}

// MARK: - Phases

private extension AccountDiscoveryView {
    var intro: some View {
        VStack(alignment: .leading, spacing: 13) {
            title(.accountDiscoveryTitle)

            Text(.accountDiscoveryIntro)
                .style(isIOS ? .large : .medium, foreground: .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, isIOS ? 8 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("account-discovery-intro")
    }

    var noResults: some View {
        VStack(spacing: 0) {
            if isIOS {
                Spacer()
            }

            KeyStoreKindIcon(kind: model.keyStore.kind, model: model.keyStore.model, size: 40)
                .foregroundStyle(Color.sidebarSecondaryLabel)

            Text(.accountDiscoveryNoneFound)
                .style(isIOS ? .title : .largeHeader, foreground: .primary)
                .padding(.top, 16)

            Text(.accountDiscoveryNoneFoundDetail)
                .style(isIOS ? .callout : .medium, foreground: .secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, isIOS ? 8 : 13)

            Spacer()
                .frame(height: isIOS ? nil : 18)
        }
        .padding(.top, isIOS ? 0 : 34)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("account-discovery-none")
    }

    var review: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: isIOS ? 7 : 6) {
                title(.accountDiscoveryReviewTitle)

                if !model.found.isEmpty {
                    Text(.accountDiscoveryReviewSummary)
                        .style(isIOS ? .callout : .medium, foreground: .secondary)
                }
            }
            .padding(.horizontal, isIOS ? 8 : 0)
            .padding(.bottom, isIOS ? 15 : 7)

            DiscoveryList(maxHeight: 377) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(model.rows.filter { !$0.found.isEmpty }) { row in
                        resultsCard(row)
                    }

                    if !model.networksToReview.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(.accountDiscoveryNetworksToReview)
                                .style(isIOS ? .headline : .mediumHeader, foreground: .primary)
                                .padding(.horizontal, isIOS ? 8 : 0)

                            DiscoveryCard {
                                rowsWithSeparators(model.networksToReview, inset: networkRowInset) { row in
                                    networkRow(row)
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                }
            }

            if model.addFailure != nil {
                Text(.accountDiscoveryAddFailed)
                    .style(.caption, foreground: .negative)
                    .padding(.top, 16)
                    .padding(.horizontal, isIOS ? 8 : 0)
                    .help(model.addFailure ?? "")
            }
        }
        .accessibilityIdentifier("account-discovery-review")
    }

    var scanning: some View {
        VStack(alignment: .leading, spacing: isIOS ? 12 : 25) {
            title(.accountDiscoverySearching)
                .padding(.horizontal, isIOS ? 8 : 0)

            DiscoveryList(maxHeight: 331) {
                DiscoveryCard {
                    rowsWithSeparators(model.rows, inset: networkRowInset) { row in
                        networkRow(row)
                    }
                }
            }
        }
        .accessibilityIdentifier("account-discovery-scanning")
    }

    func title(_ title: LocalizedStringResource) -> some View {
        Text(title)
            .style(isIOS ? .title : .largeHeader, foreground: .primary)
    }
}

// MARK: - Results

private extension AccountDiscoveryView {
    func binding(for account: DiscoveredAccount) -> Binding<Bool> {
        Binding {
            model.selection.contains(account.id)
        } set: { isOn in
            if isOn {
                model.selection.insert(account.id)
            } else {
                model.selection.remove(account.id)
            }
        }
    }

    func resultRow(_ account: DiscoveredAccount) -> some View {
        Toggle(isOn: binding(for: account)) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: account.address.count > 24
                    ? "\(account.address.prefix(12))…\(account.address.suffix(8))"
                    : account.address)
                    .style(.mono, foreground: .primary)

                Text(verbatim: account.path.string)
                    .style(.caption, foreground: .secondary)
            }
        }
        .toggleStyle(.trailing)
        .tint(.accentColor)
        .padding(.horizontal, 12)
        .frame(minHeight: isIOS ? 60 : 48)
    }

    func resultsCard(_ row: AccountDiscoveryModel.Row) -> some View {
        let isPartial = row.progress == .completed(partial: true)

        return DiscoveryCard {
            HStack(spacing: 8) {
                networkIcon(row.series.blockchain)

                Text(verbatim: row.series.displayName)
                    .style(isIOS ? .headline : .mediumHeader, foreground: .primary)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: isIOS ? 41 : 33, alignment: .leading)
            .help(row.coverageLimit ?? "")
            .accessibilityHint(row.coverageLimit ?? "")
            .accessibilityAddTraits(.isHeader)

            DiscoverySeparator()
                .padding(.horizontal, 12)

            rowsWithSeparators(row.found, separatorAfterLast: isPartial) { account in
                resultRow(account)
            }

            if isPartial {
                Text(.accountDiscoveryPartial)
                    .style(.caption, foreground: .caution)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
            }
        }
    }

    func rowsWithSeparators<Item: Identifiable, Row: View>(
        _ items: [Item],
        inset: CGFloat = 12,
        separatorAfterLast: Bool = false,
        @ViewBuilder row: @escaping (Item) -> Row
    ) -> some View {
        ForEach(items) { item in
            row(item)
                .overlay(alignment: .bottom) {
                    if separatorAfterLast || item.id != items.last?.id {
                        DiscoverySeparator()
                            .padding(.leading, inset)
                            .padding(.trailing, 12)
                    }
                }
        }
    }
}

// MARK: - Networks

private extension AccountDiscoveryView {
    func explanation(_ row: AccountDiscoveryModel.Row) -> (text: Text, color: Color)? {
        switch row.progress {
        case .completed(partial: true):
            (Text(.accountDiscoveryPartial), .caution)
        case let .failed(reason):
            (Text(verbatim: reason), .negative)
        case .notFinished:
            (Text(.accountDiscoveryNotFinished), .secondary)
        case let .skipped(reason):
            (Text(verbatim: reason), .secondary)
        case .completed, .scanning, .waiting:
            nil
        }
    }

    /// Separators start under the network name.
    var networkRowInset: CGFloat {
        isIOS ? 44 : 36
    }

    func networkIcon(_ blockchain: Blockchain) -> some View {
        blockchain.networkImage
            .resizable()
            .scaledToFit()
            .frame(width: isIOS ? 24 : 16, height: isIOS ? 24 : 16)
            .foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
    }

    func networkRow(_ row: AccountDiscoveryModel.Row) -> some View {
        let explanation = explanation(row)

        return HStack(spacing: 8) {
            networkIcon(row.series.blockchain)

            VStack(alignment: .leading, spacing: isIOS ? 2 : 1) {
                Text(verbatim: row.series.displayName)
                    .style(isIOS ? .large : .medium, foreground: .primary)

                if let explanation {
                    explanation.text
                        .style(isIOS ? .caption : .small, foreground: explanation.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 8)

            status(row)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: explanation == nil ? (isIOS ? 56 : 46) : (isIOS ? 70 : 54))
    }

    @ViewBuilder
    func status(_ row: AccountDiscoveryModel.Row) -> some View {
        if model.phase == .review, row.canRetry {
            Button {
                model.retry(row)
            } label: {
                Text(.accountDiscoveryRetry)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(isIOS ? .capsule : .automatic)
            .controlSize(.large)
        } else {
            switch row.progress {
            case .completed:
                Text(.accountDiscoveryFoundCount(row.found.count))
                    .style(.caption, foreground: .secondary)
            case let .scanning(checked):
                HStack(spacing: 8) {
                    Text(.accountDiscoveryChecked(checked))
                        .style(.caption, foreground: .secondary)

                    ProgressView()
                        .controlSize(.small)
                        .frame(width: isIOS ? 20 : 16, height: isIOS ? 20 : 16)
                }

            case .waiting:
                Text(.accountDiscoveryWaiting)
                    .style(.caption, foreground: .secondary)
            case .failed, .notFinished, .skipped:
                EmptyView()
            }
        }
    }
}
