struct ClickSequence {
  private var clickCount = 0
  private var deadline = 0.0
  private var pressedAt: Double?
  private var dragArmed = false
  private var dragDistance = 0.0
  private var adjusting = false

  mutating func begin(at time: Double) -> TweakConfig.Action? {
    guard pressedAt == nil else { return nil }
    let pending = time >= deadline ? commitClicks() : nil
    pressedAt = time
    return pending
  }

  mutating func drag(by distance: Double, at time: Double) -> Double? {
    guard let pressedAt, clickCount == 1,
      time - pressedAt >= TweakConfig.sensitivityHoldDuration
    else { return nil }
    // The first eligible delta may include motion from before the hold elapsed.
    guard dragArmed else {
      dragArmed = true
      return nil
    }
    dragDistance += distance
    if abs(dragDistance) >= TweakConfig.sensitivityDragThreshold { adjusting = true }
    return adjusting ? dragDistance : nil
  }

  mutating func end(at time: Double) -> TweakConfig.Action? {
    guard let pressedAt else { return nil }
    self.pressedAt = nil
    if adjusting {
      let action = TweakConfig.Action.saveSensitivity(dragDistance)
      self = ClickSequence()
      return action
    }
    dragArmed = false
    dragDistance = 0
    if clickCount == 0, time - pressedAt >= TweakConfig.longPressDuration {
      return TweakConfig.longClick
    }
    clickCount += 1
    if clickCount == 3 {
      clickCount = 0
      return TweakConfig.tripleClick
    }
    deadline = time + TweakConfig.clickInterval
    return nil
  }

  mutating func commitClicks() -> TweakConfig.Action? {
    defer { clickCount = 0 }
    switch clickCount {
    case 1: return TweakConfig.click
    case 2: return TweakConfig.doubleClick
    default: return nil
    }
  }
}
