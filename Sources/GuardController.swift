import Cocoa
import ApplicationServices
import IOKit.pwr_mgt

// MARK: - Settings types

enum GestureMode: String, CaseIterable, Identifiable {
    case keys
    case corners
    var id: String { rawValue }
    var label: String {
        switch self {
        case .keys: return L("Secret keys", "キー入力")
        case .corners: return L("Corner trace", "四隅をなぞる")
        }
    }
}

enum Corner: String, CaseIterable, Identifiable {
    case topLeft = "TL", topRight = "TR", bottomRight = "BR", bottomLeft = "BL"
    var id: String { rawValue }
    var arrow: String {
        switch self {
        case .topLeft: return "↖"
        case .topRight: return "↗"
        case .bottomRight: return "↘"
        case .bottomLeft: return "↙"
        }
    }

    var name: String {
        switch self {
        case .topLeft: return L("Top-left", "左上")
        case .topRight: return L("Top-right", "右上")
        case .bottomRight: return L("Bottom-right", "右下")
        case .bottomLeft: return L("Bottom-left", "左下")
        }
    }

    static func decode(_ s: String) -> [Corner] {
        s.split(separator: ",").compactMap { Corner(rawValue: String($0)) }
    }
    static func encode(_ list: [Corner]) -> String {
        list.map(\.rawValue).joined(separator: ",")
    }
}

enum SettingsKey {
    static let mode = "gestureMode"
    static let passphrase = "passphrase"
    static let corners = "cornerSequence"
    static let grace = "graceSeconds"
    static let timeout = "gestureTimeout"
    static let tolerance = "moveTolerance"
    static let keepAwake = "keepAwake"
    static let practice = "practiceMode"
    static let sound = "playSound"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            mode: GestureMode.keys.rawValue,
            passphrase: "",
            corners: "TL,TR,BR",
            grace: 5,
            timeout: 6.0,
            tolerance: 40.0,
            keepAwake: true,
            practice: false,
            sound: true,
        ])
    }
}

private struct ArmConfig {
    var mode: GestureMode
    var passphrase: [Character]
    var corners: [Corner]
    var timeout: Double
    var tolerance: Double
    var keepAwake: Bool
    var practice: Bool
    var sound: Bool

    static func load() -> ArmConfig {
        let d = UserDefaults.standard
        return ArmConfig(
            mode: GestureMode(rawValue: d.string(forKey: SettingsKey.mode) ?? "") ?? .keys,
            passphrase: Array((d.string(forKey: SettingsKey.passphrase) ?? "").lowercased()),
            corners: Corner.decode(d.string(forKey: SettingsKey.corners) ?? ""),
            timeout: max(1, d.double(forKey: SettingsKey.timeout)),
            tolerance: max(0, d.double(forKey: SettingsKey.tolerance)),
            keepAwake: d.bool(forKey: SettingsKey.keepAwake),
            practice: d.bool(forKey: SettingsKey.practice),
            sound: d.bool(forKey: SettingsKey.sound)
        )
    }
}

enum GuardState: Equatable {
    case off
    case countdown(Int)
    case armed       // 監視中、まだ何も入力なし
    case verifying   // ジェスチャー入力中
}

struct LockRecord: Identifiable {
    let id = UUID()
    let date: Date
    let reason: String
    let practice: Bool
}

// MARK: - Controller

@MainActor
final class GuardController: ObservableObject {
    static let shared = GuardController()

    @Published private(set) var state: GuardState = .off
    @Published private(set) var message: String = ""
    @Published private(set) var records: [LockRecord] = []
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var countdownTimer: Timer?
    private var gestureTimer: Timer?
    private var trustPoller: Timer?
    private var sleepAssertion: IOPMAssertionID = 0
    private var hasSleepAssertion = false

    private var config = ArmConfig.load()
    private var progress = 0
    private var movedDistance: Double = 0
    private var lastCorner: Corner?

