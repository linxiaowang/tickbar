import Foundation

/// OKX USDT-margined perpetual contracts (`*-USDT-SWAP`) provider.
public struct OKXProvider: MarketDataProvider {
    public let exchange: Exchange = .okx

    private static let wsURL = URL(string: "wss://ws.okx.com:8443/ws/v5/public")!
    private static let restBaseURL = "https://www.okx.com/api/v5/market/ticker"
    private static let heartbeatIntervalNanoseconds: UInt64 = 20_000_000_000

    public init() {}

    public func fetchSnapshot(for symbols: [SymbolItem]) async -> [PriceQuote] {
        guard !symbols.isEmpty else { return [] }
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }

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

            let session = Self.makeSession()
            let wsTask = session.webSocketTask(with: Self.wsURL)
            let symbolLookup = Dictionary(uniqueKeysWithValues: symbols.map { ($0.okxInstId, $0.id) })

            let worker = Task {
                wsTask.resume()

                // Subscribe to OKX perpetual SWAP tickers (e.g., BTC-USDT-SWAP, NVDA-USDT-SWAP)
                let args = symbols.map { ["channel": "tickers", "instId": $0.okxInstId] }
                let subscribePayload: [String: Any] = [
                    "op": "subscribe",
                    "args": args
                ]

                do {
                    let jsonData = try JSONSerialization.data(withJSONObject: subscribePayload)
                    guard let jsonText = String(data: jsonData, encoding: .utf8) else {
                        throw ProviderError.connectionClosed
                    }
                    try await wsTask.send(.string(jsonText))
                } catch {
                    wsTask.cancel(with: .goingAway, reason: nil)
                    session.invalidateAndCancel()
                    continuation.finish(throwing: error)
                    return
                }

                // OKX protocol heartbeat: send text "ping" periodically
                let heartbeatTask = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: Self.heartbeatIntervalNanoseconds)
                        guard !Task.isCancelled else { break }
                        do {
                            try await wsTask.send(.string("ping"))
                        } catch {
                            wsTask.cancel(with: .goingAway, reason: nil)
                            break
                        }
                    }
                }

                defer {
                    heartbeatTask.cancel()
                    wsTask.cancel(with: .goingAway, reason: nil)
                    session.invalidateAndCancel()
                }

                do {
                    while !Task.isCancelled {
                        let message = try await wsTask.receive()
                        let data: Data
                        switch message {
                        case .string(let text):
                            if text == "pong" { continue }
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
        guard let envelope = try? JSONDecoder().decode(OKXStreamEnvelope.self, from: data),
              let first = envelope.data?.first,
              let price = Double(first.last),
              price.isFinite else {
            return nil
        }
        let symbolId = symbolLookup[first.instId] ?? first.instId
        return PriceQuote(symbolId: symbolId, price: price, updatedAt: Date())
    }

    public static func parseRestResponse(_ data: Data, symbolId: String) -> PriceQuote? {
        guard let response = try? JSONDecoder().decode(OKXRestResponse.self, from: data),
              let first = response.data.first,
              let price = Double(first.last),
              price.isFinite else {
            return nil
        }
        return PriceQuote(symbolId: symbolId, price: price, updatedAt: Date())
    }

    private static func fetchSingleSnapshot(for symbol: SymbolItem, session: URLSession) async -> PriceQuote? {
        var components = URLComponents(string: restBaseURL)
        components?.queryItems = [URLQueryItem(name: "instId", value: symbol.okxInstId)]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return parseRestResponse(data, symbolId: symbol.id)
        } catch {
            return nil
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

private struct OKXStreamEnvelope: Decodable {
    let data: [OKXTickerPayload]?
}

private struct OKXRestResponse: Decodable {
    let data: [OKXTickerPayload]
}

private struct OKXTickerPayload: Decodable {
    let instId: String
    let last: String
}
