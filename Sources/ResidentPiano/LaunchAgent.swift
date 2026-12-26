import Foundation

/// launchd のユーザーエージェントとして常駐するための登録と、起動の引き継ぎ。
enum LaunchAgent {
    static let label = "com.euphmat.ResidentPiano"
    /// 動いている本体に、二重に開かれたことを知らせる通知。
    static let reopenNotification = Notification.Name("com.euphmat.ResidentPiano.reopen")

    private static let loginDisabledKey = "launchAtLoginDisabled"

    static var isRunningAsAgent: Bool {
        ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label
    }

    /// ログイン時に自動で起動するか。
    static var launchesAtLogin: Bool {
        get { !UserDefaults.standard.bool(forKey: loginDisabledKey) }
        set {
            UserDefaults.standard.set(!newValue, forKey: loginDisabledKey)
            // 登録済みのジョブは今のログイン中そのまま生かし、次のログインで読む plist だけを出し入れする。
            _ = try? writePropertyList()
        }
    }

    /// 自分が launchd の管理下にないアプリなら、登録して引き継ぐ。引き継げたら true。
    static func handOffIfNeeded() -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app",
              !isRunningAsAgent,
              !CommandLine.arguments.contains("--foreground")
        else { return false }

        do {
            let changed = try writePropertyList()
            if isLoaded && !changed {
                launchctl("kickstart", "\(domain)/\(label)")
                DistributedNotificationCenter.default().postNotificationName(
                    reopenNotification, object: nil, userInfo: nil, deliverImmediately: true)
                return true
            }
            if isLoaded { launchctl("bootout", "\(domain)/\(label)") }
            return bootstrap()
        } catch {
            Log.error("launchd に登録できませんでした: \(error)")
            return false
        }
    }

    // MARK: launchd

    private static var domain: String { "gui/\(getuid())" }

    private static var isLoaded: Bool { launchctl("print", "\(domain)/\(label)") == 0 }

    /// bootout の直後は登録がしばらく断られるので、少しだけ粘る。
    private static func bootstrap() -> Bool {
        for _ in 0..<20 {
            if launchctl("bootstrap", domain, propertyListURL.path) == 0 { return true }
            if isLoaded { return true }
            usleep(250_000)
        }
        return false
    }

    @discardableResult
    private static func launchctl(_ arguments: String...) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }

    // MARK: plist

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    /// ここに置いた plist は、次のログインのときに launchd が自動で読む。
    private static var loginURL: URL { home.appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    /// 自動起動しない設定のときに、今回のログインの間だけ使う plist の置き場所。
    private static var manualURL: URL { home.appendingPathComponent("Library/Application Support/ResidentPiano/\(label).plist") }

    private static var propertyListURL: URL { launchesAtLogin ? loginURL : manualURL }

    /// 中身が変わったら true。
    @discardableResult
    private static func writePropertyList() throws -> Bool {
        guard let executable = Bundle.main.executableURL?.path else { return false }
        let contents: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            // メニューから終了したとき（終了コード 0）だけ止まり、それ以外は起動し直す。
            "KeepAlive": ["SuccessfulExit": false],
            "ThrottleInterval": 1,
            // 演奏の遅れにつながる、バックグラウンド用の速度制限を受けないようにする。
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
            "AssociatedBundleIdentifiers": [label],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
        let target = propertyListURL
        let other = target == loginURL ? manualURL : loginURL
        let changed = (try? Data(contentsOf: target)) != data
        if changed {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        }
        try? FileManager.default.removeItem(at: other)
        return changed
    }
}