    private init() {
        #if SCREENSHOTS
        // README 用の撮影ビルド専用（scripts/screenshots.sh）。入力の監視は行わず、表示だけを再現する。
        accessibilityGranted = true
        switch UserDefaults.standard.string(forKey: "ScreenshotState") {
        case "armed": state = .armed
        case "countdown": state = .countdown(3)
        default: break
        }
        return
        #endif
        trustPoller = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                let t = AXIsProcessTrusted()
                if t != GuardController.shared.accessibilityGranted {
                    GuardController.shared.accessibilityGranted = t
                }
            }
        }
    }

    var isActive: Bool { state != .off }

    // MARK: Public actions

    func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        accessibilityGranted = AXIsProcessTrustedWithOptions(opts)
        if !accessibilityGranted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 設定が有効かどうか。問題があれば理由を返す。
    func validationError() -> String? {
        let c = ArmConfig.load()
        switch c.mode {
        case .keys:
            if c.passphrase.count < 2 { return L("Set a secret key of at least 2 characters", "解除キーを2文字以上で設定してください") }
        case .corners:
            if c.corners.count < 2 { return L("Choose at least 2 corners to trace", "なぞる角を2つ以上設定してください") }
        }
        return nil
    }

    func toggle() {
        if isActive { cancel() } else { start() }
    }

    func start() {
        guard state == .off else { return }
        if let err = validationError() { message = err; return }
        guard AXIsProcessTrusted() else {
            accessibilityGranted = false
            message = L("Accessibility permission is required", "アクセシビリティの許可が必要です")
            requestAccessibility()
            return
        }
        config = ArmConfig.load()
        let grace = max(0, UserDefaults.standard.integer(forKey: SettingsKey.grace))
        message = ""
        if grace == 0 { arm(); return }
        state = .countdown(grace)
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { GuardController.shared.tickCountdown() }
        }
    }

    /// カウントダウン中のみ有効（監視開始後はウィンドウを触る＝ロックになる）
    func cancel() {
        countdownTimer?.invalidate(); countdownTimer = nil
        stopMonitoring()
        state = .off
        message = L("Stopped", "停止しました")
    }

    // MARK: Arming

    private func tickCountdown() {
        guard case .countdown(let n) = state else { return }
        if n <= 1 {
            countdownTimer?.invalidate(); countdownTimer = nil
            arm()
        } else {
            state = .countdown(n - 1)
        }
    }

    private func arm() {
        progress = 0
        movedDistance = 0
        lastCorner = nil
        guard startTap() else {
            state = .off
            message = L("Could not start watching input. Check the Accessibility setting.", "入力の監視を開始できませんでした（アクセシビリティ設定を確認してください）")
            return
        }
        if config.keepAwake { acquireAwake() }
        state = .armed
        message = config.practice ? L("Watching (practice mode)", "練習モードで監視中") : L("Watching", "監視中")
    }

    private func startTap() -> Bool {
        let mask = CGEventMask.max  // すべてのイベント
        let callback: CGEventTapCallBack = { _, type, event, _ in
            MainActor.assumeIsolated {
                GuardController.shared.handle(type: type, event: event)
            }
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                          place: .headInsertEventTap,
                                          options: .defaultTap,
                                          eventsOfInterest: mask,
                                          callback: callback,
                                          userInfo: nil) else { return false }
        self.tap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        tapSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func stopMonitoring() {
        gestureTimer?.invalidate(); gestureTimer = nil
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        releaseAwake()
    }

    private func acquireAwake() {
        guard !hasSleepAssertion else { return }
        let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                            "VirtualLock: keep the display on while armed" as CFString,
                                            &sleepAssertion)
        hasSleepAssertion = (r == kIOReturnSuccess)
    }

    private func releaseAwake() {
        if hasSleepAssertion { IOPMAssertionRelease(sleepAssertion) }
        hasSleepAssertion = false
    }

    // MARK: Event handling

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, state == .armed || state == .verifying { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard state == .armed || state == .verifying else {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .keyDown:
            if config.mode == .keys {
                handleKey(event)
            } else {
                trigger(L("Key press", "キー入力"))
            }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            if config.mode == .keys {
                let dx = event.getDoubleValueField(.mouseEventDeltaX)
                let dy = event.getDoubleValueField(.mouseEventDeltaY)
                movedDistance += (dx * dx + dy * dy).squareRoot()
                if movedDistance > config.tolerance { trigger(L("Mouse / trackpad", "マウス／トラックパッド操作")) }
            } else {
                handleMove(event.location)
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            trigger(L("Click", "クリック"))
        case .scrollWheel:
            trigger(L("Scroll", "スクロール"))
        default:
            // keyUp / flagsChanged / mouseUp / トラックパッドのジェスチャー系などは握りつぶすだけ
            break
        }
        // 監視中の入力は前面のアプリに届けない
        return nil
    }

    private func beginVerifyingIfNeeded() {
        guard state == .armed else { return }
        state = .verifying
        gestureTimer = Timer.scheduledTimer(withTimeInterval: config.timeout, repeats: false) { _ in
            MainActor.assumeIsolated { GuardController.shared.trigger(L("Timed out", "時間切れ")) }
        }
    }

    private func handleKey(_ event: CGEvent) {
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            trigger(L("Key held down", "キー入力（長押し）")); return
        }
        guard progress < config.passphrase.count else { return }
        let expected = config.passphrase[progress]
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let typed = Self.characters(of: event).lowercased()
        let matches = typed == String(expected) || KeyMap.character(for: keyCode) == expected
        guard matches else { trigger(L("Key press", "キー入力")); return }
        beginVerifyingIfNeeded()
        progress += 1
        if progress >= config.passphrase.count { succeed() }
    }

    private func handleMove(_ point: CGPoint) {
        beginVerifyingIfNeeded()
        guard let corner = Self.corner(at: point), corner != lastCorner else { return }
        guard progress < config.corners.count, corner == config.corners[progress] else {
            trigger(L("Wrong corner", "違う角に触れた")); return
        }
        lastCorner = corner
        progress += 1
        if progress >= config.corners.count { succeed() }
    }

    // MARK: Outcomes

    private func succeed() {
        stopMonitoring()
        state = .off
        message = L("Unlocked (\(Self.timeString(Date())))", "解除しました（\(Self.timeString(Date()))）")
        if config.sound { NSSound(named: "Glass")?.play() }
    }

    private func trigger(_ reason: String) {
        guard state == .armed || state == .verifying else { return }
        // 入力の横取りを先に止めてからロックする（失敗しても操作不能にならないように）
        stopMonitoring()
        state = .off
        records.insert(LockRecord(date: Date(), reason: reason, practice: config.practice), at: 0)
        if records.count > 20 { records.removeLast(records.count - 20) }
        if config.practice {
            message = L("Practice: would have locked (\(reason))", "練習：ロック判定（\(reason)）")
            if config.sound { NSSound(named: "Basso")?.play() }
            NSApp.activate(ignoringOtherApps: true)
        } else {
            message = L("Locked (\(reason))", "ロックしました（\(reason)）")
            DispatchQueue.main.async { ScreenLocker.lock() }
        }
    }

    // MARK: Helpers

    private static func characters(of event: CGEvent) -> String {
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &buffer)
        return String(utf16CodeUnits: buffer, count: length)
    }

    /// グローバル座標（左上原点）の点が、いずれかのディスプレイの角にあるか
    private static func corner(at p: CGPoint) -> Corner? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(p, 8, &ids, &count)
        let margin: CGFloat = 12
        for id in ids.prefix(Int(count)) {
            let b = CGDisplayBounds(id)
            let left = p.x <= b.minX + margin
            let right = p.x >= b.maxX - 1 - margin
            let top = p.y <= b.minY + margin
            let bottom = p.y >= b.maxY - 1 - margin
            if top && left { return .topLeft }
            if top && right { return .topRight }
            if bottom && right { return .bottomRight }
            if bottom && left { return .bottomLeft }
        }
        return nil
    }

    static func timeString(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "M/d HH:mm:ss"
        return f.string(from: d)
    }
}

/// IME の状態に左右されないよう、物理キーコードからも英数字を引けるようにする
enum KeyMap {
    private static let table: [Int: Character] = [
        0: "a", 11: "b", 8: "c", 2: "d", 14: "e", 3: "f", 5: "g", 4: "h", 34: "i",
        38: "j", 40: "k", 37: "l", 46: "m", 45: "n", 31: "o", 35: "p", 12: "q",
        15: "r", 1: "s", 17: "t", 32: "u", 9: "v", 13: "w", 7: "x", 16: "y", 6: "z",
        29: "0", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9",
        82: "0", 83: "1", 84: "2", 85: "3", 86: "4", 87: "5", 88: "6", 89: "7", 91: "8", 92: "9",
    ]
    static func character(for keyCode: Int) -> Character? { table[keyCode] }
}
