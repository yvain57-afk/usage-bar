import AppKit
import SwiftUI

@main
struct UsageBar {
  @MainActor static func main() {
    let app = NSApplication.shared
    let delegate = StatusController()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
}

@MainActor final class StatusController: NSObject, NSApplicationDelegate {
  let model = LocalUsage(archiveURL: BoardArchive.location)
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let popover = NSPopover()
  private var fallback: NSWindow?
  private var minute: Timer?
  private var observer: Any?

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let button = item.button else { return }
    button.target = self
    button.action = #selector(toggle)
    button.image = NSImage(
      systemSymbolName: "chart.bar.fill", accessibilityDescription: "Usage Bar")
    button.imagePosition = .imageLeading
    popover.behavior = .transient
    popover.animates = false
    let controller = NSHostingController(rootView: LivePanel(model: model))
    controller.sizingOptions = [.preferredContentSize]
    popover.contentViewController = controller
    model.onChange = { [weak self] in self?.update() }
    update()
    // Refresh the label clock only. No session reads happen on a timer.
    minute = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.update() }
    }
    observer = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.update() }
    }
    presentOnLaunch(attempt: 0)
  }
  // The status item can exist before macOS has placed it in the menu bar.
  private func presentOnLaunch(attempt: Int) {
    guard !popover.isShown, fallback?.isVisible != true else { return }
    if let frame = item.button?.window?.frame, frame.height > 0,
      NSScreen.screens.contains(where: { $0.frame.intersects(frame) })
    {
      show()
      if popover.isShown { return }
    }
    if attempt < 12 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
        self?.presentOnLaunch(attempt: attempt + 1)
      }
    } else {
      showWindow()
    }
  }
  private func showWindow() {
    if fallback == nil {
      let window = NSWindow(
        contentViewController: NSHostingController(rootView: LivePanel(model: model)))
      window.title = "Usage Bar"
      window.styleMask = [.titled, .closable]
      window.isReleasedWhenClosed = false
      window.center()
      fallback = window
    }
    NSApp.activate()
    fallback?.makeKeyAndOrderFront(nil)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if fallback?.isVisible == true { showWindow() } else { presentOnLaunch(attempt: 0) }
    return true
  }
  func update() {
    item.button?.title = " " + model.caption(.now)
    item.button?.toolTip = model.copy(
      "Usage Bar · 点击查看剩余额度", "Usage Bar · Click to view remaining usage")
  }
  @objc func toggle() {
    if fallback?.isVisible == true {
      fallback?.close()
      return
    }
    if popover.isShown { popover.close() } else { show() }
  }
  func show() {
    guard let button = item.button, !popover.isShown else { return }
    NSApp.activate()
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    popover.contentViewController?.view.window?.makeKey()
  }
}

struct LivePanel: View {
  @ObservedObject var model: LocalUsage
  var body: some View {
    TimelineView(.everyMinute) { tick in UsagePanel(model: model, now: tick.date) }
  }
}

