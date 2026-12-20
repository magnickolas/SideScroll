#if os(iOS) && !targetEnvironment(macCatalyst)
  import AVFoundation

  // The capture session is created, used and released only on this serial queue.
  final class Session: @unchecked Sendable {
    static let shared = Session()
    private let queue = DispatchQueue(label: "SideScroll.session")
    private var session: AVCaptureSession?

    func start(_ completion: @escaping @MainActor @Sendable (Bool) -> Void) {
      queue.async {
        let started = self.configure()
        DispatchQueue.main.async { completion(started) }
      }
    }

    private func configure() -> Bool {
      let session = AVCaptureSession()
      guard
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
        let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input)
      else { return false }
      session.addInput(input)
      let output = AVCapturePhotoOutput()
      guard session.canAddOutput(output) else { return false }
      session.addOutput(output)
      guard session.connections.count == 1, let link = session.connections.first else {
        return false
      }
      link.isEnabled = false
      guard !link.isEnabled else { return false }
      session.startRunning()
      guard session.isRunning, !link.isEnabled else {
        session.stopRunning()
        return false
      }
      self.session = session
      return true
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
        self.session?.stopRunning()
        self.session = nil
      }
    }
  }
#endif
