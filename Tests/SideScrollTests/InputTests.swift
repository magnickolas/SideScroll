import XCTest

@testable import SideScroll

final class InputTests: XCTestCase {
  func sample(_ y: String, phase: String = "Changed", touch: Int = 1) -> String {
    """
    EventType: TouchSensitiveButton
    Phase: \(phase)
    NormalizedPositionX: nan
    NormalizedPositionY: \(y)
    Touch: \(touch)
    ChildEvents:
        Phase: Began
    """
  }

  func testNormalizedPositionClampsWithoutChangingRawPosition() {
    for (position, expected) in [(-0.9, 0.0), (-0.25, 0.25), (0, 0.5), (0.25, 0.75), (0.9, 1)] {
      let touch = Touch(phase: .changed, contact: 1, position: position, delta: 0)
      XCTAssertEqual(touch.normalizedPosition, expected)
      XCTAssertEqual(touch.position, position)
    }
  }

  func testAbsolutePositionAndRelease() throws {
    var input = Input()
    XCTAssertTrue(input.receive(sample("0.405748", phase: "Began", touch: 0)).isEmpty)
    let first = try XCTUnwrap(input.receive(sample("0.391387")).first)
    XCTAssertEqual(first.phase, .began)
    XCTAssertEqual(first.position, 0.391387)
    XCTAssertNil(first.swipe)
    let next = try XCTUnwrap(input.receive(sample("-0.056411")).first)
    XCTAssertEqual(next.phase, .changed)
    XCTAssertEqual(next.position, -0.056411)
    XCTAssertEqual(next.swipe?.contact, first.contact)
    XCTAssertEqual(next.delta, 0.447798, accuracy: 1e-6)
    XCTAssertTrue(input.receive(sample("-0.056411")).isEmpty)
    let end = try XCTUnwrap(input.receive(sample("nan", touch: 0)).first)
    XCTAssertEqual(end.phase, .ended)
    XCTAssertEqual(end.position, next.position)
    XCTAssertEqual(end.contact, first.contact)
    XCTAssertNil(end.swipe)
    XCTAssertTrue(input.receive(sample("0", phase: "Ended")).isEmpty)
  }

  func testTapAndExplicitCancellation() {
    var input = Input()
    let down = input.receive(sample("0", phase: "Began"))
    XCTAssertEqual(down.first?.phase, .began)
    XCTAssertEqual(input.receive(sample("0", phase: "Ended")).first?.phase, .ended)
    _ = input.receive(sample("0.4"))
    XCTAssertEqual(
      input.receive(sample("0", phase: "Cancelled")).first?.phase, .cancelled)
    XCTAssertNil(input.finishTouch())
  }

  func testReplacementAndStop() throws {
    var input = Input()
    let first = try XCTUnwrap(input.receive(sample("0.2")).first)
    let replacement = input.receive(sample("-0.2", phase: "Began"))
    XCTAssertEqual(replacement.map { $0.phase }, [.cancelled, .began])
    XCTAssertEqual(first.contact, replacement.first?.contact)
    XCTAssertNotEqual(first.contact, replacement.last?.contact)
    let stop = try XCTUnwrap(input.finishTouch())
    XCTAssertEqual(stop.phase, .cancelled)
    XCTAssertEqual(stop.contact, replacement.last?.contact)
    XCTAssertNil(input.finishTouch())
  }

  func testSignedMovement() throws {
    var input = Input()
    XCTAssertNil(input.receive(sample("0.4", phase: "Began")).last?.swipe)
    let a = try XCTUnwrap(input.receive(sample("-0.1")).last?.swipe)
    let b = try XCTUnwrap(input.receive(sample("0.1")).last?.swipe)
    XCTAssertEqual(a.contact, b.contact)
    XCTAssertEqual(a.delta, 0.5, accuracy: 1e-6)
    XCTAssertEqual(b.delta, -0.2, accuracy: 1e-6)
  }

  func testLostContactAndInvalidInputNeverJump() {
    for end in [
      sample("0", touch: 0), sample("nan"), sample("inf"), sample("20"),
      sample("0", phase: "Ended"), "ChildEvents: " + sample("0"), "",
    ] {
      var input = Input()
      XCTAssertNil(input.receive(sample("0.4")).last?.swipe)
      XCTAssertNil(input.receive(end).last?.swipe)
      XCTAssertNil(input.receive(sample("-0.4")).last?.swipe)
    }
  }

