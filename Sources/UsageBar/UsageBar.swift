import AppKit
import SwiftUI

@main
struct UsageBar: App {
  @StateObject private var model = LocalUsage()
  var body: some Scene {
    MenuBarExtra {
      TimelineView(.everyMinute) { tick in
        UsagePanel(model: model, now: tick.date)
      }
    } label: {
      TimelineView(.everyMinute) { tick in
        Label(model.caption(tick.date), systemImage: "chart.bar.fill")
      }
    }.menuBarExtraStyle(.window)
  }
}

@MainActor
final class LocalUsage: ObservableObject {
  @Published var demo = true
  @Published var busy = false
  @Published var error = false
  @Published var snapshot = UsageSnapshot.empty
  @Published var confirm = false
  @Published var chinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
  func copy(_ cn: String, _ en: String) -> String { chinese ? cn : en }
  func caption(_ time: Date) -> String {
    if demo { return copy("示例 43%", "Demo 43%") }
    if busy { return copy("读取中", "Reading…") }
    return snapshot.title(at: time, failed: error) ?? "Codex —"
  }
  func refresh() {
    guard !busy else { return }
    confirm = false
    demo = false
    busy = true
    error = false
    snapshot = .empty
    Task {
      let result = await Task.detached(priority: .userInitiated) {
        try? CodexUsageReader().loadSnapshot()
      }.value
      snapshot = result ?? .empty
      error = result == nil
      busy = false
    }
  }
}

struct UsagePanel: View {
  @ObservedObject var model: LocalUsage
  let now: Date
  private func t(_ cn: String, _ en: String) -> String { model.copy(cn, en) }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Image(systemName: "chart.bar.fill").foregroundStyle(.teal)
        Text("Usage Bar").font(.headline)
        Text(model.demo ? t("示例", "Demo") : t("本机", "Local"))
          .font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 3)
          .background(.teal.opacity(0.14), in: Capsule())
        Spacer()
        Button(t("EN", "中文")) { model.chinese.toggle() }.buttonStyle(.borderless)
      }
      if model.confirm {
        Text(t("读取本机 Codex 记录？", "Read local Codex records?")).font(.title3.bold())
        Text(
          t(
            "将读取最近 8 天会话文件末尾的片段，其中可能含对话。只在内存提取额度，不上传、不保存。切换账号后可能显示上一个账号的记录。",
            "Reads the ends of session files from the past 8 days. These may include chats. Usage is extracted in memory, never uploaded or saved. Records may belong to a previous account."
          ))
        HStack {
          Button(t("取消", "Cancel")) { model.confirm = false }
          Spacer()
          Button(t("读取一次", "Read once")) { model.refresh() }.buttonStyle(.borderedProminent)
        }
      } else if model.busy {
        ProgressView(t("正在读取本机记录…", "Reading local records…"))
      } else {
        if model.error {
          Text(
            t(
              "未找到可用额度。请先使用 Codex，确认会话记录可读，再点刷新。",
              "No usage found. Run Codex, check that local session logs are available, then refresh."
            ))
        } else {
          meter(
            t("5 小时", "5 hours"),
            model.demo
              ? .init(usedPercent: 24, windowMinutes: 300, resetsAt: now.addingTimeInterval(8700))
              : model.snapshot.fiveHour)
          meter(
            t("每周", "Weekly"),
            model.demo
              ? .init(
                usedPercent: 57, windowMinutes: 10080, resetsAt: now.addingTimeInterval(194400))
              : model.snapshot.oneWeek)
          if let last = model.snapshot.lastUpdatedAt, !model.demo {
            Text(
              t("记录于 ", "Recorded ")
                + last.formatted(
                  .dateTime.month(.abbreviated).day().hour().minute().locale(
                    Locale(identifier: model.chinese ? "zh_CN" : "en_US")))
            )
            .font(.caption)
            if Freshness.isStale(last, maxAge: 300, now: now) {
              Text(t("~ 表示记录已超过 5 分钟。", "~ means this reading is over 5 minutes old."))
                .foregroundStyle(.orange)
            }
          }
        }
        Divider()
        Text(
          model.demo
            ? t("当前为演示，未读取会话。", "Sample data. No sessions accessed.")
            : t("仅显示最近一次记录，未核对账号。", "Latest local record. Account unverified.")
        ).font(.caption).foregroundStyle(.primary.opacity(0.75))
        HStack {
          Button(model.demo ? t("查看本机额度…", "View local usage…") : t("刷新", "Refresh")) {
            if model.demo { model.confirm = true } else { model.refresh() }
          }.buttonStyle(.borderedProminent).tint(Color(red: 0.02, green: 0.44, blue: 0.43))
          if !model.demo {
            Button(t("返回示例", "Demo")) {
              model.demo = true
              model.error = false
              model.snapshot = .empty
            }
          }
          Spacer()
          Button(t("退出", "Quit")) { NSApp.terminate(nil) }
        }
      }
    }.padding(20).frame(width: 346).fixedSize(horizontal: false, vertical: true)
  }
  private func meter(_ name: String, _ window: RateWindowSnapshot?) -> some View {
    let expired = Freshness.isExpired(window?.resetsAt, now: now)
    let value = expired ? nil : window?.remainingPercent
    return VStack(alignment: .leading, spacing: 7) {
      HStack(alignment: .firstTextBaseline) {
        Text(name).font(.body.bold())
        Spacer()
        Text(value.map { "\(Int($0.rounded()))%" } ?? "—").font(
          .system(size: 23, weight: .semibold, design: .rounded)
        ).monospacedDigit()
        Text(t("剩余", "left")).font(.caption).foregroundStyle(.primary.opacity(0.75))
      }
      if let value {
        GeometryReader { geometry in
          Capsule().fill(.secondary.opacity(0.16)).overlay(alignment: .leading) {
            Capsule().fill(value < 15 ? Color.orange : .teal).frame(
              width: geometry.size.width * value / 100)
          }
        }.frame(height: 8)
      }
      if expired {
        Text(t("已到重置时间，等待新记录", "Reset passed. Waiting for a new record.")).font(.caption)
          .foregroundStyle(.orange)
      } else if let date = window?.resetsAt {
        Text(
          t("距重置 ", "Resets in ") + resetInterval(date, now: now, chinese: model.chinese) + " · "
            + date.formatted(
              .dateTime.month(.abbreviated).day().hour().minute().locale(
                Locale(identifier: model.chinese ? "zh_CN" : "en_US")))
        ).font(.caption).foregroundStyle(.primary.opacity(0.75))
      } else {
        Text(t("暂无重置记录", "Reset time unavailable")).font(.caption).foregroundStyle(
          .primary.opacity(0.75))
      }
    }
  }
}
