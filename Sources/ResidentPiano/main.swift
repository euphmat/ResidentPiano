import AppKit

// Finder などから開かれたときは、launchd に起動を引き継いで自分は終わる。
// 以後は launchd が見張るので、強制終了されてもすぐに立ち上がり直す。
if LaunchAgent.handOffIfNeeded() {
    exit(EXIT_SUCCESS)
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    // NSApplication は delegate を弱く持つので、動いている間はここで持ち続ける。
    withExtendedLifetime(delegate) { application.run() }
}
