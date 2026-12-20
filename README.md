# SideScroll

Use the iPhone’s Camera Control to scroll, turn pages, or trigger actions in your app.

**Swift 6 · iOS 18+ · Private APIs · Sideloading only**

![A finger swipes along the iPhone’s Camera Control to scroll a book up and down](Media/SideScroll.webp)

## Try it on your iPhone

You’ll need a Mac with Xcode and an iPhone with Camera Control. Open Xcode once to finish setup.

1. Download and unzip this repository. Open Terminal, type `cd` followed by a space, drag the unzipped folder into Terminal, then press Return.
2. Run `bash build-demo.sh`. It creates **SideScrollDemo.ipa** in that folder.
3. Connect your iPhone to your Mac. Use your preferred sideloading tool to sign and install **SideScrollDemo.ipa** on your iPhone.
4. Open **SideScroll** and allow camera access when prompted. Camera Control starts automatically. Slide your finger along Camera Control to move the ruler. Click to switch between scrolling and paging.

**Cave Flyer** — Tap **Cave Flyer**, then **Launch**. Slide along Camera Control to steer or drag on the screen. Lift to hold altitude. Click for a shield and collect gold gems to recharge it. You can play by touch even without camera access.

## Use it in your app

1. In Xcode, choose **File → Add Package Dependency…** and paste `https://github.com/magnickolas/SideScroll.git`.
2. Choose **Up to Next Major Version** starting at **1.0.0**. Add the **SideScroll** product to your app target.
3. In **Target → Info**, add **Privacy - Camera Usage Description** (`NSCameraUsageDescription`). For example, “Camera access enables scrolling with Camera Control. No photos or videos are taken.”

### SwiftUI

In a new iOS 18+ SwiftUI app, replace `ContentView.swift` with this example. Swipe to move the slider and click to reset it.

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

Select your team under **Signing & Capabilities** and run on an iPhone with Camera Control (⌘R). Turn on the toggle and allow camera access. SideScroll runs a camera session with image delivery disabled.

Attach `.onCameraControlClick` directly after `.sideScroll`. Only one view can listen at a time. Input pauses when the app is inactive and resumes when the view is active again. See the [demo](Demo/Source/Demo.swift) for touch tracking, paging and error handling.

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
        try input.start(in: view)
    }
}
```

`onTouch` reports a signed finger position and a contact ID shared with `onSwipe`. Each touch begins with `.began`, moves with `.changed`, and finishes with `.ended` or `.cancelled`. A physical click cancels touch tracking. The final event keeps the last valid position.

Call `enableControls()` while the view is visible. Call `input.stop()` when leaving the reader. Input stops automatically when the app becomes inactive.

[SwiftUI example](Demo/Source/Demo.swift) · [Xcode project](Demo/SideScrollDemo.xcodeproj)

## Disclaimer

SideScroll is intended for research and personal use. It relies on undocumented iOS APIs that may change or stop working with any iOS update.

SideScroll is provided as-is, without warranty of any kind, under the [MIT License](LICENSE). Use it at your own risk.
