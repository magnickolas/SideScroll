# SideScroll

Use the iPhone’s Camera Control to scroll, turn pages, or trigger actions.

**Swift 6 · iOS 18+ · Private APIs**

- **[Swift package](#use-it-in-your-app)** for adding swipe, touch, press, and click input to a SwiftUI or UIKit app.
- **[Sideloadable tweak](Tweak/README.md)** for adding scrolling and page turns to compatible iPhone apps using a prebuilt dylib.

![A finger swipes along the iPhone’s Camera Control to scroll a book up and down](Media/SideScroll.webp)

## Try the Swift package demo

Run `bash build-demo.sh` on a Mac with Xcode, then sideload `SideScrollDemo.ipa`. Camera Control starts automatically once you grant camera access.

Slide your finger along Camera Control to move the ruler. Click to switch between scrolling and paging.

Tap **Cave Flyer**, then **Launch**. Your finger’s position on Camera Control sets the ship’s altitude. Lift to hold steady, click to activate the shield, and collect gold gems to recharge it.

## Use it in your app

Add `https://github.com/magnickolas/SideScroll.git` via Swift Package Manager.

Set `NSCameraUsageDescription` in your app’s Info.plist. SideScroll uses a camera session with image delivery disabled.

### SwiftUI

Swipe to move the slider and click to reset it.

```swift
import SideScroll
import SwiftUI

struct ContentView: View {
    @State private var enabled = false
    @State private var position = 50.0

    var body: some View {
        VStack {
            Toggle("Use Camera Control", isOn: $enabled)
            Slider(value: $position, in: 0...100)
        }
        .padding()
        .sideScroll(isEnabled: enabled) { swipe in
            position = min(100, max(0, position + swipe.delta * 12))
        }
        .onCameraControlClick { position = 50 }
    }
}
```

Use `.onCameraControlPress` for press events (`.began`, `.ended`, `.cancelled`) or `.onCameraControlClick` for completed clicks.

`onTouch` provides absolute finger position. Use `touch.normalizedPosition` for a value between `0` and `1`.

Only one view can listen at a time. The newest visible SwiftUI listener takes over, and the previous one resumes when it closes. Input pauses while the app is inactive. See the [demo](Demo/Source/Demo.swift) for touch tracking, paging and error handling.

### UIKit

```swift
import SideScroll
import UIKit

@MainActor
final class Reader: UIViewController {
    private let input = SideScroll()

    func enableControls() async throws {
        guard await SideScroll.requestAccess() else { return }
        input.onTouch = { print($0.phase, $0.position, $0.contact) }
        input.onSwipe = { print($0.delta) }
        input.onClick = { print("Click") }
        input.onStateChange = { print($0) }
        guard viewIfLoaded?.window?.windowScene?.activationState == .foregroundActive else { return }
        try input.start(in: view)
    }
}
```

`onTouch` reports a signed finger position and a contact ID shared with `onSwipe`. Each touch begins with `.began`, moves with `.changed`, and finishes with `.ended` or `.cancelled`. A physical click cancels touch tracking. The final event keeps the last valid position.

Set `onPressedSwipe` to receive strip movement during a physical press through a separate callback.

In UIKit, call `enableControls()` when the view appears and `input.stop()` when it disappears. SideScroll stops when the app becomes inactive. Call `enableControls()` again on `UIApplication.didBecomeActiveNotification` if the reader is still visible.

[SwiftUI example](Demo/Source/Demo.swift) · [Xcode project](Demo/SideScrollDemo.xcodeproj)

## Add scrolling to a sideloaded app

Download `SideScrollTweak.dylib` for scrolling and paging. Use the included injector to add the dylib to an unencrypted IPA, then sign and sideload the modified app.

[GitHub Releases](https://github.com/magnickolas/SideScroll/releases) · [Installation and controls](Tweak/README.md)

## Disclaimer

SideScroll uses private APIs and does not comply with [App Store Review Guideline 2.5.1](https://developer.apple.com/app-store/review/guidelines/#software-requirements). These APIs may change or stop working with any iOS update.

SideScroll is intended for research and personal use.

SideScroll is provided as-is, without warranty of any kind, under the [MIT License](LICENSE). Use it at your own risk.

---

*Built with AI assistance. Tested on an iPhone 16 Pro Max running iOS 27.2.1.*
