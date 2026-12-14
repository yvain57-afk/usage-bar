# Usage Bar · 菜单栏额度查看器

**[下载源码 · Download source](https://github.com/yvain57-afk/usage-bar/archive/refs/tags/v0.1.0.zip)**　·　[反馈 · Report a problem](https://github.com/yvain57-afk/usage-bar/issues/new?template=bug.md)

<img src="preview-zh.png" width="346" alt="中文示例，显示五小时与每周额度" /> <img src="preview-en.png" width="346" alt="Demo with weekly and five-hour limits" />

A small offline macOS utility for the latest recorded Codex limits. It starts in demo mode. Open the menu and explicitly choose to read local records. No sign-in, telemetry, scheduled scans or network calls.

下载并解压，按下方步骤编译打开。在 Mac 顶部找「示例 43%」。示例固定显示五小时剩余 76%、每周剩余 43%。点「查看本机额度…」再点「读取一次」才会读取本机记录。点「刷新」重读一次，点「返回示例」清空界面中的本机读数。点右上角切换语言，用「退出」关闭。重置倒计时随界面刷新，额度数值只在你点击读取时更新。

| 标记 | 含义 |
| --- | --- |
| Pro 43% | 周额度记录还剩 43% |
| 5h | 当前只有五小时读数可用 |
| ~ | 记录已过五分钟，实际值可能变了 |
| — | 缺少可用读数，或已到重置时间 |

## Build · 本机编译

需要 macOS 14 或更新版本以及 Apple 的 Swift 开发工具。解压源码，在项目文件夹打开终端，依次执行以下三行。首次使用可先看示例，无需登录。

macOS 14+, Swift 5.9+ with the macOS SDK. Open Terminal in the extracted folder and run

```sh
swift test
./package.sh
open .build/UsageBar.app
```

The build uses local signing only. No developer account required. The identifier is separate from the original private utility. No package dependencies.

## Data boundary · 数据范围

Reads up to the last 1 MiB of recent JSONL session files in ~/.codex/sessions, modified within eight days. Fragments may contain conversation text. Nothing is uploaded or written by the reader. Only selected usage events are retained in memory. If multiple accounts share the folder the latest record may belong to another account. This is a local estimate, not a live balance.

本版只读默认目录。切换过账号时请到官方用量页核实。文件格式变化、最近片段里没有额度、目录不可读或记录过期，都可能导致没有数字。不会尝试其他登录方式。反馈问题只需系统版本和复现操作，切勿附带真实日志。

## License

[MIT](LICENSE) · AprilCat Labs. Independent utility, unaffiliated with OpenAI.
