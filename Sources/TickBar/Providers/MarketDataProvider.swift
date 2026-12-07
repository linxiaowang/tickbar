import Foundation

public enum ProviderError: Error, LocalizedError, Sendable {
    case invalidURL
    case emptySymbols
    case connectionClosed
    case heartbeatTimeout

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的接口地址"
        case .emptySymbols: return "未配置监控币种"
        case .connectionClosed: return "实时连接已断开"
        case .heartbeatTimeout: return "心跳超时"
        }
    }
}

/// Extensible market data source abstraction.
/// Future providers (e.g., Bybit, Coinbase, Hyperliquid, Stocks) only need to conform to this protocol.
public protocol MarketDataProvider: Sendable {
    var exchange: Exchange { get }

    /// Fetches an initial price snapshot via REST so UI populates immediately on launch or switch.
    func fetchSnapshot(for symbols: [SymbolItem]) async -> [PriceQuote]

    /// Streams real-time price updates over WebSocket until cancelled or an error occurs.
    func priceStream(for symbols: [SymbolItem]) -> AsyncThrowingStream<PriceQuote, Error>
}

public enum ProviderFactory {
    public static func make(for exchange: Exchange) -> any MarketDataProvider {
        switch exchange {
        case .okx:
            return OKXProvider()
        case .binance:
            return BinanceProvider()
        }
    }
}
