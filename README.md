# Usage Bar for Mac

[**Visit the website**](https://yvain57-afk.github.io/usage-bar/) · [**Download for Mac · 下载 Mac 版**](https://github.com/yvain57-afk/usage-bar/releases/download/v0.3.0/UsageBar-0.3.0.zip) · [Report a problem](https://github.com/yvain57-afk/usage-bar/issues/new?template=bug.md)

Compare weekly and five-hour limits across Codex and Antigravity accounts in your Mac menu bar. Pin the reading you care about and see when it resets. The app works offline. You decide which account each reading belongs to.

<img src="docs/preview-en.png" width="355" alt="Four example accounts with a pinned weekly percentage and reset times" /> <img src="docs/preview-zh.png" width="355" alt="四个示例账号的周额度、五小时额度和重置倒计时" />

## Looking for 5 Mac testers · 招募 5 位试用者

Use two Codex accounts or switch between coding tools? [Tell us which limits you would put side by side](https://github.com/yvain57-afk/usage-bar/issues/1). No installation needed. Please keep your account details and logs private.

你会在两套 Codex 账号之间切换，或同时用多种编程工具吗？[告诉我们你想一起看到哪两个额度](https://github.com/yvain57-afk/usage-bar/issues/1)。只说工具名称即可，不需要留下联系方式或贴出日志。

## First launch

Unzip, move UsageBar to Applications, then open it. The universal download is signed with Developer ID and notarized by Apple. You only need Swift if you want to build from source.

The first launch uses fictional readings. Try the tool filters, then add your own.

1. **Codex**. Choose **Local Codex → View local usage… → Read once**. Check the timestamp and the account you used. Click **Compare**, enter a nickname and choose **Save on Mac**. The latest session may belong to a previous login.
2. **Antigravity**. Choose **Accounts → Add reading → Antigravity**. Enter a nickname and the remaining percentages for a model group. You can also paste an existing `agy usage --json` report and set its original reading time. Only the weekly and five-hour windows are supported.
3. **Compare**. Use different nicknames for different accounts in the same tool. Reuse a nickname to update that account and model group. Right-click a row to manage it. The pin keeps a reading in the menu bar without switching your login.

The two providers can have different reset times. A dash means a limit was unavailable. An expired reading is hidden. The menu bar prefers the weekly reading, falls back to **5h**, and uses **~** when a reading is five minutes old. Only the clock updates automatically.

**Scope.** This release compares snapshots. It does not sign you in or poll providers. Refreshing the Local Codex tab does not overwrite your saved accounts. Confirm the nickname again to update a saved reading. Antigravity’s Claude / GPT group is separate from a standalone Claude subscription.

## Build from source

Use macOS 14 or later and Apple's Swift toolchain with the macOS SDK. No third-party packages are required. From the extracted project folder, run

```sh
swift test
./package.sh
open .build/UsageBar.app
```

The script builds a universal app for Intel and Apple silicon and signs it locally. The local build does not require an Apple developer account.

## Privacy and accuracy

Usage Bar makes no network requests and includes no analytics. It does not read login credentials or run external quota commands.

- After confirmation, **Local Codex** checks `~/.codex/sessions` for files changed within eight days. It reads up to the last 1 MiB of each candidate. Fragments may include chats and are processed in memory. The account is unverified.
- **Save on Mac** persists only the comparison data, including nicknames, local account codes, model groups, readings, timestamps and pin selection in `~/Library/Application Support/UsageBar/board.json`. Raw pasted reports and session text are excluded. Use a non-sensitive nickname. Remove individual readings from the context menu.
- **More → Import legacy…** optionally reads compatible Codex and Antigravity snapshots from the older Codex用量 app on this Mac. Imported codes and manually assigned nicknames are separate. No legacy app is required.
- Share synthetic examples only when reporting a problem. Keep logs, addresses and account data private.

## 中文说明

支持 macOS 14 及以上的苹果芯片和英特尔 Mac。下载后解压，拖入「应用程序」再打开。首次显示示例，右上角可切换语言。

- **Codex**　点「Codex 本机记录」→「查看本机额度」→「读取一次」。确认时间和账号后，点「加入对照」，填写昵称并保存。刚切换过账号时，最近记录可能属于上一个账号。
- **Antigravity**　在「账号对照」里点「添加读数」，按模型组填写剩余百分比，或粘贴已有用量报告并核对记录时间。这里的 Claude / GPT 是 Antigravity 内的模型组。
- **多账号**　同一工具的不同账号请用不同昵称。更新某个账号时沿用原昵称。右键管理记录，点图钉固定到菜单栏。读数满五分钟会标旧，重置后不再显示过期百分比。倒计时自动走，额度需要自行更新。
- **隐私**　全程离线。确认后才读取最近八天的本机会话文件，每个最多读取末尾 1 MiB。片段可能包含对话，仅在内存中处理。保存后会在本机保留昵称、账号代号、读数、时间和固定选择，不保存原始报告或对话。旧版用户可从「更多」导入本机记录。

[MIT](LICENSE) · AprilCat Labs. Independent project, unaffiliated with OpenAI or Google.
