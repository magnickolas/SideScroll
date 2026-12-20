#if os(iOS) && !targetEnvironment(macCatalyst)
  import SwiftUI

  @available(iOS 18, *)
  extension View {
    /// Keep a trailing closure bound to swipe events even when other handlers are omitted.
    @MainActor public func sideScroll(
      isEnabled: Bool = true,
      onTouch: ((Touch) -> Void)? = nil,
      onStateChange: ((SideScroll.State) -> Void)? = nil,
      onSwipe: @escaping (Swipe) -> Void
    ) -> SideScrollView<Self> {
      sideScroll(
        isEnabled: isEnabled, onTouch: onTouch, onStateChange: onStateChange,
        onSwipe: Optional(onSwipe))
    }

    /// Listen for Camera Control input while this view is visible and active.
    /// Enabling requests camera access. Add NSCameraUsageDescription to Info.plist.
    /// Only one view can own Camera Control at a time.
    @MainActor public func sideScroll(
      isEnabled: Bool = true,
      onTouch: ((Touch) -> Void)? = nil,
      onStateChange: ((SideScroll.State) -> Void)? = nil,
      onSwipe: ((Swipe) -> Void)? = nil
    ) -> SideScrollView<Self> {
      SideScrollView(
        content: self, enabled: isEnabled, onTouch: onTouch,
        onStateChange: onStateChange, onSwipe: onSwipe)
    }
  }

  /// A view listening for Camera Control input. Create it with `sideScroll`.
  @available(iOS 18, *)
  public struct SideScrollView<Content: View>: View {
    fileprivate let content: Content
    fileprivate let enabled: Bool
    fileprivate let onTouch: ((Touch) -> Void)?
    fileprivate let onStateChange: ((SideScroll.State) -> Void)?
    fileprivate let onSwipe: ((Swipe) -> Void)?
    fileprivate var press: ((SideScroll.Press) -> Void)?
    fileprivate var click: (() -> Void)?
    @Environment(\.scenePhase) private var phase
    @State private var visible = false

    /// Receive physical button down, release, and cancellation events.
    /// On release, this runs before any registered click handler.
    public func onCameraControlPress(_ action: @escaping (SideScroll.Press) -> Void) -> Self {
      var result = self
      result.press = action
      return result
    }

    /// Attach directly after `sideScroll` to share its session.
    public func onCameraControlClick(_ action: @escaping () -> Void) -> Self {
      var result = self
      result.click = action
      return result
    }

    public var body: some View {
      content
        .background {
          if enabled && visible && phase == .active {
            InputHost(
              onTouch: onTouch, onStateChange: onStateChange, onSwipe: onSwipe, press: press,
              click: click)
          }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
    }
  }

  @available(iOS 18, *)
  private struct InputHost: UIViewRepresentable {
    let onTouch: ((Touch) -> Void)?
    let onStateChange: ((SideScroll.State) -> Void)?
    let onSwipe: ((Swipe) -> Void)?
    let press: ((SideScroll.Press) -> Void)?
    let click: (() -> Void)?

    func makeUIView(context: Context) -> InputView { InputView() }

    func updateUIView(_ view: InputView, context: Context) {
      view.input.onSwipe = onSwipe
      view.input.onTouch = onTouch
      view.input.onPress = press
      view.input.onClick = click
      view.input.onStateChange = onStateChange
    }

    static func dismantleUIView(_ view: InputView, coordinator: ()) { view.stop() }
  }

  @available(iOS 18, *)
  private final class InputView: UIView {
    let input = SideScroll()
    private var startup: Task<Void, Never>?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard window != nil else {
        stop()
        return
      }
      startup?.cancel()
      startup = Task { [weak self] in
        guard !Task.isCancelled, self?.window?.windowScene?.activationState == .foregroundActive
        else { return }
        let allowed = await SideScroll.requestAccess()
        guard !Task.isCancelled, let self,
          window?.windowScene?.activationState == .foregroundActive
        else { return }
        do {
          guard allowed else { throw SideScroll.Failure.permissionRequired }
          try input.start(in: self)
        } catch {
          input.onStateChange?(.failed(error as? SideScroll.Failure ?? .sessionUnavailable))
        }
      }
    }

    func stop() {
      startup?.cancel()
      startup = nil
      guard input.state == .starting || input.state == .running else { return }
      // Release hardware immediately, but deliver terminal events after SwiftUI's update.
      let touch = input.onTouch
      let press = input.onPress
      let state = input.onStateChange
      input.onTouch = { event in Task { @MainActor in touch?(event) } }
      input.onPress = { event in Task { @MainActor in press?(event) } }
      input.onStateChange = { event in Task { @MainActor in state?(event) } }
      input.stop()
      input.onTouch = touch
      input.onPress = press
      input.onStateChange = state
    }
  }
#endif
