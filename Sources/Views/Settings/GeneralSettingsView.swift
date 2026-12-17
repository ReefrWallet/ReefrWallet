//
//  GeneralSettingsView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

/// Updates and dApp browser (Mac), market data key and proxy.
struct GeneralSettingsView: View {
    @AppStorage("ProxyHost") private var proxyHost: String = ""
    @AppStorage("ProxyPort") private var proxyPort: Int = 9_090
    @AppStorage("UseProxy") private var useProxy: Bool = false

    @AppStorage(PreferredBrowser.bundleIdKey) private var preferredBrowserBundleId: String = ""

    #if os(macOS)
    @Environment(AppUpdater.self) private var updater: AppUpdater?
    #endif

    @State private var editedKey: APIKeySetting?

    var body: some View {
        SettingsPageLayout {
            Text(.settingsGeneral)
                .style(.title, foreground: .primary)
        } content: {
            form
        }
        .navigationTitle(isIOS ? String(localized: .settingsGeneral) : "")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .sheet(item: $editedKey) { setting in
                APIKeySheet(setting: setting)
            }
    }

    private var form: some View {
        Form {
            #if os(macOS)
            if let updater {
                Section(header: Text(.settingsUpdates)) {
                    Toggle(.settingsCheckForUpdatesAutomatically, isOn: Bindable(updater).automaticallyChecksForUpdates)
                        .accessibilityIdentifier("settings-automatic-updates-toggle")

                    LabeledContent {
                        CheckForUpdatesButton(updater: updater)
                    } label: {
                        Text(.settingsVersion(Bundle.main.versionDescription))
                    }
                }
            }

            Section(header: Text(.settingsDapps)) {
                Picker(.settingsOpenDappsIn, selection: $preferredBrowserBundleId) {
                    Text(.settingsSystemDefaultBrowser).tag("")

                    ForEach(PreferredBrowser.installedApps) { app in
                        Text(verbatim: app.name).tag(app.bundleId)
                    }
                }
                .accessibilityIdentifier("settings-preferred-browser-picker")
            }
            #endif

            Section {
                APIKeyRow(setting: .coinGecko) { editedKey = $0 }
            } header: {
                Text(.settingsMarketData)
            } footer: {
                SettingsFootnote(APIKeySetting.coinGecko.footer)
            }

            Section(header: Text(.settingsProxySettings)) {
                Toggle(.settingsUseProxy, isOn: $useProxy)

                LabeledContent {
                    TextField("", text: $proxyHost, prompt: Text(verbatim: "—"))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    #endif
                } label: {
                    Text(.settingsProxyHostname)
                }
                .disabled(!useProxy)

                LabeledContent {
                    TextField("", value: $proxyPort, format: .number.grouping(.never))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                    #if os(iOS)
                        .keyboardType(.numberPad)
                    #endif
                } label: {
                    Text(.settingsProxyPort)
                }
                .disabled(!useProxy)
            }
        }
        .formStyle(.grouped)
    }
}

#Preview {
    GeneralSettingsView()
}
