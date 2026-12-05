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
/// draws the whole sheet; on iOS the host's navigation bar carries Skip and
/// this view adds the primary action as a footer. Network lists scroll under both.
struct AccountDiscoveryView: View {
    @Bindable var model: AccountDiscoveryModel

    @State private var buttonsHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0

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
    /// Sized like the app's other sheets (`TransactionSheet`). Lists scroll under the title and buttons.
    @ViewBuilder
    var macBody: some View {
        if hasList {
            ScrollView {
                phaseBody
                    .padding(.horizontal, 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .discoveryBar(edge: .top) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            }
            .discoveryBar(edge: .bottom) {
                macButtons
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonsHeight = $0 }
            }
            .frame(width: 560, height: min(headerHeight + contentHeight + buttonsHeight, 560))
        } else {
            VStack(alignment: .leading, spacing: 16) {
                header
                phaseBody
                macButtons
            }
            .padding(20)
            .frame(width: 560)
        }
    }

    var macButtons: some View {
        HStack {
            if model.addFailure != nil {
                addFailure
            }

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
    }

    var phoneBody: some View {
        Group {
            if isNoResults {
                noResults
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                            .padding(.horizontal, 8)
                            .padding(.bottom, model.phase == .intro ? 13 : 15)

                        phaseBody
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 17)
                    .padding(.bottom, 10)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.discoveryBackground)
        .discoveryBar(edge: .bottom) {
            VStack(spacing: 8) {
                if model.addFailure != nil {
                    addFailure
                }

                primaryButton
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
    }

    var addFailure: some View {
        Text(.accountDiscoveryAddFailed)
            .style(isIOS ? .caption : .small, foreground: .negative)
            .help(model.addFailure ?? "")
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
        .buttonBorderShape(.sheetButton)
        .controlSize(isIOS ? .large : .regular)
        .keyboardShortcut(.defaultAction)
        .disabled(!model.isPrimaryEnabled)
    }

    /// Scanning and review show network lists; intro and no results fit without scrolling.
    var hasList: Bool {
        model.phase == .scanning || (model.phase == .review && !model.isEmptyResult)
    }

    var isNoResults: Bool {
        model.phase == .review && model.isEmptyResult
    }

    /// The title, plus the summary once accounts are found. Empty when nothing was found.
    @ViewBuilder
    var header: some View {
        switch model.phase {
        case .intro:
            title(.accountDiscoveryTitle)
        case .review:
            if !model.isEmptyResult {
                VStack(alignment: .leading, spacing: isIOS ? 7 : 4) {
                    title(.accountDiscoveryReviewTitle)

                    if !model.found.isEmpty {
                        Text(.accountDiscoveryReviewSummary)
                            .style(isIOS ? .callout : nil, foreground: .secondary)
                    }
                }
            }

        case .scanning:
            title(.accountDiscoverySearching)
        }
    }

    @ViewBuilder
    var phaseBody: some View {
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
        Text(.accountDiscoveryIntro)
            .style(isIOS ? .large : nil, foreground: .secondary)
            .fixedSize(horizontal: false, vertical: true)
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
                .style(isIOS ? .callout : nil, foreground: .secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            if isIOS {
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isIOS ? 0 : 16)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("account-discovery-none")
    }

    var review: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.rows.filter { !$0.found.isEmpty }) { row in
                resultsCard(row)
            }

            if !model.networksToReview.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(.accountDiscoveryNetworksToReview)
                        .style(isIOS ? .headline : .smallHeader, foreground: isIOS ? .primary : .secondary)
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
        .accessibilityIdentifier("account-discovery-review")
    }

    var scanning: some View {
        DiscoveryCard {
            rowsWithSeparators(model.rows, inset: networkRowInset) { row in
                networkRow(row)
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
                Text(verbatim: account.address)
                    .style(isIOS ? .mono : .smallMono, foreground: .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(verbatim: account.path.string)
                    .style(isIOS ? .caption : .small, foreground: .secondary)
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
                chainLogo(row.series.blockchain)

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
                    .style(isIOS ? .caption : .small, foreground: .caution)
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

    /// The chain's color logo, as in the sidebar.
    func chainLogo(_ blockchain: Blockchain) -> some View {
        blockchain.logoImage
            .resizable()
            .scaledToFit()
            .frame(width: isIOS ? 24 : 16, height: isIOS ? 24 : 16)
            .accessibilityHidden(true)
    }

    func networkRow(_ row: AccountDiscoveryModel.Row) -> some View {
        let explanation = explanation(row)

        return HStack(spacing: 8) {
            chainLogo(row.series.blockchain)

            VStack(alignment: .leading, spacing: isIOS ? 2 : 1) {
                Text(verbatim: row.series.displayName)
                    .style(isIOS ? .large : nil, foreground: .primary)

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
            .buttonBorderShape(.sheetButton)
        } else {
            switch row.progress {
            case .completed:
                Text(.accountDiscoveryFoundCount(row.found.count))
                    .style(isIOS ? .caption : .small, foreground: .secondary)
            case let .scanning(checked):
                HStack(spacing: 8) {
                    Text(.accountDiscoveryChecked(checked))
                        .style(isIOS ? .caption : .small, foreground: .secondary)

                    ProgressView()
                        .controlSize(.small)
                        .frame(width: isIOS ? 20 : 16, height: isIOS ? 20 : 16)
                }

            case .waiting:
                Text(.accountDiscoveryWaiting)
                    .style(isIOS ? .caption : .small, foreground: .secondary)
            case .failed, .notFinished, .skipped:
                EmptyView()
            }
        }
    }
}
