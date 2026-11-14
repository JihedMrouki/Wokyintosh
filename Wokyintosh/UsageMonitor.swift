import Foundation
import SQLite3
import WokyintoshCore

/// Provider spend, counted the way T3 Code counts it.
///
/// T3's usage page reads each provider's own history and prices every message
/// with the LiteLLM rate table, instead of trusting a client's running total.
/// This monitor follows the same two readers:
///
/// - **Claude Code** — assistant records in `~/.claude/projects/**/*.jsonl`.
///   Each one carries its timestamp, model and token buckets; the per-message
///   `costUSD` is used when Claude Code wrote one, otherwise T3's pricing table
///   (`usage-model-rates.json`) prices the tokens.
/// - **OpenCode** — assistant rows in `~/.local/share/opencode/opencode.db`.
///   OpenCode reports its own cost (zero for free gateways) plus token buckets.
///
/// Both readers are incremental: Claude transcripts are read from the last
/// offset, OpenCode rows are queried by timestamp. No network, no credentials.
struct UsageSnapshot: Codable {
    struct Provider: Codable {
        let id: String
        let label: String
        let model: String
        let todayCost: Double
        let weekCost: Double
        let todayTokens: Double
        let weekTokens: Double
        let sessionsToday: Int
        /// Oldest first, today last. Always seven entries.
        let costByDay: [Double]
        let tokensByDay: [Double]
        let available: Bool
        let note: String

        enum CodingKeys: String, CodingKey {
            case id, label, model, available, note
            case todayCost = "today_cost"
            case weekCost = "week_cost"
            case todayTokens = "today_tokens"
            case weekTokens = "week_tokens"
            case sessionsToday = "sessions_today"
            case costByDay = "cost_by_day"
            case tokensByDay = "tokens_by_day"
        }
    }

    let providers: [Provider]
    let totalWeekCost: Double

    enum CodingKeys: String, CodingKey {
        case providers
        case totalWeekCost = "total_week_cost"
    }
}

final class UsageMonitor {
    private struct FileState {
        var offset: UInt64
        var records: [UsageRecord]
        var seen: [String: Int]
    }

    private let queue = DispatchQueue(label: "wokyintosh.usage", qos: .utility)
    private var claudeFiles: [String: FileState] = [:]
    private var rates = RateTable()
    private var ratesStamp = ""
    private var starts: [Date] = []

    private static let home = URL(fileURLWithPath: NSHomeDirectory())
    private static let projectsRoot = home.appendingPathComponent(".claude/projects")
    private static let t3State = home.appendingPathComponent(".t3/userdata")
    private static let ratesURL = t3State.appendingPathComponent("usage-model-rates.json")
    private static let openCodeDB = home.appendingPathComponent(".local/share/opencode/opencode.db")

    static let windowDays = 7

    func snapshot() -> UsageSnapshot {
        queue.sync {
            let now = Date()
            starts = dayStarts(now)
            loadRatesIfNeeded()

            let claudeUsage = claude()
            let openCodeUsage = openCode()
            return UsageSnapshot(
                providers: [claudeUsage, openCodeUsage],
                totalWeekCost: claudeUsage.weekCost + openCodeUsage.weekCost
            )
        }
    }

    // MARK: - Day buckets

    private var calendar: Calendar { Calendar.current }

