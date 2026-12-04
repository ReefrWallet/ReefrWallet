import SwiftUI

/// Sidebar glyph for a key store's kind.
struct KeyStoreKindIcon: View {
    let kind: KeyStore.Kind
    /// Hardware model, e.g. `Safe 5`.
    var model: String?
    /// Glyph size in points.
    var size: CGFloat = 16

    var body: some View {
        switch kind {
        case .local, .trezor:
            // Trezor shares the key glyph until it has a template icon.
            Image(systemName: "key.2.on.ring")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        case .watchOnly:
            EmptyView()
        }
    }
}
