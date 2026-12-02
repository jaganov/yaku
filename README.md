<p align="center">
  <img src="screenshots/hero.png" width="900" alt="Yaku! — local-first macOS translation from screen capture">
</p>

<h1 align="center">Yaku! <small>（ホンヤク）</small></h1>

<p align="center">
  <img alt="Local-first" src="https://img.shields.io/badge/local--first-works%20offline-2ea44f">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-black">
  <img alt="License Apache-2.0" src="https://img.shields.io/badge/license-Apache%202.0-blue">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-5-F05138">
</p>

Capture Japanese (or English / Russian) text from slides, chat, mail, or images you can’t copy — then translate it without leaving the page and **without sending anything to the cloud**.

OCR and translation run on your Mac (Vision + Apple Translation). After language packs are downloaded once, **Yaku! works fully offline**.

## Try the DMG

No Xcode needed for a quick look:

```bash
cd Yaku
./scripts/package-dmg.sh
open dist/Yaku-0.1.0.dmg
```

Then drag **Yaku** into Applications, enable Screen Recording, quit and reopen. The installer lands at `dist/Yaku-0.1.0.dmg`.

## Screenshots

| Panel | Menu bar |
|:-----:|:--------:|
| <img src="screenshots/panel.png" width="360" alt="Main panel"> | <img src="screenshots/menubar.png" width="280" alt="Menu bar"> |

## What it does

- **Capture & translate** — drag a rectangle, see the screenshot, OCR, then translation
- **Type & translate** — paste or type text without a screenshot
- **Clipboard image** — translate an image already on the pasteboard
- **Live status** — Shot → Read → Translate, with a banner for every step
- **Languages** — From / To are explicit (JA / EN / RU)
- **Local-first / offline** — Apple Translate by default; no API keys, no account
- **Stage timings** — OCR, Apple Translate, and optional Ozek latency
- **Optional Ozek compare** — appears only when a local `ozek-server` is reachable; configure model / URL in Settings

## Stack

| Piece | API |
|-------|-----|
| Region capture | ScreenCaptureKit |
| OCR | Vision (`ja-JP`, `en-US`, `ru-RU`) |
| Translation | Apple Translation (macOS 15+) |
| UI | AppKit menubar + SwiftUI panel |

## Requirements

- macOS 15 Sequoia or later
- Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) — only if you build from source
- **Screen Recording** permission
- Translation language packs for the pairs you use  
  System Settings → General → Language & Region → Translation Languages  
  (one-time download while online; after that, offline)

## Build from source

```bash
cd Yaku
./scripts/run.sh
```

Builds Debug, installs `/Applications/Yaku.app`, and launches it. Allow Screen Recording when macOS asks, then quit and reopen Yaku! once so capture works.

## Usage

| Action | How |
|--------|-----|
| Capture & translate | **⌃⌥⌘T** or menubar |
| Type / paste & translate | **⌃⌥⌘Y** or *Type & Translate…* |
| Cancel selection | **Esc** |
| Source language | **From** JA / EN / RU |
| Target language | **To** JA / EN / RU |
| Fix OCR, retranslate | Edit text → **⌘↩** |
| Copy translation | *Copy* or *Auto-copy* |
| History | *History* in the panel footer |
| Clipboard screenshot | Menubar → *Translate Clipboard Image* |
| Start at login | Menubar → *Open at Login* |

## Project layout

```
Yaku/
├── project.yml
├── scripts/run.sh
├── scripts/package-dmg.sh
├── screenshots/
├── dist/
├── Yaku.xcodeproj/
└── Yaku/
    ├── Brand.swift
    ├── Capture/
    ├── OCR/
    ├── Hotkey/
    └── UI/
```

## License

Apache License 2.0 — see [`LICENSE`](../LICENSE) at the repository root.
