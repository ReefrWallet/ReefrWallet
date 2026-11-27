//
//  AccountDiscoveryView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// The content of the account discovery step; the owner supplies the
/// Skip and primary buttons (``primaryTitle``, ``isPrimaryEnabled``).
struct AccountDiscoveryView: View {
    @Bindable var model: AccountDiscoveryModel

    var body: some View {
        switch model.phase {
        case .intro: intro
        case .review: review
        case .scanning: scanning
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

// MARK: - Phases

private extension AccountDiscoveryView {
    var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(.accountDiscoveryTitle)
                .style(isPhone ? .title : .largeHeader, foreground: .primary)

            Text(.accountDiscoveryIntro)
                .style(isPhone ? .body : .medium, foreground: .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("account-discovery-intro")
    }

    var review: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.found.isEmpty {
                EmptyStateView(.accountDiscoveryNoneFound)
                    .frame(maxWidth: .infinity, minHeight: 160)
            }

            List {
                ForEach(model.rows.filter { !$0.found.isEmpty }) { row in
                    Section {
                        ForEach(row.found) { account in
                            Toggle(isOn: binding(for: account)) {
                                accountLabel(account)
                            }
                        }
                    } header: {
                        seriesTitle(row.series)
                    } footer: {
                        if let limit = row.coverageLimit {
                            Text(verbatim: limit)
                                .style(.caption, foreground: .secondary)
                        }
                    }
                }

                let unfinished = model.rows.filter { !isComplete($0.progress) }

                if !unfinished.isEmpty {
                    Section {
                        ForEach(unfinished) { row in
                            seriesRow(row)
                        }
                    }
                }
            }
            .frame(minHeight: isPhone ? nil : 280)

            if let failure = model.addFailure {
                Text(verbatim: failure)
                    .style(.caption, foreground: .red)
            }
        }
        .accessibilityIdentifier("account-discovery-review")
    }

    var scanning: some View {
        List(model.rows) { row in
            seriesRow(row)
        }
        .frame(minHeight: isPhone ? nil : 280)
        .accessibilityIdentifier("account-discovery-scanning")
    }
}

// MARK: - Rows

private extension AccountDiscoveryView {
    func accountLabel(_ account: DiscoveredAccount) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: account.address.count > 24
                ? "\(account.address.prefix(12))…\(account.address.suffix(8))"
                : account.address)
                .style(isPhone ? .phoneMono : .smallMono, foreground: .primary)

            Text(verbatim: account.path.string)
                .style(.caption, foreground: .secondary)
        }
    }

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

    func isComplete(_ progress: SeriesProgress) -> Bool {
        if case .completed(partial: false) = progress {
            return true
        }

        return false
    }

    func seriesRow(_ row: AccountDiscoveryModel.Row) -> some View {
        HStack(spacing: 12) {
            seriesTitle(row.series)

            Spacer()

            status(row)
        }
        .accessibilityElement(children: .combine)
    }

    func seriesTitle(_ series: DiscoverySeries) -> some View {
        HStack(spacing: 8) {
            series.blockchain.logoImage
                .resizable()
                .scaledToFit()
                .frame(width: isPhone ? 24 : 16, height: isPhone ? 24 : 16)

            Text(verbatim: [series.blockchain.name, series.variantName].compactMap(\.self).joined(separator: " · "))
                .style(isPhone ? .body : .medium, foreground: .primary)
        }
    }

    @ViewBuilder
    func status(_ row: AccountDiscoveryModel.Row) -> some View {
        switch row.progress {
        case let .completed(partial):
            Text(.accountDiscoveryFoundCount(row.found.count))
                .style(.caption, foreground: .secondary)

            if partial {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .help(Text(.accountDiscoveryPartial))
                    .accessibilityLabel(Text(.accountDiscoveryPartial))
            }

        case let .failed(reason):
            Text(verbatim: reason)
                .style(.caption, foreground: .red)
                .lineLimit(2)

            retryButton(row)
        case .notFinished:
            Text(.accountDiscoveryNotFinished)
                .style(.caption, foreground: .secondary)

            retryButton(row)
        case let .scanning(checked):
            Text(.accountDiscoveryChecked(checked))
                .style(.caption, foreground: .secondary)

            ProgressView()
                .controlSize(.small)
        case let .skipped(reason):
            Text(verbatim: reason)
                .style(.caption, foreground: .secondary)
                .lineLimit(2)
        case .waiting:
            Text(.accountDiscoveryWaiting)
                .style(.caption, foreground: .secondary)
        }
    }

    func retryButton(_ row: AccountDiscoveryModel.Row) -> some View {
        Button {
            model.retry(row)
        } label: {
            Text(.accountDiscoveryRetry)
        }
        .disabled(model.phase == .scanning)
    }
}

extension DiscoverySeries {
    /// The variant shown next to the chain name: script type or curve, when the chain has several.
    var variantName: String? {
        switch blockchain {
        case .bitcoin:
            scriptType == .p2tr ? "Taproot" : "Native SegWit"
        case .aptos, .sui:
            curve == .secp256k1 ? "secp256k1" : "Ed25519"
        default:
            nil
        }
    }
}
