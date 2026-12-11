import Cocoa

enum ScreenLocker {
    /// 画面をロックする。macOS 標準の「画面をロック」(⌃⌘Q) と同じ動作。
    static func lock() {
        typealias LockFn = @convention(c) () -> Void
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let sym = dlsym(handle, "SACLockScreenImmediate") {
            unsafeBitCast(sym, to: LockFn.self)()
            return
        }
        // 予備: ⌃⌘Q を送る
        let src = CGEventSource(stateID: .hidSystemState)
        let q: CGKeyCode = 12
        let down = CGEvent(keyboardEventSource: src, virtualKey: q, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: q, keyDown: false)
        down?.flags = [.maskCommand, .maskControl]
        up?.flags = [.maskCommand, .maskControl]
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
