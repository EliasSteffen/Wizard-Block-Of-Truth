import SwiftUI
import UIKit

// Temporary: which way of dragging works together with tapping and scrolling?
@main
struct VariantsApp: App {
  var body: some Scene { WindowGroup { Variants() } }
}

@MainActor @Observable final class Log {
  var counts: [String: Int] = [:]
  func add(_ v: Int, _ what: String) { counts["\(v) \(what)", default: 0] += 1 }
  func text(_ v: Int) -> String {
    ["tap", "began", "moved", "ended", "drop"].map { "\($0)=\(counts["\(v) \($0)", default: 0])" }.joined(separator: " ")
  }
}

struct Press: UIGestureRecognizerRepresentable {
  var simultaneous = false
  let onEvent: (String) -> Void
  final class Delegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
  }
  func makeCoordinator(converter: CoordinateSpaceConverter) -> Delegate { Delegate() }
  func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
    let r = UILongPressGestureRecognizer()
    r.minimumPressDuration = 0.3
    if simultaneous { r.delegate = context.coordinator }
    return r
  }
  func handleUIGestureRecognizerAction(_ r: UILongPressGestureRecognizer, context: Context) {
    switch r.state {
    case .began: onEvent("began")
    case .changed: onEvent("moved")
    case .ended, .cancelled, .failed: onEvent("ended")
    default: break
    }
  }
}

struct Tap: UIGestureRecognizerRepresentable {
  let action: () -> Void
  func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer { UITapGestureRecognizer() }
  func handleUIGestureRecognizerAction(_ r: UITapGestureRecognizer, context: Context) { if r.state == .ended { action() } }
}

struct Variants: View {
  @State private var log = Log()

  var body: some View {
    ScrollView {
      VStack(spacing: 6) {
        ForEach(1..<9) { v in
          VStack(spacing: 2) {
            row(v)
            Text(verbatim: log.text(v)).font(.caption).accessibilityIdentifier("log\(v)")
          }
        }
        Color.gray.frame(height: 700)
      }
      .padding(.top, 20)
    }
  }

  private func tile(_ v: Int, _ i: Int) -> some View {
    Text(verbatim: "\(v)-\(i)").frame(maxWidth: .infinity).frame(height: 58).background(.yellow).contentShape(Rectangle())
  }

  private func buttons(_ v: Int) -> some View {
    HStack {
      ForEach(0..<3) { i in
        Button { log.add(v, "tap") } label: { tile(v, i) }.buttonStyle(.plain).accessibilityIdentifier("t\(v)\(i)")
      }
    }
  }

  private func plain(_ v: Int) -> some View {
    HStack { ForEach(0..<3) { i in tile(v, i).accessibilityIdentifier("t\(v)\(i)") } }
  }

  private var sequence: SequenceGesture<LongPressGesture, DragGesture> {
    LongPressGesture(minimumDuration: 0.3).sequenced(before: DragGesture(minimumDistance: 0))
  }

  @ViewBuilder private func row(_ v: Int) -> some View {
    switch v {
    case 1: buttons(v).gesture(Press { log.add(v, $0) })
    case 2: buttons(v).gesture(Press(simultaneous: true) { log.add(v, $0) })
    case 3:
      HStack {
        ForEach(0..<3) { i in
          tile(v, i).accessibilityIdentifier("t\(v)\(i)").onTapGesture { log.add(v, "tap") }
        }
      }
      .gesture(Press { log.add(v, $0) })
    case 4: plain(v).gesture(Press { log.add(v, $0) }).gesture(Tap { log.add(v, "tap") })
    case 5: plain(v).gesture(Tap { log.add(v, "tap") }).gesture(Press { log.add(v, $0) })
    case 6:
      buttons(v).simultaneousGesture(
        sequence
          .onChanged { value in if case .second(true, let drag) = value { log.add(v, drag == nil ? "began" : "moved") } }
          .onEnded { _ in log.add(v, "ended") }
      )
    case 7:
      buttons(v).highPriorityGesture(
        sequence
          .onChanged { value in if case .second(true, let drag) = value { log.add(v, drag == nil ? "began" : "moved") } }
          .onEnded { _ in log.add(v, "ended") }
      )
    default:
      HStack {
        ForEach(0..<3) { i in
          Button { log.add(v, "tap") } label: { tile(v, i) }.buttonStyle(.plain).accessibilityIdentifier("t\(v)\(i)")
            .onDrag { log.add(v, "began"); return NSItemProvider(object: "\(i)" as NSString) }
            .onDrop(of: [.text], isTargeted: Binding(get: { false }, set: { if $0 { log.add(v, "moved") } })) { _ in
              log.add(v, "drop"); return true
            }
        }
      }
    }
  }
}
