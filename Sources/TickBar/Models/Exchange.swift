import Foundation

public enum Exchange: String, CaseIterable, Codable, Identifiable, Sendable {
    case okx
    case binance

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .okx: return "OKX"
        case .binance: return "Binance"
        }
    }
}
