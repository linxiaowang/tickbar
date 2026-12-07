# TickBar

轻量级 macOS 状态栏实时加密资产价格展示工具（原生 Swift + AppKit / SwiftUI）。

## 特性

- **极简状态栏**：默认展示 `BTC 98,420  ETH 3,810`，无美元符号、无涨跌幅干扰，使用等宽数字字体防抖动
- **多交易所实时推送**：默认 **OKX** WebSocket，支持一键切换 **Binance**，启动先拉取 REST 快照秒出价格
- **稳健重连**：支持心跳保活、指数退避自动重连、macOS 休眠唤醒恢复、网络变化监听、1 秒 UI 刷新节流
- **灵活管理**：点击状态栏弹出面板，随时添加/删除/排序币种、切换状态栏固定展示、设置开机自启
- **易于扩展**：基于 `MarketDataProvider` 协议抽象，后续可轻松接入更多交易所、美股、链上 Gas 或价格预警

## 构建与运行

```bash
# 运行单元测试
swift test

# 编译并打包 dist/TickBar.app
./Scripts/build_app.sh

# 启动应用
open dist/TickBar.app
```

如需长期使用，可将 `dist/TickBar.app` 拖入 `/Applications`，并在弹出面板中勾选「开机自启」。
