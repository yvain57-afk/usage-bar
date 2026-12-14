import ServiceManagement
import SwiftUI

struct CompareView: View {
  @ObservedObject var model: LocalUsage
  let now: Date
  @State private var launchStatus = SMAppService.mainApp.status
  @State private var loginError = false
  @State private var filter = "all"
  @State private var editing = ""
  @State private var removing: AccountRow?
  @State private var nickname = ""
  private let teal = Color(red: 0.035, green: 0.55, blue: 0.45)
  private func t(_ zh: String, _ en: String) -> String { model.copy(zh, en) }
  private var rows: [AccountRow] {
    model.boardDemo ? AccountRow.demo(at: now) : model.board
  }
  private var filtered: [AccountRow] {
    rows.filter { filter == "all" || $0.tool.rawValue == filter }
  }
  private func name(_ row: AccountRow) -> String {
    if model.boardDemo {
      switch row.shortCode {
      case "057ADE", "3EA8BC": return t("工作", "Work")
      default: return t("个人", "Personal")
      }
    }
    return model.nicknames[row.account] ?? t("账号", "Account")
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Image(systemName: "person.2").font(.callout).foregroundStyle(teal)
        Text(
          t(
            "共 \(Set(filtered.map(\.account)).count) 个账号",
            "\(Set(filtered.map(\.account)).count) accounts")
        )
        .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Text(t("显示剩余量", "Remaining")).font(.caption).foregroundStyle(.secondary)
      }
      Picker("", selection: $filter) {
        Text(t("全部", "All")).tag("all")
        ForEach(AccountRow.Tool.allCases, id: \.rawValue) { tool in
          Text(tool.rawValue).tag(tool.rawValue)
        }
      }.pickerStyle(.segmented).labelsHidden()
      if filtered.isEmpty {
        Label(t("没有该工具的可用记录", "No usable records for this tool"), systemImage: "tray")
          .frame(maxWidth: .infinity, minHeight: 74)
      } else {
        HStack {
          Text(t("工具 / 账号", "Tool / Account")).frame(maxWidth: .infinity, alignment: .leading)
          Text(t("每周", "Weekly")).frame(width: 94)
          Text(t("5 小时", "5 hours")).frame(width: 94)
          Color.clear.frame(width: 14, height: 1)
        }.font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal, 8)
        ScrollView {
          VStack(alignment: .leading, spacing: 8) {
            ForEach(filtered) { row in
              HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                  HStack(spacing: 5) {
                    Text(row.tool.rawValue).font(.system(size: 13, weight: .semibold))
                    Text(name(row)).font(.system(size: 12, weight: .medium)).lineLimit(1)
                      .truncationMode(.middle)
                  }
                  HStack(spacing: 5) {
                    Text(row.groupLabel).lineLimit(1).truncationMode(.tail)
                    if !model.boardDemo {
                      Text(row.manual == true ? t("手动", "Manual") : row.shortCode).font(
                        .system(size: 10, design: .monospaced))
                    }
                  }.font(.caption).foregroundStyle(.secondary)
                  if let stamp = row.usage.lastUpdatedAt {
                    HStack(spacing: 4) {
                      if row.isOld(now) { Text(t("上次记录", "Old")).foregroundStyle(.orange) }
                      Text(
                        stamp.formatted(
                          .dateTime.month(.twoDigits).day(.twoDigits).hour().minute().locale(
                            Locale(identifier: model.chinese ? "zh_CN" : "en_GB")))
                      ).foregroundStyle(.secondary)
                    }.font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8)
                  }
                }.frame(maxWidth: .infinity, alignment: .leading)
                gauge(row.usage.oneWeek)
                gauge(row.usage.fiveHour)
                Button {
                  model.pin(row)
                } label: {
                  Image(systemName: model.activeRow(now)?.id == row.id ? "pin.fill" : "pin").frame(
                    width: 14)
                }.buttonStyle(.borderless).disabled(model.boardDemo)
                  .help(t("固定到菜单栏", "Pin to menu bar"))
              }
              .padding(.horizontal, 8).frame(height: 64)
              .background(
                (row.tool == .codex ? teal : Color.indigo).opacity(0.08),
                in: RoundedRectangle(cornerRadius: 11)
              )
              .contextMenu {
                if row.manual == true {
                  Button(t("更新读数…", "Update reading…")) {
                    model.entry = Entry(
                      tool: row.tool, label: name(row),
                      group: row.group.isEmpty ? "Gemini Models" : row.group)
                    model.showEntry = true
                  }
                }
                Button(t("设置昵称", "Set nickname")) {
                  nickname = model.nicknames[row.account] ?? ""
                  editing = row.account
                }.disabled(model.boardDemo || row.manual == true || model.loadingBoard)
                Button(t("移除这条记录…", "Remove reading…")) { removing = row }.disabled(
                  model.boardDemo || model.loadingBoard)
              }
            }
          }
        }.frame(
          height: min(
            model.compareConfirm || !editing.isEmpty ? 276 : 352, CGFloat(filtered.count) * 72 - 8))
      }
      if !editing.isEmpty {
        HStack {
          TextField(t("账号昵称", "Nickname"), text: $nickname)
          Button(t("取消", "Cancel")) { editing = "" }
          Button(t("确定", "Save")) {
            model.nicknames[editing] = String(
              nickname.trimmingCharacters(in: .whitespacesAndNewlines).prefix(14))
            if model.nicknames[editing]?.isEmpty == true { model.nicknames[editing] = nil }
            model.persist()
            editing = ""
          }
        }
      }
      if model.boardDemo {
        Text(
          t(
            "示例仅用于演示。横线代表未提供，倒计时表示距重置时间。",
            "Demo only. A dash means no data. Time below each bar is until reset.")
        )
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else {
        Text(
          t(
            "横线表示未提供 · 右键管理记录 · 图钉固定到菜单栏",
            "Dash = unavailable. Right-click to manage readings. Pin a row above.")
        )
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if model.saveError {
        Text(t("无法保存，重启后可能看不到更新。", "Could not save changes on this Mac.")).foregroundStyle(.orange)
      }
      if model.importEmpty {
        Text(t("未找到可导入的旧记录。", "No compatible records found.")).foregroundStyle(.secondary)
      }
      if loginError || launchStatus == .requiresApproval {
        Button(t("请到系统设置检查登录项", "Check Login Items in System Settings")) {
          SMAppService.openSystemSettingsLoginItems()
        }
      }
      controls
    }.alert(
      t("移除这条本机读数？", "Remove this saved reading?"),
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { row in
      Button(t("移除", "Remove"), role: .destructive) { model.forget(row) }
      Button(t("取消", "Cancel"), role: .cancel) {}
    } message: { row in
      Text(row.tool.rawValue + " · " + name(row) + " · " + row.groupLabel)
    }
  }
  @ViewBuilder var controls: some View {
    if model.compareConfirm {
      Text(
        t(
          "从旧版「Codex用量」导入 Codex 和 Antigravity 的最近记录？读数和账号代号保存在本机。",
          "Import saved readings from the legacy Codex用量 app? Readings and account codes are saved on this Mac."
        )
      )
      .font(.callout).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(t("取消", "Cancel")) { model.compareConfirm = false }
        Spacer()
        Button(t("导入", "Import")) { model.readBoard() }.buttonStyle(.borderedProminent)
      }
    } else {
      HStack {
        Button(t("添加读数", "Add reading")) {
          model.entry = Entry(tool: AccountRow.Tool(rawValue: filter) ?? .codex)
          filter = "all"
          model.showEntry = true
        }.buttonStyle(.borderedProminent).tint(teal)
        Menu(t("更多", "More")) {
          Button(t("导入旧版…", "Import legacy…")) {
            model.compareConfirm = true
            filter = "all"
            editing = ""
          }
          Button(
            launchStatus == .enabled
              ? t("关闭登录时启动", "Disable launch at login") : t("登录时启动", "Launch at login")
          ) {
            do {
              if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
              } else {
                try SMAppService.mainApp.register()
              }
              loginError = false
            } catch { loginError = true }
            launchStatus = SMAppService.mainApp.status
          }
        }.fixedSize()
        Spacer()
        Button(t("退出", "Quit")) { NSApp.terminate(nil) }.buttonStyle(.borderless)
      }.disabled(model.loadingBoard)
    }
  }
  @ViewBuilder func gauge(_ window: RateWindowSnapshot?) -> some View {
    VStack(spacing: 4) {
      if let window {
        if Freshness.isExpired(window.resetsAt, now: now) {
          Text(t("待更新", "Expired")).font(.caption).foregroundStyle(.secondary)
        } else {
          let value = window.remainingPercent
          Text("\(Int(value.rounded()))%").font(
            .system(size: 17, weight: .semibold, design: .rounded)
          ).monospacedDigit()
          Capsule().fill(.secondary.opacity(0.13)).frame(width: 78, height: 6)
            .overlay(alignment: .leading) {
              Capsule().fill(value < 15 ? Color.orange : teal).frame(
                width: CGFloat(value) * 0.78, height: 6)
            }
          Text(
            window.resetsAt.map { resetInterval($0, now: now, chinese: model.chinese) }
              ?? t("时间未知", "Unknown")
          )
          .font(.system(size: 10)).foregroundStyle(.secondary)
        }
      } else {
        Text("—").foregroundStyle(.secondary)
      }
    }.frame(width: 94)
  }
}
