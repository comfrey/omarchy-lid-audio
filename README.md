# Lid Audio

**Keep listening to YouTube, podcasts, or music with your laptop lid closed on Omarchy.**

![Lid Audio preview](preview.png)

Closing a laptop lid on battery normally suspends the machine immediately. **Lid Audio** adds a clean headphones toggle (`󰋋`) to your Omarchy bar that blocks lid-switch suspend via `systemd-inhibit` while letting your screen lock and turn off normally—and automatically lets the laptop sleep once your audio stops.

## Features

- **One-click clamshell listening:** Right-click the bar icon to toggle on/off instantly, or left-click for the popup card.
- **Lid-aware auto-sleep:** When *Auto-sleep when audio stops* is enabled (default), the 5-minute silence countdown only runs while the lid is actually closed. Arm it before shutting the lid, listen until your cast ends, and your laptop sleeps on its own so it won't drain the battery overnight.
- **Optional sleep timer:** Set a hard `30m`, `1h`, or `2h` cutoff with remaining minutes shown in horizontal bars (compact icon on vertical bars).
- **Zero idle overhead:** No timers or subprocesses run when Lid Audio is off.
- **Multi-monitor safe:** Syncs state across all bar instances while running only a single background poll.
- **Survives shell reloads:** Runs the inhibitor inside a transient systemd user unit (`omarchy-lid-audio.service`) scoped to `graphical-session.target`, so reloading `omarchy-shell` never drops your playback mid-stream and logging out cleans up automatically.
- **Theme, font, RTL, and i18n native:** Built with Omarchy's `qs.Ui` kit and `Commons.Translations`.

## Install

```bash
omarchy plugin add https://github.com/comfrey/omarchy-lid-audio --enable
```

### Requirements

- Omarchy 4.5+ with Quickshell (`omarchy-shell`)
- `systemd-inhibit` and `systemd-run` (included with systemd on Arch/Omarchy)
- `pactl` (PipeWire PulseAudio layer, included on Omarchy) for active audio detection

## Remove

```bash
omarchy plugin remove io.github.comfrey.lid-audio
systemctl --user stop omarchy-lid-audio.service 2>/dev/null || true
rm -rf ~/.local/state/omarchy/lid-audio
```

## Usage

- **Left-click** `󰋋` — open the popup card (main toggle, auto-sleep on silence, active audio source, sleep timer)
- **Right-click** `󰋋` — toggle Lid Audio on/off directly

### IPC & Keybindings

You can control Lid Audio from scripts or bind a key in `~/.config/hypr/bindings.lua`:

```bash
omarchy-shell io.github.comfrey.lid-audio toggle
omarchy-shell io.github.comfrey.lid-audio enable
omarchy-shell io.github.comfrey.lid-audio disable
omarchy-shell io.github.comfrey.lid-audio status
omarchy-shell io.github.comfrey.lid-audio popup
```

Example binding in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + L", "Lid Audio", "omarchy-shell io.github.comfrey.lid-audio toggle")
```

## Development & Tests

```bash
omarchy plugin validate .
node --test tests/model.test.js
omarchy agent look plugin .
omarchy agent look plugin . --set lidAudioOn=true --set remainingMinutes=45
```

## License

MIT
