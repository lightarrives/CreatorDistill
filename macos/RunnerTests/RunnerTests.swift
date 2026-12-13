import XCTest
@testable import 博主蒸馏

final class RunnerTests: XCTestCase {
  func testRejectsNonLocalOrMalformedUpdateRequests() {
    let updater = CreatorUpdater()
    for url in ["https://example.org/appcast.xml", "http://127.0.0.1/appcast.xml",
                "http://127.0.0.1:8000/file.dmg", "http://user@127.0.0.1:8000/appcast.xml"] {
      var result: Bool?
      updater.install(url) { result = $0 }
      XCTAssertEqual(result, false)
    }
  }

  func testNoUnattendedSparkleCheck() {
    XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "SUEnableAutomaticChecks") as? Bool, false)
    XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "SUAutomaticallyUpdate") as? Bool, false)
    XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "SUFeedURL"))
  }
}
