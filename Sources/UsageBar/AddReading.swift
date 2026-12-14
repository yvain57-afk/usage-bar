import SwiftUI

struct Entry {
  var tool = AccountRow.Tool.codex
  var label = ""
  var group = "Gemini Models"
  var weekly = ""
  var five = ""
  var weeklyReset: Date?
  var fiveReset: Date?
  var fromLocal = false
  var pasteReport = false
  var report = ""
  var observed = Date()
  var legalName: Bool {
    !name.isEmpty && name.count <= 14 && !name.contains("@")
      && !name.contains(where: { $0.isNewline })
  }
  var key: String { Readings.digest("entry:" + tool.rawValue + ":" + name.lowercased()) }
  func records(at now: Date, snapshot: UsageSnapshot = .empty) -> [AccountRow] {
    guard pasteReport && tool == .antigravity else {
      return row(at: now, snapshot: snapshot).map { [$0] } ?? []
    }
    guard legalName, report.utf8.count <= 262144, observed <= now else { return [] }
    return Readings.antigravity(Data(report.utf8), owner: key, now: observed).map { item in
      var value = item
      value.manual = true
      return value
    }
  }
  var name: String { label.trimmingCharacters(in: .whitespacesAndNewlines) }
  func row(at now: Date, snapshot: UsageSnapshot = .empty) -> AccountRow? {
    guard legalName else { return nil }
    let owner = key
    let reading: UsageSnapshot
    if fromLocal && tool == .codex {
      let safe = snapshot.planLabel.lowercased()
      reading = .init(
        lastUpdatedAt: snapshot.lastUpdatedAt, fiveHour: snapshot.fiveHour,
        oneWeek: snapshot.oneWeek, planType: safe, lastTurnTokens: nil)
    } else {
      func window(_ value: String, _ span: Int, _ reset: Date?) -> RateWindowSnapshot? {
        guard let percent = Int(value), (0...100).contains(percent),
          reset.map({ $0 > now }) ?? true
        else { return nil }
        return .init(usedPercent: Double(100 - percent), windowMinutes: span, resetsAt: reset)
      }
      let week = window(weekly, 10080, weeklyReset)
      let hour = window(five, 300, fiveReset)
      guard weekly.isEmpty || week != nil, five.isEmpty || hour != nil else { return nil }
      reading = .init(
        lastUpdatedAt: now, fiveHour: hour, oneWeek: week, planType: nil, lastTurnTokens: nil)
    }
    let row = AccountRow(
      tool: tool, key: owner, group: tool == .codex ? "" : group, usage: reading, manual: true)
    return row.isValid(now) ? row : nil
  }
}

struct AddReading: View {
  @ObservedObject var model: LocalUsage
  @State var entry: Entry
  let done: () -> Void
  private func t(_ zh: String, _ en: String) -> String { model.copy(zh, en) }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(t("手动添加或更新", "Add or update a reading")).font(.headline)
      Picker("", selection: $entry.tool) {
        ForEach(AccountRow.Tool.allCases, id: \.self) { Text($0.rawValue) }
      }.labelsHidden().pickerStyle(.segmented)
      TextField(t("账号昵称，例如工作或个人", "Account nickname, e.g. Work"), text: $entry.label)
        .textFieldStyle(.roundedBorder)
      Text(
        t(
          "同一工具下，昵称相同视作同一账号。最多 14 个字，请勿填写邮箱。",
          "Reuse the nickname to update that account within a tool. Up to 14 characters. Leave out email addresses."
        )
      ).font(.caption).foregroundStyle(.secondary)
      if entry.tool == .antigravity {
        Toggle(
          t("粘贴 Antigravity 用量报告", "Paste an Antigravity usage report"), isOn: $entry.pasteReport)
        if !entry.pasteReport {
          Picker(t("模型组", "Group"), selection: $entry.group) {
            Text("Gemini").tag("Gemini Models")
            Text("Claude / GPT").tag("Claude and GPT Models")
          }.pickerStyle(.segmented)
        }
      } else if model.snapshot.lastUpdatedAt != nil {
        Toggle(
          t("使用刚读取的本机记录（账号需自行确认）", "Use local Codex reading (verify the account yourself)"),
          isOn: $entry.fromLocal)
      }
      if entry.tool == .antigravity && entry.pasteReport {
        Text(
          t(
            "只粘贴 agy usage --json 的输出，自行核对账号和记录时间。仅保存解析出的读数。",
            "Paste only the output of agy usage --json. Verify the account and reading time. Only parsed readings are saved."
          ))
        TextEditor(text: $entry.report).font(.system(.caption, design: .monospaced)).frame(
          height: 68
        )
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.3)))
        DatePicker(t("记录时间", "Recorded"), selection: $entry.observed, in: ...Date())
        if !entry.report.isEmpty {
          let count = entry.records(at: .now).count
          Text(
            count == 0
              ? t("请检查昵称和报告内容", "Check the nickname and report")
              : t("识别到 \(count) 组额度", "Found \(count) groups")
          ).font(.caption)
        }
      } else if entry.tool == .codex && entry.fromLocal {
        Text(
          t(
            "保留读数原时间。切换账号后，请先确认本机记录对应的账号。",
            "The original time is kept. A local record may belong to a previous login."))
      } else {
        Text(
          t(
            "填剩余百分比（0–100），没有的留空",
            "Enter remaining percentages (0–100). Leave missing limits blank.")
        ).font(.callout)
        field(t("每周", "Weekly"), $entry.weekly, $entry.weeklyReset, 604800)
        field(t("5 小时", "5 hours"), $entry.five, $entry.fiveReset, 18000)
      }
      Divider()
      Text(
        t(
          "读数、代号、昵称和固定选择只保存在这台 Mac。",
          "Readings, codes, nicknames and pins are saved on this Mac only.")
      ).font(.caption).foregroundStyle(.secondary)
      HStack {
        Button(t("取消", "Cancel")) { done() }
        Spacer()
        Button(t("保存到本机", "Save on Mac")) {
          let rows = entry.records(at: .now, snapshot: model.snapshot)
          if !rows.isEmpty {
            model.addBatch(rows, label: entry.name)
            done()
          }
        }.buttonStyle(.borderedProminent).disabled(
          entry.records(at: .now, snapshot: model.snapshot).isEmpty)
      }
    }.fixedSize(horizontal: false, vertical: true)
  }

  func field(_ name: String, _ value: Binding<String>, _ reset: Binding<Date?>, _ seconds: Double)
    -> some View
  {
    HStack {
      Text(name).frame(width: 54, alignment: .leading)
      TextField("—", text: value).textFieldStyle(.roundedBorder).frame(width: 45)
      Text("%")
      Toggle(
        t("重置", "Reset"),
        isOn: Binding(
          get: { reset.wrappedValue != nil },
          set: { enabled in
            reset.wrappedValue = enabled ? Date().addingTimeInterval(seconds) : nil
          })
      ).disabled(value.wrappedValue.isEmpty)
      if let date = Binding(reset), !value.wrappedValue.isEmpty {
        DatePicker(
          "", selection: date, in: Date()..., displayedComponents: [.date, .hourAndMinute]
        ).labelsHidden().controlSize(.small)
      }
    }
  }
}
