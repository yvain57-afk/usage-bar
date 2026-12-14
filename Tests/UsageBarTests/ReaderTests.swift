import XCTest

@testable import UsageBar

final class ReaderTests: XCTestCase {
  let tick = Date(timeIntervalSince1970: 1_800_000_000)
  func event(_ used: String, _ limit: String = "codex", _ stamp: String = "2027-01-15T08:00:00Z")
    -> String
  {
    #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"token_count","info":{},"rate_limits":{"limit_id":"\#(limit)","primary":{"used_percent":\#(used),"window_minutes":300},"secondary":null}}}"#
  }
  func read(_ lines: [String]) throws -> UsageSnapshot {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: url) }
    let file = url.appendingPathComponent("sample.jsonl")
    try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.modificationDate: tick], ofItemAtPath: file.path)
    return try CodexUsageReader(sessionsRootPath: url.path, now: { [tick] in tick }).loadSnapshot()
  }
  func testLatestMainRecord() throws {
    let item = try read([event("88"), event("13"), event("45", "different"), "unfinished"])
    XCTAssertEqual(item.fiveHour?.remainingPercent, 87)
    XCTAssertEqual(item.title(at: tick, failed: false), "Codex 5h 87%")
  }
  func testCorruptPercentages() {
    for v in ["true", "null", "101", "-1"] { XCTAssertThrowsError(try read([event(v)])) }
  }
  func testExpiryFallback() {
    let h = RateWindowSnapshot(
      usedPercent: 23, windowMinutes: 300, resetsAt: tick.addingTimeInterval(900))
    let w = RateWindowSnapshot(
      usedPercent: 91, windowMinutes: 10080, resetsAt: tick.addingTimeInterval(500))
    let item = UsageSnapshot(
      lastUpdatedAt: tick, fiveHour: h, oneWeek: w, planType: "Pro", lastTurnTokens: nil)
    XCTAssertEqual(item.title(at: tick, failed: false), "Pro 9%")
    XCTAssertEqual(item.title(at: tick.addingTimeInterval(500), failed: false), "Pro ~5h 77%")
    XCTAssertEqual(item.title(at: tick.addingTimeInterval(900), failed: false), "Pro —")
  }
  func testTailAndFuture() throws {
    let item = try read([
      String(repeating: "x", count: 1_050_000), event("80"),
      event("15", "codex", "2035-01-01T00:00:00Z"),
    ])
    XCTAssertEqual(item.fiveHour?.remainingPercent, 20)
  }
}

extension ReaderTests {
  func testCountdownBoundaries() {
    XCTAssertEqual(resetInterval(tick.addingTimeInterval(1), now: tick, chinese: true), "1分钟")
    XCTAssertEqual(
      resetInterval(tick.addingTimeInterval(8700), now: tick, chinese: false), "2h 25m")
    XCTAssertEqual(
      resetInterval(tick.addingTimeInterval(194400), now: tick, chinese: true), "2天 6小时")
    XCTAssertEqual(resetInterval(tick.addingTimeInterval(-1), now: tick, chinese: false), "0m")
  }
  @MainActor func testLaunchUsesDemo() {
    let model = LocalUsage()
    model.chinese = false
    XCTAssertTrue(model.demo)
    XCTAssertFalse(model.busy)
    XCTAssertEqual(model.caption(tick), "Demo 43%")
    model.chinese = true
    XCTAssertEqual(model.caption(tick), "示例 43%")
  }
}
extension ReaderTests {
  func testWeeklyOnlyWithoutTokenDetails() throws {
    let s = event("12").replacingOccurrences(of: "300,", with: "10080,").replacingOccurrences(
      of: "300}", with: "10080}"
    ).replacingOccurrences(of: "\"info\":{},", with: "")
    let result = try read([s])
    XCTAssertNil(result.fiveHour)
    XCTAssertEqual(result.oneWeek?.remainingPercent, 88)
  }
  @MainActor func testCannotReadUntilOptIn() {
    let m = LocalUsage()
    m.refresh()
    XCTAssertTrue(m.demo)
    XCTAssertFalse(m.busy)
    m.confirm = true
    m.reset()
    XCTAssertFalse(m.confirm)
    XCTAssertNil(m.snapshot.lastUpdatedAt)
  }
  func testBadResetIgnored() throws {
    let bad = event("22").replacingOccurrences(of: "300}", with: "300,\"resets_at\":false}")
    XCTAssertThrowsError(try read([bad]))
  }
}
