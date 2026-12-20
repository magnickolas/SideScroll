import SwiftUI

struct CaveFlyer: View {
  let game: Flight
  let enabled: Bool
  let status: String
  let toggle: () -> Void
  let exit: () -> Void
  @AppStorage("flightBest") private var best = 0
  @Environment(\.scenePhase) private var scene

  private var actionDisabled: Bool {
    game.phase == .flying && (!game.charged || game.shield > 0)
  }

  private var action: String {
    switch game.phase {
    case .ready: "Launch"
    case .paused: "Resume"
    case .crashed: "Fly again"
    case .flying: game.shield > 0 ? "Protected" : game.charged ? "Shield" : "Find a gem"
    }
  }

  var body: some View {
    VStack(spacing: 12) {
      HStack {
        Button(action: exit) { Image(systemName: "chevron.left").frame(width: 36, height: 40) }
          .accessibilityLabel("Back to ruler")
        Text("Cave Flyer").font(.title2.bold())
        Spacer()
        if game.phase == .flying {
          Button("Pause", systemImage: "pause.fill") { game.pause() }
        }
      }
      GeometryReader { geo in
        Canvas { context, size in game.draw(&context, size) }
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged {
              game.aim($0.location.y / max(1, geo.size.height))
            }
          )
          .overlay(alignment: .top) {
            HStack {
              Text(String(format: "%05d", game.score)).font(.title.bold())
              Spacer()
              Label("\(game.gems)", systemImage: "diamond.fill").foregroundStyle(.yellow)
              Text("BEST \(max(best, game.score))")
            }.font(.caption.bold()).monospacedDigit().padding()
              .background(
                LinearGradient(
                  colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
              )
              .allowsHitTesting(false)
          }
          .overlay(alignment: .bottom) {
            if game.phase != .flying {
              VStack(spacing: 6) {
                Text(
                  game.phase == .crashed
                    ? "Impact · \(game.score) pts"
                    : game.phase == .paused ? "Paused" : "Skim the crystal caves"
                )
                .font(.headline)
                Text(
                  "Slide or drag to steer. Click for shield.\nGems recharge it and add 50 points."
                )
                .font(.footnote).foregroundStyle(.white.opacity(0.8))
              }.multilineTextAlignment(.center).padding(.bottom, 18).padding(.top, 30)
                .frame(maxWidth: .infinity)
                .background(
                  LinearGradient(
                    colors: [.clear, .black.opacity(0.8), .black.opacity(0.88)], startPoint: .top,
                    endPoint: .bottom)
                )
                .allowsHitTesting(false)
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 24))
      }
      Button(action: game.action) {
        Label(action, systemImage: game.phase == .flying ? "shield.fill" : "paperplane.fill")
          .font(.headline).frame(maxWidth: .infinity)
      }.buttonStyle(.borderedProminent).controlSize(.large)
        .foregroundStyle(actionDisabled ? Color.white : Color.black)
        .disabled(actionDisabled)
      HStack {
        Button(enabled ? "Stop input" : "Use Camera Control", action: toggle)
        Spacer()
        Toggle("Reverse", isOn: Bindable(game).reversed).fixedSize()
      }.font(.subheadline)
      Text(
        enabled || status != "Ready" && status != "Stopped"
          ? status : "Touchscreen steering available"
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    .tint(.mint).padding(.horizontal, 18).padding(.bottom, 10)
    .background(Color(red: 0.025, green: 0.035, blue: 0.08).ignoresSafeArea())
    .onChange(of: scene) { if scene != .active { game.pause() } }
    .onChange(of: game.phase) { best = max(best, game.score) }
    .onDisappear { best = max(best, game.score) }
    .sensoryFeedback(.success, trigger: game.gems) { $1 > $0 }
    .sensoryFeedback(.impact, trigger: game.phase) { _, next in next == .crashed }
    .sensoryFeedback(.selection, trigger: game.charged) { _, ready in !ready }
    .task(id: game.phase) {
      guard game.phase == .flying else { return }
      var last = ProcessInfo.processInfo.systemUptime
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
        let now = ProcessInfo.processInfo.systemUptime
        game.advance(now - last)
        last = now
      }
    }
  }
}

extension Flight {
  fileprivate func draw(_ c: inout GraphicsContext, _ size: CGSize) {
    let w = size.width
    let h = size.height
    let sky = Color(red: 0.11, green: 0.09, blue: 0.29)
    let dark = Color(red: 0.025, green: 0.04, blue: 0.115)
    let mint = Color(red: 0.3, green: 1, blue: 0.9)
    let amber = Color(red: 1, green: 0.76, blue: 0.27)
    let ship = CGPoint(x: w * 0.22, y: h * (phase == .ready ? target : altitude))
    func disc(_ p: CGPoint, _ radius: Double) -> Path {
      Path(
        ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius))
    }
    func glow(_ p: CGPoint, _ r: Double, _ color: Color) {
      c.fill(
        disc(p, r),
        with: .radialGradient(
          Gradient(colors: [color, .clear]), center: p, startRadius: 0, endRadius: r))
    }
    func polygon(_ points: [CGPoint], _ color: Color) {
      var path = Path()
      path.addLines(points)
      path.closeSubpath()
      c.fill(path, with: .color(color))
    }
    c.fill(
      Path(CGRect(origin: .zero, size: size)),
      with: .linearGradient(
        Gradient(colors: [dark, sky, .indigo, sky, dark]), startPoint: .zero,
        endPoint: CGPoint(x: 0, y: h)))
    for i in 1...96 {
      let x = (Double(i) * 0.618034 + 100 - distance * 0.065).truncatingRemainder(dividingBy: 1)
      let y = (Double(i) * 0.414214).truncatingRemainder(dividingBy: 1)
      c.fill(
        disc(CGPoint(x: x * w, y: y * h), i % 4 == 0 ? 1.3 : 0.65),
        with: .color(.white.opacity(0.55)))
    }
    let moon = CGPoint(x: w * 0.73, y: h * 0.42)
    glow(moon, w * 0.37, .orange.opacity(0.42))
    let r = w * 0.145
    c.fill(
      disc(moon, r),
      with: .linearGradient(
        Gradient(colors: [.yellow, .orange, .pink]),
        startPoint: CGPoint(x: moon.x, y: moon.y - r), endPoint: CGPoint(x: moon.x, y: moon.y + r)))
    for i in 0...5 {
      let dy = Double(i) * r / 6
      let dx = sqrt(r * r - dy * dy)
      c.fill(
        Path(CGRect(x: moon.x - dx, y: moon.y + dy, width: 2 * dx, height: 1 + dy * 0.07)),
        with: .color(sky.opacity(0.65)))
    }

