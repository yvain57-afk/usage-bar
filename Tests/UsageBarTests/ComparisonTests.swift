import XCTest

@testable import UsageBar

final class ComparisonTests: XCTestCase {
  let time = Date(timeIntervalSince1970: 1_800_000_000)
  func testDistinctAccountsAndGroups() {
    let rows = AccountRow.demo(at: time)
    let result = AccountRow.latest(rows + rows, now: time)
    XCTAssertEqual(result.count, 5)
    XCTAssertEqual(Set(result.map(\.account)).count, 4)
    XCTAssertEqual(Set(result.filter { $0.tool == .codex }.map(\.key)).count, 2)
    XCTAssertEqual(result.filter { $0.isOld(time) }.count, 1)
    XCTAssertNil(result[1].usage.fiveHour)
  }
  func testNewerObservationReplacesGroupSet() {
    var old = AccountRow.demo(at: time)
    var fresh = AccountRow.demo(at: time.addingTimeInterval(10))
    let latest = fresh.remove(at: 2)
    old.append(latest)
    let group = AccountRow.latest(old, now: time).filter { $0.account == latest.account }
    XCTAssertEqual(group, [latest])
  }
  func testInvalidOwnerAndConflictingReadings() {
    let a = AccountRow.demo(at: time)[0]
    let b = AccountRow.demo(at: time)[1]
    let bad = AccountRow(tool: a.tool, key: a.key, group: a.group, usage: b.usage)
    let anon = AccountRow(tool: a.tool, key: "", group: a.group, usage: a.usage)
    XCTAssertEqual(AccountRow.latest([a, b, bad, anon], now: time), [b])
    XCTAssertEqual(AccountRow.latest([a], now: time.addingTimeInterval(-1000)), [])
  }
  @MainActor func testPinnedAccountDoesNotFollowOrdering() {
    let model = LocalUsage()
    model.comparing = true
    model.readBoard()
    XCTAssertFalse(model.loadingBoard)
    XCTAssertTrue(model.boardDemo)
    model.boardDemo = false
    model.board = AccountRow.demo(at: time)
    let pinned = model.board[1]
    model.pin(pinned)
    model.board.reverse()
    XCTAssertEqual(model.activeRow(time), pinned)
    model.board.removeAll { $0.id == pinned.id }
    XCTAssertEqual(model.caption(time), "—")
    model.clearBoard()
    XCTAssertTrue(model.board.isEmpty)
    XCTAssertNil(model.pinned)
  }
}

extension ComparisonTests {
  func testLocalFilesStaySeparate() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let ag = dir.appendingPathComponent("Antigravity")
    try FileManager.default.createDirectory(at: ag, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let a = String(repeating: "a", count: 64)
    let b = String(repeating: "b", count: 64)
    func write(_ record: [String: Any], _ url: URL) throws {
      try JSONSerialization.data(withJSONObject: record).write(to: url)
    }
    for (name, id, used) in [("pro", a, 75), ("plus", b, 40)] {
      try write(
        [
          "accountFingerprint": id, "lastUpdatedAt": time.timeIntervalSince1970,
          "planType": name, "oneWeek": ["usedPercent": used, "windowMinutes": 10080],
        ],
        dir.appendingPathComponent("codex-" + name + "-usage.json"))
    }
    let record: [String: Any] = [
      "account": ["id": a], "fetchedAt": time.timeIntervalSinceReferenceDate,
      "groups": [
        ["name": "Gemini Models", "weekly": 71], ["name": "Claude and GPT Models", "fiveHour": 40],
      ],
    ]
    try write(record, ag.appendingPathComponent(a + ".json"))
    try write(record, ag.appendingPathComponent(b + ".json"))
    let result = LocalBridge.load(folder: dir, now: time)
    XCTAssertEqual(result.count, 4)
    XCTAssertEqual(Set(result.map(\.account)).count, 3)
    XCTAssertEqual(result.compactMap { $0.usage.oneWeek?.remainingPercent }, [25, 60, 71])
    XCTAssertTrue(result.allSatisfy { $0.usage.lastUpdatedAt == time })
  }
}

extension ComparisonTests {
  func testArchiveKeepsPinsAndRejectsAmbiguousAccounts() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("test.json")
    let samples = AccountRow.demo(at: time)
    let state = BoardArchive(
      rows: samples, nicknames: [samples[0].account: "Work"], pinned: samples[1].id)
    try state.save(to: url)
    let restored = try XCTUnwrap(BoardArchive.restore(from: url, now: time))
    XCTAssertEqual(restored.pinned, state.pinned)
    XCTAssertEqual(restored.nicknames, state.nicknames)
    XCTAssertEqual(restored.rows, AccountRow.latest(samples, now: time))
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
    let bad = AccountRow(tool: .codex, key: samples[0].key, group: "", usage: samples[1].usage)
    try BoardArchive(rows: [samples[0], bad], nicknames: [:], pinned: nil).save(to: url)
    XCTAssertNil(BoardArchive.restore(from: url, now: time))
  }
}

