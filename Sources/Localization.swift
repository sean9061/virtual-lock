import Foundation

/// UI 文言の英日切り替え。macOS の言語設定（アプリごとの言語設定を含む）に従う。
enum Lang {
    static let isJapanese: Bool = Bundle.main.preferredLocalizations.first?.hasPrefix("ja") ?? false
}

/// 英語と日本語を並べて書き、実行時の言語で片方を返す。
func L(_ en: String, _ ja: String) -> String {
    Lang.isJapanese ? ja : en
}
