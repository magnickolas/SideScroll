import Foundation

/// One relative movement. The first movement of a new contact gets a new identifier.
public struct Swipe: Equatable, Sendable {
  public let contact: UInt64
  /// Previous minus current normalized Y. A full stroke is roughly 0.8 on our test device.
  public let delta: Double

  public init(contact: UInt64, delta: Double) {
    self.contact = contact
    self.delta = delta
  }
}

/// Accumulate net movement and emit at most one turn per contact.
public struct PageTurner: Sendable {
  public enum Direction: Sendable { case forward, backward }
  private var contact: UInt64?
  private var distance = 0.0
  private var turned = false
  public var threshold: Double

  public init(threshold: Double = 0.28) {
    self.threshold = threshold
  }

  public mutating func consume(_ swipe: Swipe) -> Direction? {
    guard swipe.delta.isFinite, threshold.isFinite, threshold > 0 else { return nil }
    if contact != swipe.contact {
      contact = swipe.contact
      distance = 0
      turned = false
    }
    guard !turned else { return nil }
    distance += swipe.delta
    guard abs(distance) >= threshold else { return nil }
    turned = true
    return distance > 0 ? .forward : .backward
  }
}

/// One sample from the touch-sensitive strip, independent of physical clicks.
public struct Touch: Equatable, Sendable {
  public enum Phase: Sendable { case began, changed, ended, cancelled }
  public let phase: Phase
  /// Matches Swipe.contact for the same finger movement.
  public let contact: UInt64
  /// Signed NormalizedPositionY. Terminal events retain the last valid position.
  public let position: Double
  /// Centered unit scale, clamped to 0...1. Physical travel may cover only part of it.
  public var normalizedPosition: Double { min(1, max(0, position + 0.5)) }

  /// Previous position minus current position. Zero outside the changed phase.
  public let delta: Double

  var swipe: Swipe? {
    phase == .changed ? Swipe(contact: contact, delta: delta) : nil
  }
}

struct Input {
  private var contact: UInt64 = 0
  private var last: (y: Double, timestamp: UInt64?)?
  private(set) var pressed = false

  mutating func finishTouch(_ phase: Touch.Phase = .cancelled) -> Touch? {
    guard let prior = last else { return nil }
    last = nil
    return Touch(phase: phase, contact: contact, position: prior.y, delta: 0)
  }

  @discardableResult
  mutating func beginPress() -> Touch? {
    pressed = true
    return finishTouch()
  }

  mutating func endPress() -> Bool {
    guard pressed else { return false }
    pressed = false
    _ = finishTouch()
    return true
  }

  mutating func receive(_ description: String, includingPress: Bool = false) -> [Touch] {
    guard !pressed || includingPress else { return [] }
    // Read exact keys only from the parent, never a nested ForceStage event.
    var phase: Substring?
    var contactFlag: Substring?
    var position: Substring?
    var timestamp: UInt64?
    for line in description.split(whereSeparator: { $0.isNewline }) {
      let fields = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
      guard let key = fields.first else { continue }
      if key == "ChildEvents:" { break }
      guard fields.count == 2,
        let value = fields[1].split(maxSplits: 1, whereSeparator: { $0.isWhitespace }).first
      else { continue }
      switch key {
      case "Timestamp:": timestamp = UInt64(value)
      case "Phase:": phase = value
      case "Touch:": contactFlag = value
      case "NormalizedPositionY:": position = value
      default: break
      }
    }
    // HID timestamps are absolute ticks. Only their order matters. A quiet strip
    // or a blocked main thread says nothing about whether the finger lifted.
    if let timestamp, let previous = last?.timestamp, timestamp < previous { return [] }
    if phase == "Ended" || (phase == "Changed" && contactFlag == "0") {
      return finishTouch(.ended).map { [$0] } ?? []
    }
    guard phase == "Began" || phase == "Changed", contactFlag == "1",
      let raw = position, let y = Double(raw), y.isFinite, abs(y) <= 1
    else {
      return finishTouch().map { [$0] } ?? []
    }
    defer { last = (y, timestamp) }
    guard phase == "Changed", let prior = last else {
      // A new contact can arrive without a release for the previous one.
      var events = finishTouch().map { [$0] } ?? []
      contact &+= 1
      events.append(Touch(phase: .began, contact: contact, position: y, delta: 0))
      return events
    }
    guard prior.y != y else { return [] }
    return [Touch(phase: .changed, contact: contact, position: y, delta: prior.y - y)]
  }
}
