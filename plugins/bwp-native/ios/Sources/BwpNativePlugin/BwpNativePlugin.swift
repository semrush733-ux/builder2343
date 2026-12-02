import Foundation
import UIKit
import WebKit
import QuickLook
import LocalAuthentication
import Capacitor

/**
 Native features for iOS (BWP app shell).

 Everything that makes the app more than a plain web view lives in this plugin, so the
 generated Capacitor project (AppDelegate, storyboard) stays untouched:

  - injects src/bwp-bridge.js into the billing website and answers its requests through an
    own message handler ("bwpNative"), accepted only from the allowed https hosts
  - pull-to-refresh and the swipe-back gesture
  - status-bar strip that follows the page colour (notch / Dynamic Island safe)
  - downloads: preview with Share / Save to Files / Print (Quick Look)
  - print (AirPrint dialog) and share sheet
  - Universal Links (https://bill.bwpexperts.com/...)
  - app lock: Face ID / Touch ID / passcode when the app opens (off by default, see settings)
  - privacy cover: the app's content is hidden in the app switcher
  - home-screen quick actions (Info.plist + SceneDelegate, set up by scripts/configure-native.mjs)
  - the app's own settings screen (src/settings.html), opened from the portal menu
  - haptics for the website's navigator.vibrate()

 */
@objc(BwpNativePlugin)
public class BwpNativePlugin: CAPPlugin, CAPBridgedPlugin, QLPreviewControllerDataSource, WKScriptMessageHandlerWithReply {

