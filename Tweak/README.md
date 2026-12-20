# SideScroll tweak

Add Camera Control scrolling and page turns to a compatible iPhone app. The tweak uses the [SideScroll Swift package’s input code](../Sources/SideScroll) and runs inside the app that loads it.

## Download and install

Download `SideScrollTweak.dylib` from [GitHub Releases](https://github.com/magnickolas/SideScroll/releases). Load it with your preferred compatible tweak loader on an iPhone with Camera Control running iOS 18 or later. Grant camera access when prompted.

### Sideload with the included injector

For this method, you’ll need Python 3.9 or later, an unencrypted IPA you’re authorized to modify, and a sideloading tool that can sign and install the modified IPA.

Use the source archive from the same release for the injector script. From the extracted source directory, run the following command and adjust the paths to your IPA and download.

```sh
python3 -I Tweak/inject.py App.ipa SideScrollTweak.dylib App-SideScroll.ipa
```

Sign and sideload the resulting IPA, then grant camera access when prompted.

## Controls

| Gesture | Action |
| --- | --- |
| Swipe | Scroll or turn a page, depending on the active mode |
| Click | Resume swipe actions |
| Double click | Switch between scrolling and paging |
| Hold for at least 0.6 seconds, then release | Reverse swipe direction |
| Triple click | Turn swipe actions on or off |
| Click, then hold the second click for 0.35 seconds before dragging | Adjust sensitivity for the current mode. Release to save. |

Leave no more than 0.3 seconds between releasing one click and starting the next. Single and double clicks take effect after that window closes.

The tweak remembers the selected mode, on/off state, swipe direction, and each mode’s sensitivity when you reopen the app. Camera Control still receives presses while the tweak is off. Sensitivity ranges from 1% to 250%. Higher scroll sensitivity moves content farther. Higher paging sensitivity requires less movement to turn a page.

The tweak looks for a compatible UIKit scroll view or page view controller on the current screen. Behavior depends on how the app implements its content. See the [project’s private API disclaimer](../README.md#disclaimer).

## Build from source

On a Mac with Xcode, run `bash build-tweak.sh` from the repository root to build the dylib, or run `bash build-tweak.sh App.ipa` to build it and package it in one step.

To customize the tweak, edit [Config.swift](Source/Config.swift) and rebuild. Set `initialMode` to `.scroll` or `.page` to choose the default before a mode is saved. The `click`, `doubleClick`, `longClick`, and `tripleClick` settings accept `.resume`, `.toggleMode`, `.toggleEnabled`, `.reverseDirection`, or `.none`.

After rebuilding the dylib, run `bash Tweak/build-test-app.sh` to build the included ScrollTest app. The script produces `ScrollTest.ipa` and `ScrollTest-SideScroll.ipa`. Sign and sideload the latter to try the controls after granting camera access.
