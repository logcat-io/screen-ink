import Foundation

/// 앱 화면 글자의 언어. 맥 언어(또는 시스템 설정 → 언어 및 지역 → 앱별 언어)가 한국어면 한국어, 그 밖에는 영어.
/// 번들의 ko.lproj·en.lproj 중 macOS가 고른 쪽을 따른다. 확인용으로 SCREENINK_LANG=ko|en을 주면 그 언어로 고정한다.
enum L10n {
    static let isKorean: Bool = {
        if let forced = ProcessInfo.processInfo.environment["SCREENINK_LANG"] { return forced.hasPrefix("ko") }
        return Bundle.main.preferredLocalizations.first?.hasPrefix("ko") ?? false
    }()
}

/// 한 문장의 한국어·영어. 두 문장을 한자리에 둬서 한쪽만 고치는 일을 막는다.
func L(_ ko: String, _ en: String) -> String { L10n.isKorean ? ko : en }
