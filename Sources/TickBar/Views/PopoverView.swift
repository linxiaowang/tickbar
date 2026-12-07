import SwiftUI

struct PopoverView: View {
    @ObservedObject var store: TickerStore
    @ObservedObject var launchAtLogin: LaunchAtLoginService
    let onQuit: () -> Void

    @State private var newSymbolText: String = ""
    @State private var inputError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            exchangePicker
            Divider()
            symbolListSection
            Divider()
            addSymbolSection
            Divider()
            footerSection
        }
        .padding(14)
        .frame(width: 296)
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack(spacing: 8) {
            Text("TickBar")
                .font(.headline)

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(store.connectionState.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                store.reconnectNow()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("重新连接实时流")
        }
    }

    private var exchangePicker: some View {
        Picker("数据源", selection: Binding(
            get: { store.exchange },
            set: { store.selectExchange($0) }
        )) {
            ForEach(Exchange.allCases) { exchange in
                Text(exchange.displayName).tag(exchange)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var symbolListSection: some View {
        VStack(spacing: 6) {
            ForEach(Array(store.symbols.enumerated()), id: \.element.id) { index, item in
                symbolRow(item: item, index: index)
            }
        }
    }

    private func symbolRow(item: SymbolItem, index: Int) -> some View {
        HStack(spacing: 8) {
            Button {
                store.toggleMenuBarVisibility(for: item)
            } label: {
                Image(systemName: item.showInMenuBar ? "pin.fill" : "pin")
                    .font(.caption)
                    .foregroundStyle(item.showInMenuBar ? Color.accentColor : Color.secondary.opacity(0.6))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help(item.showInMenuBar ? "已在状态栏显示（点击取消固定）" : "点击固定到状态栏")

            VStack(alignment: .leading, spacing: 1) {
                Text(item.base)
                    .font(.system(size: 13, weight: .semibold))
                Text("\(item.quote) 永续")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let quote = store.prices[item.id] {
                Text(PriceFormatter.formatDetail(quote.price))
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .textSelection(.enabled)
            } else {
                Text("--")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 2) {
                if store.symbols.count > 1 {
                    Button {
                        store.moveSymbol(from: index, to: max(0, index - 1))
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .disabled(index == 0)
                    .opacity(index == 0 ? 0.25 : 0.7)
                    .help("上移")

                    Button {
                        store.removeSymbol(item)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help("移除 \(item.base)")
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private var addSymbolSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("添加合约，如 NVDA、XAU、SOL", text: $newSymbolText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .onSubmit {
                        submitNewSymbol()
                    }
                    .onChange(of: newSymbolText) { _ in
                        inputError = nil
                    }

                Button("添加") {
                    submitNewSymbol()
                }
                .controlSize(.small)
                .disabled(newSymbolText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let inputError {
                Text(inputError)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

            let availableSuggestions = SymbolItem.popularSuggestions.filter { base in
                !store.symbols.contains(where: { $0.base == base && $0.quote == "USDT" })
            }

            if !availableSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(availableSuggestions, id: \.self) { base in
                            Button("+ \(base)") {
                                _ = store.addSymbol(rawInput: base)
                            }
                            .font(.caption2)
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
    }

    private var footerSection: some View {
        HStack {
            if launchAtLogin.isSupported {
                Toggle("开机自启", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
            } else {
                Text("打包为 .app 后支持开机自启")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("退出") {
                onQuit()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private var statusColor: Color {
        switch store.connectionState {
        case .connected:
            return .green
        case .connecting, .reconnecting:
            return .orange
        case .idle, .offline:
            return .red
        }
    }

    private func submitNewSymbol() {
        let trimmed = newSymbolText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if store.addSymbol(rawInput: trimmed) {
            newSymbolText = ""
            inputError = nil
        } else {
            inputError = "币种格式无效或已存在"
        }
    }
}
