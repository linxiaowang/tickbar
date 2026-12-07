import AppKit
import Combine
import Foundation
import Network

@MainActor
public final class TickerStore: ObservableObject {
    @Published public private(set) var symbols: [SymbolItem]
    @Published public private(set) var exchange: Exchange
    @Published public private(set) var prices: [String: PriceQuote] = [:]
    @Published public private(set) var connectionState: ConnectionState = .idle

    private let defaults: UserDefaults
    private let symbolsKey = "tickbar.symbols.v1"
    private let exchangeKey = "tickbar.exchange.v1"

    private var streamTask: Task<Void, Never>?
    private var throttleTask: Task<Void, Never>?
    private var pendingPrices: [String: PriceQuote] = [:]

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.tickbar.network.monitor")
    private var isNetworkAvailable = true
    private var cancellables: Set<AnyCancellable> = []

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.symbols = Self.loadSymbols(from: defaults, key: symbolsKey)
        self.exchange = Self.loadExchange(from: defaults, key: exchangeKey)
        setupLifecycleObservers()
    }

    deinit {
        pathMonitor.cancel()
    }

    public var menuBarSymbols: [SymbolItem] {
        let pinned = symbols.filter(\.showInMenuBar)
        if !pinned.isEmpty {
            return pinned
        }
        return Array(symbols.prefix(1))
    }

    public func start() {
        startThrottleLoop()
        restartStream()
    }

    public func stop() {
        streamTask?.cancel()
        streamTask = nil
        throttleTask?.cancel()
        throttleTask = nil
    }

    public func reconnectNow() {
        restartStream()
    }

    public func selectExchange(_ newExchange: Exchange) {
        guard exchange != newExchange else { return }
        exchange = newExchange
        saveExchange()
        restartStream()
    }

    @discardableResult
    public func addSymbol(rawInput: String) -> Bool {
        guard let item = SymbolItem.parse(input: rawInput, showInMenuBar: true) else {
            return false
        }
        if symbols.contains(where: { $0.id == item.id }) {
            return false
        }
        symbols.append(item)
        saveSymbols()
        restartStream()
        return true
    }

    public func removeSymbol(_ item: SymbolItem) {
        guard symbols.count > 1 else { return }
        symbols.removeAll { $0.id == item.id }
        prices.removeValue(forKey: item.id)
        pendingPrices.removeValue(forKey: item.id)

        // Ensure at least one symbol remains visible in the menu bar
        if !symbols.contains(where: \.showInMenuBar), !symbols.isEmpty {
            symbols[0].showInMenuBar = true
        }
        saveSymbols()
        restartStream()
    }

    public func toggleMenuBarVisibility(for item: SymbolItem) {
        guard let idx = symbols.firstIndex(where: { $0.id == item.id }) else { return }
        let currentlyVisibleCount = symbols.filter(\.showInMenuBar).count
        if symbols[idx].showInMenuBar && currentlyVisibleCount <= 1 {
            // Keep at least one symbol pinned in the menu bar
            return
        }
        symbols[idx].showInMenuBar.toggle()
        saveSymbols()
    }

    public func moveSymbol(from sourceIndex: Int, to destinationIndex: Int) {
        guard symbols.indices.contains(sourceIndex),
              symbols.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return
        }
        let item = symbols.remove(at: sourceIndex)
        symbols.insert(item, at: destinationIndex)
        saveSymbols()
    }

    // MARK: - Streaming & Reconnect

    private func restartStream() {
        streamTask?.cancel()
        pendingPrices.removeAll()

        let currentSymbols = symbols
        let currentExchange = exchange
        guard !currentSymbols.isEmpty else {
            connectionState = .idle
            return
        }

        if !isNetworkAvailable {
            connectionState = .offline
            return
        }

        let provider = ProviderFactory.make(for: currentExchange)
        connectionState = .connecting

        streamTask = Task { [weak self] in
            guard let self else { return }

            // 1. Immediate REST snapshot so prices show up right away
            let snapshot = await provider.fetchSnapshot(for: currentSymbols)
            if !Task.isCancelled {
                for quote in snapshot {
                    self.ingestQuote(quote, forceImmediate: true)
                }
            }

            // 2. Persistent WebSocket loop with exponential backoff
            var attempt = 0
            while !Task.isCancelled {
                if attempt == 0 {
                    self.connectionState = .connecting
                } else {
                    self.connectionState = .reconnecting(attempt: attempt)
                }

                var receivedAnyMessage = false
                do {
                    for try await quote in provider.priceStream(for: currentSymbols) {
                        if Task.isCancelled { break }
                        if !receivedAnyMessage {
                            receivedAnyMessage = true
                            attempt = 0
                            self.connectionState = .connected
                        }
                        self.ingestQuote(quote, forceImmediate: false)
                    }
                } catch {
                    if Task.isCancelled { break }
                }

                if Task.isCancelled { break }

                if !self.isNetworkAvailable {
                    self.connectionState = .offline
                    break
                }

                attempt += 1
                self.connectionState = .reconnecting(attempt: attempt)
                let delaySeconds = min(15.0, pow(2.0, Double(min(attempt - 1, 4))))
                try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            }
        }
    }

    private func ingestQuote(_ quote: PriceQuote, forceImmediate: Bool) {
        if forceImmediate || prices[quote.symbolId] == nil {
            prices[quote.symbolId] = quote
            pendingPrices.removeValue(forKey: quote.symbolId)
        } else {
            pendingPrices[quote.symbolId] = quote
        }
    }

    private func startThrottleLoop() {
        throttleTask?.cancel()
        throttleTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                if !self.pendingPrices.isEmpty {
                    for (key, quote) in self.pendingPrices {
                        self.prices[key] = quote
                    }
                    self.pendingPrices.removeAll()
                }
            }
        }
    }

    // MARK: - Lifecycle (Sleep / Wake & Network Changes)

    private func setupLifecycleObservers() {
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // Give macOS a moment to restore Wi-Fi after wake, then reconnect
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    self.restartStream()
                }
            }
            .store(in: &cancellables)

        pathMonitor.pathUpdateHandler = { [weak self] path in
            let available = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasAvailable = self.isNetworkAvailable
                self.isNetworkAvailable = available

                if !available {
                    self.connectionState = .offline
                    self.streamTask?.cancel()
                } else if !wasAvailable || self.connectionState == .offline {
                    self.restartStream()
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    // MARK: - Persistence

    private func saveSymbols() {
        if let encoded = try? JSONEncoder().encode(symbols) {
            defaults.set(encoded, forKey: symbolsKey)
        }
    }

    private func saveExchange() {
        defaults.set(exchange.rawValue, forKey: exchangeKey)
    }

    private static func loadSymbols(from defaults: UserDefaults, key: String) -> [SymbolItem] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([SymbolItem].self, from: data),
              !decoded.isEmpty else {
            return SymbolItem.defaults
        }
        return decoded
    }

    private static func loadExchange(from defaults: UserDefaults, key: String) -> Exchange {
        guard let raw = defaults.string(forKey: key),
              let parsed = Exchange(rawValue: raw) else {
            return .okx
        }
        return parsed
    }
}
