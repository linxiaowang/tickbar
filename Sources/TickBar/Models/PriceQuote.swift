import Foundation

public struct PriceQuote: Equatable, Sendable {
    public let symbolId: String
    public let price: Double
    public let updatedAt: Date

    public init(symbolId: String, price: Double, updatedAt: Date = Date()) {
        self.symbolId = symbolId
        self.price = price
        self.updatedAt = updatedAt
    }
}

public enum ConnectionState: Equatable, Sendable {
    case idle
    case connecting
    case connected
    case reconnecting(attempt: Int)
    case offline

    public var label: String {
        switch self {
        case .idle:
            return "未连接"
        case .connecting:
            return "连接中..."
        case .connected:
            return "实时连接"
        case .reconnecting(let attempt):
            return "重连中 (\(attempt))"
        case .offline:
            return "网络断开"
        }
    }
}
