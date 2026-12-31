import SwiftUI

// MARK: - Buttons

/// Large action with pointed ends. One primary action per screen.
struct WizardButtonStyle: ButtonStyle {
  enum Kind {
    case primary
    case secondary
  }

  var kind: Kind = .primary
  /// Takes the whole width; otherwise only as wide as the label.
  var fillsWidth = true

  func makeBody(configuration: Configuration) -> some View {
    WizardButtonBody(configuration: configuration, kind: kind, fillsWidth: fillsWidth)
  }
}

private struct WizardButtonBody: View {
  let configuration: ButtonStyleConfiguration
  let kind: WizardButtonStyle.Kind
  let fillsWidth: Bool

  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    configuration.label
      .labelStyle(WizardButtonLabelStyle())
      .font(.headline)
      .multilineTextAlignment(.center)
      .foregroundStyle(kind == .primary ? WizardColor.onAccent : WizardColor.text)
      .padding(.horizontal, 24)
      .padding(.vertical, 8)
      .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 56)
      .background(kind == .primary ? WizardColor.accent : WizardColor.raised, in: PointedBarShape())
      .contentShape(PointedBarShape())
      .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

private struct WizardButtonLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 10) {
      configuration.icon
      configuration.title
    }
  }
}

extension ButtonStyle where Self == WizardButtonStyle {
  static var wizardPrimary: WizardButtonStyle { WizardButtonStyle(kind: .primary) }
  static var wizardSecondary: WizardButtonStyle { WizardButtonStyle(kind: .secondary) }
  static var wizardCompact: WizardButtonStyle { WizardButtonStyle(kind: .secondary, fillsWidth: false) }
}

// MARK: - Pictures and texts

/// One of the app's own symbols (`glyph.*`), drawn in the current foreground color.
struct Glyph: View {
  let name: String
  @ScaledMetric private var size: CGFloat

  init(_ name: String, size: CGFloat = 22) {
    self.name = name
    _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
  }

  var body: some View {
    Image("glyph.\(name)")
      .renderingMode(.template)
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}

/// Decorative picture from `Assets.xcassets/Illustrations`.
struct Illustration: View {
  let name: String
  var width: CGFloat
  var height: CGFloat

  var body: some View {
    Image(name)
      .resizable()
      .scaledToFit()
      .frame(width: width, height: height)
      .accessibilityHidden(true)
  }
}

struct SectionTitle: View {
  let key: LocalizedStringKey
  var detail: String?

  init(_ key: LocalizedStringKey, detail: String? = nil) {
    self.key = key
    self.detail = detail
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(key)
        .font(WizardFont.section)
        .foregroundStyle(WizardColor.text)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      if let detail {
        Text(verbatim: detail)
          .font(.footnote)
          .foregroundStyle(WizardColor.muted)
          .multilineTextAlignment(.trailing)
      }
    }
  }
}

/// A hint about the rules or the state of the round.
struct WizardNote: View {
  let text: String
  var glyph = "quill"
  var tint: Color = WizardColor.magenta

  var body: some View {
    HStack(spacing: 12) {
      Glyph(glyph, size: 22)
        .foregroundStyle(tint)
      Text(verbatim: text)
        .font(.subheadline)
        .foregroundStyle(WizardColor.text)
        .fixedSize(horizontal: false, vertical: true)
    }
    .wizardCard(padding: 14, fill: WizardColor.raised)
    .accessibilityElement(children: .combine)
  }
}

/// Picture, title, text and an optional action for a screen without content.
struct WizardEmptyState<Actions: View>: View {
  let illustration: String
  let title: LocalizedStringKey
  let message: LocalizedStringKey
  @ViewBuilder var actions: () -> Actions

  var body: some View {
    VStack(spacing: 14) {
      Illustration(name: illustration, width: 260, height: 168)
      Text(title)
        .font(WizardFont.title)
        .foregroundStyle(WizardColor.text)
        .accessibilityAddTraits(.isHeader)
      Text(message)
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
        .fixedSize(horizontal: false, vertical: true)
      actions()
        .padding(.top, 6)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.vertical, 24)
  }
}

extension WizardEmptyState where Actions == EmptyView {
  init(illustration: String, title: LocalizedStringKey, message: LocalizedStringKey) {
    self.init(illustration: illustration, title: title, message: message) { EmptyView() }
  }
}

// MARK: - Segments

/// Choice between a few options, all visible. Options wrap onto two lines when their labels are long.
struct WizardSegments<Value: Hashable>: View {
  struct Option: Identifiable {
    let value: Value
    let title: LocalizedStringKey

    var id: Value { value }
  }

  let label: LocalizedStringKey
  let options: [Option]
  @Binding var selection: Value

  init(_ label: LocalizedStringKey, selection: Binding<Value>, options: [(Value, LocalizedStringKey)]) {
    self.label = label
    self.options = options.map { Option(value: $0.0, title: $0.1) }
    _selection = selection
  }

