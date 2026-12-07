import SwiftUI

/// Glyph for a key store's kind: keys, a Trezor, or a ring for watch-only.
struct KeyStoreKindIcon: View {
    let kind: KeyStore.Kind
    /// Hardware model, e.g. `Trezor Safe 5`.
    var model: String?
    /// Glyph size in points.
    var size: CGFloat = 16

    var body: some View {
        Group {
            switch kind {
            case .local:
                Image(systemName: "key.2.on.ring")
                    .resizable()
                    .scaledToFit()
            case .trezor:
                KeyStoreGlyph(shape: model?.localizedCaseInsensitiveContains("Safe") == false ? .trezorOld : .trezor)
            case .watchOnly:
                KeyStoreGlyph(shape: .watchOnly)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - KeyStoreGlyph

/// Penpot's `trezor16`, `trezorOld16` and `circle16`, drawn on their 16-point grid.
private struct KeyStoreGlyph: View {
    enum Variant {
        case trezor
        case trezorOld
        case watchOnly
    }

    let shape: Variant

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 16, y: size.height / 16)
            let stroke = StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round)
            var screenContext = context
            screenContext.opacity = 0.5

            switch shape {
            case .trezor:
                context.stroke(Self.trezorCase, with: .foreground, style: stroke)
                screenContext.fill(Self.screen(5.333, 3.333, 5.333, 5.667), with: .foreground)
            case .trezorOld:
                context.stroke(Self.trezorOldCase, with: .foreground, style: stroke)
                screenContext.fill(Self.screen(5.667, 3, 4.667, 3.667), with: .foreground)
                context.stroke(Self.trezorOldButtons, with: .foreground, style: stroke)
            case .watchOnly:
                let ring = Path(ellipseIn: CGRect(x: 2.167, y: 2.167, width: 11.667, height: 11.667))
                context.stroke(ring, with: .foreground, style: stroke)
            }
        }
        .accessibilityHidden(true)
    }

    private static let trezorCase = Path { path in
        path.move(4, 3.167)
        path.curve(5.667, 1.5, 4, 2.246, 4.746, 1.5)
        path.line(10.333, 1.5)
        path.curve(12, 3.167, 11.254, 1.5, 12, 2.246)
        path.line(12, 9.204)
        path.curve(11.875, 9.768, 12, 9.367, 11.944, 9.62)
        path.line(9.936, 13.923)
        path.curve(9.03, 14.5, 9.787, 14.241, 9.381, 14.5)
        path.line(6.97, 14.5)
        path.curve(6.064, 13.923, 6.619, 14.5, 6.213, 14.241)
        path.line(4.125, 9.768)
        path.curve(4, 9.204, 4.056, 9.62, 4, 9.367)
        path.closeSubpath()
    }

    private static let trezorOldButtons = Path { path in
        path.move(6, 8)
        path.line(7.167, 8)
        path.move(8.833, 8)
        path.line(10, 8)
    }

    private static let trezorOldCase = Path { path in
        path.move(4.333, 3.167)
        path.curve(6, 1.5, 4.333, 2.246, 5.079, 1.5)
        path.line(10, 1.5)
        path.curve(11.667, 3.167, 10.921, 1.5, 11.667, 2.246)
        path.line(11.667, 8.803)
        path.curve(11.609, 9.189, 11.667, 8.911, 11.641, 9.085)
        path.line(10.215, 13.79)
        path.curve(9.258, 14.5, 10.096, 14.182, 9.668, 14.5)
        path.line(6.742, 14.5)
        path.curve(5.785, 13.79, 6.332, 14.5, 5.904, 14.182)
        path.line(4.391, 9.189)
        path.curve(4.333, 8.803, 4.359, 9.085, 4.333, 8.911)
        path.closeSubpath()
    }

    private static func screen(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: 0.667)
    }
}

// MARK: - Path + Grid

private extension Path {
    mutating func curve(_ x: CGFloat, _ y: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
    }

    mutating func line(_ x: CGFloat, _ y: CGFloat) {
        addLine(to: CGPoint(x: x, y: y))
    }

    mutating func move(_ x: CGFloat, _ y: CGFloat) {
        move(to: CGPoint(x: x, y: y))
    }
}

#Preview {
    HStack(spacing: 16) {
        KeyStoreKindIcon(kind: .local)
        KeyStoreKindIcon(kind: .trezor, model: "Trezor Safe 5")
        KeyStoreKindIcon(kind: .trezor, model: "Trezor Model T")
        KeyStoreKindIcon(kind: .watchOnly)
        KeyStoreKindIcon(kind: .trezor, model: "Trezor Safe 5", size: 40)
    }
    .padding()
}
