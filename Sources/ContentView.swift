import SwiftUI

struct ContentView: View {
    @EnvironmentObject var guardian: GuardController

    @AppStorage(SettingsKey.mode) private var modeRaw = GestureMode.keys.rawValue
    @AppStorage(SettingsKey.passphrase) private var passphrase = ""
    @AppStorage(SettingsKey.corners) private var cornersRaw = "TL,TR,BR"
    @AppStorage(SettingsKey.grace) private var grace = 5
    @AppStorage(SettingsKey.timeout) private var timeout = 6.0
    @AppStorage(SettingsKey.tolerance) private var tolerance = 40.0
    @AppStorage(SettingsKey.keepAwake) private var keepAwake = true
    @AppStorage(SettingsKey.practice) private var practice = false
    @AppStorage(SettingsKey.sound) private var sound = true

    @State private var showPass = false

    private var mode: GestureMode { GestureMode(rawValue: modeRaw) ?? .keys }
    private var corners: [Corner] { Corner.decode(cornersRaw) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            settings
                .disabled(guardian.isActive)
                .opacity(guardian.isActive ? 0.45 : 1)
        }
        .frame(width: 380)
    }

    // MARK: Header (ON/OFF)

    private var header: some View {
        VStack(spacing: 14) {
            if !guardian.accessibilityGranted {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("入力の監視には「アクセシビリティ」の許可が必要です")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("許可する") { guardian.requestAccessibility() }
                        .controlSize(.small)
                }
                .padding(10)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Button(action: { guardian.toggle() }) {
                ZStack {
                    Circle()
                        .fill(buttonColor.gradient)
                        .shadow(color: buttonColor.opacity(0.4), radius: 10, y: 4)
                    VStack(spacing: 4) {
                        Image(systemName: buttonIcon)
                            .font(.system(size: 38, weight: .semibold))
                        Text(buttonLabel)
                            .font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(.white)
                }
                .frame(width: 124, height: 124)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)

            Text(statusText)
                .font(.headline)
            Text(subText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 30, alignment: .top)
        }
        .padding(20)
    }

    private var buttonColor: Color {
        switch guardian.state {
        case .off: return .gray
        case .countdown: return .orange
        case .armed, .verifying: return .green
        }
    }

    private var buttonIcon: String {
        switch guardian.state {
        case .off: return "lock.open"
        case .countdown: return "timer"
        case .armed, .verifying: return "lock.shield"
        }
    }

    private var buttonLabel: String {
        switch guardian.state {
        case .off: return "OFF"
        case .countdown(let n): return "\(n)"
        case .armed, .verifying: return "ON"
        }
    }

    private var statusText: String {
        switch guardian.state {
        case .off: return "停止中"
        case .countdown(let n): return "\(n) 秒後に監視を開始"
        case .armed: return practice ? "監視中（練習モード）" : "監視中"
        case .verifying: return "解除ジェスチャーを確認中…"
        }
    }

    private var subText: String {
        switch guardian.state {
        case .off:
            if let err = guardian.validationError() { return err }
            return guardian.message.isEmpty ? "ボタンを押すと、猶予時間のあと監視を始めます" : guardian.message
        case .countdown:
            return "手を離してください。もう一度押すと取り消します"
        case .armed, .verifying:
            return mode == .keys
                ? "解除キーを入力すると停止します。それ以外の操作でロックします"
                : "設定した順に画面の角へカーソルを動かすと停止します"
        }
    }

    // MARK: Settings

    private var settings: some View {
        Form {
            Section("解除ジェスチャー") {
                Picker("方式", selection: $modeRaw) {
                    ForEach(GestureMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)

                if mode == .keys {
                    HStack {
                        Group {
                            if showPass {
                                TextField("解除キー", text: $passphrase, prompt: Text("例: open123"))
                            } else {
                                SecureField("解除キー", text: $passphrase, prompt: Text("例: open123"))
                            }
                        }
                        .onChange(of: passphrase) { _, new in
                            let cleaned = String(new.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
                            if cleaned != new { passphrase = cleaned }
                        }
                        Button { showPass.toggle() } label: {
                            Image(systemName: showPass ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                    }
                    Text("英数字のみ。大文字小文字は区別しません")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text("マウスの揺れ許容")
                        Slider(value: $tolerance, in: 0...200, step: 10)
                        Text("\(Int(tolerance))px").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                } else {
                    cornerEditor
                }

                LabeledContent("入力の制限時間") {
                    HStack {
                        Text("\(Int(timeout)) 秒").monospacedDigit()
                        Stepper("", value: $timeout, in: 2...30, step: 1).labelsHidden()
                    }
                }
            }

            Section("動作") {
                LabeledContent("開始までの猶予") {
                    HStack {
                        Text("\(grace) 秒").monospacedDigit()
                        Stepper("", value: $grace, in: 0...30).labelsHidden()
                    }
                }
                Toggle("監視中は画面をスリープさせない", isOn: $keepAwake)
                Toggle("解除・判定時に音を鳴らす", isOn: $sound)
                Toggle("練習モード（ロックせず判定だけ）", isOn: $practice)
            }

            if !guardian.records.isEmpty {
                Section("ロック履歴") {
                    ForEach(guardian.records.prefix(5)) { r in
                        HStack {
                            Text(GuardController.timeString(r.date)).monospacedDigit()
                            Spacer()
                            Text(r.practice ? "練習・\(r.reason)" : r.reason)
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: mode == .keys ? 500 : 525)
    }

    private var cornerEditor: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.secondary.opacity(0.6), lineWidth: 1.5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.4)))
                    .frame(width: 128, height: 82)
                ForEach(Corner.allCases) { c in
                    cornerButton(c)
                        .offset(cornerOffset(c))
                }
            }
            .frame(width: 150, height: 104)

            VStack(alignment: .leading, spacing: 6) {
                Text(corners.isEmpty ? "角をクリックして順番を登録" : corners.map(\.name).joined(separator: " → "))
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("同じ角を続けて使うことはできません")
                    .font(.caption).foregroundStyle(.secondary)
                Button("リセット") { cornersRaw = "" }
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    private func cornerButton(_ c: Corner) -> some View {
        let indices = corners.enumerated().filter { $0.element == c }.map { String($0.offset + 1) }
        return Button {
            var list = corners
            guard list.last != c, list.count < 8 else { return }
            list.append(c)
            cornersRaw = Corner.encode(list)
        } label: {
            ZStack {
                Circle().fill(indices.isEmpty ? Color.secondary.opacity(0.25) : Color.accentColor)
                Text(indices.isEmpty ? c.arrow : indices.joined(separator: ","))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(indices.isEmpty ? Color.primary : Color.white)
            }
            .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
    }

    private func cornerOffset(_ c: Corner) -> CGSize {
        let x: CGFloat = 64, y: CGFloat = 41
        switch c {
        case .topLeft: return CGSize(width: -x, height: -y)
        case .topRight: return CGSize(width: x, height: -y)
        case .bottomRight: return CGSize(width: x, height: y)
        case .bottomLeft: return CGSize(width: -x, height: y)
        }
    }
}
