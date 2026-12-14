import Foundation

enum LocalBridge {
  struct Codex: Decodable { var accountFingerprint: String }
  struct Saved: Decodable {
    struct Owner: Decodable { var id: String }
    struct Group: Decodable {
      var name: String
      var fiveHour, weekly: Double?
      var fiveHourReset, weeklyReset: Date?
    }
    var account: Owner
    var groups: [Group]
    var fetchedAt: Date
  }
  static func load(
    folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/CodexUsage"), now: Date = .now
  ) -> [AccountRow] {
    var rows = [AccountRow]()
    let decoder = JSONDecoder()
    func bytes(_ url: URL) -> Data? {
      guard
        let info = try? url.resourceValues(forKeys: [
          .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
        ]),
        info.isRegularFile == true, info.isSymbolicLink != true,
        (info.fileSize ?? Int.max) <= 262144
      else { return nil }
      return try? Data(contentsOf: url)
    }
    let codexDecoder = JSONDecoder()
    codexDecoder.dateDecodingStrategy = .secondsSince1970
    for name in ["codex-pro-usage.json", "codex-plus-usage.json"] {
      guard let d = bytes(folder.appendingPathComponent(name)),
        let id = try? decoder.decode(Codex.self, from: d).accountFingerprint,
        let snap = try? codexDecoder.decode(UsageSnapshot.self, from: d)
      else { continue }
      rows.append(.init(tool: .codex, key: id, group: "", usage: snap))
    }
    let dir = folder.appendingPathComponent("Antigravity")
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    for file in urls where file.pathExtension == "json" {
      guard let data = bytes(file), let saved = try? decoder.decode(Saved.self, from: data),
        file.lastPathComponent == saved.account.id + ".json"
      else { continue }
      for g in saved.groups {
        let snap = UsageSnapshot(
          lastUpdatedAt: saved.fetchedAt,
          fiveHour: g.fiveHour.map {
            RateWindowSnapshot(usedPercent: 100 - $0, windowMinutes: 300, resetsAt: g.fiveHourReset)
          },
          oneWeek: g.weekly.map {
            RateWindowSnapshot(usedPercent: 100 - $0, windowMinutes: 10080, resetsAt: g.weeklyReset)
          },
          planType: nil, lastTurnTokens: nil)
        rows.append(.init(tool: .antigravity, key: saved.account.id, group: g.name, usage: snap))
      }
    }
    return AccountRow.latest(rows, now: now)
  }
}
