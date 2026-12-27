import Foundation

/// Texts that are put together in code, in the language picked in Settings. Static texts use `Text` with the key.
///
/// Views that show such a text read `@Environment(\.locale)`, so they are drawn again when the language changes.
enum AppText {
  static func string(_ key: String, fallback: String) -> String {
    AppLocalization.string(key, languageCode: AppLanguage.catalogLookupLanguageCode, fallback: fallback)
  }

  static func format(_ key: String, fallback: String, _ arguments: CVarArg...) -> String {
    String(format: string(key, fallback: fallback), locale: locale, arguments: arguments)
  }

  /// "Nora", "Nora and Max", "Nora, Max, and Tom".
  static func list(_ names: [String]) -> String {
    names.formatted(.list(type: .and).locale(locale))
  }

  static var locale: Locale {
    AppLanguage.catalogLookupLanguageCode.map { Locale(identifier: $0) } ?? .current
  }
}