    public let identifier = "BwpNativePlugin"
    public let jsName = "BwpNative"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "saveFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "printPage", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "share", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setTheme", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setRefreshAllowed", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pageReady", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setScreenSecure", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openExternal", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getLastUrl", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openSettings", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "haptic", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getAppInfo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setLockEnabled", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setLockDelay", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setPrivacyScreen", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "clearCache", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "closeSettings", returnType: CAPPluginReturnPromise)
    ]

    // App lock, privacy cover and the settings screen. Stored on the phone only.
    private static let lockKey = "bwp.lockEnabled"
    private static let lockDelayKey = "bwp.lockDelaySeconds"
    private static let privacyKey = "bwp.privacyScreen"
    private static let lockDelays = [0, 60, 300, 900]
    private static let defaultLockDelay = 60
    /// Posted by the SceneDelegate lines that scripts/configure-native.mjs adds (home-screen quick actions).
    private static let quickActionNotification = Notification.Name("BwpQuickAction")

    // Configuration (capacitor.config.ts -> plugins.BwpNative)
    private var appName = (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? "App"
    private var homeUrl = "https://bill.bwpexperts.com/login"
    private var allowedHosts: [String] = ["bill.bwpexperts.com"]
    private var brandColor = UIColor(red: 1 / 255, green: 79 / 255, blue: 74 / 255, alpha: 1)
    private var shellColor = UIColor.white
    private var pullToRefresh = true
    private var downloadExtensions: [String] = ["pdf", "csv", "xls", "xlsx", "doc", "docx", "zip"]
    private var secureScreenPaths: [String] = []
    private var latestVersionUrl = ""
    private var shareText = ""

    // State
    private var lastUrl: String?
    private var statusStrip: UIView?
    private var refreshControl: UIRefreshControl?
    private var observations: [NSKeyValueObservation] = []
    private var previewFile: URL?
    private var isSetUp = false

    // App lock state. The plugin lives as long as the app process, so this is process-wide.
    private var locked = false
    private var promptActive = false
    private var promptOnActive = false
    private var backgroundAt: Date?
    private var coverWindow: UIWindow?
    private var coverController: BwpCoverViewController?

    // MARK: - Lifecycle

    override public func load() {
        readConfig()
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(handleUniversalLink(_:)),
            name: Notification.Name.capacitorOpenUniversalLink,
            object: nil
        )
        center.addObserver(self, selector: #selector(handleQuickAction(_:)), name: BwpNativePlugin.quickActionNotification, object: nil)
        center.addObserver(self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(appWillEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        // Locked from the very start, before the page can show anything.
        locked = lockEnabled
        promptOnActive = locked
        if Thread.isMainThread {
            setUp(attempt: 0)
        } else {
            DispatchQueue.main.async { [weak self] in self?.setUp(attempt: 0) }
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func readConfig() {
        let config = getConfig()
        homeUrl = config.getString("homeUrl", homeUrl) ?? homeUrl
        if let name = config.getString("appName"), !name.isEmpty {
            appName = name
        }
        pullToRefresh = config.getBoolean("pullToRefresh", true)
        if let value = config.getString("brandColor"), let color = BwpNativePlugin.color(fromHex: value) {
            brandColor = color
        }
        if let value = config.getString("backgroundColor"), let color = BwpNativePlugin.color(fromHex: value) {
            shellColor = color
        }
        let json = config.getConfigJSON()
        if let hosts = json["allowedHosts"] as? [String], !hosts.isEmpty {
            allowedHosts = hosts.map { $0.lowercased() }
        } else if let host = URL(string: homeUrl)?.host {
            allowedHosts = [host.lowercased()]
        }
        if let list = json["downloadExtensions"] as? [String] {
            downloadExtensions = list
        }
        if let list = json["secureScreenPaths"] as? [String] {
            secureScreenPaths = list
        }
        latestVersionUrl = config.getString("latestVersionUrlIos", "") ?? ""
        shareText = config.getString("shareText", "") ?? ""
    }

    private func setUp(attempt: Int) {
        guard !isSetUp else { return }
        guard let webView = bridge?.webView else {
            // The web view is created together with the bridge; retry briefly if it is not there yet.
            if attempt < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.setUp(attempt: attempt + 1)
                }
            }
            return
        }
        isSetUp = true

        // Capacitor's own bridge is meant for the local pages; the billing website talks to this
        // plugin through this handler: webkit.messageHandlers.bwpNative.postMessage({method, args})
        webView.configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "bwpNative")

        let scriptInstalled = installBridgeScript(webView)
        BwpNativePlugin.debugLog("BwpNative: ready (bridge script \(scriptInstalled ? "installed" : "MISSING"))")

        // Native navigation feel: swipe from the left edge goes back.
        webView.allowsBackForwardNavigationGestures = true

        if pullToRefresh {
            webView.scrollView.bounces = true
            webView.scrollView.alwaysBounceVertical = true
            let control = UIRefreshControl()
            control.tintColor = brandColor
            control.addTarget(self, action: #selector(handleRefresh(_:)), for: .valueChanged)
            webView.scrollView.refreshControl = control
            refreshControl = control
        }

        installStatusStrip(on: webView)

        observations.append(webView.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
            guard !view.isLoading else { return }
            DispatchQueue.main.async { self?.refreshControl?.endRefreshing() }
        })
        observations.append(webView.observe(\.url, options: [.new]) { [weak self] view, _ in
            let current = view.url
            DispatchQueue.main.async { self?.urlChanged(current) }
        })

        if locked {
            showCover(locked: true, attempt: 0)
            if UIApplication.shared.applicationState == .active {
                promptOnActive = false
                schedulePrompt()
            }
        }
    }

    // MARK: - Bridge script

    @discardableResult
    private func installBridgeScript(_ webView: WKWebView) -> Bool {
        guard
            let file = Bundle.main.url(forResource: "bwp-bridge", withExtension: "js", subdirectory: "public"),
            let source = try? String(contentsOf: file, encoding: .utf8)
        else {
            CAPLog.print("BwpNative: public/bwp-bridge.js not found in the app bundle. Run: npx cap sync ios")
            return false
        }
        let config: [String: Any] = [
            "platform": "ios",
            "appName": appName,
            "homeUrl": homeUrl,
            "allowedHosts": allowedHosts,
            "pullToRefresh": pullToRefresh,
            "downloadExtensions": downloadExtensions,
            "secureScreenPaths": secureScreenPaths
        ]
        var json = "{}"
        if let data = try? JSONSerialization.data(withJSONObject: config, options: []),
           let text = String(data: data, encoding: .utf8) {
            json = text
        }
        // The script itself only runs on the allowed hosts (main frame).
        let script = WKUserScript(
            source: "window.__BWP_CONFIG__ = \(json);\n\(source)",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        webView.configuration.userContentController.addUserScript(script)
        return true
    }

    // MARK: - Status bar strip (safe area)

    private func installStatusStrip(on webView: WKWebView) {
        let strip = UIView()
        strip.translatesAutoresizingMaskIntoConstraints = false
        strip.isUserInteractionEnabled = false
        strip.backgroundColor = shellColor
        webView.addSubview(strip)
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: webView.topAnchor),
            strip.leadingAnchor.constraint(equalTo: webView.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: webView.trailingAnchor),
            strip.bottomAnchor.constraint(equalTo: webView.safeAreaLayoutGuide.topAnchor)
        ])
        statusStrip = strip
        applyTheme(top: shellColor, bottom: shellColor)
    }

    /// top    = colour behind the status bar (notch / Dynamic Island area)
    /// bottom = colour behind the page, visible in the home-indicator area and when the page bounces
    private func applyTheme(top: UIColor, bottom: UIColor) {
        statusStrip?.backgroundColor = top
        // Dark icons on a light strip, light icons on a dark strip.
        bridge?.statusBarStyle = BwpNativePlugin.isLight(top) ? .darkContent : .lightContent
        if let webView = bridge?.webView {
            webView.backgroundColor = bottom
            webView.scrollView.backgroundColor = bottom
            webView.underPageBackgroundColor = bottom
        }
        refreshControl?.tintColor = BwpNativePlugin.isLight(bottom) ? brandColor : UIColor.white
    }

    private func urlChanged(_ url: URL?) {
        guard let url = url else { return }
        if isAllowed(url) {
            lastUrl = url.absoluteString
        } else if url.host == nil || url.host == "localhost" {
            // Local launch / error screen.
            applyTheme(top: shellColor, bottom: shellColor)
        }
    }

    private func isAllowed(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return allowedHosts.contains(host)
    }

    // MARK: - Pull to refresh

    @objc private func handleRefresh(_ sender: UIRefreshControl) {
        guard let webView = bridge?.webView else {
            sender.endRefreshing()
            return
        }
        if let url = webView.url, isAllowed(url) {
            webView.reload()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak sender] in
            sender?.endRefreshing()
        }
    }

    // MARK: - Universal Links

    @objc private func handleUniversalLink(_ notification: Notification) {
        var target: URL?
        if let info = notification.object as? [String: Any] {
            if let url = info["url"] as? URL {
                target = url
            } else if let text = info["url"] as? String {
                target = URL(string: text)
            }
        }
        guard let url = target, isAllowed(url) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.bridge?.webView?.load(URLRequest(url: url))
        }
    }

    // MARK: - Channel between the website and this plugin

    private typealias Done = ([String: Any]?, String?) -> Void

    /// Messages from the billing website. Only the main frame of an allowed https host is answered.
    public func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
    ) {
        let origin = message.frameInfo.securityOrigin
        guard
            message.frameInfo.isMainFrame,
            origin.`protocol`.lowercased() == "https",
            allowedHosts.contains(origin.host.lowercased()),
            let body = message.body as? [String: Any],
            let method = body["method"] as? String
        else {
            replyHandler(nil, "Not allowed")
            return
        }
        let args = body["args"] as? [String: Any] ?? [:]
        handle(method, args) { result, error in
            if let error = error {
                replyHandler(nil, error)
            } else {
                replyHandler(result ?? [:], nil)
            }
        }
    }

    /// The same methods through the Capacitor bridge (used by the local launch / error screens).
    private func fromCapacitor(_ method: String, _ call: CAPPluginCall) {
        var args: [String: Any] = [:]
        if let options = call.options {
            for (key, value) in options {
                if let name = key as? String {
                    args[name] = value
                }
            }
        }
        handle(method, args) { result, error in
            if let error = error {
                call.reject(error)
            } else {
                call.resolve(result ?? [:])
            }
        }
    }

    @objc func saveFile(_ call: CAPPluginCall) { fromCapacitor("saveFile", call) }
    @objc func printPage(_ call: CAPPluginCall) { fromCapacitor("printPage", call) }
    @objc func share(_ call: CAPPluginCall) { fromCapacitor("share", call) }
    @objc func setTheme(_ call: CAPPluginCall) { fromCapacitor("setTheme", call) }
    @objc func setRefreshAllowed(_ call: CAPPluginCall) { fromCapacitor("setRefreshAllowed", call) }
    @objc func pageReady(_ call: CAPPluginCall) { fromCapacitor("pageReady", call) }
    @objc func setScreenSecure(_ call: CAPPluginCall) { fromCapacitor("setScreenSecure", call) }
    @objc func openExternal(_ call: CAPPluginCall) { fromCapacitor("openExternal", call) }
    @objc func getLastUrl(_ call: CAPPluginCall) { fromCapacitor("getLastUrl", call) }
    @objc func openSettings(_ call: CAPPluginCall) { fromCapacitor("openSettings", call) }
    @objc func haptic(_ call: CAPPluginCall) { fromCapacitor("haptic", call) }

    // MARK: - Settings screen (src/settings.html)
    // Only the app's own settings screen uses these. Every change to the app lock asks for
    // Face ID / Touch ID / the passcode first.

    @objc func getAppInfo(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else {
                call.reject("The app is not ready")
                return
            }
            call.resolve(self.appInfo())
        }
    }

    @objc func setLockEnabled(_ call: CAPPluginCall) {
        let enabled = call.getBool("enabled", false)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else {
                call.reject("The app is not ready")
                return
            }
            if enabled == self.lockEnabled {
                call.resolve(["enabled": enabled])
                return
            }
            self.authenticate(reason: enabled ? "Turn on App lock" : "Turn off App lock") { ok, message in
                guard ok else {
                    call.reject(message + " App lock was not changed.")
                    return
                }
                UserDefaults.standard.set(enabled, forKey: BwpNativePlugin.lockKey)
                self.backgroundAt = nil
                call.resolve(["enabled": enabled])
            }
        }
    }

    @objc func setLockDelay(_ call: CAPPluginCall) {
        let seconds = BwpNativePlugin.nearestLockDelay(call.getInt("seconds", BwpNativePlugin.defaultLockDelay))
        DispatchQueue.main.async { [weak self] in
            guard let self = self else {
                call.reject("The app is not ready")
                return
            }
            if !self.lockEnabled {
                UserDefaults.standard.set(seconds, forKey: BwpNativePlugin.lockDelayKey)
                call.resolve(["delay": seconds])
                return
            }
            self.authenticate(reason: "Change when App lock asks") { ok, message in
                guard ok else {
                    call.reject(message + " Nothing was changed.")
                    return
                }
                UserDefaults.standard.set(seconds, forKey: BwpNativePlugin.lockDelayKey)
                self.backgroundAt = nil
                call.resolve(["delay": seconds])
            }
        }
    }

    @objc func setPrivacyScreen(_ call: CAPPluginCall) {
        let enabled = call.getBool("enabled", true)
        UserDefaults.standard.set(enabled, forKey: BwpNativePlugin.privacyKey)
        call.resolve(["enabled": enabled])
    }

    @objc func clearCache(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            // Files only (pages, scripts, images). The login cookies and site storage stay.
            let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache, WKWebsiteDataTypeFetchCache]
            WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: Date.distantPast) {
                call.resolve()
            }
        }
    }

    @objc func closeSettings(_ call: CAPPluginCall) {
        DispatchQueue.main.async { [weak self] in
            self?.leaveSettingsPage()
            call.resolve()
        }
    }

    private func handle(_ method: String, _ args: [String: Any], _ done: @escaping Done) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else {
                done(nil, "The app is not ready")
                return
            }
            switch method {
            case "saveFile": self.doSaveFile(args, done)
            case "printPage": self.doPrintPage(args, done)
            case "share": self.doShare(args, done)
            case "setTheme": self.doSetTheme(args, done)
            case "pageReady": self.doPageReady(args, done)
            case "openExternal": self.doOpenExternal(args, done)
            case "getLastUrl": done(["url": self.lastUrl ?? self.homeUrl], nil)
            case "setRefreshAllowed":
                // iOS only triggers the refresh control from the top of the main page, so the
                // guard that Android needs is not required here.
                done([:], nil)
            case "setScreenSecure":
                // Screenshot protection hook. iOS has no public switch to block screenshots; the
                // privacy cover (app switcher) is handled by the app lock section below.
                done([:], nil)
            case "openSettings":
                self.openSettingsPage()
                done([:], nil)
            case "haptic":
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                done([:], nil)
            default: done(nil, "Unknown method: \(method)")
            }
        }
    }

    // MARK: - Native features (always called on the main thread)

    /// Saves a downloaded file and shows it in Quick Look (preview + Share / Save to Files / Print).
    private func doSaveFile(_ args: [String: Any], _ done: @escaping Done) {
        guard
            let encoded = args["data"] as? String,
            let data = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters)
        else {
            done(nil, "No file data")
            return
        }
        let name = BwpNativePlugin.safeFileName(args["name"] as? String ?? "download")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bwp-downloads", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
            let file = folder.appendingPathComponent(name)
            try data.write(to: file, options: .atomic)
            guard let presenter = bridge?.viewController else {
                done(nil, "The app is not ready to show the file")
                return
            }
            previewFile = file
            let preview = QLPreviewController()
            preview.dataSource = self
            presenter.present(preview, animated: true, completion: nil)
            done(["name": name], nil)
        } catch {
            done(nil, "Could not save the file")
        }
    }

    public func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
        return previewFile == nil ? 0 : 1
    }

    public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        let file = previewFile ?? FileManager.default.temporaryDirectory
        return file as NSURL
    }

    private func doPrintPage(_ args: [String: Any], _ done: @escaping Done) {
        guard let webView = bridge?.webView else {
            done(nil, "Nothing to print")
            return
        }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = args["title"] as? String ?? appName
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printFormatter = webView.viewPrintFormatter()
        controller.present(animated: true, completionHandler: nil)
        done([:], nil)
    }

    private func doShare(_ args: [String: Any], _ done: @escaping Done) {
        var items: [Any] = []
        if let text = args["text"] as? String, !text.isEmpty {
            items.append(text)
        }
        if let text = args["url"] as? String, !text.isEmpty, let url = URL(string: text) {
            items.append(url)
        }
        guard !items.isEmpty, let presenter = bridge?.viewController else {
            done(nil, "Nothing to share")
            return
        }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // iPad shows the sheet as a popover and needs an anchor.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        presenter.present(sheet, animated: true, completion: nil)
        done([:], nil)
    }

    private func doSetTheme(_ args: [String: Any], _ done: @escaping Done) {
        // Ignore late answers from a page that is no longer showing.
        if let top = BwpNativePlugin.color(fromHex: args["top"] as? String ?? ""),
           let url = bridge?.webView?.url, isAllowed(url) {
            let bottom = BwpNativePlugin.color(fromHex: args["bottom"] as? String ?? "") ?? top
            applyTheme(top: top, bottom: bottom)
        }
        done([:], nil)
    }

    private func doPageReady(_ args: [String: Any], _ done: @escaping Done) {
        refreshControl?.endRefreshing()
        BwpNativePlugin.debugLog("BwpNative: page ready (\(args["host"] as? String ?? "?"))")
        done([:], nil)
    }

    private func doOpenExternal(_ args: [String: Any], _ done: @escaping Done) {
        guard
            let text = args["url"] as? String,
            let url = URL(string: text),
            let scheme = url.scheme?.lowercased(),
            ["https", "http", "tel", "mailto", "sms", "whatsapp", "maps"].contains(scheme)
        else {
            done(nil, "This kind of link is not allowed")
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        done([:], nil)
    }

    // MARK: - App lock and privacy cover

    private var lockEnabled: Bool {
        return UserDefaults.standard.bool(forKey: BwpNativePlugin.lockKey)
    }

    private var lockDelay: Int {
        let stored = UserDefaults.standard.object(forKey: BwpNativePlugin.lockDelayKey) as? Int ?? BwpNativePlugin.defaultLockDelay
        return BwpNativePlugin.nearestLockDelay(stored)
    }

    /// On unless it was turned off in the settings screen.
    private var privacyEnabled: Bool {
        return UserDefaults.standard.object(forKey: BwpNativePlugin.privacyKey) as? Bool ?? true
    }

    private static func nearestLockDelay(_ seconds: Int) -> Int {
        var best = lockDelays[0]
        for option in lockDelays where abs(option - seconds) < abs(best - seconds) {
            best = option
        }
        return best
    }

    @objc private func appWillResignActive() {
        // App switcher, Control Center, an incoming call: cover the page while the app is not in front.
        if !locked && privacyEnabled {
            showCover(locked: false, attempt: 0)
        }
    }

    @objc private func appDidBecomeActive() {
        if locked {
            if promptOnActive {
                promptOnActive = false
                schedulePrompt()
            }
        } else {
            hideCover()
        }
    }

    @objc private func appDidEnterBackground() {
        if locked {
            backgroundAt = nil
            return
        }
        backgroundAt = Date()
        if lockEnabled && lockDelay == 0 {
            // "Immediately": lock now, so the app switcher and the way back both show the lock screen.
            lock()
        }
    }

    @objc private func appWillEnterForeground() {
        guard lockEnabled else {
            backgroundAt = nil
            return
        }
        if !locked, let since = backgroundAt, Date().timeIntervalSince(since) >= Double(lockDelay) {
            lock()
        }
        backgroundAt = nil
        if locked {
            promptOnActive = true
        }
    }

    private func lock() {
        locked = true
        showCover(locked: true, attempt: 0)
    }

    private func unlock() {
        locked = false
        backgroundAt = nil
        hideCover()
    }

    private func windowScene() -> UIWindowScene? {
        if let scene = bridge?.viewController?.view.window?.windowScene {
            return scene
        }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    /// A window above everything else (alerts, previews, share sheets): the lock screen, or just the logo.
    private func showCover(locked lockedMode: Bool, attempt: Int) {
        guard let scene = windowScene() else {
            // The window scene appears a moment after launch.
            if attempt < 40 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self = self else { return }
                    let stillWanted = lockedMode ? self.locked : !self.locked
                    if stillWanted {
                        self.showCover(locked: lockedMode, attempt: attempt + 1)
                    }
                }
            }
            return
        }
        if coverWindow == nil {
            let controller = BwpCoverViewController(appName: appName, brandColor: brandColor, backgroundColor: shellColor)
            controller.onUnlock = { [weak self] in self?.promptUnlock() }
            controller.onSignOut = { [weak self] in self?.confirmSignOut() }
            let window = UIWindow(windowScene: scene)
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
            window.overrideUserInterfaceStyle = .light
            window.rootViewController = controller
            coverWindow = window
            coverController = controller
        }
        coverController?.configure(locked: lockedMode, hint: "Use \(lockMethod().name) to open the app.")
        coverWindow?.isHidden = false
        if lockedMode {
            coverController?.setStatus(nil)
            coverWindow?.makeKey()
        }
    }

    private func hideCover() {
        guard let window = coverWindow, !window.isHidden else { return }
        window.isHidden = true
        bridge?.viewController?.view.window?.makeKey()
    }

    private func schedulePrompt() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, self.locked, !self.promptActive,
                  UIApplication.shared.applicationState == .active else { return }
            self.promptUnlock()
        }
    }

    private func promptUnlock() {
        guard locked, !promptActive else { return }
        coverController?.setStatus(nil)
        authenticate(reason: "Unlock \(appName)") { [weak self] ok, message in
            guard let self = self else { return }
            if ok {
                self.unlock()
            } else {
                self.coverController?.setStatus(message)
            }
        }
    }

    /// Face ID / Touch ID with the passcode as the alternative. The answer arrives on the main thread.
    private func authenticate(reason: String, _ done: @escaping (Bool, String) -> Void) {
        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            done(false, BwpNativePlugin.unavailableMessage(error))
            return
        }
        guard !promptActive else {
            done(false, "Finish the open prompt first.")
            return
        }
        promptActive = true
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, failure in
            DispatchQueue.main.async {
                self?.promptActive = false
                done(success, success ? "" : BwpNativePlugin.failureMessage(failure))
            }
        }
    }

    private static func unavailableMessage(_ error: NSError?) -> String {
        if let code = error?.code, code == LAError.Code.passcodeNotSet.rawValue {
            return "Set a passcode on this iPhone (Settings, Face ID & Passcode) to use App lock."
        }
        return "App lock is not available on this iPhone."
    }

    private static func failureMessage(_ error: Error?) -> String {
        guard let code = (error as? LAError)?.code else { return "Not confirmed." }
        switch code {
        case .biometryLockout:
            return "Too many attempts. Use your passcode."
        case .passcodeNotSet:
            return "This iPhone has no passcode set."
        default:
            return "Not confirmed."
        }
    }

    /// Whether the lock can work on this phone, and what it asks for, in words.
    private func lockMethod() -> (available: Bool, name: String, reason: String) {
        let context = LAContext()
        var error: NSError?
        let available = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        var name = "your passcode"
        let biometric = LAContext()
        if biometric.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) {
            switch biometric.biometryType {
            case .faceID:
                name = "Face ID"
            case .touchID:
                name = "Touch ID"
            default:
                break
            }
        }
        return (available, name, available ? "" : BwpNativePlugin.unavailableMessage(error))
    }

    private func confirmSignOut() {
        guard let presenter = coverController else { return }
        let alert = UIAlertController(
            title: "Sign out?",
            message: "You will need your username and password to sign in again.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "Sign out", style: .destructive) { [weak self] _ in
            self?.signOutAndUnlock()
        })
        presenter.present(alert, animated: true, completion: nil)
    }

    /// The way out for someone who cannot unlock: the login session is deleted from this phone,
    /// then the sign-in page opens.
    private func signOutAndUnlock() {
        let lockUsable = lockMethod().available
        coverController?.setStatus("Signing out...")
        let store = WKWebsiteDataStore.default()
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: Date.distantPast) { [weak self] in
            guard let self = self else { return }
            if !lockUsable {
                UserDefaults.standard.set(false, forKey: BwpNativePlugin.lockKey)
            }
            self.unlock()
            if let url = URL(string: self.homeUrl) {
                self.bridge?.webView?.load(URLRequest(url: url))
            }
        }
    }

    // MARK: - Home-screen quick actions

    @objc private func handleQuickAction(_ notification: Notification) {
        let info = notification.userInfo ?? [:]
        let type = info["type"] as? String ?? ""
        let text = info["url"] as? String ?? ""
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if type.hasSuffix(".settings") {
                self.openSettingsPage()
            } else if let url = URL(string: text), self.isAllowed(url) {
                self.bridge?.webView?.load(URLRequest(url: url))
            }
        }
    }

    // MARK: - Settings screen navigation

    private func isSettingsPage(_ url: URL) -> Bool {
        return !isAllowed(url) && url.lastPathComponent == "settings.html"
    }

    private func openSettingsPage() {
        guard let webView = bridge?.webView, let base = bridge?.config.localURL else { return }
        if let current = webView.url, isSettingsPage(current) {
            return
        }
        webView.load(URLRequest(url: base.appendingPathComponent("settings.html")))
    }

    /// Back to the portal page that was open before the settings screen.
    private func leaveSettingsPage() {
        guard let webView = bridge?.webView else { return }
        if let back = webView.backForwardList.backItem, isAllowed(back.url) {
            webView.goBack()
            return
        }
        if let url = URL(string: lastUrl ?? homeUrl) {
            webView.load(URLRequest(url: url))
        }
    }

    private func appInfo() -> [String: Any] {
        let method = lockMethod()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let lock: [String: Any] = [
            "enabled": lockEnabled,
            "delay": lockDelay,
            "available": method.available,
            "method": method.name,
            "unavailableReason": method.reason
        ]
        let privacy: [String: Any] = [
            "enabled": privacyEnabled,
            "text": "Hide the app's content in the app switcher."
        ]
        return [
            "appName": appName,
            "platform": "ios",
            "homeUrl": homeUrl,
            "version": version,
            "build": build,
            "lock": lock,
            "privacy": privacy,
            "latestVersionUrl": latestVersionUrl,
            "shareText": shareText
        ]
    }

    // MARK: - Helpers

    /// Debug builds only. Release builds log nothing.
    private static func debugLog(_ message: String) {
        #if DEBUG
        NSLog("%@", message)
        #endif
    }

    private static func safeFileName(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
        var safe = name.components(separatedBy: forbidden).joined(separator: "_").trimmingCharacters(in: .whitespaces)
        while safe.hasPrefix(".") {
            safe.removeFirst()
        }
        if safe.isEmpty {
            safe = "download"
        }
        if safe.count > 120 {
            safe = String(safe.suffix(120))
        }
        return safe
    }

    private static func color(fromHex text: String) -> UIColor? {
        var hex = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") {
            hex.removeFirst()
        }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    private static func isLight(_ color: UIColor) -> Bool {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return true }
        return (0.299 * red + 0.587 * green + 0.114 * blue) > 0.6
    }
}

