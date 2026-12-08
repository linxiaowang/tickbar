import Foundation

public enum PriceFormatter {
    /// Clean menu bar format without currency symbol, e.g.:
    /// BTC 98420.5 -> "98,420"
    /// ETH 3810.2  -> "3,810.20"
    /// 215.42      -> "215.42"
    /// 2.452       -> "2.452"
    /// 0.3421      -> "0.3421"
    /// 0.00001842  -> "0.00001842"
    public static func formatMenuBar(_ price: Double, baseSymbol: String? = nil) -> String {
        guard price.isFinite else { return "--" }
        if baseSymbol?.uppercased() == "ETH" {
            return formatFixed(price, fractionDigits: 2)
        }
        let absPrice = abs(price)
        if absPrice >= 1000 {
            return formatFixed(price, fractionDigits: 0)
        } else if absPrice >= 10 {
            return formatFixed(price, fractionDigits: 2)
        } else if absPrice >= 1 {
            return formatFixed(price, fractionDigits: 3)
        } else if absPrice >= 0.01 {
            return formatFixed(price, fractionDigits: 4)
        } else if absPrice >= 0.0001 {
            return formatFixed(price, fractionDigits: 6)
        } else if absPrice > 0 {
            return formatFixed(price, fractionDigits: 8)
        } else {
            return "0"
        }
    }

    /// Detailed popover format with slightly higher precision for large-cap assets.
    public static func formatDetail(_ price: Double) -> String {
        guard price.isFinite else { return "--" }
        let absPrice = abs(price)
        if absPrice >= 100 {
            return formatFixed(price, fractionDigits: 2)
        } else if absPrice >= 1 {
            return formatFixed(price, fractionDigits: 3)
        } else if absPrice >= 0.01 {
            return formatFixed(price, fractionDigits: 4)
        } else if absPrice >= 0.0001 {
            return formatFixed(price, fractionDigits: 6)
        } else if absPrice > 0 {
            return formatFixed(price, fractionDigits: 8)
        } else {
            return "0"
        }
    }

    private static func formatFixed(_ value: Double, fractionDigits: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.*f", fractionDigits, value)
    }
}
