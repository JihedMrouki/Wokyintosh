import Foundation

/// Lenient number parse: AppleScript formats reals with the system locale's
/// decimal separator (e.g. "253,79" on French/Tunisian systems), which
/// Double() rejects. Normalize commas to dots first.
public func parseNumber(_ raw: String) -> Double {
    Double(raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0
}

/// Escapes a value for use inside an AppleScript string literal.
public func appleScriptEscaped(_ value: String) -> String {
    value
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
}
