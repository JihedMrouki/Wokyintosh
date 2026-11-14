import Foundation

/// One line of a Claude Code transcript (`~/.claude/projects/**/*.jsonl`).
public enum ClaudeTranscript {
    private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    public static func record(fromLine line: Data, since: Double, rates: RateTable) -> UsageRecord? {
        line.withUnsafeBytes { raw in
            record(fromLine: raw.bindMemory(to: UInt8.self), since: since, rates: rates)
        }
    }

    /// Returns nil for lines without assistant usage, synthetic messages,
    /// zero-token messages and messages older than `since`.
    public static func record(
        fromLine line: UnsafeBufferPointer<UInt8>,
        since: Double,
        rates: RateTable
    ) -> UsageRecord? {
        // Cheap rejects before JSON: most transcript lines carry no usage.
        guard line.count > 40, contains(line, "\"usage\""), contains(line, "\"assistant\"") else {
            return nil
        }
        let data = Data(buffer: line)
        guard
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            object["type"] as? String == "assistant",
            let message = object["message"] as? [String: Any],
            let usage = message["usage"] as? [String: Any],
            let stamp = object["timestamp"] as? String,
            let date = isoFractional.date(from: stamp) ?? isoPlain.date(from: stamp)
        else { return nil }

        let model = (message["model"] as? String) ?? ""
        if model.isEmpty || model == "<synthetic>" { return nil }

        let input = number(usage["input_tokens"])
        let cacheRead = number(usage["cache_read_input_tokens"])
        let cacheWrite = number(usage["cache_creation_input_tokens"])
        let output = number(usage["output_tokens"])
        let oneHour = number((usage["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"])
        let tokens = input + cacheRead + cacheWrite + output
        if tokens <= 0 { return nil }

        guard date.timeIntervalSince1970 >= since else { return nil }

        let reported = (object["costUSD"] as? NSNumber)?.doubleValue
        let cost = reported ?? rates.price(
            model: model,
            input: input,
            cacheRead: cacheRead,
            cacheWrite: cacheWrite,
            cacheWrite1h: oneHour,
            output: output
        )

        let session = (object["sessionId"] as? String) ?? ""
        let messageId = (message["id"] as? String) ?? ""
        let requestId = (object["requestId"] as? String) ?? ""
        let key = messageId + ":" + requestId
        if key == ":" { return nil }

        return UsageRecord(
            ts: date.timeIntervalSince1970,
            session: session,
            model: model,
            key: key,
            tokens: tokens,
            cost: cost
        )
    }

    static func contains(_ line: UnsafeBufferPointer<UInt8>, _ needle: String) -> Bool {
        let pattern = Array(needle.utf8)
        guard !pattern.isEmpty, line.count >= pattern.count else { return false }
        let last = line.count - pattern.count
        var index = 0
        while index <= last {
            if line[index] == pattern[0] {
                var matched = true
                for offset in 1..<pattern.count where line[index + offset] != pattern[offset] {
                    matched = false
                    break
                }
                if matched { return true }
            }
            index += 1
        }
        return false
    }
}

/// One assistant row of OpenCode's SQLite store (`data` column JSON).
public enum OpenCodeMessage {
    /// `createdAt` is the row's `time_created` in milliseconds, used when the
    /// JSON carries no `time.created`.
    public static func record(
        id: String,
        session: String,
        createdAt: Double,
        json: String,
        since: Double,
        rates: RateTable
    ) -> UsageRecord? {
        guard
            let data = json.data(using: .utf8),
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        if let role = object["role"] as? String, role != "assistant" { return nil }
        guard let usage = object["tokens"] as? [String: Any] else { return nil }

        let cache = usage["cache"] as? [String: Any]
        let input = number(usage["input"])
        let cacheRead = number(cache?["read"])
        let cacheWrite = number(cache?["write"])
        let reasoning = number(usage["reasoning"])
        let output = number(usage["output"]) + reasoning
        let tokens = input + cacheRead + cacheWrite + output
        if tokens <= 0 { return nil }

        let modelRef = object["model"] as? [String: Any]
        let model = (modelRef?["id"] as? String)
            ?? (modelRef?["modelID"] as? String)
            ?? (object["modelID"] as? String)
            ?? ""
        let providerId = (modelRef?["providerID"] as? String)
            ?? (object["providerID"] as? String)
            ?? ""

        let milliseconds = number((object["time"] as? [String: Any])?["created"])
        let stamp = milliseconds > 0 ? milliseconds : createdAt
        let date = Date(timeIntervalSince1970: stamp / 1000)
        guard date.timeIntervalSince1970 >= since else { return nil }

        let reported = (object["cost"] as? NSNumber)?.doubleValue
        // OpenCode records zero for free gateway models and for unknown rates
        // alike; only its own gateways' "-free" models are really free.
        let knownFree = (providerId == "opencode" || providerId == "opencode-go")
            && model.hasSuffix("-free")
        let cost: Double
        if let reported, reported > 0 || (knownFree && reported == 0) {
            cost = reported
        } else {
            cost = rates.price(
                model: model,
                input: input,
                cacheRead: cacheRead,
                cacheWrite: cacheWrite,
                cacheWrite1h: 0,
                output: output
            )
        }

        return UsageRecord(
            ts: date.timeIntervalSince1970,
            session: session,
            model: model,
            key: id,
            tokens: tokens,
            cost: cost
        )
    }
}