/// Full-screen cover above everything, in the look of the launch screen.
///  - locked:  logo, app name, Unlock, and "Sign out instead" as the way out
///  - privacy: logo and app name only (app switcher)
final class BwpCoverViewController: UIViewController {

    var onUnlock: (() -> Void)?
    var onSignOut: (() -> Void)?

    private let appName: String
    private let brandColor: UIColor
    private let surfaceColor: UIColor
    private let inkColor = UIColor(red: 14 / 255, green: 43 / 255, blue: 47 / 255, alpha: 1)
    private let softColor = UIColor(red: 75 / 255, green: 102 / 255, blue: 99 / 255, alpha: 1)

    private let logoView = UIImageView()
    private let nameLabel = UILabel()
    private let hintLabel = UILabel()
    private let statusLabel = UILabel()
    private let unlockButton = UIButton(type: .system)
    private let signOutButton = UIButton(type: .system)

    private var lockedMode = false
    private var hintText = ""
    private var statusText = ""

    init(appName: String, brandColor: UIColor, backgroundColor: UIColor) {
        self.appName = appName
        self.brandColor = brandColor
        self.surfaceColor = backgroundColor
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .darkContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = surfaceColor
        view.accessibilityViewIsModal = true

        if let file = Bundle.main.url(forResource: "logo", withExtension: "png", subdirectory: "public") {
            logoView.image = UIImage(contentsOfFile: file.path)
        }
        logoView.contentMode = .scaleAspectFit
        logoView.isAccessibilityElement = false

        nameLabel.text = appName
        nameLabel.textColor = brandColor
        nameLabel.font = UIFont.systemFont(ofSize: 26, weight: .bold)
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 0
        nameLabel.accessibilityTraits = .header

        hintLabel.textColor = softColor
        hintLabel.font = UIFont.systemFont(ofSize: 15)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0

        statusLabel.textColor = inkColor
        statusLabel.font = UIFont.systemFont(ofSize: 14)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        unlockButton.setTitle("Unlock", for: .normal)
        unlockButton.setTitleColor(.white, for: .normal)
        unlockButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        unlockButton.backgroundColor = brandColor
        unlockButton.layer.cornerRadius = 12
        unlockButton.addTarget(self, action: #selector(unlockTapped), for: .touchUpInside)

        let signOutTitle = NSAttributedString(string: "Sign out instead", attributes: [
            .font: UIFont.systemFont(ofSize: 15),
            .foregroundColor: softColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ])
        signOutButton.setAttributedTitle(signOutTitle, for: .normal)
        signOutButton.addTarget(self, action: #selector(signOutTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [logoView, nameLabel, hintLabel, unlockButton, statusLabel, signOutButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.setCustomSpacing(14, after: logoView)
        stack.setCustomSpacing(32, after: hintLabel)
        stack.setCustomSpacing(14, after: unlockButton)
        stack.setCustomSpacing(10, after: statusLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            logoView.widthAnchor.constraint(equalToConstant: 112),
            logoView.heightAnchor.constraint(equalToConstant: 112),
            unlockButton.heightAnchor.constraint(equalToConstant: 50),
            unlockButton.widthAnchor.constraint(equalToConstant: 200),
            signOutButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            hintLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
            statusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
            stack.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -28)
        ])
        apply()
    }

    func configure(locked: Bool, hint: String) {
        lockedMode = locked
        hintText = hint
        if isViewLoaded {
            apply()
        }
    }

    func setStatus(_ text: String?) {
        statusText = text ?? ""
        if isViewLoaded {
            apply()
            if lockedMode && !statusText.isEmpty {
                UIAccessibility.post(notification: .announcement, argument: statusText)
            }
        }
    }

    private func apply() {
        hintLabel.text = hintText
        hintLabel.isHidden = !lockedMode
        unlockButton.isHidden = !lockedMode
        signOutButton.isHidden = !lockedMode
        statusLabel.text = statusText
        statusLabel.isHidden = !lockedMode || statusText.isEmpty
    }

    @objc private func unlockTapped() {
        onUnlock?()
    }

    @objc private func signOutTapped() {
        onSignOut?()
    }
}