@MainActor final class LocalUsage: ObservableObject {
  @Published var comparing = true {
    didSet {
      compareConfirm = false
      confirm = false
      onChange?()
    }
  }
  @Published var boardDemo = true
  @Published var board = [AccountRow]()
  @Published var loadingBoard = false
  @Published var compareConfirm = false
  @Published var nicknames = [String: String]()
  @Published var pinned: String?
  let archiveURL: URL?
  @Published var saveError = false
  @Published var importEmpty = false
  @Published var showEntry = false
  @Published var entry = Entry()
  init(archiveURL: URL? = nil) {
    self.archiveURL = archiveURL
    if let url = archiveURL, let state = BoardArchive.restore(from: url) {
      board = state.rows
      nicknames = state.nicknames
      pinned = state.pinned
      boardDemo = false
    }
  }
  func persist() {
    guard let url = archiveURL else { return }
    do {
      try BoardArchive(rows: board, nicknames: nicknames, pinned: pinned).save(to: url)
      saveError = false
    } catch { saveError = true }
  }
  func addBatch(_ rows: [AccountRow], label: String) {
    guard !rows.isEmpty, rows.allSatisfy({ $0.isValid(.now) }), !loadingBoard else { return }
    for row in rows {
      board.removeAll { $0.id == row.id }
      board.append(row)
      nicknames[row.account] = label
    }
    boardDemo = false
    importEmpty = false
    persist()
    onChange?()
  }
  func forget(_ row: AccountRow) {
    guard !loadingBoard else { return }
    board.removeAll { $0.id == row.id }
    if !board.contains(where: { $0.account == row.account }) { nicknames[row.account] = nil }
    if pinned == row.id { pinned = nil }
    boardDemo = board.isEmpty
    persist()
    onChange?()
  }
  func pin(_ row: AccountRow) {
    guard !boardDemo, board.contains(row) else { return }
    pinned = row.id
    persist()
    onChange?()
  }
  func activeRow(_ now: Date) -> AccountRow? {
    if boardDemo { return AccountRow.demo(at: now).first }
    if let pinned { return board.first { $0.id == pinned } }
    return board.first
  }
  func clearBoard() {
    guard !loadingBoard else { return }
    board = []
    nicknames = [:]
    pinned = nil
    boardDemo = true
    compareConfirm = false
    importEmpty = false
    persist()
    onChange?()
  }
  func readBoard() {
    guard !loadingBoard, compareConfirm else { return }
    compareConfirm = false
    loadingBoard = true
    boardDemo = false
    onChange?()
    Task {
      let result = await Task.detached(priority: .userInitiated) { LocalBridge.load() }.value
      importEmpty = result.isEmpty
      board = AccountRow.latest(board + result, now: .now)
      boardDemo = board.isEmpty
      if !result.isEmpty { persist() }
      loadingBoard = false
      onChange?()
    }
  }
  @Published var demo = true
  @Published var busy = false
  @Published var error = false
  @Published var snapshot = UsageSnapshot.empty
  @Published var confirm = false
  @Published var chinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false {
    didSet { onChange?() }
  }
  var onChange: (() -> Void)?
  func copy(_ cn: String, _ en: String) -> String { chinese ? cn : en }
  func caption(_ time: Date) -> String {
    if comparing && !boardDemo {
      if loadingBoard { return copy("读取中", "Reading…") }
      guard let row = activeRow(time) else { return "—" }
      let prefix =
        row.tool == .codex
        ? "C" : (row.groupLabel == "Gemini" ? "AG" : "A·" + String(row.groupLabel.prefix(2)))
      let pieces =
        row.usage.title(at: time, failed: false)?.split(separator: " ").dropFirst().joined(
          separator: " ") ?? "—"
      let code =
        nicknames[row.account].flatMap { $0.isEmpty ? nil : String($0.prefix(6)) }
        ?? String(row.shortCode.prefix(4))
      return prefix + "·" + code + " " + pieces
    }
    if comparing || demo { return copy("示例 43%", "Demo 43%") }
    if busy { return copy("读取中", "Reading…") }
    return snapshot.title(at: time, failed: error) ?? "Codex —"
  }
  func reset() {
    guard !busy else { return }
    snapshot = .empty
    demo = true
    error = false
    confirm = false
    onChange?()
  }
  func refresh() {
    guard !busy, !demo || confirm else { return }
    confirm = false
    demo = false
    busy = true
    error = false
    snapshot = .empty
    onChange?()
    Task {
      let result = await Task.detached(priority: .userInitiated) {
        try? CodexUsageReader().loadSnapshot()
      }.value
      snapshot = result ?? .empty
      error = result == nil
      busy = false
      onChange?()
    }
  }
}

