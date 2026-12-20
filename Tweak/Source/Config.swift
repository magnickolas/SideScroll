enum TweakConfig {
  enum Mode: String { case scroll, page }
  enum Action {
    case resume, toggleMode, toggleEnabled, reverseDirection, none
    case saveSensitivity(Double)
  }

  static let initialMode: Mode = .scroll
  static let click: Action = .resume
  static let doubleClick: Action = .toggleMode
  static let longClick: Action = .reverseDirection
  static let tripleClick: Action = .toggleEnabled
  static let clickInterval = 0.3
  static let longPressDuration = 0.6
  static let sensitivityHoldDuration = 0.35
  static let sensitivityDragThreshold = 0.035
  static let sensitivityRange = 0.01...2.5

  static func pageThreshold(for sensitivity: Double) -> Double {
    let standardThreshold = 0.2
    // Keep page turns within one swipe even at minimum sensitivity.
    let maximumThreshold = 0.6
    if sensitivity >= 1 { return standardThreshold / sensitivity }
    let fraction = (1 - sensitivity) / (1 - sensitivityRange.lowerBound)
    return standardThreshold + (maximumThreshold - standardThreshold) * fraction
  }
}
