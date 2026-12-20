#if os(iOS) && !targetEnvironment(macCatalyst)
  import AVFoundation
  import UIKit

  /// Entry point called from the dylib constructor, before the host's main().
  @_cdecl("SideScrollTweakLoad")
  public func SideScrollTweakLoad() {
    trace("loaded into \(Bundle.main.bundleIdentifier ?? "?")")
    let center = NotificationCenter.default
    let names = [
      UIApplication.didBecomeActiveNotification,
      UIScene.didActivateNotification,
      UIWindow.didBecomeKeyNotification,
    ]
    for name in names {
      center.addObserver(forName: name, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { Controller.shared.activate() }
      }
    }
  }

  /// Logs to stderr and the unified log (Console.app, filter "SideScrollTweak").
  func trace(_ message: String) {
    NSLog("[SideScrollTweak] %@", message)
  }

  /// Drives whatever scrollable content is on screen from Camera Control.
  @MainActor
  final class Controller {
    static let shared = Controller()

    private let input = SideScroll()
    private weak var window: UIWindow?
    /// SideScroll needs a view inside the window: a UIWindow's own `window` is nil.
    private weak var anchor: UIView?
    private var mode: TweakConfig.Mode
    private var paused: Bool
    private var turner = PageTurner(threshold: TweakConfig.pageThreshold(for: 1))
    private var clicks = ClickSequence()
    private var pendingClick: Task<Void, Never>?
    private var retries = 0
    private var requesting = false
    private var warnedDenied = false
    private let defaults = UserDefaults.standard
    private let pausedKey = "SideScrollTweak.paused"
    private let invertKey = "SideScrollTweak.inverted"
    private let modeKey = "SideScrollTweak.mode"
    private let legacySensitivityKey = "SideScrollTweak.sensitivity"
    /// Visible heights per full stroke of the strip (a full stroke is roughly 0.8).
    private let speed = 1.6

    private init() {
      paused = defaults.bool(forKey: pausedKey)
      mode = defaults.string(forKey: modeKey).flatMap(TweakConfig.Mode.init(rawValue:))
        ?? TweakConfig.initialMode
      turner.threshold = TweakConfig.pageThreshold(for: sensitivity(for: .page))
      input.onSwipe = { [weak self] in self?.swipe($0) }
      input.onPressedSwipe = { [weak self] swipe in self?.adjustSensitivity(with: swipe) }
      input.onPress = { [weak self] in self?.press($0) }
      input.onStateChange = { [weak self] state in
        trace("state \(state)")
        guard let self, state != .running else { return }
        self.cancelClicks()
        if case .failed(let failure) = state, failure != .inUse {
          self.toast("SideScroll unavailable (\(failure))")
        }
      }
    }

    // MARK: Lifecycle

    /// Called on app, scene and window activation. Retries reuse the remaining budget.
    func activate(retry: Bool = false) {
      if !retry { retries = 0 }
      let appState = UIApplication.shared.applicationState
      let camera = AVCaptureDevice.authorizationStatus(for: .video)
      trace("activate: app \(appState.rawValue), camera \(camera.rawValue), input \(input.state)")
      guard appState == .active else { return }
      guard let window = keyWindow(), let host = Self.topController(in: window)?.view,
        host.window === window
      else {
        trace("no key window yet")
        return retryLater()
      }
      let anchor = Anchor.install(in: host)
      if input.state == .running || input.state == .starting {
        guard self.anchor !== anchor else { return }
        input.stop()
      }
      // Without a usage description iOS kills the app on the access request.
      guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") is String else {
        if !warnedDenied {
          warnedDenied = true
          toast("SideScroll: add NSCameraUsageDescription to Info.plist")
        }
        return
      }
      switch AVCaptureDevice.authorizationStatus(for: .video) {
      case .authorized:
        break
      case .notDetermined:
        guard !requesting else { return }
        requesting = true
        Task { @MainActor in
          let granted = await SideScroll.requestAccess()
          trace("camera access granted: \(granted)")
          self.requesting = false
          if granted { self.activate() }
        }
        return
      default:
        if !warnedDenied {
          warnedDenied = true
          toast("SideScroll needs camera access in Settings")
        }
        return
      }
      do {
        self.window = window
        self.anchor = anchor
        try input.start(in: anchor)
        trace("started in \(type(of: host))")
        watchTopController()
      } catch SideScroll.Failure.inactiveView {
        trace("start: inactive view, retrying")
        retryLater()
      } catch SideScroll.Failure.inUse {
        trace("start: Camera Control in use")
        // The host app or another listener already owns Camera Control.
      } catch {
        trace("start failed: \(error)")
        toast("SideScroll unavailable (\(error))")
      }
    }

    private func retryLater() {
      guard retries < 10 else { return }
      retries += 1
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        MainActor.assumeIsolated { Controller.shared.activate(retry: true) }
      }
    }

    /// The visible leaf view controller: Camera Control presses only reach an interaction
    /// inside it, not one in a container around it.
    static func topController(in window: UIWindow) -> UIViewController? {
      var current = window.rootViewController
      while let controller = current {
        if let presented = controller.presentedViewController, !presented.isBeingDismissed {
          current = presented
        } else if let navigation = controller as? UINavigationController,
          let top = navigation.topViewController
        {
          current = top
        } else if let tabs = controller as? UITabBarController, let selected = tabs.selectedViewController {
          current = selected
        } else if let child = controller.children.last(where: {
          $0.isViewLoaded && $0.view.window != nil && !$0.view.isHidden
        }) {
          current = child
        } else {
          return controller
        }
      }
      return nil
    }

    private var watcher: Timer?

    /// Move to the new top view controller after pushes, pops and presentations.
    private func watchTopController() {
      guard watcher == nil else { return }
      watcher = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
        MainActor.assumeIsolated {
          let controller = Controller.shared
          guard UIApplication.shared.applicationState == .active,
            controller.input.state == .running || controller.input.state == .starting,
            let window = controller.window,
            let host = Self.topController(in: window)?.view,
            controller.anchor?.superview !== host
          else { return }
          trace("top view controller changed, moving")
          controller.input.stop()
          controller.activate()
        }
      }
    }

    private func keyWindow() -> UIWindow? {
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        .filter { $0.activationState == .foregroundActive }
      for scene in scenes {
        if let key = scene.keyWindow { return key }
      }
      return scenes.flatMap(\.windows).first { !$0.isHidden && $0.windowLevel == .normal }
    }

    // MARK: Input

    /// A rising strip position (finger toward the lens on iPhone 16) moves forward by default.
    private var inverted: Bool { defaults.bool(forKey: invertKey) }
    private func sensitivityKey(for mode: TweakConfig.Mode) -> String {
      "\(legacySensitivityKey).\(mode.rawValue)"
    }

    private func sensitivity(for mode: TweakConfig.Mode) -> Double {
      let range = TweakConfig.sensitivityRange
      let saved = defaults.double(forKey: sensitivityKey(for: mode))
      if range.contains(saved) { return saved }
      let legacy = defaults.double(forKey: legacySensitivityKey)
      return range.contains(legacy) ? legacy : 1
    }

    private func swipe(_ swipe: Swipe) {
      guard !paused, let window else { return }
      let delta = inverted ? swipe.delta : -swipe.delta
      switch mode {
      case .scroll:
        if let target = Target.find(in: window) {
          target.scroll(by: CGFloat(delta * speed * sensitivity(for: .scroll)))
        } else if let pages = Target.pageController(in: window) {
          // Page-curl readers have no scroll view: fall back to page turns.
          if let turn = turner.consume(Swipe(contact: swipe.contact, delta: delta)) {
            Target.turn(pages, forward: turn == .forward)
          }
        }
      case .page:
        guard let turn = turner.consume(Swipe(contact: swipe.contact, delta: delta)) else {
          return
        }
        turnPage(forward: turn == .forward, in: window)
      }
    }

    private func turnPage(forward: Bool, in window: UIWindow) {
      if let target = Target.find(in: window) {
        target.page(forward: forward)
      } else if let pages = Target.pageController(in: window) {
        Target.turn(pages, forward: forward)
      }
    }

    private func press(_ phase: SideScroll.Press) {
      let now = ProcessInfo.processInfo.systemUptime
      switch phase {
      case .began:
        pendingClick?.cancel()
        if let action = clicks.begin(at: now) { perform(action) }
      case .cancelled:
        cancelClicks()
      case .ended:
        if let action = clicks.end(at: now) {
          perform(action)
        } else {
          pendingClick = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(TweakConfig.clickInterval)) }
            catch { return }
            guard !Task.isCancelled, let self else { return }
            if let action = self.clicks.commitClicks() { self.perform(action) }
          }
        }
      }
    }

    private func cancelClicks() {
      pendingClick?.cancel()
      clicks = ClickSequence()
    }

    private func adjustedSensitivity(by distance: Double) -> Double {
      let range = TweakConfig.sensitivityRange
      return min(range.upperBound, max(range.lowerBound, sensitivity(for: mode) + distance * 2))
    }

    private func adjustSensitivity(with swipe: Swipe) {
      let now = ProcessInfo.processInfo.systemUptime
      guard let distance = clicks.drag(by: swipe.delta, at: now) else { return }
      let text = sensitivityText(adjustedSensitivity(by: distance))
      guard toastLabel?.text != text else { return }
      toast(text)
    }

    private func sensitivityText(_ value: Double) -> String {
      let label = mode == .scroll ? "Scroll sensitivity" : "Paging sensitivity"
      return "\(label) \(Int((value * 100).rounded()))%"
    }

    private func perform(_ action: TweakConfig.Action) {
      switch action {
      case .resume:
        guard paused else { return }
        setPaused(false)
      case .toggleMode:
        mode = mode == .scroll ? .page : .scroll
        defaults.set(mode.rawValue, forKey: modeKey)
        toast(mode == .scroll ? "Scroll mode" : "Page mode")
      case .toggleEnabled:
        setPaused(!paused)
      case .reverseDirection:
        defaults.set(!inverted, forKey: invertKey)
        toast(inverted ? "Direction reversed" : "Direction normal")
      case .saveSensitivity(let distance):
        let value = adjustedSensitivity(by: distance)
        defaults.set(value, forKey: sensitivityKey(for: mode))
        if mode == .page { turner.threshold = TweakConfig.pageThreshold(for: value) }
        toast(sensitivityText(value))
      case .none:
        break
      }
    }

    private func setPaused(_ paused: Bool) {
      // Keep listening for presses so a click can resume swipes.
      self.paused = paused
      defaults.set(paused, forKey: pausedKey)
      toast(paused ? "SideScroll off" : "SideScroll on")
    }

    // MARK: Feedback

    private weak var toastLabel: UILabel?

    private func toast(_ text: String) {
      guard let window = window ?? keyWindow() else { return }
      toastLabel?.removeFromSuperview()
      let label = PaddedLabel()
      label.text = text
      label.font = .preferredFont(forTextStyle: .subheadline)
      label.textColor = .white
      label.backgroundColor = UIColor.black.withAlphaComponent(0.75)
      label.layer.cornerRadius = 14
      label.layer.masksToBounds = true
      label.isUserInteractionEnabled = false
      label.translatesAutoresizingMaskIntoConstraints = false
      window.addSubview(label)
      NSLayoutConstraint.activate([
        label.centerXAnchor.constraint(equalTo: window.centerXAnchor),
        label.bottomAnchor.constraint(
          equalTo: window.safeAreaLayoutGuide.bottomAnchor, constant: -24),
      ])
      toastLabel = label
      UIView.animate(withDuration: 0.3, delay: 1.2, options: [.allowUserInteraction]) {
        label.alpha = 0
      } completion: { _ in
        label.removeFromSuperview()
      }
    }

    /// A full-size, touch-transparent leaf view at the back of the host, like the
    /// SwiftUI background view the library uses.
    final class Anchor: UIView {
      static func install(in host: UIView) -> Anchor {
        if let existing = host.subviews.lazy.compactMap({ $0 as? Anchor }).first { return existing }
        let anchor = Anchor(frame: host.bounds)
        anchor.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        anchor.backgroundColor = .clear
        host.insertSubview(anchor, at: 0)
        return anchor
      }

      override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
    }

    private final class PaddedLabel: UILabel {
      override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 28, height: size.height + 14)
      }
    }
  }

  /// The scroll view that a reader is most likely looking at.
  @MainActor
  struct Target {
    let view: UIScrollView
    let vertical: Bool

    static func find(in window: UIWindow) -> Target? {
      // Prefer vertical content under the middle of the screen, then the largest visible
      // vertical scroll view, so a horizontal carousel inside a feed does not win.
      let center = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
      var hit = window.hitTest(center, with: nil)
      var horizontalHit: Target?
      while let view = hit {
        if let scroll = view as? UIScrollView, let target = Target(scroll, in: window) {
          if target.vertical { return target }
          horizontalHit = horizontalHit ?? target
        }
        hit = view.superview
      }
      var vertical: (target: Target, area: CGFloat)?
      var horizontal: (target: Target, area: CGFloat)?
      visit(window) { view in
        guard let scroll = view as? UIScrollView, let target = Target(scroll, in: window) else {
          return
        }
        let area = visibleArea(scroll, in: window)
        if target.vertical {
          if area > (vertical?.area ?? 0) { vertical = (target, area) }
        } else if area > (horizontal?.area ?? 0) {
          horizontal = (target, area)
        }
      }
      return vertical?.target ?? horizontalHit ?? horizontal?.target
    }

    init?(_ view: UIScrollView, in window: UIWindow) {
      guard view.isScrollEnabled, view.isUserInteractionEnabled, Self.isVisible(view),
        Self.visibleArea(view, in: window) > 0
      else { return nil }
      let inset = view.adjustedContentInset
      let height = view.contentSize.height + inset.top + inset.bottom
      let width = view.contentSize.width + inset.left + inset.right
      if height > view.bounds.height + 1 {
        vertical = true
      } else if width > view.bounds.width + 1 {
        vertical = false
      } else {
        return nil
      }
      self.view = view
    }

    /// Moves by a fraction of the visible length.
    func scroll(by fraction: CGFloat) {
      view.setContentOffset(clamped(view.contentOffset, plus: fraction * visibleLength), animated: false)
    }

    func page(forward: Bool) {
      let sign: CGFloat = forward ? 1 : -1
      let delegate = view.delegate
      // Act like a finger flick so snapping feeds (Reels, TikTok) choose their own next
      // item and start its video from their usual end-of-scroll callbacks.
      let snaps = delegate?.responds(
        to: #selector(UIScrollViewDelegate.scrollViewWillEndDragging(_:withVelocity:targetContentOffset:)))
        == true
      var offset = clamped(view.contentOffset, plus: sign * (snaps ? visibleLength : pageLength))
      if view.isPagingEnabled {
        // Snap to page boundaries so paging scroll views stay aligned.
        let size = vertical ? view.bounds.height : view.bounds.width
        if size > 0 {
          if vertical {
            offset.y = (offset.y / size).rounded() * size
          } else {
            offset.x = (offset.x / size).rounded() * size
          }
          offset = clamped(offset, plus: 0)
        }
      }
      let velocity = vertical ? CGPoint(x: 0, y: sign * 2) : CGPoint(x: sign * 2, y: 0)
      delegate?.scrollViewWillBeginDragging?(view)
      if snaps {
        var target = offset
        delegate?.scrollViewWillEndDragging?(
          view, withVelocity: velocity, targetContentOffset: &target)
        if target.x.isFinite, target.y.isFinite { offset = clamped(target, plus: 0) }
      }
      delegate?.scrollViewDidEndDragging?(view, willDecelerate: true)
      delegate?.scrollViewWillBeginDecelerating?(view)
      // setContentOffset keeps collection views loading cells during the animation,
      // which lasts about 0.3 s. Report the end of "deceleration" once it settles.
      view.setContentOffset(offset, animated: true)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak view] in
        MainActor.assumeIsolated {
          guard let view, view.window != nil else { return }
          view.delegate?.scrollViewDidEndDecelerating?(view)
        }
      }
    }

    private var visibleLength: CGFloat {
      let inset = view.adjustedContentInset
      return vertical
        ? view.bounds.height - inset.top - inset.bottom
        : view.bounds.width - inset.left - inset.right
    }

    private var pageLength: CGFloat {
      if view.isPagingEnabled { return vertical ? view.bounds.height : view.bounds.width }
      // Keep a little overlap so the reader does not lose their place.
      return visibleLength * 0.9
    }

    private func clamped(_ offset: CGPoint, plus amount: CGFloat) -> CGPoint {
      let inset = view.adjustedContentInset
      var offset = offset
      if vertical {
        let low = -inset.top
        let high = max(low, view.contentSize.height + inset.bottom - view.bounds.height)
        offset.y = min(high, max(low, offset.y + amount))
      } else {
        let low = -inset.left
        let high = max(low, view.contentSize.width + inset.right - view.bounds.width)
        offset.x = min(high, max(low, offset.x + amount))
      }
      return offset
    }

    // MARK: Page view controllers

    static func pageController(in window: UIWindow) -> UIPageViewController? {
      var found: UIPageViewController?
      visit(window) { view in
        guard found == nil, isVisible(view), visibleArea(view, in: window) > 0,
          let controller = view.next as? UIPageViewController, controller.dataSource != nil
        else { return }
        found = controller
      }
      return found
    }

    static func turn(_ pages: UIPageViewController, forward: Bool) {
      guard let current = pages.viewControllers?.first, let source = pages.dataSource else {
        return
      }
      let next =
        forward
        ? source.pageViewController(pages, viewControllerAfter: current)
        : source.pageViewController(pages, viewControllerBefore: current)
      guard let next else { return }
      pages.delegate?.pageViewController?(pages, willTransitionTo: [next])
      pages.setViewControllers([next], direction: forward ? .forward : .reverse, animated: true) {
        [weak pages] done in
        guard let pages else { return }
        pages.delegate?.pageViewController?(
          pages, didFinishAnimating: done, previousViewControllers: [current],
          transitionCompleted: done)
      }
    }

    // MARK: Hierarchy

    private static func visit(_ view: UIView, _ body: (UIView) -> Void) {
      guard !view.isHidden, view.alpha > 0.01 else { return }
      body(view)
      for child in view.subviews { visit(child, body) }
    }

    private static func isVisible(_ view: UIView) -> Bool {
      var current: UIView? = view
      while let view = current {
        if view.isHidden || view.alpha <= 0.01 { return false }
        current = view.superview
      }
      return view.window != nil
    }

    private static func visibleArea(_ view: UIView, in window: UIWindow) -> CGFloat {
      let frame = view.convert(view.bounds, to: window).intersection(window.bounds)
      return frame.isNull ? 0 : frame.width * frame.height
    }
  }
#endif
