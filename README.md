# LidGlow

English · [简体中文](README.zh-CN.md)

LidGlow is a small menu bar app that controls the glowing Apple logo on the back of the MacBook Pro with PROLED XDR display (called "the logo" below).

<p align="center">
  <img src="docs/media/hero.gif" width="880" alt="Illustration: a light on the back of a MacBook Pro lid slowly breathes from dark to bright.">
</p>

> ⚠️ **Disclaimer: unofficial tool, not affiliated with Apple.** LidGlow uses undocumented macOS interfaces to drive the logo light and modifies the logo brightness settings stored by CoreBrightness (backed up first and restorable at any time). It may stop working or misbehave after a macOS update. No root, no SIP changes, no system files touched. **Use at your own risk.**

**Runs on** the MacBook Pro with PROLED XDR display only. **Source only for now**: build it with Xcode, see [Build and run](#build-and-run).

## The light language

The logo only says three kinds of things, and shows the most important one at a time.

| Kind | Meaning | Effect |
|---|---|---|
| Reminder | Needs you: the AI is waiting for your approval or reply | Two short, soft pulses, every 2.5 s by default |
| Reminder | Finished: AI done, export finished, script alert | One slow, bright swell, every 6 s by default |
| State | In a meeting (camera or microphone in use) | Steady, with a gentle "blink" every 6 s |
| State | AI working | Light breathing that never goes fully dark |
| State | Music | Follows the bass of whatever your Mac is playing |
| State | Breathing | From fully dark to full brightness |
| Base | Follow system / app-controlled | macOS adjusts it automatically / fixed brightness or off |

Reminders are bright and rhythmic, and repeat until you touch your Mac. States are soft and continuous and stop when the thing they show is over; when several happen at once, only one is shown, in this order: meeting › AI working › music › breathing. Touching the keyboard or trackpad counts as "seen": the reminder stops, the logo goes dark for a few seconds as an acknowledgement, then returns to normal.

<table>
  <tr>
    <td align="center"><img src="docs/media/needs-you.gif" width="400" alt="Brightness curve with pairs of short pulses every 2.5 seconds."><br><sub>Needs you</sub></td>
    <td align="center"><img src="docs/media/finished.gif" width="400" alt="Brightness curve with one slow, bright swell."><br><sub>Finished</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/media/meeting.gif" width="400" alt="Steady light that dims briefly once every 6 seconds."><br><sub>In a meeting</sub></td>
    <td align="center"><img src="docs/media/agent.gif" width="400" alt="Slow breathing light that never goes fully dark."><br><sub>AI working</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/media/ack.gif" width="600" alt="Pulses stop after a touch on the trackpad; the light goes dark for 5 seconds, then returns.">
  <br><sub>Touch the trackpad: the reminder stops and the logo goes dark for a moment</sub>
</p>

Music mode (sound on):

https://github.com/user-attachments/assets/225b2df9-7daa-4924-ab84-d993311954f7

Full demo:

https://github.com/user-attachments/assets/310a9a59-046c-4d91-a0e7-64c8ebff2a35

<sub>Previews are visualizations: brightness is computed from LidGlow's own light curves, and the music clip from running its soundtrack through LidGlow's music algorithm. The lid and light are drawn, not filmed.</sub>

## Features

- **Menu bar panel**: quick switches for base, brightness, off, breathing and music; icons at the top show why the light is doing what it is doing.
- **Settings window**: General / Effects / Reminders / Automation / AI assistants / About.
- **AI assistant status light**: one-click connection to Claude Code (`~/.claude/settings.json`) and Codex (`~/.codex/hooks.json`). Files are backed up before any change, and disconnecting removes only what LidGlow added.
- **Export / render finished reminders**: watches the output folders you pick. Works with Final Cut Pro, Premiere Pro, DaVinci Resolve, After Effects, CapCut, HandBrake, Blender, Logic Pro and more.
- **Automation**: meeting light, night hours with the light off, lid-closed use (needs power, an external display, and an external keyboard or mouse).
- **Script triggers**: `logoctl trigger alert`, `logoctl trigger pulse 3`.
- **`logoctl` command-line tool**: `get / set / off / on / breathe / pulse / trigger / doctor`.
- **English and Chinese**: follows the system language, or pick one in Settings › About.

## Supported devices

| Model | macOS | Status |
|---|---|---|
| Mac17,13 (MacBook Pro, M5 Pro, PROLED XDR) | 27.2.1 | ✅ Tested |

Other models with a glowing logo might work in theory, but have not been tested. Please run `logoctl doctor` and post the output in an issue.

## Build and run

There is no prebuilt download yet: you build the app yourself.

**You need**

- A MacBook Pro with PROLED XDR display, the model with the glowing logo. Other Macs have no logo light, so LidGlow has nothing to control there.
- Xcode or the Command Line Tools (`xcode-select --install`), with Swift 5.10 or later.

**Steps**

1. Get the code and build the app:

   ```bash
   git clone https://github.com/sayuriovo/LidGlow.git
   cd LidGlow
   scripts/build-app.sh          # creates build/LidGlow.app (logoctl included)
   ```

2. Check that your Mac is supported. This only reads, it does not touch the light:

   ```bash
   .build/release/logoctl doctor
   ```

   Look for `✅ Found the logo light`. If you see `❌` instead, stop here and post the output in an issue.

3. Move the app to Applications and open it:

   ```bash
   mv build/LidGlow.app /Applications/
   open /Applications/LidGlow.app
   ```

   Do this before you connect Claude Code / Codex or turn on Open at login. Both remember where the app is, and stop working if you move it later.

4. Look at the menu bar. LidGlow has no Dock icon and opens no window. Click its laptop icon at the top right of the screen to open the panel; **Settings…** is at the bottom of the panel.

If an "Apple Development" certificate is in your keychain, the build script signs with it automatically. Otherwise it uses ad-hoc signing, and **you need to re-grant Screen & System Audio Recording after every rebuild** (used by music mode).

**Updating**: quit LidGlow, run `git pull` and `scripts/build-app.sh` again, then replace the copy in Applications with the new `build/LidGlow.app`.

**Command line**: `logoctl` is inside the app. Run it by its full path, or add an alias:

```bash
/Applications/LidGlow.app/Contents/MacOS/logoctl doctor
echo 'alias logoctl="/Applications/LidGlow.app/Contents/MacOS/logoctl"' >> ~/.zshrc
```

Command-line tool only, without the app:

```bash
swift build -c release        # .build/release/logoctl
.build/release/logoctl doctor
```

## Restore and uninstall

To return the logo to its default macOS behavior: set the base back to "Follow system" in Settings, or run `scripts/restore.sh`, then adjust the screen brightness a little so macOS recalculates with its original rules.

To uninstall: open Settings › General › Uninstall LidGlow…. It restores the system settings, removes the AI assistant hooks and the login item, and then moves the app to the Trash.

> ⚠️ **Note**: app-controlled mode changes the system's brightness tables, and the change survives a reboot. If you drag the app straight to the Trash, run `scripts/restore.sh` once first, or the logo will stay at the brightness you last set.

## How it works

The logo light is a PWM device named `bklb-backlight`.

- **Animations** (breathing, reminders, music): LidGlow writes `set-duty-cycle`, `set-enabled` (must be a Boolean) and `set-hz` directly to the device. In the very dark range it lowers the PWM frequency so brightness changes stay smooth instead of stepping.
- **System-maintained** (app-controlled mode): through CoreBrightness's `BrightnessSystemClient`, LidGlow flattens the "screen brightness → logo brightness" table and widens the ambient-light limits, so macOS itself holds the logo at the chosen brightness. Nothing fights the system, so nothing flickers. The original tables are backed up first and checked entry by entry when restored.

Only Apple's own system behavior was studied; no third-party code was referenced.

## Known limitations

- Tested on one machine so far (Mac17,13, macOS 27.2.1).
- Uses interfaces Apple has not made public, which may stop working after a macOS update. LidGlow checks them at launch and turns off the affected feature if they have changed, rather than writing blindly.
- In app-controlled mode, the logo may dim briefly the first time you change the screen brightness.
- While an effect is running (for example, AI working), "Follow system" is paused and resumes automatically when the effect ends.

## Troubleshooting

Open Settings › About › Record debug log; the log is written to `~/Library/Logs/LidGlow.log`. When filing an issue, please attach this log and the output of `logoctl doctor`.

## License

[GPL-3.0](LICENSE)
