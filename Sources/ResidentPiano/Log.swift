import OSLog

/// 動作の記録。`log show --predicate 'subsystem == "com.euphmat.ResidentPiano"' --last 1h` で読める。
enum Log {
    private static let logger = Logger(subsystem: LaunchAgent.label, category: "app")

    static func notice(_ message: String) { logger.notice("\(message, privacy: .public)") }
    static func error(_ message: String) { logger.error("\(message, privacy: .public)") }
}
