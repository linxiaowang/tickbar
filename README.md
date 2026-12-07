# TickBar

轻量级 macOS 状态栏实时加密资产价格展示工具（原生 Swift + AppKit / SwiftUI，支持 macOS 13+）。

## 下载安装

前往 [Releases](https://github.com/linxiaowang/tickbar/releases/latest) 下载最新版 `TickBar-*-macOS-universal.dmg`（同时支持 Apple Silicon 与 Intel Mac）：

1. 双击 `.dmg`，将 `TickBar.app` 拖入 `Applications` 文件夹。
2. 首次启动如果 macOS 提示“无法验证开发者”或“已损坏”（因未进行 Apple 付费公证），在终端执行一次即可正常打开：
   ```bash
   xattr -cr /Applications/TickBar.app
   ```
3. 启动后可在状态栏点击价格打开面板，勾选「开机自启」。

## 特性

- **极简状态栏**：默认展示 `BTC 98,420  ETH 3,810`，无美元符号、无涨跌幅干扰，使用等宽数字字体防抖动
- **交易所永续合约实时推送**：默认 **OKX 永续合约**（`*-USDT-SWAP`），支持一键切换 **Binance U 本位永续合约**，支持加密、美股合约（如 `NVDA`、`TSLA`）与黄金合约（`XAU`，输入 `GOLD`/`黄金` 自动识别）
- **稳健重连**：支持心跳保活、指数退避自动重连、macOS 休眠唤醒恢复、网络变化监听、1 秒 UI 刷新节流
- **灵活管理**：点击状态栏弹出面板，随时添加/删除/排序币种、切换状态栏固定展示、设置开机自启
- **内置一键更新**：自动检查 GitHub Releases 新版本，支持一键下载、SHA-256 校验并自动重启完成更新
- **易于扩展**：基于 `MarketDataProvider` 协议抽象，后续可轻松接入更多交易所或价格预警

## 从源码构建

```bash
# 运行单元测试
swift test

# 编译并打包 dist/TickBar.app
./Scripts/build_app.sh

# 编译 Universal 通用版并生成 .dmg / .zip
./Scripts/build_app.sh --universal --package --version v0.1.0

# 启动应用
open dist/TickBar.app
```

## 发布新版本

推送形如 `v0.1.0` 的 Git Tag 即可自动触发 GitHub Actions 编译并发布 Release：

```bash
git tag v0.1.0
git push origin v0.1.0
```
