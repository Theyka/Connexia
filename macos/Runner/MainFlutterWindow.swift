import Cocoa
import FlutterMacOS

/// Shared with the swizzled `NSApplication.sendEvent`.
private var connexiaKeyboardLocked = false

/// Remaps the Command modifier to Control for the duration of a locked remote
/// keyboard. Used both by the local event monitor and the `sendEvent` swizzle.
private func connexiaRemapCommandToControl(_ event: NSEvent) -> NSEvent? {
  var flags = event.modifierFlags
  flags.remove(.command)
  flags.insert(.control)
  return NSEvent.keyEvent(
    with: event.type,
    location: event.locationInWindow,
    modifierFlags: flags,
    timestamp: event.timestamp,
    windowNumber: event.windowNumber,
    context: nil,
    characters: event.characters ?? "",
    charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
    isARepeat: event.isARepeat,
    keyCode: event.keyCode
  )
}

extension NSApplication {
  private static var connexiaSwizzled = false

  /// AppKit resolves the main menu's key equivalents (⌘Q, ⌘W, ⌘H, …) inside
  /// `sendEvent(_:)`. Swizzling it lets the lock intercept those combinations,
  /// which a local monitor does not reliably see (⌘Q in particular).
  static func installKeyboardLockSwizzle() {
    guard !connexiaSwizzled else { return }
    connexiaSwizzled = true
    let original = #selector(NSApplication.sendEvent(_:))
    let replacement = #selector(NSApplication.cx_sendEvent(_:))
    guard let m1 = class_getInstanceMethod(NSApplication.self, original),
          let m2 = class_getInstanceMethod(NSApplication.self, replacement)
    else { return }
    method_exchangeImplementations(m1, m2)
  }

  @objc private func cx_sendEvent(_ event: NSEvent) {
    if connexiaKeyboardLocked,
       event.type == .keyDown || event.type == .keyUp,
       event.modifierFlags.contains(.command),
       let remapped = connexiaRemapCommandToControl(event) {
      cx_sendEvent(remapped)
      return
    }
    cx_sendEvent(event)
  }
}

class MainFlutterWindow: NSWindow {
  private static let flutterBarHeight: CGFloat = 40

  /// Notification tokens that keep the traffic lights aligned. These are plain
  /// notifications rather than key-value observations: AppKit destroys and
  /// rebuilds the title bar (e.g. around full screen), and a button that goes
  /// away while it is still being observed through KVO aborts the app.
  private var lightObservers: [NSObjectProtocol] = []
  private var isAdjustingLights = false
  private var lightAlignmentScheduled = false

  private var debugLogging = false

  private func log(_ message: String) {
    guard debugLogging else { return }
    print("[WIN] \(message)")
    fflush(stdout)
  }

  private var suppressZoomUntil: Date?

  private var keyboardChannel: FlutterMethodChannel?
  private var keyboardLocked = false
  private var keyMonitor: Any?

  private var isSystemDoubleClick: Bool {
    if let until = suppressZoomUntil, Date() < until { return true }
    guard let event = NSApp.currentEvent else { return false }
    guard event.type == .leftMouseDown || event.type == .leftMouseUp else {
      return false
    }
    return event.clickCount >= 2
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    NSApplication.installKeyboardLockSwizzle()

    // Remote keyboard lock. AppKit resolves the main menu's key equivalents
    // (⌘Q, ⌘W, ⌘H, …) inside `NSApplication.sendEvent(_:)`, before the window
    // or Flutter sees them. A local event monitor runs before that dispatch,
    // so remapping Command to Control here stops the Mac from performing its
    // menu shortcut while still delivering the equivalent Ctrl shortcut on to
    // Flutter (which translates the Command modifier to Control for the
    // remote host).
    let channel = FlutterMethodChannel(
      name: "connexia/keyboard",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setLocked" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let locked = (call.arguments as? Bool) ?? false
      self?.keyboardLocked = locked
      connexiaKeyboardLocked = locked
      result(nil)
    }
    self.keyboardChannel = channel

    installKeyMonitor()

    // The window keeps an invisible native title bar over the top of Flutter's
    // own 40pt bar. Single clicks pass through to Flutter, but AppKit also
    // claims press-and-drag inside that band as a window move, which steals
    // drags that start on a terminal tab's label and moves the whole window
    // instead of reordering the tab. Disable AppKit's automatic title-bar
    // drag; Flutter's blank-area drag region calls startDragging() explicitly.
    self.isMovable = false

    super.awakeFromNib()
    guard debugLogging else { return }
    let center = NotificationCenter.default
    center.addObserver(
      forName: NSWindow.didEnterFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in self?.log("didEnterFullScreen frame=\(self?.frame ?? .zero)") }
    center.addObserver(
      forName: NSWindow.didExitFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in self?.log("didExitFullScreen frame=\(self?.frame ?? .zero)") }
    center.addObserver(
      forName: NSWindow.didResizeNotification, object: self, queue: .main
    ) { [weak self] _ in self?.log("didResize frame=\(self?.frame ?? .zero)") }
  }

