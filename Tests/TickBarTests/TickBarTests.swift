import Foundation
import Testing
@testable import TickBar

@Suite("TickBar Core Tests")
struct TickBarTests {
    @Test("Menu bar price formatting matches clean numeric rules")
    func testMenuBarFormatting() {
        #expect(PriceFormatter.formatMenuBar(98420.5) == "98,420")
        #expect(PriceFormatter.formatMenuBar(3810.2) == "3,810")
        #expect(PriceFormatter.formatMenuBar(215.42) == "215.42")
        #expect(PriceFormatter.formatMenuBar(2.452) == "2.452")
        #expect(PriceFormatter.formatMenuBar(0.3421) == "0.3421")
        #expect(PriceFormatter.formatMenuBar(0.00001842) == "0.00001842")
    }

    @Test("Detail price formatting retains higher precision")
    func testDetailFormatting() {
        #expect(PriceFormatter.formatDetail(98420.5) == "98,420.50")
        #expect(PriceFormatter.formatDetail(3810.25) == "3,810.25")
        #expect(PriceFormatter.formatDetail(2.452) == "2.452")
    }

    @Test("Symbol parsing normalizes various user input styles")
    func testSymbolParsing() {
        let btc = SymbolItem.parse(input: " btc ")
        #expect(btc?.base == "BTC")
        #expect(btc?.quote == "USDT")
        #expect(btc?.okxInstId == "BTC-USDT")
        #expect(btc?.binanceSymbol == "BTCUSDT")

        let ethPair = SymbolItem.parse(input: "eth/usdc")
        #expect(ethPair?.base == "ETH")
        #expect(ethPair?.quote == "USDC")

        let compact = SymbolItem.parse(input: "SOLUSDT")
        #expect(compact?.base == "SOL")
        #expect(compact?.quote == "USDT")

        #expect(SymbolItem.parse(input: "   ") == nil)
        #expect(SymbolItem.parse(input: "BTC$%") == nil)
    }

    @Test("OKX WebSocket message parsing")
    func testOKXMessageParsing() {
        let payload = """
        {
          "arg": {"channel": "tickers", "instId": "BTC-USDT"},
          "data": [{"instId": "BTC-USDT", "last": "98420.5", "ts": "1700000000000"}]
        }
        """
        let quote = OKXProvider.parseWebSocketMessage(
            Data(payload.utf8),
            symbolLookup: ["BTC-USDT": "BTC-USDT"]
        )
        #expect(quote?.symbolId == "BTC-USDT")
        #expect(quote?.price == 98420.5)
    }

    @Test("Binance WebSocket combined stream parsing")
    func testBinanceMessageParsing() {
        let payload = """
        {
          "stream": "ethusdt@miniTicker",
          "data": {
            "e": "24hrMiniTicker",
            "s": "ETHUSDT",
            "c": "3810.25000000"
          }
        }
        """
        let quote = BinanceProvider.parseWebSocketMessage(
            Data(payload.utf8),
            symbolLookup: ["ETHUSDT": "ETH-USDT"]
        )
        #expect(quote?.symbolId == "ETH-USDT")
        #expect(quote?.price == 3810.25)
    }
}
