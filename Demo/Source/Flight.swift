import Foundation
import Observation

// Horizontal units are screen widths. Altitude is a fraction of the playfield, top to bottom.
@Observable final class Flight {
  enum Phase { case ready, flying, paused, crashed }
  private(set) var phase = Phase.ready
  private(set) var distance = 0.0
  private(set) var altitude = 0.5
  private(set) var target = 0.5
  private(set) var shield = 0.0
  private(set) var charged = true
  private(set) var gems = 0
  private(set) var nextGem = 0.58
  var reversed = false

  var score: Int { Int(distance * 100) + gems * 50 }

  static func center(_ x: Double) -> Double {
    let curve = 0.15 * sin(x * 3.1) + 0.077 * sin(x * 5.7) + 0.036 * sin(x * 9.3)
    return 0.5 + curve * min(1, max(0, x - 0.22))
  }

  static func radius(_ x: Double) -> Double {
    0.27 - min(0.115, max(0, x) * 0.009) + 0.016 * cos(x * 7)
  }

  var gemAltitude: Double { Self.center(nextGem) + 0.075 * cos(nextGem * 8) }

  func steer(_ position: Double) {
    // Measured usable travel is about -0.4 ... 0.4.
    aim(0.5 + (reversed ? -position : position))
  }

  func aim(_ y: Double) {
    guard phase == .flying || phase == .ready, y.isFinite else { return }
    target = phase == .ready ? min(0.73, max(0.27, y)) : min(0.94, max(0.06, y))
  }

  func action() {
    switch phase {
    case .ready:
      altitude = target
      phase = .flying
    case .paused: phase = .flying
    case .crashed:
      distance = 0
      altitude = 0.5
      target = 0.5
      shield = 0
      charged = true
      gems = 0
      nextGem = 0.58
      phase = .flying
    case .flying:
      guard charged, shield == 0 else { return }
      charged = false
      shield = 1.6
    }
  }

  func pause() {
    if phase == .flying { phase = .paused }
  }

  func advance(_ seconds: Double) {
    guard phase == .flying else { return }
    var remaining = min(seconds, 0.1)
    while remaining > 0 {
      let dt = min(remaining, 1.0 / 120)
      remaining -= dt
      distance += dt * min(0.56, 0.245 + 0.019 * distance)
      altitude += (target - altitude) * (1 - exp(-dt * 16))
      let center = Self.center(distance)
      let limit = Self.radius(distance) - 0.02
      if abs(altitude - center) > limit {
        guard shield > 0 else {
          phase = .crashed
          return
        }
        altitude = center + min(limit, max(-limit, altitude - center))
      }
      shield = max(0, shield - dt)
      if abs(distance - nextGem) < 0.045 && abs(altitude - gemAltitude) < 0.045 {
        gems += 1
        charged = true
        nextGem += 0.73
      } else if distance > nextGem + 0.045 {
        nextGem += 0.73
      }
    }
  }
}
