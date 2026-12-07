import Foundation

public struct SymbolItem: Identifiable, Codable, Hashable, Sendable {
    public let base: String
    public let quote: String
    public var showInMenuBar: Bool

    public var id: String { "\(base)-\(quote)" }

    public init(base: String, quote: String = "USDT", showInMenuBar: Bool = true) {
        self.base = Self.normalizeToken(base)
        self.quote = Self.normalizeToken(quote)
        self.showInMenuBar = showInMenuBar
    }

    public static func parse(input: String, showInMenuBar: Bool = true) -> SymbolItem? {
        let cleaned = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")

        guard !cleaned.isEmpty else { return nil }

        let separators: [Character] = ["-", "/", "_"]
        for sep in separators where cleaned.contains(sep) {
            let parts = cleaned.split(separator: sep, maxSplits: 1).map(String.init)
            guard parts.count == 2,
                  let base = validateToken(parts[0]),
                  let quote = validateToken(parts[1]) else {
                return nil
            }
            return SymbolItem(base: base, quote: quote, showInMenuBar: showInMenuBar)
        }

        // Allow typing "BTCUSDT" directly
        if cleaned.count > 4 && cleaned.hasSuffix("USDT") {
            let basePart = String(cleaned.dropLast(4))
            if let base = validateToken(basePart) {
                return SymbolItem(base: base, quote: "USDT", showInMenuBar: showInMenuBar)
            }
        }

        guard let base = validateToken(cleaned) else { return nil }
        return SymbolItem(base: base, quote: "USDT", showInMenuBar: showInMenuBar)
    }

    public var okxInstId: String {
        "\(base)-\(quote)"
    }

    public var binanceSymbol: String {
        "\(base)\(quote)"
    }

    public var binanceStreamName: String {
        "\(base.lowercased())\(quote.lowercased())@miniTicker"
    }

    public static let defaults: [SymbolItem] = [
        SymbolItem(base: "BTC", quote: "USDT", showInMenuBar: true),
        SymbolItem(base: "ETH", quote: "USDT", showInMenuBar: true)
    ]

    public static let popularSuggestions: [String] = [
        "BTC", "ETH", "SOL", "BNB", "XRP", "DOGE", "SUI", "HYPE"
    ]

    private static func normalizeToken(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func validateToken(_ raw: String) -> String? {
        let token = normalizeToken(raw)
        guard (1...12).contains(token.count) else { return nil }
        guard token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return nil
        }
        return token
    }
}
