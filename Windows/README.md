# Pyon for Windows · 0.3.1 Alpha

The official x64 build is signed and timestamped. Local builds are unsigned by default. Check the Digital Signatures tab in the properties of Pyon.exe to verify the official build. The self-contained executable includes the .NET desktop runtime. Keep the license notices with the distribution.

## Use

Run Pyon.exe as a regular user. Right-click the rabbit in the notification area to see status, pause auto-skip or quit. Keep a YouTube video in the foreground in Chrome or Edge. The app checks the active document URL, video player and visible Skip button through Windows UI Automation. It sends an Invoke request without moving the pointer. It takes no screenshots. Click counts, playback resumes, estimated seconds saved and the mute preference are saved under %LOCALAPPDATA%\Pyon. No browsing history is saved.

- **Playback resumed** counts a return of playback controls within six seconds after Skip when the ad markers disappear. **Est. saved** adds the remaining ad time only when the timer and ad can be identified. For example, skipping at 0:05 of 0:30 adds 25 seconds. Unreadable timers contribute no estimate. Old click totals are retained. Timing starts with this version. Totals are kept in stats.txt and survive restarts.
- **Mute during ads** starts off. Pyon can mute the active YouTube player when it detects an ad marker. It tries to restore sound after the ad, including when the player replaces its controls. It leaves an already-muted video alone. If controls disappear or the process is forcibly terminated, you may need to unmute the player yourself.
- **Launch at login** starts off. Extract the folder to a permanent location first. When enabled, Pyon registers this copy of Pyon.exe under your Windows user account. Disable it before moving or deleting that copy. No administrator privileges are needed.
- Quit any older copy from the tray before launching an update. Right-click the new tray icon to check the version.

If the browser does not expose its document URL or player through UI Automation, the app skips the action. Windows does not yet support OCR. No browser extension is required.

## Build

Install the .NET 10 SDK. From the repository root, run the following commands.

```
dotnet run --project Tests/Windows/RulesTests.csproj -c Release
dotnet publish Windows/Pyon.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -o dist/windows
```

## Before release

- In Chrome, leave the mouse still until the player controls hide. Test a mid-roll with Mute during ads enabled. Check that the original sound returns after both a skip and a natural ad ending. Repeat after manually muting the video.
- Test the tray icon and single-instance behavior on a clean Windows 11 x64 machine.
- In both Chrome and Edge, verify an actual pre-roll and mid-roll. Confirm the ad ended early and the pointer stayed in place. A recorded click alone does not establish that playback resumed.
- Verify no action on countdowns, unrelated pages, embedded frames, paused auto-skip or a browser losing focus.
- Verify duplicate prevention during consecutive ads, full screen and a second monitor.
- Check mute and restoration on ads that end naturally and on skipped ads. Repeat with a pre-muted video, a manual unmute, and the tray pause control.
- Enable launch at login and sign out and back in. Disable it and confirm that Pyon no longer launches automatically.
- Sign the final executable with a Windows code-signing certificate and check the signature on the downloaded copy.
