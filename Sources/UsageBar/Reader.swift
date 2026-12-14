import Foundation

struct RateWindowSnapshot: Codable, Equatable, Sendable {
  let usedPercent: Double
  let windowMinutes: Int
  let resetsAt: Date?

  var remainingPercent: Double { max(0, min(100, 100 - usedPercent)) }
}

struct UsageSnapshot: Codable, Equatable, Sendable {
  let lastUpdatedAt: Date?
  let fiveHour: RateWindowSnapshot?
  let oneWeek: RateWindowSnapshot?
  let planType: String?
  let lastTurnTokens: Int?

  static let empty = Self(
    lastUpdatedAt: nil, fiveHour: nil, oneWeek: nil, planType: nil, lastTurnTokens: nil)

  var planLabel: String {
    switch planType?.lowercased() {
    case "pro": "Pro"
    case "plus": "Plus"
    case "free": "Free"
    case "team", "business": "Business"
    case "enterprise": "Enterprise"
    default: "Codex"
    }
  }

  func title(at now: Date, failed: Bool) -> String? {
    let stale = failed || Freshness.isStale(lastUpdatedAt, maxAge: 300, now: now)
    let prefix = "\(planLabel) \(stale ? "~" : "")"
    if let oneWeek, !Freshness.isExpired(oneWeek.resetsAt, now: now) {
      return prefix + "\(Int(oneWeek.remainingPercent.rounded()))%"
    }
    if let fiveHour, !Freshness.isExpired(fiveHour.resetsAt, now: now) {
      return prefix + "5h \(Int(fiveHour.remainingPercent.rounded()))%"
    }
    return lastUpdatedAt == nil ? nil : "\(planLabel) —"
  }
}

enum CodexUsageReaderError: LocalizedError {
  case sessionsDirectoryMissing(path: String)
  case noUsageEventsFound(path: String)

  var errorDescription: String? {
    switch self {
    case .sessionsDirectoryMissing(let path):
      return "找不到 Codex 会话目录: \(path)"
    case .noUsageEventsFound(let path):
      return "没有在 \(path) 里找到可用的 5 小时 / 1 周用量事件"
    }
  }
}

struct CodexUsageReader: Sendable {
  private static let tailReadLimit = 1_048_576

  private let sessionsRootPath: String
  private let now: @Sendable () -> Date
  private let calendar: Calendar

  init(
    sessionsRootPath: String = NSString(string: "~/.codex/sessions").expandingTildeInPath,
    now: @escaping @Sendable () -> Date = { Date() },
    calendar: Calendar = .current
  ) {
    self.sessionsRootPath = sessionsRootPath
    self.now = now
    self.calendar = calendar
  }

  func loadSnapshot() throws -> UsageSnapshot {
    let sessionsURL = URL(fileURLWithPath: sessionsRootPath)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: sessionsURL.path, isDirectory: &isDirectory),
      isDirectory.boolValue
    else {
      throw CodexUsageReaderError.sessionsDirectoryMissing(path: sessionsRootPath)
    }

    let cutoffDate =
      calendar.date(byAdding: .day, value: -8, to: now()) ?? now().addingTimeInterval(-8 * 86_400)
    let candidateFiles = try recentSessionFiles(in: sessionsURL, cutoffDate: cutoffDate)
    var latestMainEvent: UsageEvent?

    for candidateFile in candidateFiles {
      if canStopScanning(
        before: candidateFile.modifiedAt,
        mainEvent: latestMainEvent
      ) {
        break
      }

      for event in (try? latestUsageEvents(in: candidateFile.url)) ?? [] {
        if event.isMainCodex,
          latestMainEvent.map({ event.timestamp > $0.timestamp }) ?? true
        {
          latestMainEvent = event
        }
      }
    }

    guard let latestMainEvent else {
      throw CodexUsageReaderError.noUsageEventsFound(path: sessionsRootPath)
    }

