import XCTest
@testable import WokyintoshCore

private func rateTable(_ document: [String: Any]) throws -> RateTable {
    let data = try JSONSerialization.data(withJSONObject: ["document": document])
    return try XCTUnwrap(RateTable(jsonData: data))
}

/// $3 / $15 per million in/out, $0.30 cache read, $3.75 cache write, $6 1h write.
private let sonnetEntry: [String: Any] = [
    "input_cost_per_token": 3e-6,
    "output_cost_per_token": 15e-6,
    "cache_read_input_token_cost": 0.3e-6,
    "cache_creation_input_token_cost": 3.75e-6,
    "cache_creation_input_token_cost_above_1hr": 6e-6,
    "litellm_provider": "anthropic"
]

final class RateTableTests: XCTestCase {
    func testRejectsDocumentsWithoutTable() {
        XCTAssertNil(RateTable(jsonData: Data("[]".utf8)))
        XCTAssertNil(RateTable(jsonData: Data(#"{"other": {}}"#.utf8)))
        XCTAssertTrue(RateTable().isEmpty)
    }

    func testExactAliasAndVariantLookup() throws {
        let table = try rateTable([
            "anthropic/claude-sonnet-4-5": sonnetEntry,
            "anthropic.claude-haiku-4-5": ["input_cost_per_token": 1e-6, "output_cost_per_token": 5e-6]
        ])
        XCTAssertNotNil(table.rate(for: "anthropic/claude-sonnet-4-5"))
        XCTAssertEqual(table.rate(for: "claude-sonnet-4-5"), table.rate(for: "anthropic/claude-sonnet-4-5"))
        XCTAssertEqual(table.rate(for: " Claude-Sonnet-4-5[1m] "), table.rate(for: "claude-sonnet-4-5"))
        XCTAssertEqual(table.rate(for: "claude-haiku-4-5")?.input, 1e-6)
        XCTAssertNil(table.rate(for: "gpt-unknown"))
    }

    func testMissingCacheRatesFallBack() throws {
        let table = try rateTable(["m": ["input_cost_per_token": 2e-6, "output_cost_per_token": 8e-6]])
        let rate = try XCTUnwrap(table.rate(for: "m"))
        XCTAssertEqual(rate.cacheRead, 2e-6)
        XCTAssertEqual(rate.cacheWrite, 2e-6)
        XCTAssertEqual(rate.cacheWrite1h, 2e-6)
    }

    func testFirstPartyWinsAliasConflict() throws {
        var reseller = sonnetEntry
        reseller["input_cost_per_token"] = 99e-6
        reseller["litellm_provider"] = "openrouter"
        let table = try rateTable([
            "anthropic/claude-sonnet-4-5": sonnetEntry,
            "openrouter/claude-sonnet-4-5": reseller
        ])
        XCTAssertEqual(table.rate(for: "claude-sonnet-4-5")?.input, 3e-6)
    }

    func testPriceSplitsOneHourCacheWrites() throws {
        let table = try rateTable(["claude-sonnet-4-5": sonnetEntry])
        let cost = table.price(
            model: "claude-sonnet-4-5",
            input: 1_000_000,
            cacheRead: 1_000_000,
            cacheWrite: 1_000_000,
            cacheWrite1h: 400_000,
            output: 1_000_000
        )
        // 3 + 0.30 + 0.6 * 3.75 + 0.4 * 6 + 15
        XCTAssertEqual(cost, 3 + 0.3 + 2.25 + 2.4 + 15, accuracy: 1e-9)
        XCTAssertEqual(table.price(model: "nope", input: 1e6, cacheRead: 0, cacheWrite: 0, cacheWrite1h: 0, output: 0), 0)
    }
}

final class ClaudeTranscriptTests: XCTestCase {
    private let since = ISO8601DateFormatter().date(from: "2026-11-10T00:00:00Z")!.timeIntervalSince1970

    private func line(
        model: String = "claude-sonnet-4-5",
        timestamp: String = "2026-11-14T10:00:00.123Z",
        cost: Double? = nil,
        messageID: String = "msg_1",
        requestID: String = "req_1"
    ) throws -> Data {
        var object: [String: Any] = [
            "type": "assistant",
            "timestamp": timestamp,
            "sessionId": "s1",
            "requestId": requestID,
            "message": [
                "id": messageID,
                "model": model,
                "usage": [
                    "input_tokens": 1000,
                    "output_tokens": 500,
                    "cache_read_input_tokens": 2000,
                    "cache_creation_input_tokens": 0
                ]
            ]
        ]
        if let cost { object["costUSD"] = cost }
        return try JSONSerialization.data(withJSONObject: object)
    }

    func testPricesTokensWithTable() throws {
        let table = try rateTable(["claude-sonnet-4-5": sonnetEntry])
        let record = try XCTUnwrap(ClaudeTranscript.record(fromLine: line(), since: since, rates: table))
        XCTAssertEqual(record.tokens, 3500)
        XCTAssertEqual(record.cost, 1000 * 3e-6 + 500 * 15e-6 + 2000 * 0.3e-6, accuracy: 1e-12)
        XCTAssertEqual(record.key, "msg_1:req_1")
        XCTAssertEqual(record.session, "s1")
    }

    func testReportedCostWins() throws {
        let record = try XCTUnwrap(ClaudeTranscript.record(fromLine: line(cost: 0.42), since: since, rates: RateTable()))
        XCTAssertEqual(record.cost, 0.42)
    }

    func testAcceptsTimestampsWithoutFraction() throws {
        XCTAssertNotNil(ClaudeTranscript.record(fromLine: try line(timestamp: "2026-11-14T10:00:00Z"), since: since, rates: RateTable()))
    }

    func testRejectsUnusableLines() throws {
        let rates = RateTable()
        XCTAssertNil(ClaudeTranscript.record(fromLine: try line(model: "<synthetic>"), since: since, rates: rates))
        XCTAssertNil(ClaudeTranscript.record(fromLine: try line(timestamp: "2026-11-01T00:00:00Z"), since: since, rates: rates))
        XCTAssertNil(ClaudeTranscript.record(fromLine: try line(messageID: "", requestID: ""), since: since, rates: rates))
        XCTAssertNil(ClaudeTranscript.record(fromLine: Data(#"{"type":"user","message":{"content":"hi there, how are you"}}"#.utf8), since: since, rates: rates))
        XCTAssertNil(ClaudeTranscript.record(fromLine: Data("not json".utf8), since: since, rates: rates))
    }
}

final class OpenCodeMessageTests: XCTestCase {
    private let since: Double = 1_700_000_000
    private let created: Double = 1_763_000_000_000 // ms

    private func json(
        role: String = "assistant",
        cost: Double? = nil,
        provider: String = "anthropic",
        model: String = "claude-sonnet-4-5",
        timeCreated: Double? = nil
    ) throws -> String {
        var object: [String: Any] = [
            "role": role,
            "modelID": model,
            "providerID": provider,
            "tokens": ["input": 1000, "output": 100, "reasoning": 50, "cache": ["read": 0, "write": 0]]
        ]
        if let cost { object["cost"] = cost }
        if let timeCreated { object["time"] = ["created": timeCreated] }
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func record(_ json: String, rates: RateTable = RateTable()) -> UsageRecord? {
        OpenCodeMessage.record(id: "m1", session: "s1", createdAt: created, json: json, since: since, rates: rates)
    }

    func testReportedCostAndReasoningTokens() throws {
        let result = try XCTUnwrap(record(try json(cost: 0.01)))
        XCTAssertEqual(result.cost, 0.01)
        XCTAssertEqual(result.tokens, 1150)
        XCTAssertEqual(result.ts, created / 1000)
        XCTAssertEqual(result.key, "m1")
    }

    func testFreeGatewayModelStaysFree() throws {
        let table = try rateTable(["big-pickle-free": sonnetEntry])
        let result = try XCTUnwrap(record(try json(cost: 0, provider: "opencode", model: "big-pickle-free"), rates: table))
        XCTAssertEqual(result.cost, 0)
    }

    func testZeroCostForKnownModelIsPriced() throws {
        let table = try rateTable(["claude-sonnet-4-5": sonnetEntry])
        let result = try XCTUnwrap(record(try json(cost: 0), rates: table))
        XCTAssertEqual(result.cost, 1000 * 3e-6 + 150 * 15e-6, accuracy: 1e-12)
    }

    func testMessageTimeOverridesRowTime() throws {
        let result = try XCTUnwrap(record(try json(timeCreated: 1_763_000_500_000)))
        XCTAssertEqual(result.ts, 1_763_000_500)
    }

    func testRejectsUserAndOldMessages() throws {
        XCTAssertNil(record(try json(role: "user")))
        XCTAssertNil(record(try json(timeCreated: 1_600_000_000_000)))
        XCTAssertNil(record("{}"))
        XCTAssertNil(record("garbage"))
    }
}
