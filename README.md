# SideScroll

Use the iPhone’s Camera Control to scroll, turn pages, or trigger actions in your app.

**Swift 6 · iOS 18+ · Private APIs · Sideloading only**

![A finger swipes along the iPhone’s Camera Control to scroll a book up and down](Media/SideScroll.webp)

## Try it on your iPhone

You’ll need a Mac with Xcode and an iPhone with Camera Control. Open Xcode once to finish setup.

1. Download and unzip this repository. Open Terminal, type `cd` followed by a space, drag the unzipped folder into Terminal, then press Return.
2. Run `bash build-demo.sh`. It creates **SideScrollDemo.ipa** in that folder.
3. Connect your iPhone to your Mac. Use your preferred sideloading tool to sign and install **SideScrollDemo.ipa** on your iPhone.
4. Open **SideScroll**, tap **Start**, and allow camera access. Slide your finger along Camera Control to move the ruler. Click to switch between scrolling and paging.

## Use it in your app

Add SideScroll via Swift Package Manager and set `NSCameraUsageDescription` in your app’s Info.plist. SideScroll runs a camera session with image delivery disabled.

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
