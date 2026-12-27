import SwiftUI

public struct IncognitoEyes: View {
  public enum Size {
    public static let bar: CGFloat = 28
    public static let pill: CGFloat = 22.75
    public static let searchToggle: CGFloat = 15.6
  }

  public enum Look {
    case drawn
    case system
  }

  let isOpen: Bool
  let size: CGFloat
  let look: Look

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var squash: CGFloat = 1
  @State private var lidsShown = false

  public init(isOpen: Bool = true, size: CGFloat, look: Look = .drawn) {
    self.isOpen = isOpen
    self.size = size
    self.look = look
  }

  public var body: some View {
    ZStack {
      openEyes
        .scaleEffect(x: 1, y: squash, anchor: .center)
        .opacity(lidsShown ? 0 : 1)
      lids
        .opacity(lidsShown ? 1 : 0)
    }
    .accessibilityHidden(true)
    .onAppear { settle(open: isOpen) }
    .onChange(of: isOpen) { _, open in animate(open: open) }
  }

  @ViewBuilder
  private var openEyes: some View {
    switch look {
    case .drawn:
      OpenEyes()
        .fill(style: FillStyle(eoFill: true))
        .frame(width: size * 1.2, height: size * 1.2 * EyeGrid.aspect)
    case .system:
      Image(systemName: "eyes")
        .font(.system(size: size))
    }
  }

  @ViewBuilder
  private var lids: some View {
    switch look {
    case .drawn:
      ShutEyes()
        .stroke(style: StrokeStyle(lineWidth: max(size * 1.2 * EyeGrid.lidStroke / EyeGrid.box.width, 1), lineCap: .round))
        .frame(width: size * 1.2, height: size * 1.2 * EyeGrid.aspect)
    case .system:
      ClosedLids()
        .stroke(style: StrokeStyle(lineWidth: max(0.09 * size, 1), lineCap: .round))
        .frame(width: size * 1.2, height: size * 0.6)
    }
  }

  private func settle(open: Bool) {
    squash = open ? 1 : 0.08
    lidsShown = !open
  }

  private func animate(open: Bool) {
    if reduceMotion {
      withAnimation(Motion.fade) { settle(open: open) }
      return
    }
    withAnimation(Motion.snap.animation) { squash = open ? 1 : 0.08 }
    withAnimation(Motion.fade.delay(open ? 0 : Motion.fadeDuration / 2)) { lidsShown = !open }
  }
}

nonisolated enum EyeGrid {
  static let box = CGRect(x: 1.05, y: 3.85, width: 13.9, height: 8.35)
  static let aspect = box.height / box.width
  static let lidStroke: CGFloat = 1.7

  static func transform(into rect: CGRect) -> CGAffineTransform {
    let scale = min(rect.width / box.width, rect.height / box.height)
    return CGAffineTransform(translationX: rect.midX, y: rect.midY)
      .scaledBy(x: scale, y: scale)
      .translatedBy(x: -box.midX, y: -box.midY)
  }
}

nonisolated struct OpenEyes: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    for left in [1.05, 8.55] {
      let right = left + 6.4
      path.move(to: CGPoint(x: left, y: 4.95))
      path.addCurve(to: CGPoint(x: left + 1.1, y: 3.85), control1: CGPoint(x: left, y: 4.3), control2: CGPoint(x: left + 0.45, y: 3.85))
      path.addLine(to: CGPoint(x: right - 1.1, y: 3.85))
      path.addCurve(to: CGPoint(x: right, y: 4.95), control1: CGPoint(x: right - 0.45, y: 3.85), control2: CGPoint(x: right, y: 4.3))
      path.addLine(to: CGPoint(x: right, y: 9))
      path.addArc(center: CGPoint(x: left + 3.2, y: 9), radius: 3.2, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
      path.closeSubpath()
      path.addEllipse(in: CGRect(x: left + 0.95, y: 5.2, width: 2.7, height: 3))
    }
    return path.applying(EyeGrid.transform(into: rect))
  }
}

nonisolated struct ShutEyes: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    for left in [1.9, 9.4] {
      path.move(to: CGPoint(x: left, y: 7))
      path.addCurve(to: CGPoint(x: left + 4.7, y: 7), control1: CGPoint(x: left + 0.7, y: 10.1), control2: CGPoint(x: left + 4, y: 10.1))
    }
    return path.applying(EyeGrid.transform(into: rect))
  }
}

nonisolated struct ClosedLids: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    let y = rect.minY + rect.height * 0.3
    for share in [0.27, 0.73] {
      let center = rect.minX + rect.width * share
      path.move(to: CGPoint(x: center - rect.width * 0.16, y: y))
      path.addQuadCurve(
        to: CGPoint(x: center + rect.width * 0.16, y: y),
        control: CGPoint(x: center, y: y + rect.height * 0.4)
      )
    }
    return path
  }
}

#Preview("Incognito Eyes") {
  @Previewable @State var open = true
  VStack(spacing: Spacing.large) {
    IncognitoEyes(isOpen: open, size: IncognitoEyes.Size.bar)
    IncognitoEyes(isOpen: open, size: IncognitoEyes.Size.searchToggle)
    Button(open ? "Close" : "Open") { open.toggle() }
  }
  .padding()
}
