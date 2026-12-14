# Usage Bar for Mac

[**Visit the website**](https://yvain57-afk.github.io/usage-bar/) · [**Download for Mac · 下载 Mac 版**](https://github.com/yvain57-afk/usage-bar/releases/download/v0.2.0/UsageBar-0.2.0.zip) · [Report a problem](https://github.com/yvain57-afk/usage-bar/issues/new?template=bug.md)

See how much of your weekly and five-hour Codex limits was left at the last recorded turn. The menu bar shows your weekly percentage first. If only a five-hour reading is available, it says **5h**. Missing windows stay hidden.

<img src="docs/preview-en.png" width="346" alt="Weekly and five-hour demo readings in English" /> <img src="docs/preview-zh.png" width="346" alt="中文示例中的每周和五小时额度" />

## Looking for 5 Mac testers · 招募 5 位试用者

Use two Codex accounts or switch between coding tools? [Tell us which limits you would put side by side](https://github.com/yvain57-afk/usage-bar/issues/1). No installation needed. Please keep your account details and logs private.

你会在两套 Codex 账号之间切换，或同时用多种编程工具吗？[告诉我们你想一起看到哪两个额度](https://github.com/yvain57-afk/usage-bar/issues/1)。只说工具名称即可，不需要留下联系方式或贴出日志。

## First launch

Unzip, move UsageBar to Applications, then open it. The universal download is signed with Developer ID and notarized by Apple. You only need Swift if you want to build from source.

The panel opens in **Demo** with sample numbers. Choose **View local usage… → Read once** to read a snapshot. Click **Refresh** after another turn to get newer data. **Demo** clears the local reading. The timer updates the countdown only. No automatic session reads, sign-in, analytics or network requests.

| Menu bar | Meaning |
| --- | --- |
| Pro 43% | 43% of the weekly allowance remained when recorded |
| Plus 5h 76% | Only the five-hour reading is usable |
| Pro ~43% | The record is at least five minutes old |
| Codex — | No usable record or the reset time has passed |

## Build from source

Use macOS 14 or later and Apple's Swift toolchain with the macOS SDK. No third-party packages are required. From the extracted project folder, run

```sh
swift test
./package.sh
open .build/UsageBar.app
```

The script builds a universal app for Intel and Apple silicon and signs it locally. The local build does not require an Apple developer account.

## Privacy and accuracy

Only after confirmation, Usage Bar looks in `~/.codex/sessions` for JSONL files modified within eight days. It reads up to the last 1 MiB of each candidate file. Fragments may include chat text. The reader extracts usage in memory and never uploads or saves those fragments. It does not read account credentials. If you change accounts, the latest snapshot may belong to another account. Check Codex for a live balance. Use synthetic data in bug reports and leave out logs and personal details.

## 中文说明

下载上方的 Mac 版，解压后将 UsageBar 拖入「应用程序」并双击打开。已通过苹果公证，无需编译。需要 macOS 14 或更高版本，支持苹果芯片和英特尔芯片。首次打开会弹出示例面板。点击右上角的「中文」切换语言。选择「查看本机额度…」再点「读取一次」，才会读取本机记录。「刷新」只重读一次，「返回示例」清空界面里的本机读数。重置倒计时会自动更新，额度数字以最近一次读取为准。

菜单栏默认显示每周剩余额度。只有五小时额度可用时会带上 5h。出现 ~ 表示记录已有至少五分钟，出现 — 代表还没有可用的读数或已到重置时间。只提供一项额度时，另一项不会被当成零。

程序只检查默认会话目录里最近八天改动过的文件，每个文件最多读取末尾 1 MiB。片段可能包含对话，只在内存里提取额度，不保存或上传。用过多个账号时，记录可能属于另一个账号。如果没有读数，先在 Codex 完成一次对话再刷新。反馈问题时请勿上传真实会话记录。

[MIT](LICENSE) · AprilCat Labs. Independent project, unaffiliated with OpenAI.
