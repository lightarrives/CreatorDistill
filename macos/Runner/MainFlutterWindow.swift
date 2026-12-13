import Cocoa
import Sparkle
import FlutterMacOS
import ImageIO
import Vision
import WebKit

class MainFlutterWindow: NSWindow, WKNavigationDelegate {
  private let installer = CreatorUpdater()
  private var documentChannel: FlutterMethodChannel?
  private var cookieWarmupWebView: WKWebView?
  private var cookieStoreReady = false
  private var cookieStoreWaiters: [() -> Void] = []

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let updates = FlutterMethodChannel(name: "CreatorDistill/updates",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    updates.setMethodCallHandler { [weak self] call, result in
      guard call.method == "install" else { result(FlutterMethodNotImplemented); return }
      guard let self, let url = call.arguments as? String else { result(false); return }
      self.installer.install(url) { result($0) }
    }

    documentChannel = FlutterMethodChannel(
      name: "cn.qkfintech.zhiban/local-documents",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    documentChannel?.setMethodCallHandler { [weak self] call, result in
      if call.method == "ensureWebKitCookieStoreReady" {
        guard let self else {
          result(true)
          return
        }
        if self.cookieStoreReady {
          result(true)
          return
        }
        self.cookieStoreWaiters.append { result(true) }
        self.warmUpWebKitCookieStore()
        return
      }
      guard call.method == "recognizeCreatorImage" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let bytes = call.arguments as? FlutterStandardTypedData,
            bytes.data.count <= 10 * 1024 * 1024 else {
        result(FlutterError(code: "invalid_image", message: "图片不能超过 10 MiB", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let text = try Self.recognizeCreatorImage(bytes.data)
          DispatchQueue.main.async { result(text) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "image_ocr_failed", message: "无法识别这张图片的文字", details: nil))
          }
        }
      }
    }

    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.center()
    self.styleMask.insert(.fullSizeContentView)

    super.awakeFromNib()
    warmUpWebKitCookieStore()
  }

  /// Hydrate WKWebsiteDataStore's persistent cookies on launch before Dart checks login state.
  private func warmUpWebKitCookieStore() {
    if cookieStoreReady { return }
    if cookieWarmupWebView == nil {
      let config = WKWebViewConfiguration()
      config.websiteDataStore = .default()
      let webView = WKWebView(frame: .zero, configuration: config)
      webView.navigationDelegate = self
      cookieWarmupWebView = webView
      webView.loadHTMLString("<!doctype html>", baseURL: URL(string: "https://www.douyin.com/"))
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
        self?.completeCookieStoreWarmup()
      }
    }
  }

  private func completeCookieStoreWarmup() {
    guard !cookieStoreReady else { return }
    cookieStoreReady = true
    let waiters = cookieStoreWaiters
    cookieStoreWaiters.removeAll()
    for waiter in waiters {
      waiter()
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard webView === cookieWarmupWebView else { return }
    WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] _ in
      DispatchQueue.main.async {
        self?.completeCookieStoreWarmup()
      }
    }
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    guard webView === cookieWarmupWebView else { return }
    WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] _ in
      DispatchQueue.main.async {
        self?.completeCookieStoreWarmup()
      }
    }
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    guard webView === cookieWarmupWebView else { return }
    WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] _ in
      DispatchQueue.main.async {
        self?.completeCookieStoreWarmup()
      }
    }
  }

  private static func recognizeCreatorImage(_ data: Data) throws -> String {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
          let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
          (1...8000).contains(width), (1...8000).contains(height),
          width * height <= 24_000_000 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    let supported = try request.supportedRecognitionLanguages()
    let preferred = ["zh-Hans", "zh-Hant", "en-US"].filter(supported.contains)
    if !preferred.isEmpty { request.recognitionLanguages = preferred }
    try VNImageRequestHandler(data: data).perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    return String(lines.joined(separator: "\n").prefix(6000))
  }

  override func performClose(_ sender: Any?) {
    self.orderOut(sender)
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseUp, event.clickCount == 2 {
      let titleBarHeight: CGFloat = 40
      if event.locationInWindow.y >= self.frame.height - titleBarHeight {
        self.performZoom(nil)
        return
      }
    }
    super.sendEvent(event)
  }
}

// Flutter owns scheduling, download and confirmation. Only run Sparkle on an
// explicit restart request, with the verified file served from this process.
final class CreatorUpdater: NSObject, SPUUserDriver, SPUUpdaterDelegate {
  private var feed: String?
  private var completion: ((Bool) -> Void)?
  private var started = false
  private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                       userDriver: self, delegate: self)

  func install(_ address: String, completion: @escaping (Bool) -> Void) {
    guard self.completion == nil,
          let url = URL(string: address), url.scheme == "http", url.host == "127.0.0.1",
          url.port != nil, url.lastPathComponent == "appcast.xml",
          url.user == nil, url.password == nil else { completion(false); return }
    self.completion = completion
    feed = address
    do {
      if !started {
        try updater.start()
        started = true
        updater.automaticallyChecksForUpdates = false
      }
      updater.checkForUpdates()
    } catch { failed() }
  }

  private func failed() {
    let callback = completion
    completion = nil
    feed = nil
    callback?(false)
  }

  func feedURLString(for updater: SPUUpdater) -> String? { feed }
  func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
    NSLog("CreatorDistill update failed: %@", error.localizedDescription)
    failed()
  }
  func show(_ request: SPUUpdatePermissionRequest,
            reply: @escaping (SUUpdatePermissionResponse) -> Void) {
    reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
  }
  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
  func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState,
                       reply: @escaping (SPUUserUpdateChoice) -> Void) {
    guard completion != nil, !appcastItem.isInformationOnlyUpdate else {
      reply(.dismiss)
      failed()
      return
    }
    reply(.install)
  }
  func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
  func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
  func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
    acknowledgement()
    failed()
  }
  func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
    acknowledgement()
    failed()
  }
  func showDownloadInitiated(cancellation: @escaping () -> Void) {}
  func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
  func showDownloadDidReceiveData(ofLength length: UInt64) {}
  func showDownloadDidStartExtractingUpdate() {}
  func showExtractionReceivedProgress(_ progress: Double) {}
  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    reply(completion == nil ? .dismiss : .install)
  }
  func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool,
                            retryTerminatingApplication: @escaping () -> Void) {}
  func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
    acknowledgement()
  }
  func dismissUpdateInstallation() {}
}
