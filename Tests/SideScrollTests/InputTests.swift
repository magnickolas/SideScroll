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
    XCTAssertTrue(input.receive(sample("0.405748", phase: "Began", touch: 0), at: 0).isEmpty)
    let first = try XCTUnwrap(input.receive(sample("0.391387"), at: 0.01).first)
    XCTAssertEqual(first.phase, .began)
    XCTAssertEqual(first.position, 0.391387)
    XCTAssertNil(first.swipe)
    let next = try XCTUnwrap(input.receive(sample("-0.056411"), at: 0.1).first)
    XCTAssertEqual(next.phase, .changed)
    XCTAssertEqual(next.position, -0.056411)
    XCTAssertEqual(next.swipe?.contact, first.contact)
    XCTAssertEqual(next.delta, 0.447798, accuracy: 1e-6)
    XCTAssertTrue(input.receive(sample("-0.056411"), at: 0.11).isEmpty)
    let end = try XCTUnwrap(input.receive(sample("nan", touch: 0), at: 0.12).first)
    XCTAssertEqual(end.phase, .ended)
    XCTAssertEqual(end.position, next.position)
    XCTAssertEqual(end.contact, first.contact)
    XCTAssertNil(end.swipe)
    XCTAssertTrue(input.receive(sample("0", phase: "Ended"), at: 0.13).isEmpty)
  }

  func testTapAndExplicitCancellation() {
    var input = Input()
    let down = input.receive(sample("0", phase: "Began"), at: 0)
    XCTAssertEqual(down.first?.phase, .began)
    XCTAssertEqual(input.receive(sample("0", phase: "Ended"), at: 0.01).first?.phase, .ended)
    _ = input.receive(sample("0.4"), at: 1)
    XCTAssertEqual(
      input.receive(sample("0", phase: "Cancelled"), at: 1.01).first?.phase, .cancelled)
    XCTAssertNil(input.finishTouch())
  }

  func testReplacementAndStop() throws {
    var input = Input()
    let first = try XCTUnwrap(input.receive(sample("0.2"), at: 0).first)
    let replacement = input.receive(sample("-0.2"), at: 1)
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
    XCTAssertNil(input.receive(sample("0.4", phase: "Began"), at: 1).last?.swipe)
    let a = try XCTUnwrap(input.receive(sample("-0.1"), at: 1.02).last?.swipe)
    let b = try XCTUnwrap(input.receive(sample("0.1"), at: 1.03).last?.swipe)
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
      XCTAssertNil(input.receive(sample("0.4"), at: 1).last?.swipe)
      XCTAssertNil(input.receive(end, at: 1.01).last?.swipe)
      XCTAssertNil(input.receive(sample("-0.4"), at: 1.02).last?.swipe)
    }
  }

  func testMissingEndAndNewBegan() throws {
    var input = Input()
    _ = input.receive(sample("0.2"), at: 0)
    let a = try XCTUnwrap(input.receive(sample("0"), at: 0.01).last?.swipe)
    XCTAssertNil(input.receive(sample("-0.3"), at: 1).last?.swipe)
    let b = try XCTUnwrap(input.receive(sample("0"), at: 1.01).last?.swipe)
    XCTAssertNotEqual(a.contact, b.contact)
    XCTAssertNil(input.receive(sample("0.4", phase: "Began"), at: 1.02).last?.swipe)
    let c = try XCTUnwrap(input.receive(sample("0"), at: 1.03).last?.swipe)
    XCTAssertNotEqual(b.contact, c.contact)
  }

  func testClickAndCancel() {
    var input = Input()
    _ = input.receive(sample("0.2"), at: 1)
    XCTAssertEqual(input.beginPress()?.phase, .cancelled)
    XCTAssertTrue(input.receive(sample("-0.2"), at: 1.02).isEmpty)
    XCTAssertTrue(input.endPress())
    XCTAssertFalse(input.endPress())
    XCTAssertEqual(input.receive(sample("0"), at: 1.03).first?.phase, .began)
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