struct UsagePanel: View {
  @ObservedObject var model: LocalUsage
  let now: Date
  private func t(_ zh: String, _ en: String) -> String { model.copy(zh, en) }
  private var ink: Color { Color(red: 0.025, green: 0.38, blue: 0.31) }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 8) {
        Image(systemName: "chart.bar.fill").font(.title3).foregroundStyle(.white).frame(
          width: 32, height: 32
        ).background(ink, in: RoundedRectangle(cornerRadius: 9))
        Text("Usage Bar").font(.system(size: 17, weight: .semibold, design: .rounded))
        Text((model.comparing ? model.boardDemo : model.demo) ? t("示例", "DEMO") : t("本机", "LOCAL"))
          .font(.system(size: 10, weight: .bold))
          .tracking(0.6)
          .padding(.horizontal, 7).padding(.vertical, 4).background(
            .mint.opacity(0.18), in: Capsule())
        Spacer()
        Button(t("EN", "中文")) { model.chinese.toggle() }.buttonStyle(.borderless).help(
          t("切换为英文", "Switch to Chinese"))
      }
      Picker("", selection: $model.comparing) {
        Text(t("账号对照", "Accounts")).tag(true)
        Text(t("Codex 本机记录", "Local Codex")).tag(false)
      }.pickerStyle(.segmented).labelsHidden().disabled(
        model.busy || model.loadingBoard || model.showEntry)
      if model.comparing && model.showEntry {
        AddReading(model: model, entry: model.entry) { model.showEntry = false }
      } else if model.comparing {
        CompareView(model: model, now: now)
      } else if model.confirm {
        Text(t("允许读取本机记录？", "Read local Codex records?")).font(.headline)
        Text(
          t(
            "程序只检查最近 8 天内变动的会话文件，最多读取每个文件末尾 1 MB，可能包含对话。仅在内存提取额度，不上传或保存。使用过多个账号时，最后一条记录可能来自其他账号。",
            "Checks session files modified within 8 days, up to the last 1 MB of each file. Fragments may contain chats. Nothing is saved or sent. If you switch accounts, the latest record may belong to another account."
          )
        ).fixedSize(horizontal: false, vertical: true)
        HStack {
          Button(t("取消", "Cancel")) { model.confirm = false }
          Spacer()
          Button(t("读取一次", "Read once")) { model.refresh() }.buttonStyle(.borderedProminent).tint(
            ink)
        }
      } else if model.busy {
        ProgressView(t("读取本机记录…", "Reading local records…"))
      } else {
        if model.error {
          Label(t("没有找到额度记录", "No usage record found"), systemImage: "doc.text.magnifyingglass")
            .font(.headline)
          Text(
            t(
              "先在 Codex 完成一次对话，然后刷新。如果记录移到了别处，请确认默认会话目录可读。",
              "Complete a turn in Codex, then refresh. Usage Bar checks the default sessions folder only."
            ))
        } else {
          let hours =
            model.demo
            ? RateWindowSnapshot(
              usedPercent: 24, windowMinutes: 300, resetsAt: now.addingTimeInterval(8700))
            : model.snapshot.fiveHour
          let week =
            model.demo
            ? RateWindowSnapshot(
              usedPercent: 57, windowMinutes: 10080, resetsAt: now.addingTimeInterval(194400))
            : model.snapshot.oneWeek
          if let week { meter(t("本周额度", "Weekly"), week) }
          if let hours { meter(t("5 小时额度", "5 hours"), hours) }
          if !model.demo && (hours == nil || week == nil) {
            Text(t("仅显示最近记录中提供的额度。", "Only limits reported in the latest record are shown.")).font(
              .caption
            ).foregroundStyle(.secondary)
          }
          if !model.demo, let last = model.snapshot.lastUpdatedAt {
            Text(t("记录于 ", "Recorded ") + stamp(last)).font(.caption)
            if Freshness.isStale(last, maxAge: 300, now: now) {
              Text(t("~ 表示这是五分钟前的旧数据。", "~ marks a reading at least 5 minutes old."))
                .foregroundStyle(.orange).font(.caption)
            }
          }
        }
        Divider()
        Label(
          model.demo
            ? t("示例数据 · 尚未读取本机记录", "Demo data · No sessions read")
            : t("只在本机处理 · 未核对账号", "Local only · Account unverified"), systemImage: "lock.fill"
        ).font(.caption).foregroundStyle(.primary.opacity(0.75))
        HStack {
          Button(model.demo ? t("查看本机额度…", "View local usage…") : t("刷新", "Refresh")) {
            if model.demo { model.confirm = true } else { model.refresh() }
          }.buttonStyle(.borderedProminent).tint(ink).controlSize(.large)
          if !model.demo && !model.error {
            Button(t("加入对照", "Compare")) {
              model.entry = Entry(fromLocal: true)
              model.comparing = true
              model.showEntry = true
            }
          }
          if !model.demo { Button(t("返回示例", "Demo")) { model.reset() } }
          Spacer()
          Button(t("退出", "Quit")) { NSApp.terminate(nil) }.buttonStyle(.borderless)
        }
      }
    }.padding(20).frame(width: model.comparing ? 462 : 354).fixedSize(
      horizontal: false, vertical: true)
  }
  private func stamp(_ date: Date) -> String {
    date.formatted(
      .dateTime.month(.abbreviated).day().hour().minute().locale(
        Locale(identifier: model.chinese ? "zh_CN" : "en_US")))
  }
  private func meter(_ name: String, _ window: RateWindowSnapshot) -> some View {
    let expired = Freshness.isExpired(window.resetsAt, now: now)
    let value = window.remainingPercent
    return VStack(alignment: .leading, spacing: 7) {
      HStack(alignment: .firstTextBaseline) {
        Text(name).font(.body.bold())
        Spacer()
        if !expired {
          Text("\(Int(value.rounded()))%").font(
            .system(size: 26, weight: .semibold, design: .rounded)
          ).monospacedDigit()
          Text(t("剩余", "left")).foregroundStyle(.secondary)
        }
      }
      if expired {
        Text(t("重置时间已过，等待新记录", "Reset passed. Waiting for a new record.")).foregroundStyle(.orange)
      } else {
        GeometryReader { geo in
          Capsule().fill(.secondary.opacity(0.13)).overlay(alignment: .leading) {
            Capsule().fill(value < 15 ? Color.orange : Color(red: 0.04, green: 0.64, blue: 0.51))
              .frame(width: geo.size.width * value / 100)
          }
        }.frame(height: 9)
        if let date = window.resetsAt {
          Text(
            t("距重置 ", "Resets in ") + resetInterval(date, now: now, chinese: model.chinese) + " · "
              + stamp(date)
          ).font(.caption).foregroundStyle(.primary.opacity(0.76))
        } else {
          Text(t("重置时间未知", "Reset time unavailable")).font(.caption)
        }
      }
    }
  }
}
