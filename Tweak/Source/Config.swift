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
  static let sensitivityDragThreshold = 0.035
  static let sensitivityRange = 0.5...2.5
}
