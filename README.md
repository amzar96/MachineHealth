<div align="center">
  <img src="assets/icon.png" width="96" alt="MachineHealth icon">
  <h1>MachineHealth</h1>
  <p>A lightweight macOS menu bar app that keeps an eye on your machine's health — CPU, memory, disk, network, and battery — at a glance.</p>
  <p>Rewritten in <a href="https://blood-lang.org/">Blood</a>, with a native GPU-drawn interface.</p>

  [![CI](https://github.com/amzar96/MachineHealth/actions/workflows/ci.yml/badge.svg)](https://github.com/amzar96/MachineHealth/actions/workflows/ci.yml)
  [![Release](https://img.shields.io/github/v/release/amzar96/MachineHealth)](https://github.com/amzar96/MachineHealth/releases/latest)
  [![macOS](https://img.shields.io/badge/macOS-15%2B-blue)](https://github.com/amzar96/MachineHealth)
  [![License](https://img.shields.io/github/license/amzar96/MachineHealth)](LICENSE)
</div>

---

## Screenshot

<div align="center">
<img src="assets/screenshot.png" width="392" alt="MachineHealth popover">
</div>

## Features

- **Menu bar readout** — icon only, CPU %, RAM %, compact `CPU · RAM`, or battery %
- **Live dashboard** — ring gauges for CPU, memory and disk with health colours
- **Activity chart** — CPU, memory or network (download / upload) history sparkline
- **Memory detail** — used / total, memory pressure, wired, compressed, cached and swap
- **Battery** — charge, state, time remaining, cycle count and condition
- **System** — load average, thermal state, uptime, chip, core/thread counts and macOS version
- **Alerts** — native notification on critical CPU, memory or low battery (latched, no spam)
- **Settings** — System / Light / Dark appearance, menu bar display, refresh interval (1 / 2 / 5 / 10 s), alert sensitivity, notifications, launch at login
- **Copy report** — writes a full plain-text health report to the clipboard
- **Frosted glass panel** — native vibrancy, rounded corners, keyboard shortcuts (`Esc` close, `⌘R` refresh, `⌘C` copy report, `⌘Q` quit)
- **Small and quiet** — pure native binary, no Electron, no web view; the GPU window is only created while the popover is open
  - idle: ~12 MB physical footprint, 0% CPU (measured on an 8 GB M2 MacBook Air)
  - popover open: ~34 MB physical footprint

## Requirements

- Apple silicon Mac running macOS 15 or later
- [Blood](https://github.com/anomalyco/blood) 0.0.30
- Clang 17+ (Xcode 16.3+ Command Line Tools, or `brew install llvm` and set `BLOOD_CC`)

> Blood is early pre-alpha software; this project pins `0.0.30` in `package.blood` and `package.lock`.

## Installation

### Homebrew (recommended)

```sh
brew tap amzar96/tap
brew trust --cask amzar96/tap/machinehealth   # Homebrew 7+ only
brew install --cask machinehealth
```

Updating an existing install:

```sh
brew trust --cask amzar96/tap/machinehealth   # Homebrew 7+ only
brew upgrade --cask machinehealth
```

> MachineHealth is not notarized by Apple. If macOS blocks it on first launch:
> - **Option 1** — System Settings → Privacy & Security → **Open Anyway**
> - **Option 2** — run `sudo xattr -dr com.apple.quarantine /Applications/MachineHealth.app`

### Build from source

```sh
curl -fsSL https://blood-lang.org/install.sh | sh
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/amzar96/MachineHealth.git
cd MachineHealth
make bundle          # produces dist/MachineHealth.app
make install         # copies it to /Applications
```

If your system Clang is older than 17, point Blood at Homebrew's LLVM:

```sh
BLOOD_CC=/opt/homebrew/opt/llvm/bin/clang make bundle
```

## Usage

MachineHealth lives in the menu bar. Click the icon to open the popover; click again or press `Esc` to close. Right-click the menu bar icon for quick actions (Refresh Now, Settings, Quit).

| Area | What you see |
|---|---|
| Header | Machine name, overall status (Healthy / Elevated / Critical), Settings |
| Rings | CPU (with load average), Memory (used / total), Disk (free) |
| Activity | Switch between CPU, Memory and Network history charts |
| Memory | Percentage, used / total, pressure, swap |
| Battery / Swap | Charge, state, time remaining, cycles, condition (Swap card on desktops) |
| System | Load average, 5m/15m trends, thermal state, uptime |

Open **Settings** (gear icon) to configure:
- Appearance — System / Light / Dark
- Menu bar display — Icon / CPU / RAM / Both / Batt
- Refresh interval — 1s / 2s / 5s / 10s
- Alert sensitivity — Balanced (70/90%) / Sensitive (55/80%) / Relaxed (85/95%)
- Critical notifications and Launch at login

Settings are stored in `~/Library/Application Support/MachineHealth/settings.tsv`.

## Updating

```sh
brew upgrade --cask machinehealth
```

## Build Commands

```sh
make check     # type-check the app
make test      # run unit tests
make build     # compile release binary
make run       # run from source (dev)
make bundle    # produce dist/MachineHealth.app
make install   # bundle + copy to /Applications
make clean     # remove build output
```

## Project Layout

```
src/main.blood        native loop, status item lifecycle, panel open/close
src/state.blood       sampling, history, formatting, settings, alerts
src/view.blood        declarative UI and canvas charts/rings
src/platform.blood    C ABI declarations for the native shims
src/state_tests.blood unit tests
native/macos.m        NSStatusItem, glass panel anchor, notifications, launch at login
native/probe.c        Mach / sysctl / IOKit / getifaddrs metric probes
```

## License

MIT
