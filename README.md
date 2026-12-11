# Headroom

Your Claude usage in the macOS menu bar: how much of the 5-hour session and the weekly limits you have used, whether they last until they reset at your current pace, extra usage, your Claude Code calls and sessions, and Claude's service status, with alerts before you run out.

**[Download the latest release](https://github.com/videlov/headroom/releases/latest)** · macOS 13 or later · [MIT license](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="screenshots/popup-dark.png">
  <img src="screenshots/popup-light.png" width="520" alt="The Headroom popup under its menu bar icon: rings for the 5-hour session at 42 %, on track to about 79 % when it resets, and the weekly limit at 76 %, on course to run out in about a day; the weekly Fable limit at 18 % and €4.64 of €20.00 extra usage; 350 Claude Code calls today, 2 failed, 205 of them Opus 5.5, 127 Sonnet 5.5 and 18 Haiku 5.5; the week's course since 16 October, with the forecast reaching 100 % on 21 October, before the reset on the 23rd; 3 Claude Code sessions, 1 busy; and all Claude services operational">
</picture>

## Features

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="screenshots/menu-bar-dark.png">
  <img src="screenshots/menu-bar-light.png" width="792" alt="The menu bar icon in six states: the session at 42 % in green; the session at 78 % in yellow; the session at 42 % in yellow, on course to run out before it resets; a yellow ring for a weekly limit at 85 %; €4.64 in red while extra usage covers a used-up limit; 11h 20m with a full red ring while the weekly limit is used up">
</picture>

- **Menu bar icon** with your session usage in percent. The Claude symbol turns yellow at 70 % and red at 90 % of your session limit. From 70 % of a weekly limit, a ring around the symbol shows how full the fullest one is, yellow and then red from 90 %. Both turn yellow earlier when the limit is on course to run out before it resets (see **Pace forecast**). Gray means the numbers aren't current; `!` means claude.ai no longer accepts your session cookie.
- **When a limit is used up**, the menu bar says what happens now: `€4.64`, this month's extra usage, while extra usage covers you; otherwise the time until the limit resets, such as `11h 20m`, with a full red ring when it's the weekly limit. Hover over the icon to see every limit in words.
- **Usage at a glance:** the 5-hour session and the weekly limit as rings with the time left until they reset, the Sonnet and Fable limits when your plan has them, extra usage spend, free credits and limit resets. Numbers that aren't current turn gray.
- **Pace forecast:** under each ring, whether the limit lasts until it resets if you go on as you have: `~87% at reset` with a green dot, or `Runs out in ~1h 50m` with a yellow dot. The ring continues faintly to where the limit would stand at the reset. Headroom works out one speed, a fading average: what you used counts half as much after 90 minutes (session) or 2 days (weekly), and a session starts with an assumed hour of no usage, so an early burst doesn't count as your pace. When the limit would run out before the reset at that speed, it turns yellow in the popup and the menu bar, and the tooltip says when. There's no forecast below 10 %, in a session's first 20 minutes or a week's first 12 hours, or while the numbers aren't current.
- **The week so far:** the weekly limit's course from the window's start, with the forecast dashed to the reset, or to the day the limit runs out, in bold. Headroom keeps the weekly limit's readings of the last eight days for it, so the course starts when Headroom does; before the first reading the line runs straight from 0 %.
- **Claude Code:** today's calls by model, Opus in blue, Sonnet in orange and Haiku in aqua, other models in gray, with the failed ones counted apart; and the running sessions, each with its state and for how long: busy, waiting for you, or idle. **Hide** folds the list away. Headroom reads them from Claude Code's own files, for the profiles logged in to the same claude.ai organization as your session cookie: `~/.claude` and every `~/.claude-*` folder that `CLAUDE_CONFIG_DIR` points at. Calls from claude.ai and the Claude app aren't in them, though they count towards the same limits.
- **Alerts** when the session passes 25, 50, 75 and 90 %, when the weekly limit passes 90 % and when it's used up, once per window when the session is about to run out before it resets (within 90 minutes) or the weekly limit is (within 2 days), when extra usage starts being charged, and when a Claude service you track has an incident. If macOS has Headroom's notifications turned off, Settings says so and opens System Settings for you.
- **Refresh interval** from 1 to 60 minutes (default 1), and a refresh after the Mac wakes up. The refresh button in the popup fetches right away.
- **⌘U** opens the popup from anywhere. Settings and the session cookie have pages of their own in it: **Open at Login**, System, Dark or Light appearance, the services to track, and **Quit**.
- **Liquid Glass** buttons on macOS 26 and later.
- **Menu bar only:** no Dock icon.

## Install

1. Download `Headroom.dmg` from the [latest release](https://github.com/videlov/headroom/releases/latest).
2. Open it and drag **Headroom** to **Applications**.
3. Start Headroom. Releases are signed with a self-signed certificate and not notarized by Apple, so macOS blocks the first launch: open **System Settings → Privacy & Security** and click **Open Anyway**.

macOS asks once whether Headroom may send notifications. Every 3 hours Headroom checks this repository for a new version and shows a banner when one is out.

## Connect your Claude account

Headroom reads your usage with your claude.ai session cookie.

1. Open [claude.ai/settings/usage](https://claude.ai/settings/usage) in your browser.
2. In the browser's developer tools, find the **usage** REST API request.
3. Copy the value of its **Cookie** request header.
4. Click the Headroom icon, then the gear and **Session Cookie** (on the first start, **Add Session Cookie**), paste the value and click **Save**.

When the session ends, for example because you logged out of claude.ai, the menu bar shows `!` and the popup asks for a fresh session cookie; copy one the same way. Headroom stops polling claude.ai until you do.

## Privacy

The session cookie is kept in your login keychain and nowhere else, by Headroom's keychain service, a small helper inside the app that only Headroom can talk to: Headroom keeps no cookie store or HTTP cache on disk, and deletes the ones earlier versions left in `~/Library/HTTPStorages` and `~/Library/Caches`. The popup doesn't show the saved cookie, only the last characters of its sessionKey. The settings are in Headroom's preferences, and so are the running numbers for the pace forecast: for the session and the week, the last percentage, when it was seen and the fading average; and the weekly limit's readings of the last eight days, each a time, a percentage and a reset time.

For the Claude Code statistics Headroom reads, on your Mac: the organization each Claude Code profile is logged in to, from its `.claude.json`; the session files in its `sessions` folder, for each session's name, folder, state and process; and today's transcripts in its `projects` folder, of which it keeps only each reply's model and whether it failed, in memory. It writes nothing there and sends none of it anywhere. Headroom connects only to:

- `claude.ai`, for the same usage data the claude.ai usage page loads;
- `status.claude.com`, for service incidents;
- `raw.githubusercontent.com`, for this repository's [`latest.json`](latest.json), the update feed.

Headroom is not affiliated with Anthropic. It relies on claude.ai's internal API, which can change and break it at any time.

## Build from source

You need Xcode or the Xcode Command Line Tools.

```bash
scripts/make-signing-cert.sh   # once per Mac
scripts/test.sh                # run the self-tests
scripts/build.sh               # build/Headroom.app
scripts/install.sh             # copy it to /Applications and start it
scripts/package.sh             # build/Headroom.dmg
scripts/screenshots.sh         # redraw the screenshots in this README
scripts/preview.sh             # render every page of the popup into build/preview
```

`make-signing-cert.sh` creates a self-signed code-signing certificate, `videlov Code Signing`, in your login keychain, and `build.sh` signs with it. With a stable certificate, macOS treats every build as the same app for permissions such as notifications. The keychain still asks again for every new build, so the cookie is kept by the keychain service in [`KeychainService`](KeychainService): `scripts/build-keychain-service.sh` builds and signs it once into `Resources/HeadroomKeychain.xpc`, and `build.sh` copies it into every build unchanged. The cookie's keychain item trusts that service, which stays the same, so macOS asks only once, when the cookie moves over from an earlier version. The service only answers Headroom signed with the certificate it names in `callerRequirement`; a build signed with another certificate, or ad hoc, keeps the cookie itself and is asked after every build. To use your own name, run `scripts/make-signing-cert.sh "My Code Signing"` and build with `SIGNING_IDENTITY="My Code Signing" scripts/build.sh`; `SIGNING_IDENTITY=-` signs ad hoc.

The code is in [`Sources`](Sources): `UsageStore` and `ClaudeAPI` fetch the usage, `Forecast` and `UsagePace` work out the pace, `UsageReadings` keeps the week's readings, `ClaudeCode` reads Claude Code's profiles, sessions and transcripts, `StatusStore` fetches the service status and `UpdateStore` the update feed; `UsageView` and its pages draw the popup, `StatsCard` and `SessionsCard` among them, and `MenuBarController` the menu bar item. The self-tests that `scripts/test.sh` runs are in [`Tests`](Tests). `scripts/screenshots.sh` draws the screenshots with [`screenshots/main.swift`](screenshots/main.swift), from the same views filled with sample data; its renderer can't draw Liquid Glass, so they show the buttons as before macOS 26. `scripts/preview.sh` renders every page of the popup with [`screenshots/preview.swift`](screenshots/preview.swift), through the window server, so the glass shows.

## Release a new version

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`, and `version`, `title` and `description` in `latest.json`. The update banner shows that title and description.
2. Build and package, then commit and push to `main`.
3. Publish the DMG under its usual name, which the update banner downloads:

   ```bash
   gh release create vX.Y.Z build/Headroom.dmg --title "Headroom X.Y.Z"
   ```

## License

MIT, see [LICENSE](LICENSE). The Claude symbol in the menu bar and the app icon comes from [Simple Icons](https://simpleicons.org) (CC0) and is a trademark of Anthropic.
