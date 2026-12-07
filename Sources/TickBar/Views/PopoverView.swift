import SwiftUI

struct PopoverView: View {
    @ObservedObject var store: TickerStore
    @ObservedObject var launchAtLogin: LaunchAtLoginService
    @ObservedObject var updateService: UpdateService
    let onQuit: () -> Void

    @State private var newSymbolText: String = ""
    @State private var inputError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            updateBannerSection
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

    @ViewBuilder
    private var updateBannerSection: some View {
        switch updateService.status {
        case .available(let release):
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .font(.system(size: 13))

                Text("新版本 \(release.tagName)")
                    .font(.caption)
                    .fontWeight(.medium)

                Spacer()

                Button("立即更新") {
                    Task {
                        await updateService.installUpdate(release)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)

                Button {
                    updateService.openReleasePage(release)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("在 GitHub 查看更新日志")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
            )

        case .downloading(let release):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在下载 \(release.tagName)...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )

        case .installing(let release):
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在安装 \(release.tagName) 并重启...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )

        case .failed(let message):
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("下载页") {
                    updateService.openReleasePage()
                }
                .buttonStyle(.borderless)
                .font(.caption2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.orange.opacity(0.12))
            )

        case .idle, .checking, .upToDate:
            EmptyView()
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
        HStack(spacing: 8) {
            if launchAtLogin.isSupported {
                Toggle("开机自启", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
            } else {
                Text("v\(updateService.currentVersionString)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            updateFooterButton

            Button("退出") {
                onQuit()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var updateFooterButton: some View {
        switch updateService.status {
        case .checking:
            Text("检查中...")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .upToDate:
            Text("已是最新")
                .font(.caption)
                .foregroundStyle(.green)
        case .downloading, .installing:
            EmptyView()
        default:
            Button("检查更新") {
                Task {
                    await updateService.checkForUpdates(userInitiated: true)
                }
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
            .help("当前版本 v\(updateService.currentVersionString)")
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
            inputError = "合约格式无效或已存在"
        }
    }
}
