import SideScroll
import SwiftUI

@main
struct Demo: App {
  var body: some Scene {
    WindowGroup { Dashboard().preferredColorScheme(.dark) }
  }
}

@MainActor
private final class Model: ObservableObject {
  let control = SideScroll()
  weak var host: UIView?
  @Published var status = "Ready"
  @Published var enabled = false
  @Published var paged = false
  @Published var position = 50.0
  @Published var touch: Touch?
  @Published var clicks = 0
  @Published var samples = 0
  private var turner = PageTurner()

  init() {
    control.onTouch = { [weak self] in self?.touch = $0 }
    control.onSwipe = { [weak self] swipe in
      guard let self else { return }
      samples += 1
      if paged {
        guard let turn = turner.consume(swipe) else { return }
        position = position.rounded() + (turn == .forward ? 1 : -1)
      } else {
        position += swipe.delta * 12
      }
      position = min(100, max(0, position))
    }
    control.onClick = { [weak self] in
      guard let self else { return }
      clicks += 1
      paged.toggle()
      position = position.rounded()
    }
    control.onStateChange = { [weak self] state in
      guard let self else { return }
      switch state {
      case .starting: status = "Starting session"
      case .running: status = "Session running"
      case .stopped: status = "Stopped"
      case .failed(let reason):
        status = String(describing: reason)
        enabled = false
      }
    }
  }

  func toggle() {
    enabled.toggle()
    guard enabled else {
      control.stop()
      status = "Stopped"
      return
    }
    status = "Requesting camera access"
    Task {
      let allowed = await SideScroll.requestAccess()
      guard enabled else { return }
      guard allowed else {
        status = "Allow Camera in Settings"
        enabled = false
        return
      }
      resume()
    }
  }

  func resume() {
    guard enabled, let host, host.window?.windowScene?.activationState == .foregroundActive else {
      return
    }
    do { try control.start(in: host) } catch {
      status = String(describing: error)
      enabled = false
    }
  }
}

private struct Host: UIViewRepresentable {
  let model: Model
  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    model.host = view
    return view
  }
  func updateUIView(_ uiView: UIView, context: Context) {}
}

private struct Dashboard: View {
  @StateObject private var model = Model()
  @Environment(\.scenePhase) private var phase

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Label("SideScroll", systemImage: "slider.vertical.3").font(.headline)
        Spacer()
        Text(model.status).font(.caption).foregroundStyle(.mint)
      }
      Picker("Mode", selection: $model.paged) {
        Text("Scroll").tag(false)
        Text("Pages").tag(true)
      }.pickerStyle(.segmented)
      GeometryReader { geo in
        let step: CGFloat = 66
        let center = Int(model.position.rounded())
        ZStack {
          ForEach(max(0, center - 10)...min(100, center + 10), id: \.self) { i in
            HStack(spacing: 16) {
              Text(String(format: "%03d", i)).monospacedDigit().font(.title.bold())
              Rectangle().frame(height: 1)
              Image(systemName: i == center ? "arrowtriangle.left.fill" : "minus")
            }
            .foregroundStyle(i == center ? Color.mint : Color.secondary)
            .padding(.horizontal)
            .frame(height: step - 6)
            .background(
              i == center ? Color.mint.opacity(0.13) : Color.clear,
              in: RoundedRectangle(cornerRadius: 12)
            )
            .offset(y: CGFloat(Double(i) - model.position) * step)
          }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .clipped()
        .mask(
          LinearGradient(
            colors: [.clear, .white, .white, .clear], startPoint: .top, endPoint: .bottom))
      }
      TouchMeter(touch: model.touch)
      Text("\(model.samples) movements     \(model.clicks) clicks").font(.caption.monospaced())
      Text("Slide on Camera Control to move. Click to switch modes.").font(.headline)
      Text("Uses a camera session with image delivery disabled. No photos or video are saved.")
        .font(.footnote).foregroundStyle(.secondary)
      Button(action: model.toggle) {
        Text(model.enabled ? "Stop" : "Start").bold().frame(maxWidth: .infinity)
      }.buttonStyle(.borderedProminent).controlSize(.large).tint(.mint).foregroundStyle(.black)
    }
    .padding(22)
    .background(Host(model: model))
    .onChange(of: phase) { _, next in
      if next == .active { model.resume() } else { model.control.stop() }
    }
    .onDisappear {
      model.enabled = false
      model.control.stop()
    }
  }
}

private struct TouchMeter: View {
  let touch: Touch?

  var body: some View {
    let active = touch?.phase == .began || touch?.phase == .changed
    VStack(spacing: 8) {
      HStack {
        Text("Touch")
        Spacer()
        if let touch {
          Text("#\(touch.contact)  \(String(describing: touch.phase))")
          Text(String(format: "%+.3f", touch.position)).monospacedDigit()
        } else {
          Text("No contact")
        }
      }.font(.subheadline)
      GeometryReader { geo in
        Capsule().fill(.secondary.opacity(0.35)).frame(height: 4)
          .overlay { Rectangle().fill(.secondary).frame(width: 1, height: 12) }
          .overlay(alignment: .leading) {
            if let touch {
              // Display a centered unit span. Keep the numeric value unscaled.
              let fraction = CGFloat(min(1, max(0, touch.position + 0.5)))
              Circle().fill(active ? Color.mint : Color.secondary)
                .frame(width: 14, height: 14)
                .offset(x: fraction * (geo.size.width - 14))
            }
          }
          .frame(height: 16)
      }.frame(height: 16)
    }
  }
}
