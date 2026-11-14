import Foundation

/// A priced provider message, reduced to what the dashboard needs.
public struct UsageRecord: Equatable {
    public let ts: Double          // seconds since 1970
    public let session: String
    public let model: String
    public let key: String
    public let tokens: Double
    public let cost: Double

    public init(ts: Double, session: String, model: String, key: String, tokens: Double, cost: Double) {
        self.ts = ts
        self.session = session
        self.model = model
        self.key = key
        self.tokens = tokens
        self.cost = cost
    }
}

/// USD per token for one model.
public struct ModelRate: Equatable {
    public let input: Double
    public let output: Double
    public let cacheRead: Double
    public let cacheWrite: Double
    public let cacheWrite1h: Double

    public init(input: Double, output: Double, cacheRead: Double, cacheWrite: Double, cacheWrite1h: Double) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.cacheWrite1h = cacheWrite1h
    }
}

/// T3 Code's `usage-model-rates.json` (a LiteLLM-style table under a
/// `document` key), with the same alias rules T3 applies: a key's last path
/// component, or a key without its `anthropic.` prefix, also resolves, and
/// first-party Anthropic entries win alias conflicts.
public struct RateTable {
    public private(set) var exact: [String: ModelRate] = [:]
    public private(set) var aliases: [String: ModelRate] = [:]

    public var isEmpty: Bool { exact.isEmpty }

    public init() {}

    public init?(jsonData: Data) {
        guard
            let root = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any],
            let document = root["document"] as? [String: Any]
        else { return nil }

        var aliasFirstParty: [String: Bool] = [:]
        // Sorted so alias resolution does not depend on dictionary order.
        for rawKey in document.keys.sorted() {
            guard let entry = document[rawKey] as? [String: Any] else { continue }
            guard
                let input = finiteNumber(entry["input_cost_per_token"]),
                let output = finiteNumber(entry["output_cost_per_token"])
            else { continue }

            let cacheRead = finiteNumber(entry["cache_read_input_token_cost"]) ?? input
            let cacheWrite = finiteNumber(entry["cache_creation_input_token_cost"]) ?? input
            let oneHour = finiteNumber(entry["cache_creation_input_token_cost_above_1hr"]) ?? cacheWrite
            let rate = ModelRate(
                input: input,
                output: output,
                cacheRead: cacheRead,
                cacheWrite: cacheWrite,
                cacheWrite1h: oneHour
            )

            let key = rawKey.trimmingCharacters(in: .whitespaces).lowercased()
            guard !key.isEmpty else { continue }
            if exact[key] == nil { exact[key] = rate }

            let alias: String
            if let slash = key.lastIndex(of: "/") {
                alias = String(key[key.index(after: slash)...])
            } else if key.hasPrefix("anthropic.") {
                alias = String(key.dropFirst("anthropic.".count))
            } else {
                continue
            }
            guard !alias.isEmpty, alias != key, exact[alias] == nil else { continue }

            let firstParty = (entry["litellm_provider"] as? String) == "anthropic"
                || key.hasPrefix("anthropic/")
            if let held = aliasFirstParty[alias], held, !firstParty { continue }
            aliases[alias] = rate
            aliasFirstParty[alias] = firstParty || (aliasFirstParty[alias] ?? false)
        }
    }

    /// Looks a model up by exact key, then alias. A trailing `[…]` variant
    /// tag (e.g. `claude-opus-4[1m]`) is ignored.
    public func rate(for model: String) -> ModelRate? {
        var key = model.trimmingCharacters(in: .whitespaces).lowercased()
        if let bracket = key.firstIndex(of: "[") {
            key = String(key[key.startIndex..<bracket])
        }
        guard !key.isEmpty else { return nil }
        return exact[key] ?? aliases[key]
    }

    /// API-equivalent cost in USD; 0 for an unknown model.
    public func price(
        model: String,
        input: Double,
        cacheRead: Double,
        cacheWrite: Double,
        cacheWrite1h: Double,
        output: Double
    ) -> Double {
        guard let rate = rate(for: model) else { return 0 }
        let oneHour = min(max(0, cacheWrite1h), cacheWrite)
        return input * rate.input
            + cacheRead * rate.cacheRead
            + (cacheWrite - oneHour) * rate.cacheWrite
            + oneHour * rate.cacheWrite1h
            + output * rate.output
    }
}

func number(_ value: Any?) -> Double {
    (value as? NSNumber)?.doubleValue ?? 0
}

func finiteNumber(_ value: Any?) -> Double? {
    guard let number = value as? NSNumber else { return nil }
    let double = number.doubleValue
    return double.isFinite ? double : nil
}
