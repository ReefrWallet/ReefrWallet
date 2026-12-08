import SwiftUI

extension KeyStore {
    /// Glyph for the key store's kind and model.
    var icon: Image {
        kind.icon(model: model)
    }
}

extension KeyStore.Kind {
    /// Keys, a Trezor (Penpot `trezor16`, or `trezorOld16` for models before Safe), or a ring for watch-only.
    func icon(model: String? = nil) -> Image {
        switch self {
        case .local:
            Image(systemName: "key.2.on.ring")
        case .trezor:
            Image(model?.localizedCaseInsensitiveContains("Safe") == false ? .trezorOld16 : .trezor16)
        case .watchOnly:
            Image(systemName: "circle")
        }
    }
}

#Preview {
    HStack(spacing: 16) {
        ForEach([nil, "Trezor Safe 5", "Trezor Model T"], id: \.self) { model in
            KeyStore.Kind.trezor.icon(model: model)
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
        }

        KeyStore.Kind.local.icon()
        KeyStore.Kind.watchOnly.icon()
    }
    .padding()
}
