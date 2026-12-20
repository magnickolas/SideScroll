#if os(iOS) && !targetEnvironment(macCatalyst)
  import AVFoundation

  // The capture session is created, used and released only on this serial queue.
  final class Session: @unchecked Sendable {
    static let shared = Session()
    private let queue = DispatchQueue(label: "SideScroll.session")
    private var session: AVCaptureSession?

    enum Event: Sendable { case running, interrupted, failed }
    private var observers: [NSObjectProtocol] = []

    func start(_ report: @escaping @MainActor @Sendable (Event) -> Void) {
      queue.async {
        guard let session = self.configure() else {
          DispatchQueue.main.async { report(.failed) }
          return
        }
        self.session = session
        self.observe(session, report: report)
        session.startRunning()
        let event = Self.statusEvent(session)
        DispatchQueue.main.async { report(event) }
      }
    }

    private static func statusEvent(_ session: AVCaptureSession) -> Event {
      guard session.connections.count == 1, session.connections.first?.isEnabled == false else {
        return .failed
      }
      if session.isInterrupted { return .interrupted }
      return session.isRunning ? .running : .failed
    }

    private func observe(
      _ session: AVCaptureSession,
      report: @escaping @MainActor @Sendable (Event) -> Void
    ) {
      let names = [
        AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification,
        AVCaptureSession.interruptionEndedNotification, AVCaptureSession.didStopRunningNotification,
      ]
      let id = ObjectIdentifier(session)
      for name in names {
        let token = NotificationCenter.default.addObserver(
          forName: name, object: session, queue: nil
        ) {
          [weak self] _ in
          guard let self else { return }
          self.queue.async {
            guard let current = self.session, ObjectIdentifier(current) == id else { return }
            let event: Event
            switch name {
            case AVCaptureSession.runtimeErrorNotification: event = .failed
            case AVCaptureSession.wasInterruptedNotification: event = .interrupted
            default: event = Self.statusEvent(current)
            }
            DispatchQueue.main.async { report(event) }
          }
        }
        observers.append(token)
      }
    }

    private func configure() -> AVCaptureSession? {
      let session = AVCaptureSession()
      guard
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
        let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input)
      else { return nil }
      session.addInput(input)
      let output = AVCapturePhotoOutput()
      guard session.canAddOutput(output) else { return nil }
      session.addOutput(output)
      guard session.connections.count == 1, let link = session.connections.first else {
        return nil
      }
      link.isEnabled = false
      guard !link.isEnabled else { return nil }
      return session
    }

    func status() async -> (Bool, Bool, Bool) {
      await withCheckedContinuation { continuation in
        queue.async {
          let session = self.session
          continuation.resume(
            returning: (
              session?.isRunning == true, session?.isInterrupted == true,
              session?.connections.count == 1 && session?.connections.first?.isEnabled == false
            ))
        }
      }
    }

    func stop() {
      queue.async {
        for token in self.observers { NotificationCenter.default.removeObserver(token) }
        self.observers.removeAll()
        self.session?.stopRunning()
        self.session = nil
      }
    }
  }
#endif