  override func zoom(_ sender: Any?) {
    if isSystemDoubleClick { return }
    super.zoom(sender)
  }

  override func performZoom(_ sender: Any?) {
    if isSystemDoubleClick { return }
    super.performZoom(sender)
  }

  override func toggleFullScreen(_ sender: Any?) {
    if isSystemDoubleClick { return }
    super.toggleFullScreen(sender)
  }

  // AppKit gates some drag machinery on `isMovable`. Flutter's drag region
  // calls this explicitly via window_manager.startDragging(), so re-enable
  // movability for the duration of the programmatic drag only.
  override func performDrag(with event: NSEvent) {
    let wasMovable = isMovable
    isMovable = true
    super.performDrag(with: event)
    isMovable = wasMovable
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown, event.clickCount >= 2 {
      suppressZoomUntil = Date().addingTimeInterval(0.4)
    }
    if debugLogging,
       event.type == .leftMouseDown || event.type == .leftMouseUp {
      let p = contentView?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
      log("EV \(event.type == .leftMouseDown ? "DOWN" : "UP") clicks=\(event.clickCount) relY=\(String(format: "%.1f", p.y)) relX=\(String(format: "%.1f", p.x))")
    }
    super.sendEvent(event)
  }

  override func becomeKey() {
    super.becomeKey()
    // `close()` removes these, and a closed window can be shown again.
    installKeyMonitor()
    installLightObservers()
    alignTrafficLights()
  }

  override func close() {
    removeObservers()
    super.close()
  }

  deinit {
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    for observer in lightObservers {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  private func installKeyMonitor() {
    guard keyMonitor == nil else { return }
    keyMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.keyDown, .keyUp]
    ) { [weak self] event in
      guard let self, self.keyboardLocked else { return event }
      guard event.modifierFlags.contains(.command),
            let remapped = connexiaRemapCommandToControl(event)
      else { return event }
      return remapped
    }
  }

  private func removeObservers() {
    if let keyMonitor {
      NSEvent.removeMonitor(keyMonitor)
      self.keyMonitor = nil
    }
    for observer in lightObservers {
      NotificationCenter.default.removeObserver(observer)
    }
    lightObservers.removeAll()
  }

  private var trafficLights: [NSButton] {
    let types: [NSWindow.ButtonType] = [
      .closeButton, .miniaturizeButton, .zoomButton,
    ]
    return types.compactMap { self.standardWindowButton($0) }
  }

  private func installLightObservers() {
    guard lightObservers.isEmpty else { return }
    let center = NotificationCenter.default

    // AppKit has finished its own title bar layout when it posts these.
    for name in [
      NSWindow.didResizeNotification,
      NSWindow.didExitFullScreenNotification,
    ] {
      lightObservers.append(
        center.addObserver(forName: name, object: self, queue: nil) {
          [weak self] _ in self?.alignTrafficLights()
        }
      )
    }

    // AppKit also moves the buttons on its own, for example when the window's
    // title or key state changes. Filtering by window instead of observing the
    // individual buttons keeps working after they have been recreated.
    lightObservers.append(
      center.addObserver(
        forName: NSView.frameDidChangeNotification, object: nil, queue: nil
      ) { [weak self] notification in
        guard let self, !self.isAdjustingLights,
              let button = notification.object as? NSButton,
              button.window === self,
              self.trafficLights.contains(button)
        else { return }
        self.scheduleLightAlignment()
      }
    )
  }

  /// Aligns after AppKit has finished the layout pass that is moving the
  /// buttons, instead of changing their frames in the middle of it.
  private func scheduleLightAlignment() {
    guard !lightAlignmentScheduled else { return }
    lightAlignmentScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.lightAlignmentScheduled = false
      self.alignTrafficLights()
    }
  }

  private func alignTrafficLights() {
    // In full screen the buttons live in AppKit's own overlay title bar.
    guard !isAdjustingLights, !styleMask.contains(.fullScreen) else { return }
    // Moving a button notifies the observer above. Ignoring that also means a
    // position AppKit rounds or clamps cannot trigger another attempt.
    isAdjustingLights = true
    defer { isAdjustingLights = false }
    for button in trafficLights {
      button.postsFrameChangedNotifications = true
      applyLightOffset(button)
    }
  }

  private func applyLightOffset(_ button: NSButton) {
    guard let superview = button.superview else { return }

    let targetFromTop =
      Self.flutterBarHeight / 2 - button.bounds.height / 2
    let targetY = superview.isFlipped
        ? targetFromTop
        : superview.bounds.height - targetFromTop - button.bounds.height
    if abs(button.frame.origin.y - targetY) > 0.5 {
      button.frame.origin.y = targetY
    }
  }
}