extension ComparisonTests {
  func testModelBucketsAreCombinedOnlyWithinGroup() {
    let json =
      #"{"command":{"name":"usage","data":{"groups":[{"name":"A","buckets":[{"window":"weekly","remaining_fraction":0.25}]},{"name":"B","buckets":[{"window":"weekly","remaining_fraction":0}]},{"name":"A","buckets":[{"window":"5h","remaining_fraction":0.6}]}]}}}"#
    func parse(_ s: String) -> [AccountRow] {
      Readings.antigravity(Data(s.utf8), owner: Readings.digest("a"), now: time)
    }
    let entry = Entry(
      tool: .antigravity, label: "Work", pasteReport: true, report: json, observed: time)
    let stored = entry.records(at: time)
    XCTAssertEqual(stored.count, 2)
    XCTAssertTrue(stored.allSatisfy { $0.manual == true && $0.usage.lastUpdatedAt == time })
    XCTAssertEqual(entry.records(at: time.addingTimeInterval(-5)), [])
    let rows = parse(json)
    XCTAssertEqual(rows.compactMap { $0.usage.oneWeek?.remainingPercent }, [25, 0])
    XCTAssertEqual(rows.compactMap { $0.usage.fiveHour?.remainingPercent }, [60])
    XCTAssertTrue(parse(json.replacingOccurrences(of: "5h", with: "weekly")).isEmpty)
    XCTAssertTrue(parse(json.replacingOccurrences(of: "0.6", with: "1.1")).isEmpty)
  }
}

extension ComparisonTests {
  @MainActor func testPublicEntryWorkflow() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("board.json")
    let model = LocalUsage(archiveURL: file)
    XCTAssertTrue(model.boardDemo)
    var entry = Entry(tool: .antigravity, label: "Work", weekly: "62")
    let now = Date()
    let a = try XCTUnwrap(entry.row(at: now))
    model.addBatch([a], label: entry.name)
    model.pin(a)
    entry.group = "Claude and GPT Models"
    let b = try XCTUnwrap(entry.row(at: now.addingTimeInterval(1)))
    model.addBatch([b], label: entry.name)
    entry.label = "Home"
    let c = try XCTUnwrap(entry.row(at: now.addingTimeInterval(2)))
    model.addBatch([c], label: entry.name)
    entry.weekly = "0"
    model.addBatch([try XCTUnwrap(entry.row(at: now.addingTimeInterval(3)))], label: entry.name)
    XCTAssertEqual(model.board.count, 3)
    let reopened = LocalUsage(archiveURL: file)
    XCTAssertFalse(reopened.boardDemo)
    XCTAssertEqual(reopened.activeRow(now)?.id, a.id)
    XCTAssertEqual(reopened.nicknames[a.account], "Work")
    XCTAssertEqual(reopened.board.count, 3)
    XCTAssertEqual(reopened.board.first { $0.id == c.id }?.usage.oneWeek?.remainingPercent, 0)
    reopened.forget(a)
    XCTAssertEqual(reopened.nicknames[b.account], "Work")
    reopened.forget(b)
    XCTAssertNil(reopened.nicknames[b.account])
    reopened.forget(c)
    XCTAssertTrue(LocalUsage(archiveURL: file).boardDemo)
  }

  func testManualGuardsAndLocalTimestamp() throws {
    var entry = Entry(label: "Test")
    XCTAssertNil(entry.row(at: time))
    entry.five = "101"
    XCTAssertNil(entry.row(at: time))
    entry.five = "39"
    entry.weekly = "abc"
    XCTAssertNil(entry.row(at: time))
    entry.weekly = ""
    entry.fiveReset = time
    XCTAssertNil(entry.row(at: time))
    entry.fromLocal = true
    let old = AccountRow.demo(at: time)[0].usage
    let row = try XCTUnwrap(entry.row(at: time.addingTimeInterval(600), snapshot: old))
    XCTAssertTrue(row.isOld(time.addingTimeInterval(600)))
    XCTAssertEqual(row.usage.lastUpdatedAt, old.lastUpdatedAt)
    XCTAssertNil(row.usage.lastTurnTokens)
  }
}
