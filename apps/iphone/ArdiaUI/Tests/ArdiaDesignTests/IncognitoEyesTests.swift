import Foundation
import SwiftUI
import Testing
@testable import ArdiaDesign

struct IncognitoEyesTests {
  @Test func theEyesFillTheirFrameAndShutInsideIt() {
    let frame = CGRect(x: 0, y: 0, width: 139, height: 83.5)
    let open = OpenEyes().path(in: frame).boundingRect
    #expect(abs(open.minX) < 0.5 && abs(open.minY) < 0.5)
    #expect(abs(open.width - frame.width) < 0.5 && abs(open.height - frame.height) < 0.5)
    #expect(frame.contains(ShutEyes().path(in: frame).boundingRect))
  }

  @Test func bothEyesLookLeft() {
    let frame = CGRect(x: 0, y: 0, width: 139, height: 83.5)
    let eyes = OpenEyes().path(in: frame)
    for left in [0.0, 75.0] {
      #expect(!eyes.contains(CGPoint(x: left + 23, y: 28.5), eoFill: true))
      #expect(eyes.contains(CGPoint(x: left + 50, y: 28.5), eoFill: true))
    }
  }

  @Test func theWidgetControlDrawsTheSameSymbolAsTheApp() throws {
    let iphone = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..").standardizedFileURL
    let symbol = "Symbols.xcassets/\(ArdiaSymbol.eyes).symbolset/\(ArdiaSymbol.eyes).svg"
    let app = try Data(contentsOf: iphone.appending(path: "ArdiaUI/Sources/ArdiaDesign/Resources/\(symbol)"))
    let widgets = try Data(contentsOf: iphone.appending(path: "Extensions/Widgets/\(symbol)"))
    #expect(app == widgets)
  }
}
