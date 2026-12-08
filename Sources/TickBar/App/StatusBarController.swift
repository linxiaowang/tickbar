import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let store: TickerStore
    private var cancellables: Set<AnyCancellable> = []
    private var outsideClickMonitor: Any?

    private static let symbolFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
    private static let priceFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)

    init(
        store: TickerStore,
        launchAtLogin: LaunchAtLoginService,
        updateService: UpdateService
    ) {
        self.store = store
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        setupButton()
        setupPopover(launchAtLogin: launchAtLogin, updateService: updateService)
        bindStore()
        renderMenuBarTitle()
    }

    private func setupButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func setupPopover(
        launchAtLogin: LaunchAtLoginService,
        updateService: UpdateService
    ) {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        let contentView = PopoverView(
            store: store,
            launchAtLogin: launchAtLogin,
            updateService: updateService
        ) {
            NSApp.terminate(nil)
        }
        popover.contentViewController = NSHostingController(rootView: contentView)
    }

    private func bindStore() {
        Publishers.CombineLatest3(store.$symbols, store.$prices, store.$connectionState)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.renderMenuBarTitle()
            }
            .store(in: &cancellables)
    }

    private func renderMenuBarTitle() {
        guard let button = statusItem.button else { return }
        let displaySymbols = store.menuBarSymbols

        guard !displaySymbols.isEmpty else {
            button.title = "TickBar"
            return
        }

        let attributed = NSMutableAttributedString()
        for (index, item) in displaySymbols.enumerated() {
            if index > 0 {
                attributed.append(NSAttributedString(
                    string: "  ",
                    attributes: [.font: Self.symbolFont]
                ))
            }

            let priceText: String
            if let quote = store.prices[item.id] {
                priceText = PriceFormatter.formatMenuBar(quote.price, baseSymbol: item.base)
            } else {
                priceText = "--"
            }

            attributed.append(NSAttributedString(
                string: "\(item.base) ",
                attributes: [.font: Self.symbolFont]
            ))
            attributed.append(NSAttributedString(
                string: priceText,
                attributes: [.font: Self.priceFont]
            ))
        }

        button.attributedTitle = attributed
        button.toolTip = "TickBar (\(store.exchange.displayName) 永续) · \(store.connectionState.label)"
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        removeOutsideClickMonitor()
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitor()
    }
}