  var body: some View {
    HStack(spacing: 4) {
      ForEach(options) { option in
        let isSelected = option.value == selection
        Button {
          selection = option.value
        } label: {
          Text(option.title)
            .font(.footnote.weight(.semibold))
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isSelected ? WizardColor.onAccent : WizardColor.text)
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
            .background(
              isSelected ? WizardColor.accent : .clear,
              in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(4)
    .fixedSize(horizontal: false, vertical: true)
    .background(WizardColor.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .sensoryFeedback(.selection, trigger: selection)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(label))
  }
}

// MARK: - Rounds

/// One mark per planned round: finished, open, still to come.
struct RoundMarks: View {
  let finished: Int
  let total: Int

  var body: some View {
    HStack(spacing: total > 12 ? 3 : 4) {
      ForEach(0..<max(0, total), id: \.self) { index in
        PointedBarShape(point: 3)
          .fill(color(at: index))
          .frame(maxWidth: .infinity)
          .frame(height: 8)
      }
    }
    .accessibilityHidden(true)
  }

  private func color(at index: Int) -> Color {
    if index < finished { return WizardColor.amber }
    return index == finished ? WizardColor.accent : WizardColor.line
  }
}

// MARK: - Numbers

/// Keys for 0…`maximum`. The forbidden number is struck through, the suggested one outlined.
struct NumberGrid: View {
  let maximum: Int
  let selected: Int?
  var forbidden: Int?
  var suggested: Int?
  var isDisabled = false
  let onSelect: (Int) -> Void

  private var columns: [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 8), count: maximum > 11 ? 5 : 4)
  }

  var body: some View {
    LazyVGrid(columns: columns, spacing: 8) {
      ForEach(0...max(0, maximum), id: \.self) { number in
        NumberKey(
          number: number,
          maxWidth: 59,
          isSelected: number == selected,
          isForbidden: number == forbidden,
          isSuggested: number == suggested
        ) { onSelect(number) }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
      }
    }
    .sensoryFeedback(.impact(weight: .light), trigger: selected)
  }
}

/// Keys for 0…`maximum` in centered rows, for a screen that also has to show the cards. A tap is the decision.
struct NumberRows: View {
  let maximum: Int
  var forbidden: Int?
  let onSelect: (Int) -> Void

  private static let maximumPerRow = 7

  private var rows: [[Int]] {
    let numbers = Array(0...max(0, maximum))
    let rowCount = (numbers.count + Self.maximumPerRow - 1) / Self.maximumPerRow
    let perRow = (numbers.count + rowCount - 1) / rowCount
    return stride(from: 0, to: numbers.count, by: perRow).map { Array(numbers[$0..<min($0 + perRow, numbers.count)]) }
  }

  var body: some View {
    let rows = rows
    VStack(spacing: 6) {
      ForEach(rows, id: \.first) { row in
        HStack(spacing: 6) {
          ForEach(row, id: \.self) { number in
            NumberKey(number: number, maxWidth: rows.count > 1 ? 44 : 60, isForbidden: number == forbidden) {
              onSelect(number)
            }
          }
        }
      }
    }
    // The keys are as high as their width asks for.
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// A regular hexagon with a number.
private struct NumberKey: View {
  let number: Int
  let maxWidth: CGFloat
  var isSelected = false
  var isForbidden = false
  var isSuggested = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HexagonShape()
        .fill(isSelected ? WizardColor.accent : WizardColor.raised)
        .overlay {
          if isSuggested, !isSelected {
            HexagonShape().strokeBorder(WizardColor.amber, lineWidth: 2)
          }
        }
        .overlay {
          Text(verbatim: "\(number)")
            .font(maxWidth > 50 ? WizardFont.title : WizardFont.section)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(isSelected ? WizardColor.onAccent : isForbidden ? WizardColor.muted : WizardColor.text)
            .padding(.horizontal, 6)
        }
        .overlay {
          if isForbidden {
            Capsule()
              .fill(WizardColor.ember)
              .frame(width: maxWidth * 0.7, height: 4)
              .rotationEffect(.degrees(-38))
          }
        }
        .aspectRatio(1 / 1.12, contentMode: .fit)
        .frame(maxWidth: maxWidth, maxHeight: maxWidth * 1.12)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(isForbidden)
    .accessibilityLabel(Text(verbatim: "\(number)"))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityHint(isForbidden ? Text("UI.NumberGrid.Forbidden.AccessibilityHint") : Text(verbatim: ""))
  }
}

/// "− 3 +" for values that need no keyboard.
struct WizardStepper: View {
  let label: LocalizedStringKey
  @Binding var value: Int
  let range: ClosedRange<Int>

  init(_ label: LocalizedStringKey, value: Binding<Int>, in range: ClosedRange<Int>) {
    self.label = label
    _value = value
    self.range = range
  }

  var body: some View {
    HStack(spacing: 4) {
      Text(label)
        .font(.subheadline)
        .foregroundStyle(WizardColor.muted)
      Spacer(minLength: 8)
      button("minus", offset: -1)
      Text(verbatim: "\(value)")
        .font(WizardFont.section)
        .foregroundStyle(WizardColor.text)
        .frame(minWidth: 32)
        .contentTransition(.numericText(value: Double(value)))
      button("plus", offset: 1)
    }
    .sensoryFeedback(.selection, trigger: value)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(label))
    .accessibilityValue(Text(verbatim: "\(value)"))
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment:
        change(by: 1)
      case .decrement:
        change(by: -1)
      @unknown default:
        break
      }
    }
  }

  private func button(_ symbol: String, offset: Int) -> some View {
    Button {
      change(by: offset)
    } label: {
      Image(systemName: symbol)
        .font(.subheadline.weight(.bold))
        .foregroundStyle(WizardColor.text)
        .frame(width: 40, height: 40 * 1.12)
        .background(WizardColor.raised, in: HexagonShape())
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!range.contains(value + offset))
    .opacity(range.contains(value + offset) ? 1 : 0.4)
  }

  private func change(by offset: Int) {
    guard range.contains(value + offset) else { return }
    withAnimation(.snappy) { value += offset }
  }
}