    return UsageSnapshot(
      lastUpdatedAt: latestMainEvent.timestamp,
      fiveHour: latestMainEvent.fiveHour,
      oneWeek: latestMainEvent.oneWeek,
      planType: latestMainEvent.planType,
      lastTurnTokens: latestMainEvent.lastTurnTokens
    )
  }

  private func recentSessionFiles(in rootURL: URL, cutoffDate: Date) throws -> [SessionFile] {
    let resourceKeys: Set<URLResourceKey> = [
      .isSymbolicLinkKey, .isRegularFileKey, .contentModificationDateKey,
    ]
    guard
      let enumerator = FileManager.default.enumerator(
        at: rootURL,
        includingPropertiesForKeys: Array(resourceKeys),
        options: [.skipsHiddenFiles]
      )
    else {
      return []
    }

    var result: [SessionFile] = []
    for case let fileURL as URL in enumerator {
      guard let resourceValues = try? fileURL.resourceValues(forKeys: resourceKeys) else {
        continue
      }
      guard resourceValues.isSymbolicLink != true, resourceValues.isRegularFile == true else {
        continue
      }
      guard fileURL.pathExtension == "jsonl" else { continue }
      guard let modifiedAt = resourceValues.contentModificationDate, modifiedAt >= cutoffDate else {
        continue
      }
      result.append(SessionFile(url: fileURL, modifiedAt: modifiedAt))
    }

    return result.sorted { $0.modifiedAt > $1.modifiedAt }
  }

  private func canStopScanning(
    before modificationDate: Date,
    mainEvent: UsageEvent?
  ) -> Bool {
    guard let mainEvent else { return false }
    return modificationDate < mainEvent.timestamp
  }

  private func latestUsageEvents(in fileURL: URL) throws -> [UsageEvent] {
    let fileHandle = try FileHandle(forReadingFrom: fileURL)
    defer { try? fileHandle.close() }

    let fileSize = try fileHandle.seekToEnd()
    let bytesToRead = min(Int(fileSize), Self.tailReadLimit)
    try fileHandle.seek(toOffset: fileSize - UInt64(bytesToRead))

    guard var data = try fileHandle.read(upToCount: bytesToRead) else {
      return []
    }

    if fileSize > UInt64(bytesToRead) {
      guard let firstNewline = data.firstIndex(of: 0x0A) else { return [] }
      data.removeSubrange(...firstNewline)
    }

    guard let fileTail = String(data: data, encoding: .utf8)
    else {
      return []
    }

    for line in fileTail.split(whereSeparator: \.isNewline).reversed() {
      guard line.contains("rate_limits"), line.contains("token_count"),
        let event = parseUsageEvent(from: line)
      else { continue }
      if event.isMainCodex, event.timestamp <= now().addingTimeInterval(300),
        event.fiveHour != nil || event.oneWeek != nil
      {
        return [event]
      }
    }
    return []
  }

  private func parseUsageEvent(from line: Substring) -> UsageEvent? {
    guard let data = String(line).data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      object["type"] as? String == "event_msg",
      let timestampString = object["timestamp"] as? String,
      let payload = object["payload"] as? [String: Any],
      payload["type"] as? String == "token_count",
      let rateLimits = payload["rate_limits"] as? [String: Any]
    else {
      return nil
    }

    let fractionalFormatter = ISO8601DateFormatter()
    fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let timestamp =
      fractionalFormatter.date(from: timestampString)
      ?? ISO8601DateFormatter().date(from: timestampString)
    guard let timestamp else { return nil }

    let windows = ["primary", "secondary", "individual_limit"]
      .compactMap { parseRateWindow(from: rateLimits[$0] as? [String: Any]) }
    let fiveHour = windows.first { $0.windowMinutes == 300 }
    let oneWeek = windows.first { $0.windowMinutes == 10_080 }
    let info = payload["info"] as? [String: Any] ?? [:]
    let lastTurnTokens =
      ((info["last_token_usage"] as? [String: Any])?["total_tokens"] as? NSNumber)?.intValue

    return UsageEvent(
      timestamp: timestamp,
      fiveHour: fiveHour,
      oneWeek: oneWeek,
      limitID: rateLimits["limit_id"] as? String,
      limitName: rateLimits["limit_name"] as? String,
      planType: rateLimits["plan_type"] as? String,
      lastTurnTokens: lastTurnTokens
    )
  }

  private func parseRateWindow(from object: [String: Any]?) -> RateWindowSnapshot? {
    guard let object,
      let usedPercent = (object["used_percent"] as? NSNumber)?.doubleValue,
      usedPercent.isFinite, (0...100).contains(usedPercent),
      let minutes = object["window_minutes"] as? NSNumber,
      minutes.doubleValue == 300 || minutes.doubleValue == 10080,
      let used = object["used_percent"] as? NSNumber, CFGetTypeID(used) != CFBooleanGetTypeID()
    else {
      return nil
    }

    var resetsAt: Date?
    if let reset = object["resets_at"], !(reset is NSNull) {
      guard let n = reset as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
        (1...253_402_300_799).contains(n.doubleValue)
      else { return nil }
      resetsAt = Date(timeIntervalSince1970: n.doubleValue)
    }
    return RateWindowSnapshot(
      usedPercent: usedPercent, windowMinutes: minutes.intValue, resetsAt: resetsAt)
  }
}

private struct SessionFile {
  let url: URL
  let modifiedAt: Date
}

private struct UsageEvent {
  let timestamp: Date
  let fiveHour: RateWindowSnapshot?
  let oneWeek: RateWindowSnapshot?
  let limitID: String?
  let limitName: String?
  let planType: String?
  let lastTurnTokens: Int?

  var isSpark: Bool {
    limitID == "codex_bengalfox" || limitName?.localizedCaseInsensitiveContains("spark") == true
  }

  var isMainCodex: Bool {
    !isSpark && (limitID == nil || limitID == "codex")
  }
}

enum Freshness {
  static func isExpired(_ date: Date?, now: Date) -> Bool { date.map { $0 <= now } ?? false }
  static func isStale(_ date: Date?, maxAge: TimeInterval, now: Date) -> Bool {
    date.map { now.timeIntervalSince($0) >= maxAge || $0.timeIntervalSince(now) > 300 } ?? true
  }
}

func resetInterval(_ date: Date, now: Date, chinese: Bool) -> String {
  let seconds = date.timeIntervalSince(now)
  guard seconds.isFinite, seconds <= 366 * 86400 else { return "—" }
  let minutes = Int(ceil(max(0, seconds) / 60))
  let hours = minutes / 60
  if hours >= 24 {
    return chinese ? "\(hours/24)天 \(hours%24)小时" : "\(hours/24)d \(hours%24)h"
  }
  if hours > 0 {
    return chinese ? "\(hours)小时 \(minutes%60)分" : "\(hours)h \(minutes%60)m"
  }
  return chinese ? "\(minutes)分钟" : "\(minutes)m"
}
