#if os(iOS) && !targetEnvironment(macCatalyst)
  import AVKit
  import UIKit

  /// A single, foreground-only Camera Control input source. All callbacks run on the main actor.
  @available(iOS 18, *)
  @MainActor
  public final class SideScroll: NSObject {
    public enum Failure: Error, Equatable {
      case permissionRequired, inactiveView, inUse, monitorUnavailable, interactionUnavailable,
        sessionUnavailable
    }

    public enum State: Equatable {
      case stopped, starting, running
      case failed(Failure)
    }

    /// Called before onSwipe for movement. A physical press cancels strip tracking.
    public var onTouch: ((Touch) -> Void)?
    public var onSwipe: ((Swipe) -> Void)?
    /// Optional strip movement during a physical press, delivered separately from ordinary swipes.
    public var onPressedSwipe: ((Swipe) -> Void)?
    /// Optional press lifecycle for clients that must track selection changes during a click.
    public enum Press { case began, ended, cancelled }
    public var onPress: ((Press) -> Void)?
    public var onClick: (() -> Void)?
    public var onStateChange: ((State) -> Void)?
    public private(set) var state: State = .stopped

    /// Read-only diagnostics for checking the capture session during power tests.
    public func sessionStatus() async -> (running: Bool, interrupted: Bool, deliveryDisabled: Bool)
    {
      await Session.shared.status()
    }

    private var input = Input()
    private static let hardware = Hardware()
    private let id = UUID()

    /// Call in response to a user action. Include NSCameraUsageDescription in Info.plist.
    public static func requestAccess() async -> Bool {
      await AVCaptureDevice.requestAccess(for: .video)
    }

    /// The view must belong to an active window. Observe onStateChange for startup failures.
    public func start(in view: UIView) throws {
      if state == .running || state == .starting { return }
      guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
        throw Failure.permissionRequired
      }
      guard view.window?.windowScene?.activationState == .foregroundActive else {
        throw Failure.inactiveView
      }
      let hardware = Self.hardware
      // Deinit can run off the main actor. Reclaim a dead owner before its
      // queued cleanup runs, without preempting a live UIKit client.
      if let id = hardware.owner, hardware.instance == nil { hardware.release(id) }
      guard hardware.owner == nil else { throw Failure.inUse }
      guard let interaction = installCameraButton(on: view) else {
        throw Failure.interactionUnavailable
      }
      do {
        try ButtonMonitor.shared.start { [weak self] event in
          guard let self, self.state == .running else { return }
          if self.input.pressed {
            guard let onPressedSwipe = self.onPressedSwipe else { return }
            for touch in self.input.receive(event, includingPress: true) {
              if let swipe = touch.swipe { onPressedSwipe(swipe) }
            }
            return
          }
          let touches = self.input.receive(event)
          for touch in touches {
            guard self.state == .running else { break }
            self.onTouch?(touch)
            if self.state == .running, let swipe = touch.swipe { self.onSwipe?(swipe) }
          }
        }
      } catch {
        view.removeInteraction(interaction)
        throw error
      }
      hardware.owner = id
      hardware.instance = self
      hardware.interaction = interaction
      NotificationCenter.default.addObserver(
        self, selector: #selector(stop),
        name: UIApplication.willResignActiveNotification, object: nil)
      let generation = hardware.generation
      state = .starting
      Session.shared.start { [weak self] event in
        guard let self, generation == Self.hardware.generation else { return }
        switch event {
        case .running:
          guard self.state == .starting else { return }
          self.state = .running
          self.onStateChange?(.running)
        case .interrupted:
          guard self.state == .running else { return }
          self.transition(to: .starting)
        case .failed:
          self.finish(.failed(.sessionUnavailable))
        }
      }
      onStateChange?(.starting)
    }

    /// Called automatically on app deactivation. Start again when your view is active.
    @objc public func stop() {
      guard state != .stopped else { return }
      finish(.stopped)
    }

    private func finish(_ next: State) {
      NotificationCenter.default.removeObserver(self)
      Self.hardware.release(id)
      transition(to: next)
    }

    private func transition(to next: State) {
      let cancelled = input.endPress()
      let touch = input.finishTouch()
      state = next
      if let touch { onTouch?(touch) }
      if cancelled { onPress?(.cancelled) }
      if state == next { onStateChange?(next) }
    }

    deinit {
      let id = id
      Task { @MainActor in SideScroll.hardware.release(id) }
    }

    @MainActor private final class Hardware {
      var owner: UUID?
      weak var instance: SideScroll?
      var generation = 0
      var interaction: UIInteraction?

      func release(_ id: UUID) {
        guard owner == id else { return }
        generation &+= 1
        owner = nil
        instance = nil
        ButtonMonitor.shared.stop()
        if let interaction { interaction.view?.removeInteraction(interaction) }
        interaction = nil
        Session.shared.stop()
      }
    }

    private func installCameraButton(on view: UIView) -> UIInteraction? {
      let existing = Set(view.interactions.map { ObjectIdentifier($0) })
      let capture = AVCaptureEventInteraction { [weak self] event in
        guard let self, self.state == .running else { return }
        switch event.phase {
        case .began:
          if let touch = self.input.beginPress() { self.onTouch?(touch) }
          if self.state == .running { self.onPress?(.began) }
        case .ended:
          if self.input.endPress() {
            self.onPress?(.ended)
            self.onClick?()
          }
        default:
          if self.input.endPress() { self.onPress?(.cancelled) }
        }
      }
      view.addInteraction(capture)
      // AVKit normally also intercepts volume buttons. Restrict its new interaction
      // to Camera Control and remove it entirely if we cannot verify the change.
      let read = NSSelectorFromString("_configurations")
      let write = NSSelectorFromString("_setConfigurations:")
      for item in view.interactions where !existing.contains(ObjectIdentifier(item)) {
        guard let buttons = item as? NSObject,
          NSStringFromClass(type(of: buttons)) == "_UIPhysicalButtonInteraction",
          buttons.responds(to: read), buttons.responds(to: write),
          let configs = buttons.perform(read)?.takeUnretainedValue() as? NSSet
        else { continue }
        let camera = configs.allObjects.filter {
          String(describing: $0).contains("button: cameraCapture;")
        }
        guard camera.count == 1 else { continue }
        let selected = NSSet(array: camera)
        _ = buttons.perform(write, with: selected)
        if let actual = buttons.perform(read)?.takeUnretainedValue() as? NSSet,
          actual.isEqual(selected)
        {
          return capture
        }
      }
      view.removeInteraction(capture)
      return nil
    }
  }
#endif
