import SwiftUI

/// Temporary, for the pictures only.
func zzText(_ key: LocalizedStringKey) -> String {
  let name = Mirror(reflecting: key).children.first { $0.label == "key" }?.value as? String ?? "?"
  return Bundle.main.localizedString(forKey: name, value: name, table: nil)
}

extension Text {
  init(_ key: LocalizedStringKey) { self.init(verbatim: zzText(key)) }
}

extension Label where Title == Text, Icon == Image {
  init(_ titleKey: LocalizedStringKey, systemImage name: String) {
    self.init { Text(verbatim: zzText(titleKey)) } icon: { Image(systemName: name) }
  }
}

extension Button where Label == Text {
  init(_ titleKey: LocalizedStringKey, action: @escaping @MainActor () -> Void) {
    self.init(action: action) { Text(verbatim: zzText(titleKey)) }
  }
}