  func testPauseDoesNotRearmPageTurnUntilLift() throws {
    var input = Input()
    var pages = PageTurner()
    func send(_ ticks: UInt64, _ y: String, _ phase: String = "Changed") -> [Touch] {
      input.receive("Timestamp: \(ticks)\n" + sample(y, phase: phase))
    }
    let id = try XCTUnwrap(send(10, "0.4", "Began").first?.contact)
    let first = try XCTUnwrap(send(20, "0.1").first?.swipe)
    XCTAssertEqual(pages.consume(first), .forward)
    let next = try XCTUnwrap(send(100_000_000, "0").first?.swipe)
    XCTAssertEqual(next.contact, id)
    XCTAssertEqual(next.delta, 0.1, accuracy: 1e-6)
    XCTAssertNil(pages.consume(next))
    XCTAssertTrue(send(30, "0", "Ended").isEmpty)
    XCTAssertNil(pages.consume(try XCTUnwrap(send(100_000_001, "-0.3").first?.swipe)))
    XCTAssertEqual(send(100_000_002, "0", "Ended").first?.phase, .ended)
    XCTAssertNotEqual(send(100_000_003, "0.4", "Began").first?.contact, id)
    XCTAssertEqual(pages.consume(try XCTUnwrap(send(100_000_004, "0").first?.swipe)), .forward)
  }

  func testPrefixedKeysAndChildFieldsDoNotOverrideTouch() {
    var input = Input()
    let prefix = "ScrollPhase: Ended\nOtherTouch: 0\nFakeNormalizedPositionY: -1\n"
    let first = input.receive(prefix + sample("0.3"))
    XCTAssertEqual(first.first?.position, 0.3)
    XCTAssertEqual(input.receive(sample("0")).first?.phase, .changed)
  }

  func testClickAndCancel() {
    var input = Input()
    _ = input.receive(sample("0.2"))
    XCTAssertEqual(input.beginPress()?.phase, .cancelled)
    XCTAssertTrue(input.receive(sample("-0.2")).isEmpty)
    XCTAssertTrue(input.endPress())
    XCTAssertFalse(input.endPress())
    XCTAssertEqual(input.receive(sample("0")).first?.phase, .began)
  }

  func testPressedMovementStartsAndEndsWithItsOwnContact() throws {
    var input = Input()
    let before = try XCTUnwrap(input.receive(sample("0.4")).first)
    XCTAssertEqual(input.beginPress()?.contact, before.contact)
    let held = try XCTUnwrap(input.receive(sample("0.2"), includingPress: true).first)
    XCTAssertEqual(held.phase, .began)
    XCTAssertNotEqual(held.contact, before.contact)
    let moved = try XCTUnwrap(input.receive(sample("0.1"), includingPress: true).first?.swipe)
    XCTAssertEqual(moved.contact, held.contact)
    XCTAssertEqual(moved.delta, 0.1, accuracy: 0.0001)
    XCTAssertTrue(input.endPress())
    let after = try XCTUnwrap(input.receive(sample("0")).first)
    XCTAssertEqual(after.phase, .began)
    XCTAssertNotEqual(after.contact, held.contact)
  }

  func testNetTravelAndSingleTurn() {
    var pages = PageTurner()
    XCTAssertNil(pages.consume(Swipe(contact: 1, delta: 0.2)))
    XCTAssertNil(pages.consume(Swipe(contact: 2, delta: 0.2)))
    XCTAssertNil(pages.consume(Swipe(contact: 2, delta: -0.15)))
    XCTAssertNil(pages.consume(Swipe(contact: 2, delta: 0.2)))
    XCTAssertEqual(pages.consume(Swipe(contact: 2, delta: 0.05)), .forward)
    XCTAssertNil(pages.consume(Swipe(contact: 2, delta: -0.7)))
    XCTAssertEqual(pages.consume(Swipe(contact: 3, delta: -0.3)), .backward)
  }
}