    // Sample the collision curve in world space so the rock faces stay fixed as they scroll.
    for sign in [-1.0, 1.0] {
      let edge = sign < 0 ? 0.0 : h
      for layer in 0...3 {
        var points = [CGPoint]()
        let step = layer == 1 ? 0.02 : 0.065
        let origin = distance - 0.22
        let first = Int(floor(origin / step))
        for i in first...first + Int(ceil(1 / step)) + 1 {
          let x = Double(i) * step
          let offset = [-0.065, 0, 0.055, 0.12][layer]
          let noise =
            layer == 1
            ? 0
            : 0.022 * sin(Double(i) * 2.37 + Double(layer)) + 0.012 * cos(Double(i) * 5.8 + sign)
          let y = Self.center(x) + sign * (Self.radius(x) + offset + noise)
          points.append(CGPoint(x: (x - origin) * w, y: y * h))
        }
        let colors = [
          sky.opacity(0.48), Color.teal.opacity(0.8), Color(red: 0.06, green: 0.16, blue: 0.26),
          dark,
        ]
        polygon(points + [CGPoint(x: w + 40, y: edge), CGPoint(x: -40, y: edge)], colors[layer])
        if layer == 1 {
          var rim = Path()
          rim.addLines(points)
          c.stroke(rim, with: .color(mint.opacity(0.22)), lineWidth: 7)
          c.stroke(rim, with: .color(mint), lineWidth: 1.6)
        }
      }
    }
    let gem = CGPoint(x: ship.x + (nextGem - distance) * w, y: gemAltitude * h)
    glow(gem, 25, amber.opacity(0.65))
    c.fill(disc(gem, 12), with: .color(dark.opacity(0.68)))
    polygon(
      [
        CGPoint(x: gem.x - 7, y: gem.y), CGPoint(x: gem.x, y: gem.y - 11),
        CGPoint(x: gem.x + 7, y: gem.y), CGPoint(x: gem.x, y: gem.y + 11),
      ], amber)
    c.fill(disc(gem, 3), with: .color(.white))
    if shield > 0 {
      c.fill(disc(ship, 25), with: .color(mint.opacity(0.18)))
      c.stroke(disc(ship, 25), with: .color(mint), lineWidth: 2)
    }
    if phase == .crashed { glow(ship, 46, .red) }
    c.translateBy(x: ship.x, y: ship.y)
    c.rotate(by: .radians(min(0.46, max(-0.46, (target - altitude) * 4))))
    let flame = 30 + 5 * sin(distance * 100)
    polygon([CGPoint(x: -6, y: -4), CGPoint(x: -flame, y: 0), CGPoint(x: -6, y: 4)], mint)
    polygon(
      [
        CGPoint(x: -13, y: -10), CGPoint(x: 17, y: 0), CGPoint(x: -13, y: 10), CGPoint(x: -7, y: 0),
      ], .white)
    polygon([CGPoint(x: -7, y: 0), CGPoint(x: 17, y: 0), CGPoint(x: -13, y: 10)], mint)
  }
}
