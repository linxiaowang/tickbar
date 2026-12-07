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

    @Test("Symbol parsing normalizes crypto, stock, and gold perpetuals")
    func testSymbolParsing() {
        let btc = SymbolItem.parse(input: " btc ")
        #expect(btc?.base == "BTC")
        #expect(btc?.quote == "USDT")
        #expect(btc?.okxInstId == "BTC-USDT-SWAP")
        #expect(btc?.binanceSymbol == "BTCUSDT")

        let nvdaSwap = SymbolItem.parse(input: "NVDA-USDT-SWAP")
        #expect(nvdaSwap?.base == "NVDA")
        #expect(nvdaSwap?.quote == "USDT")
        #expect(nvdaSwap?.okxInstId == "NVDA-USDT-SWAP")
        #expect(nvdaSwap?.binanceSymbol == "NVDAUSDT")

        let goldEn = SymbolItem.parse(input: "gold")
        #expect(goldEn?.base == "XAU")
        #expect(goldEn?.okxInstId == "XAU-USDT-SWAP")
        #expect(goldEn?.binanceSymbol == "XAUUSDT")

        let goldZh = SymbolItem.parse(input: "黄金")
        #expect(goldZh?.base == "XAU")

        let compact = SymbolItem.parse(input: "SOLUSDT")
        #expect(compact?.base == "SOL")
        #expect(compact?.quote == "USDT")

        #expect(SymbolItem.parse(input: "   ") == nil)
        #expect(SymbolItem.parse(input: "BTC$%") == nil)
    }

    @Test("OKX perpetual SWAP WebSocket message parsing")
    func testOKXMessageParsing() {
        let payload = """
        {
          "arg": {"channel": "tickers", "instId": "NVDA-USDT-SWAP"},
          "data": [{"instId": "NVDA-USDT-SWAP", "last": "138.50", "ts": "1700000000000"}]
        }
        """
        let quote = OKXProvider.parseWebSocketMessage(
            Data(payload.utf8),
            symbolLookup: ["NVDA-USDT-SWAP": "NVDA-USDT"]
        )
        #expect(quote?.symbolId == "NVDA-USDT")
        #expect(quote?.price == 138.50)
    }

    @Test("Binance USDS-M Futures WebSocket combined stream parsing")
    func testBinanceMessageParsing() {
        let payload = """
        {
          "stream": "xauusdt@miniTicker",
          "data": {
            "e": "24hrMiniTicker",
            "s": "XAUUSDT",
            "c": "2910.40"
          }
        }
        """
        let quote = BinanceProvider.parseWebSocketMessage(
            Data(payload.utf8),
            symbolLookup: ["XAUUSDT": "XAU-USDT"]
        )
        #expect(quote?.symbolId == "XAU-USDT")
        #expect(quote?.price == 2910.40)
    }
}
