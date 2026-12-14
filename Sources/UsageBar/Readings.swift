import CryptoKit
import Foundation

enum Readings {
  static func digest(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  struct Report: Decodable {
    struct Command: Decodable {
      struct Body: Decodable {
        struct Group: Decodable {
          struct Bucket: Decodable {
            let window: String?
            let remaining_fraction: Double?
            let reset_time: String?
          }
          let name: String
          let buckets: [Bucket]
        }
        let groups: [Group]
      }
      let name: String
      let data: Body
    }
    let command: Command
    let status: String?
  }

  static func antigravity(_ data: Data, owner: String, now: Date) -> [AccountRow] {
    guard let report = try? JSONDecoder().decode(Report.self, from: data),
      report.command.name == "usage",
      !["failed", "failure", "error"].contains(report.status?.lowercased() ?? "")
    else { return [] }
    let date = ISO8601DateFormatter()
    let precise = ISO8601DateFormatter()
    precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var groups = [String: [Int: RateWindowSnapshot]]()
    for group in report.command.data.groups {
      let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
      for bucket in group.buckets {
        guard let window = bucket.window, let span = ["weekly": 10080, "5h": 300][window] else {
          continue
        }
        guard let fraction = bucket.remaining_fraction, (0...1).contains(fraction) else {
          return []
        }
        var reset: Date?
        if let stamp = bucket.reset_time, !stamp.isEmpty {
          guard let parsed = precise.date(from: stamp) ?? date.date(from: stamp) else { return [] }
          if parsed.timeIntervalSince1970 > 0 { reset = parsed }
        }
        let value = RateWindowSnapshot(
          usedPercent: 100 - 100 * fraction, windowMinutes: span, resetsAt: reset)
        if let old = groups[name]?[span], old != value { return [] }
        groups[name, default: [:]][span] = value
      }
    }
    return AccountRow.latest(
      groups.map { name, windows in
        AccountRow(
          tool: .antigravity, key: owner, group: name,
          usage: UsageSnapshot(
            lastUpdatedAt: now, fiveHour: windows[300], oneWeek: windows[10080],
            planType: nil, lastTurnTokens: nil))
      }, now: now)
  }
}
