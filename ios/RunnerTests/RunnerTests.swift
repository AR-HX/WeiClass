import Foundation
import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  func testStandaloneHostNeedsNoGroupOrExtensions() {
    XCTAssertNil(IOSGroup.container)
    XCTAssertNil(IOSGroup.defaults)
    let plugins = Bundle.main.builtInPlugInsURL
    let files = plugins.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []
    XCTAssertFalse(files.contains { $0.hasSuffix(".appex") })
  }

  func testShortcutDestinationsAndRejectedLaunchURLs() throws {
    let shortcuts = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: Any]])
    let routes = shortcuts.compactMap { $0["UIApplicationShortcutItemType"] as? String }
    XCTAssertEqual(routes, ["weiclass://week", "weiclass://tasks"])
    for value in ["https://schedule", "weiclass://unknown", "weiclass://name@tasks",
                  "weiclass://week:123", "weiclass://schedule?" + String(repeating: "a", count: 4096)] {
      XCTAssertFalse(IOSLaunch.receive(value))
    }
  }
}