    /// Local midnight for each of the last seven days, oldest first.
    private func dayStarts(_ now: Date) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<Self.windowDays).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
    }

    private func dayIndex(_ date: Date, starts: [Date]) -> Int? {
        let day = calendar.startOfDay(for: date)
        guard let first = starts.first, let last = starts.last, day >= first, day <= last else {
            return nil
        }
        let delta = calendar.dateComponents([.day], from: first, to: day).day ?? 0
        return min(Self.windowDays - 1, max(0, delta))
    }

    private func report(
        id: String,
        label: String,
        model: String,
        records: [UsageRecord],
        available: Bool,
        note: String
    ) -> UsageSnapshot.Provider {
        var costByDay = Array(repeating: 0.0, count: Self.windowDays)
        var tokensByDay = Array(repeating: 0.0, count: Self.windowDays)
        var sessions = Set<String>()
        var totalCost = 0.0
        var totalTokens = 0.0

        for record in records {
            let date = Date(timeIntervalSince1970: record.ts)
            guard let day = dayIndex(date, starts: starts) else { continue }
            costByDay[day] += record.cost
            tokensByDay[day] += record.tokens
            totalCost += record.cost
            totalTokens += record.tokens
            if day == Self.windowDays - 1 && !record.session.isEmpty {
                sessions.insert(record.session)
            }
        }

        return UsageSnapshot.Provider(
            id: id,
            label: label,
            model: model,
            todayCost: costByDay[Self.windowDays - 1],
            weekCost: totalCost,
            todayTokens: tokensByDay[Self.windowDays - 1],
            weekTokens: totalTokens,
            sessionsToday: sessions.count,
            costByDay: costByDay,
            tokensByDay: tokensByDay,
            available: available,
            note: note
        )
    }

    // MARK: - Claude Code transcripts

    private func claude() -> UsageSnapshot.Provider {
        guard let windowStart = starts.first else {
            return report(id: "claude", label: "Claude Code", model: "", records: [],
                          available: false, note: "no window")
        }

        var seenFiles = Set<String>()
        if let walker = FileManager.default.enumerator(
            at: Self.projectsRoot,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let url as URL in walker where url.pathExtension == "jsonl" {
                guard
                    let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                    let size = values.fileSize,
                    let modified = values.contentModificationDate,
                    modified >= windowStart
                else { continue }
                seenFiles.insert(url.path)
                readClaudeFile(url, size: UInt64(size))
            }
        }
        for key in claudeFiles.keys where !seenFiles.contains(key) {
            claudeFiles.removeValue(forKey: key)
        }

        let records = claudeFiles.values.flatMap { $0.records }
        var latest = (0.0, "")
        for record in records where record.ts > latest.0 && !record.model.isEmpty {
            latest = (record.ts, record.model)
        }
        return report(
            id: "claude",
            label: "Claude Code",
            model: shortModel(latest.1),
            records: records,
            available: !records.isEmpty,
            note: rates.isEmpty ? "no pricing table" : ""
        )
    }

    private func readClaudeFile(_ url: URL, size: UInt64) {
        let path = url.path
        var state = claudeFiles[path] ?? FileState(offset: 0, records: [], seen: [:])
        if size < state.offset {
            state = FileState(offset: 0, records: [], seen: [:])
        }
        guard size > state.offset else {
            claudeFiles[path] = state
            return
        }

        guard let handle = try? FileHandle(forReadingFrom: url) else {
            claudeFiles[path] = state
            return
        }
        defer { try? handle.close() }
        guard
            (try? handle.seek(toOffset: state.offset)) != nil,
            let data = try? handle.readToEnd(),
            !data.isEmpty,
            let newline = data.lastIndex(of: 0x0A)
        else {
            claudeFiles[path] = state
            return
        }

        let complete = data[data.startIndex...newline]
        state.offset += UInt64(complete.count)

        var nextIndex = state.records.count
        complete.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var lineStart = 0
            for position in 0..<raw.count where base[position] == 0x0A {
                let line = UnsafeBufferPointer(start: base + lineStart, count: position - lineStart)
                lineStart = position + 1
                guard let record = ClaudeTranscript.record(
                    fromLine: line,
                    since: (starts.first ?? Date()).timeIntervalSince1970,
                    rates: rates
                ) else { continue }
                if let existing = state.seen[record.key] {
                    // Claude Code repeats a message per content block; keep the
                    // largest channels, as T3 does, instead of double counting.
                    let previous = state.records[existing]
                    state.records[existing] = UsageRecord(
                        ts: max(previous.ts, record.ts),
                        session: record.session,
                        model: record.model,
                        key: record.key,
                        tokens: max(previous.tokens, record.tokens),
                        cost: max(previous.cost, record.cost)
                    )
                } else {
                    state.seen[record.key] = nextIndex
                    state.records.append(record)
                    nextIndex += 1
                }
            }
        }

        // Drop records that fell out of the window so the cache stays bounded.
        if state.records.count > 4096 {
            let cutoff = (starts.first ?? Date()).timeIntervalSince1970
            let kept = state.records.filter { $0.ts >= cutoff }
            if kept.count != state.records.count {
                state.records = kept
                state.seen = [:]
                for (position, record) in kept.enumerated() {
                    state.seen[record.key] = position
                }
            }
        }
        claudeFiles[path] = state
    }

    // MARK: - OpenCode

    private func openCode() -> UsageSnapshot.Provider {
        guard let windowStart = starts.first else {
            return report(id: "opencode", label: "OpenCode", model: "", records: [],
                          available: false, note: "no window")
        }
        guard FileManager.default.fileExists(atPath: Self.openCodeDB.path) else {
            return report(id: "opencode", label: "OpenCode", model: "", records: [],
                          available: false, note: "opencode.db not found")
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(Self.openCodeDB.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let handle = db
        else {
            sqlite3_close(db)
            return report(id: "opencode", label: "OpenCode", model: "", records: [],
                          available: false, note: "could not read opencode.db")
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 800)

        let since = Int64(windowStart.timeIntervalSince1970 * 1000)
        // OpenCode v1 keeps `message`, v2 keeps `session_message`; a new install
        // can hold both, so rows are deduped by message id below.
        let queries = [
            "SELECT id, session_id, time_created, data FROM message WHERE time_created >= ?",
            "SELECT id, session_id, time_created, data FROM session_message WHERE time_created >= ? AND type = 'assistant'"
        ]

        var records: [UsageRecord] = []
        var seen = Set<String>()
        var latest = (0.0, "")
        var readable = false

        for query in queries {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, query, -1, &statement, nil) == SQLITE_OK,
                  let prepared = statement
            else { continue }
            defer { sqlite3_finalize(prepared) }
            readable = true
            sqlite3_bind_int64(prepared, 1, since)

            while sqlite3_step(prepared) == SQLITE_ROW {
                guard
                    let idText = sqlite3_column_text(prepared, 0),
                    let dataText = sqlite3_column_text(prepared, 3)
                else { continue }
                let id = String(cString: idText)
                if !seen.insert(id).inserted { continue }

                let createdAt = sqlite3_column_int64(prepared, 2)
                let sessionText = sqlite3_column_text(prepared, 1)
                let session = sessionText.map { String(cString: $0) } ?? ""

                guard let record = OpenCodeMessage.record(
                    id: id,
                    session: session,
                    createdAt: Double(createdAt),
                    json: String(cString: dataText),
                    since: windowStart.timeIntervalSince1970,
                    rates: rates
                ) else { continue }
                records.append(record)
                if record.ts > latest.0 {
                    latest = (record.ts, record.model)
                }
            }
        }

        return report(
            id: "opencode",
            label: "OpenCode",
            model: shortModel(latest.1),
            records: records,
            available: readable,
            note: readable ? "" : "no message tables"
        )
    }

    // MARK: - Pricing (T3's usage-model-rates.json)

    private func loadRatesIfNeeded() {
        guard
            let attributes = try? FileManager.default.attributesOfItem(atPath: Self.ratesURL.path),
            let modified = attributes[.modificationDate] as? Date
        else { return }
        let stamp = String(modified.timeIntervalSince1970)
        guard stamp != ratesStamp else { return }

        guard
            let data = try? Data(contentsOf: Self.ratesURL),
            let table = RateTable(jsonData: data)
        else { return }

        rates = table
        ratesStamp = stamp
        debugLog("usage: pricing table loaded (\(table.exact.count) models)")
    }

    // MARK: - Helpers

    private func shortModel(_ model: String) -> String {
        guard !model.isEmpty else { return "" }
        return model
            .replacingOccurrences(of: "claude-", with: "")
            .replacingOccurrences(of: "-", with: " ")
            .uppercased()
    }
}
