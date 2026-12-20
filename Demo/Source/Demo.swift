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
  @Published var status = "Ready"
  @Published var enabled = false
  @Published var paged = false
  @Published var position = 50.0
  @Published var touch: Touch?
  @Published var clicks = 0
  @Published var samples = 0
  private var turner = PageTurner()

  func swipe(_ swipe: Swipe) {
    samples += 1
    if paged {
      guard let turn = turner.consume(swipe) else { return }
      position = position.rounded() + (turn == .forward ? 1 : -1)
    } else {
      position += swipe.delta * 12
    }
    position = min(100, max(0, position))
  }

  func click() {
    clicks += 1
    paged.toggle()
    position = position.rounded()
  }

  func update(_ state: SideScroll.State) {
    switch state {
    case .starting: status = "Starting session"
    case .running: status = "Session running"
    case .stopped: status = "Stopped"
    case .failed(let reason):
      status =
        reason == .permissionRequired ? "Allow Camera in Settings" : String(describing: reason)
      enabled = false
    }
  }

  func toggle() {
    enabled.toggle()
    status = enabled ? "Requesting camera access" : "Stopped"
  }
}

private struct Dashboard: View {
  @StateObject private var model = Model()
  @State private var flight: Flight?

  var body: some View {
    ZStack {
      if let flight {
        CaveFlyer(
          game: flight, enabled: model.enabled, status: model.status,
          toggle: model.toggle, exit: { self.flight = nil })
      } else {
        ruler
      }
    }
    .sideScroll(
      isEnabled: model.enabled,
      onTouch: { touch in
        if let flight {
          if touch.phase == .began || touch.phase == .changed { flight.steer(touch.position) }
        } else {
          model.touch = touch
        }
      },
      onStateChange: model.update,
      onSwipe: { if flight == nil { model.swipe($0) } }
    )
    .onCameraControlClick {
      if let flight { flight.action() } else { model.click() }
    }
    .onDisappear { model.enabled = false }
  }

  private var ruler: some View {
    VStack(alignment: .leading, spacing: 16) {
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
      HStack {
        Button(action: model.toggle) {
          Text(model.enabled ? "Stop" : "Start").bold().frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
        Button {
          model.touch = nil
          flight = Flight()
        } label: {
          Label("Cave Flyer", systemImage: "airplane").frame(maxWidth: .infinity)
        }.buttonStyle(.bordered).tint(.mint)
      }.controlSize(.large)
    }
    .padding(22)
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
