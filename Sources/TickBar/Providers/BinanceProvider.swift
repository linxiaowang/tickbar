import Foundation

public struct BinanceProvider: MarketDataProvider {
    public let exchange: Exchange = .binance

    private static let wsBaseURL = "wss://stream.binance.com:9443/stream?streams="
    private static let restPriceURL = "https://api.binance.com/api/v3/ticker/price"
    private static let pingIntervalNanoseconds: UInt64 = 20_000_000_000

    public init() {}

    public func fetchSnapshot(for symbols: [SymbolItem]) async -> [PriceQuote] {
        guard !symbols.isEmpty else { return [] }
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }

        let symbolLookup = Dictionary(uniqueKeysWithValues: symbols.map { ($0.binanceSymbol, $0.id) })

        // Try batch endpoint first; fall back to per-symbol if an invalid symbol breaks the batch query.
        if let batchQuotes = await Self.fetchBatchSnapshot(symbols: symbols, symbolLookup: symbolLookup, session: session) {
            return batchQuotes
        }

        return await withTaskGroup(of: PriceQuote?.self, returning: [PriceQuote].self) { group in
            for symbol in symbols {
                group.addTask {
                    await Self.fetchSingleSnapshot(for: symbol, session: session)
                }
            }
            var quotes: [PriceQuote] = []
            for await quote in group {
                if let quote {
                    quotes.append(quote)
                }
            }
            return quotes
        }
    }

    public func priceStream(for symbols: [SymbolItem]) -> AsyncThrowingStream<PriceQuote, Error> {
        AsyncThrowingStream { continuation in
            guard !symbols.isEmpty else {
                continuation.finish(throwing: ProviderError.emptySymbols)
                return
            }

            let streams = symbols.map(\.binanceStreamName).joined(separator: "/")
            guard let url = URL(string: Self.wsBaseURL + streams) else {
                continuation.finish(throwing: ProviderError.invalidURL)
                return
            }

            let session = Self.makeSession()
            let wsTask = session.webSocketTask(with: url)
            let symbolLookup = Dictionary(uniqueKeysWithValues: symbols.map { ($0.binanceSymbol, $0.id) })

            let worker = Task {
                wsTask.resume()

                // Periodic WebSocket protocol ping to detect silent half-open connections
                let pingTask = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: Self.pingIntervalNanoseconds)
                        guard !Task.isCancelled else { break }
                        let ok = await Self.sendPing(wsTask)
                        if !ok {
                            wsTask.cancel(with: .goingAway, reason: nil)
                            break
                        }
                    }
                }

                defer {
                    pingTask.cancel()
                    wsTask.cancel(with: .goingAway, reason: nil)
                    session.invalidateAndCancel()
                }

                do {
                    while !Task.isCancelled {
                        let message = try await wsTask.receive()
                        let data: Data
                        switch message {
                        case .string(let text):
                            data = Data(text.utf8)
                        case .data(let raw):
                            data = raw
                        @unknown default:
                            continue
                        }

                        if let quote = Self.parseWebSocketMessage(data, symbolLookup: symbolLookup) {
                            continuation.yield(quote)
                        }
                    }
                    continuation.finish()
                } catch {
                    if Task.isCancelled {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }

            continuation.onTermination = { _ in
                worker.cancel()
                wsTask.cancel(with: .goingAway, reason: nil)
                session.invalidateAndCancel()
            }
        }
    }

    public static func parseWebSocketMessage(_ data: Data, symbolLookup: [String: String]) -> PriceQuote? {
        guard let envelope = try? JSONDecoder().decode(BinanceStreamEnvelope.self, from: data),
              let price = Double(envelope.data.c),
              price.isFinite else {
            return nil
        }
        let symbolId = symbolLookup[envelope.data.s] ?? envelope.data.s
        return PriceQuote(symbolId: symbolId, price: price, updatedAt: Date())
    }

    public static func parseRestBatchResponse(_ data: Data, symbolLookup: [String: String]) -> [PriceQuote] {
        guard let items = try? JSONDecoder().decode([BinanceRestTicker].self, from: data) else {
            return []
        }
        let now = Date()
        return items.compactMap { item in
            guard let price = Double(item.price), price.isFinite else { return nil }
            let symbolId = symbolLookup[item.symbol] ?? item.symbol
            return PriceQuote(symbolId: symbolId, price: price, updatedAt: now)
        }
    }

    private static func fetchBatchSnapshot(
        symbols: [SymbolItem],
        symbolLookup: [String: String],
        session: URLSession
    ) async -> [PriceQuote]? {
        guard let jsonSymbols = try? JSONSerialization.data(withJSONObject: symbols.map(\.binanceSymbol)),
              let encoded = String(data: jsonSymbols, encoding: .utf8) else {
            return nil
        }

        var components = URLComponents(string: restPriceURL)
        components?.queryItems = [URLQueryItem(name: "symbols", value: encoded)]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return parseRestBatchResponse(data, symbolLookup: symbolLookup)
        } catch {
            return nil
        }
    }

    private static func fetchSingleSnapshot(for symbol: SymbolItem, session: URLSession) async -> PriceQuote? {
        var components = URLComponents(string: restPriceURL)
        components?.queryItems = [URLQueryItem(name: "symbol", value: symbol.binanceSymbol)]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let ticker = try? JSONDecoder().decode(BinanceRestTicker.self, from: data),
                  let price = Double(ticker.price), price.isFinite else {
                return nil
            }
            return PriceQuote(symbolId: symbol.id, price: price, updatedAt: Date())
        } catch {
            return nil
        }
    }

    private static func sendPing(_ wsTask: URLSessionWebSocketTask) async -> Bool {
        await withCheckedContinuation { continuation in
            wsTask.sendPing { error in
                continuation.resume(returning: error == nil)
            }
        }
    }

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 0
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }
}

private struct BinanceStreamEnvelope: Decodable {
    let data: BinanceMiniTicker
}

private struct BinanceMiniTicker: Decodable {
    let s: String
    let c: String
}

private struct BinanceRestTicker: Decodable {
    let symbol: String
    let price: String
}
