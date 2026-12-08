import Testing
@testable import ReefrWallet

struct TokenDisplayTests {
    static let mint = "TestMint111111111111111111111111111111111vaU5"

    struct StubToken: TokenDisplaying {
        var address: String? = TokenDisplayTests.mint
        var isNativeToken = false
        let name: String
        let symbol: String
    }

    static func token(name: String, symbol: String) -> StubToken {
        StubToken(name: name, symbol: symbol)
    }

    @Test
    func abbreviatedAddressShowsWholeAndHasNoSymbol() {
        let token = Self.token(name: "Test…vaU5", symbol: "Test…vaU5")

        #expect(token.displayName == Self.mint)
        #expect(token.displaySymbol == nil)
    }

    @Test
    func fullAddressHasNoSymbol() {
        let token = Self.token(name: Self.mint, symbol: Self.mint)

        #expect(token.displayName == Self.mint)
        #expect(token.displaySymbol == nil)
    }

    @Test
    func namedTokenKeepsItsNameAndSymbol() {
        let token = Self.token(name: "Wormhole", symbol: "W")

        #expect(token.displayName == "Wormhole")
        #expect(token.displaySymbol == "W")
    }
}
