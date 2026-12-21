# Pyon for Mac and Windows

**You watch. Pyon skips.**

Pyon presses the Skip button when YouTube makes it available in your active browser. It runs in the Mac menu bar or Windows notification area and leaves your pointer in place.

<img src="Resources/Panel-light.png" alt="Pyon menu bar panel" width="344">

## Get Pyon

- **Build it yourself for free.** The source includes the app, icons, tests and build scripts. No paid account or activation key is needed.
- **Official direct downloads (planned) · US$1.99 once per person.** One purchase covers both Mac and Windows, including lifetime access to official builds and all future upgrades. No subscription. Sales have not opened yet.

Pyon runs as a standalone desktop app. No browser extension is required.

| Platform | Build | Status |
| --- | --- | --- |
| Mac | 0.3.4 Beta · Apple silicon and Intel | Universal build signed with Developer ID. |
| [Windows](Windows/README.md) | 0.3.1 Alpha · x64 | Official build signed and timestamped with Microsoft Artifact Signing. Ad muting and launch at login are experimental. |

For Windows features and build instructions, see the [Windows guide](Windows/README.md). The remaining setup and privacy notes below describe the Mac build.

## Build the Mac app from source

Use a Mac with a current Xcode installation and the macOS SDK. Open Terminal in the extracted source directory and run the following commands.

```sh
scripts/test
scripts/build
open ./Pyon.app
```

The build targets the current Mac's architecture, uses an ad hoc signature by default on a clean checkout and needs no third-party dependencies. Rebuilding can require reauthorizing Accessibility. Quit any other copy of Pyon before launching your build.

## First run

1. Click the bunny in the menu bar and choose **Open System Settings**. Allow Pyon in Privacy & Security under Accessibility or Device Control and Data Access. If Pyon is missing, click + and select Pyon.app. This grants broad control of your Mac. Only authorize builds you trust.
2. Play a YouTube video in the active browser. Look for **Player connected**. Chrome and Safari have been tested on a Mac. Edge, Brave, Arc and Vivaldi need further live testing.
3. Use the top switch to pause. The bunny closes its eyes. **Detection & diagnostics** shows recent activity. Include the browser, button label and time of a missed skip when reporting a problem. Avoid sharing your browsing history.

macOS 13 or later is required. Background tabs and unskippable ads are outside the scope of automatic skipping. Move Pyon to Applications before enabling **Launch at login**.

## Privacy and limitations

- **Mute during ads** is optional. Pyon tries to restore only the player control it muted. If the control disappears or the app is forcibly closed, you may need to unmute the player yourself.
- **Visual detection** is optional on macOS 14 or later. It needs Screen Recording access. When ad indicators appear, it can recognize text in the bounds of unlabeled player buttons. Images are processed in memory on the Mac and never saved or uploaded.
- Pyon has no account, analytics or backend. Preferences, aggregate counters and the latest status are stored locally. The last 12 activity changes are kept in memory. Pyon does not log URLs or page titles.
- Skip clicks include accepted retries. Resumed counts a return of playback controls within six seconds after a click when ad indicators disappear. Natural ad endings may count. Time saved is an estimate based on readable ad timers.

## License

Copyright © 2026 Pyon contributors. Licensed under [GNU GPL version 3 only](LICENSE). See [NOTICE](NOTICE). You may redistribute and modify Pyon under that license. Purchases cover access to official builds and upgrades. They do not restrict your GPL rights. Pyon is an independent project and is not affiliated with YouTube or Google.
