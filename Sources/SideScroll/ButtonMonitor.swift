#if os(iOS) && !targetEnvironment(macCatalyst)
  import Foundation

  // Private SPI. The main run loop is the only delivery and ownership domain.
  @available(iOS 18, *)
  @MainActor
  final class ButtonMonitor {
    static let shared = ButtonMonitor()
    private typealias Pointer = UnsafeMutableRawPointer
    private typealias Callback = @convention(c) (Pointer?, Pointer?, Pointer?, Pointer?) -> Void
    private typealias Scheduling = @convention(c) (Pointer, CFRunLoop, CFString) -> Void
    private let library = dlopen(
      "/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW | RTLD_LOCAL)
    private var client: Pointer?
    private var unschedule: Scheduling?
    private var eventType: (@convention(c) (Pointer) -> UInt32)?
    private var typeID: (@convention(c) () -> CFTypeID)?
    private var receive: ((String) -> Void)?

    private func symbol<T>(_ name: String, _ type: T.Type) -> T? {
      guard let library, let ptr = dlsym(library, name) else { return nil }
      return unsafeBitCast(ptr, to: T.self)
    }

    func start(_ receive: @escaping (String) -> Void) throws {
      eventType = symbol("IOHIDEventGetType", (@convention(c) (Pointer) -> UInt32).self)
      typeID = symbol("IOHIDEventGetTypeID", (@convention(c) () -> CFTypeID).self)
      unschedule = symbol("IOHIDEventSystemClientUnscheduleWithRunLoop", Scheduling.self)
      guard client == nil, eventType != nil, typeID != nil, unschedule != nil,
        let create = symbol(
          "IOHIDEventSystemClientCreateWithType",
          (@convention(c) (Pointer?, Int32, Pointer?) -> Pointer?).self),
        let register = symbol(
          "IOHIDEventSystemClientRegisterEventCallback",
          (@convention(c) (Pointer, Callback, Pointer?, Pointer?) -> Void).self),
        let schedule = symbol("IOHIDEventSystemClientScheduleWithRunLoop", Scheduling.self),
        let monitor = create(nil, 1, nil)
      else { throw SideScroll.Failure.monitorUnavailable }
      client = monitor
      self.receive = receive
      register(
        monitor,
        { _, _, _, event in
          guard Thread.isMainThread, let event else { return }
          MainActor.assumeIsolated {
            let monitor = ButtonMonitor.shared
            guard let receive = monitor.receive else { return }
            let object = Unmanaged<AnyObject>.fromOpaque(event).takeUnretainedValue()
            guard CFGetTypeID(object) == monitor.typeID?(), monitor.eventType?(event) == 42 else {
              return
            }
            receive(CFCopyDescription(object) as String)
          }
        }, nil, nil)
      schedule(monitor, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }

    func stop() {
      receive = nil
      guard let client else { return }
      self.client = nil
      unschedule?(client, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
      // A caller can stop from inside the HID callback. Keep the Create reference
      // alive until the main queue has unwound that callback.
      let retained = Unmanaged<AnyObject>.fromOpaque(client).takeRetainedValue()
      DispatchQueue.main.async { withExtendedLifetime(retained) {} }
    }
  }
#endif
