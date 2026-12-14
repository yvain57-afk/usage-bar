import Foundation

struct AccountRow: Identifiable, Equatable, Sendable, Codable {
  enum Tool: String, CaseIterable, Sendable, Codable {
    case codex = "Codex"
    case antigravity = "Antigravity"
  }
  let tool: Tool
  let key: String
  let group: String
  let usage: UsageSnapshot
  var manual: Bool? = nil
  var account: String { tool.rawValue + "/" + key }
  var id: String { account + "/" + group }
  var shortCode: String { String(key.prefix(6)).uppercased() }
  var groupLabel: String {
    switch group.lowercased() {
    case "gemini models": return "Gemini"
    case "claude and gpt models": return "Claude / GPT"
    case "": return usage.planLabel
    default: return group
    }
  }
  func isOld(_ now: Date) -> Bool {
    Freshness.isStale(usage.lastUpdatedAt, maxAge: 300, now: now)
  }
  func isValid(_ now: Date) -> Bool {
    guard key.utf8.count == 64,
      key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
      let stamp = usage.lastUpdatedAt, stamp.timeIntervalSince1970 > 0,
      stamp.timeIntervalSince(now) <= 300,
      group.count <= 80, !group.contains("@"), !group.contains(where: { $0.isNewline }),
      (tool == .codex) == group.isEmpty,
      usage.fiveHour != nil || usage.oneWeek != nil
    else { return false }
    for (span, value) in [(300, usage.fiveHour), (10080, usage.oneWeek)] {
      if let value {
        guard value.windowMinutes == span, (0...100).contains(value.usedPercent) else {
          return false
        }
        if let reset = value.resetsAt, !(1...253_402_300_799).contains(reset.timeIntervalSince1970)
        {
          return false
        }
      }
    }
    return true
  }
  // Take the entire most recent observation of an account, never mix its model groups across reads.
  static func latest(_ rows: [Self], now: Date) -> [Self] {
    var result: [Self] = []
    for batch in Dictionary(grouping: rows, by: { $0.manual == true ? $0.id : $0.account }).values {
      guard let date = batch.compactMap({ $0.usage.lastUpdatedAt }).max() else { continue }
      let current = batch.filter { $0.usage.lastUpdatedAt == date }
      guard current.allSatisfy({ $0.isValid(now) }) else { continue }
      let groups = Dictionary(grouping: current, by: \.id)
      guard groups.values.allSatisfy({ items in items.allSatisfy { $0 == items.first } }) else {
        continue
      }
      result.append(contentsOf: groups.values.compactMap(\.first))
    }
    return result.sorted { a, b in
      if a.tool != b.tool { return a.tool == .codex }
      if a.key != b.key { return a.key < b.key }
      return a.groupLabel < b.groupLabel
    }
  }
  static func demo(at now: Date) -> [Self] {
    func row(
      _ tool: Tool, _ segment: String, _ group: String, _ plan: String?,
      _ weekly: Double?, _ five: Double?, _ delay: Double, _ reset: Double
    ) -> Self {
      let usage = UsageSnapshot(
        lastUpdatedAt: now.addingTimeInterval(-delay),
        fiveHour: five.map {
          RateWindowSnapshot(
            usedPercent: 100 - $0, windowMinutes: 300, resetsAt: now.addingTimeInterval(reset))
        },
        oneWeek: weekly.map {
          RateWindowSnapshot(
            usedPercent: 100 - $0, windowMinutes: 10080,
            resetsAt: now.addingTimeInterval(reset * 16))
        },
        planType: plan, lastTurnTokens: nil)
      return Self(tool: tool, key: String(repeating: segment, count: 8), group: group, usage: usage)
    }
    return [
      row(.codex, "057adece", "", "pro", 43, 76, 0, 8700),
      row(.codex, "32b6df11", "", "plus", 82, nil, 0, 13000),
      row(.antigravity, "3ea8bc19", "Gemini Models", nil, 68, 12, 30, 2200),
      row(.antigravity, "3ea8bc19", "Claude and GPT Models", nil, 36, 85, 30, 9000),
      row(.antigravity, "e80a390c", "Gemini Models", nil, 57, 63, 940, 6200),
    ]
  }
}

// A reading is a snapshot, never proof that this account is still signed in.
struct BoardArchive: Codable, Equatable {
  var rows: [AccountRow]
  var nicknames: [String: String]
  var pinned: String?

  static var location: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/UsageBar/board.json")
  }

  static func restore(from url: URL, now: Date = .now) -> Self? {
    guard
      let info = try? url.resourceValues(forKeys: [
        .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
      ]),
      info.isRegularFile == true, info.isSymbolicLink != true,
      (info.fileSize ?? Int.max) < 1_048_576,
      let data = try? Data(contentsOf: url),
      var state = try? JSONDecoder().decode(Self.self, from: data)
    else { return nil }
    state.rows = AccountRow.latest(state.rows, now: now)
    guard !state.rows.isEmpty else { return nil }
    return state
  }

  func save(to url: URL) throws {
    let directory = url.deletingLastPathComponent()
    let data = try JSONEncoder().encode(self)
    guard data.count < 1_048_576 else { throw CocoaError(.fileWriteOutOfSpace) }
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    guard try directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
    else { throw CocoaError(.fileWriteNoPermission) }
    try data.write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
}
