# Qiiwu

**English** · [简体中文](README.zh-CN.md) · **[Download for Mac](https://github.com/haobyte/Qiiwu/releases/download/v0.6.3/Qiiwu-0.6.3-universal.zip)** · [Setup](#run-on-mac) · [Import a pet](#import-a-pet) · [Guardian demo](#guardian-demo) · [Privacy](#privacy)

A ginger cat walks around your Mac’s notch. A kingfisher flits between branches on your desktop. **Qiiwu** is a native macOS menu bar app that animates both pets with Swift and Metal. You can also bring your own 3D model.

![The built-in kingfisher flies up from a branch, pecks the Apple logo three times and returns to its perch](docs/kingfisher.gif)

*Select **Kingfisher**, turn on **Wallpaper**, then click **Peck the Apple**. The third peck briefly cracks the screen as a visual effect.*

## Run on Mac

**[Download Qiiwu 0.6.3 for macOS](https://github.com/haobyte/Qiiwu/releases/download/v0.6.3/Qiiwu-0.6.3-universal.zip)** · [Release notes](https://github.com/haobyte/Qiiwu/releases/tag/v0.6.3) · [SHA-256](https://github.com/haobyte/Qiiwu/releases/download/v0.6.3/Qiiwu-0.6.3-universal.zip.sha256)

The universal app runs on Apple silicon and Intel Macs with Metal support and macOS 13 or later. It’s signed with Developer ID and notarized by Apple.

Unzip `Qiiwu-0.6.3-universal.zip`, quit any running copy of Qiiwu, then drag `Qiiwu.app` into **Applications**. Open it and click the house icon in the menu bar.

### Build from source

GitHub’s **Code → Download ZIP** contains the source code. To build it yourself, install Xcode Command Line Tools (`xcode-select --install`) and Python 3.9+.

```sh
git clone https://github.com/haobyte/Qiiwu.git
cd Qiiwu
python3 scripts/build.py
open dist.noindex/Qiiwu.app
```

Already downloaded the source ZIP? Unzip it, open Terminal in the folder containing `scripts/`, and run the last two commands. The build targets your Mac and uses an ad hoc signature. You can drag `Qiiwu.app` from `dist.noindex/` into Applications.

## Meet the pets

Click the house icon in the menu bar to choose a pet. Qiiwu’s author created [both models](NOTICE.md#built-in-pets) in Tripo and rigged them locally. The models and textures ship with the app, so you can play offline without a Tripo account, music or camera access.

- **Ginger cat** walks beside the notch, twitches its ears and sways its tail. On a display without a notch, it walks just below the menu bar.
- **Kingfisher** can **Peck the Apple** in the menu bar or perch in **Misty grove**. Click near a branch on the exposed desktop to make the bird fly there. Turn off **Wallpaper** to reveal your usual desktop. Qiiwu leaves your macOS wallpaper settings alone.

<img src="docs/menu-en.png" width="330" alt="The two built-in pets in My pets"> <img src="docs/loaded-en.png" width="330" alt="Kingfisher selected with Wallpaper, Full-resolution texture and Peck the Apple controls">

Choose one pet at a time. Qiiwu remembers your selection and each pack’s wallpaper setting. The gear opens **General settings** for language, default entrance music and **Mute all**.

## Import a pet

| What you have | Where to open it | What to expect |
| --- | --- | --- |
| A standalone `.glb` | **Add… → Add pets and music…** | A pet at the top of the screen. Animated models can play a walk cycle. A static model moves as a whole. |
| A Qiiwu pet pack (`.zip`) | **Add… → Import pack…** | Leave the ZIP intact. Its manifest selects the model, actions and optional interactive wallpaper. |
| A compatible six-leg pack | **Add… → Import pack…** | Your pet can patrol all four screen edges or wade through the lake. Some packs let you parry a beam with your palm. |

**Looking for palm parry?** You’ll need a separate [six-leg pack](docs/PACKS.en.md#drivers) with the required rig and actions. The built-in pets and standalone GLBs don’t offer camera controls. The repository includes the animation code. Supply your own six-leg model and any music you want to use.

[GLB and Tripo guide](docs/MODELS.md) · [Build a pet pack](docs/PACKS.en.md) · [Palm gestures and shields](docs/PACKS.en.md#palm-parry) · [Troubleshooting](docs/MODELS.md#troubleshooting)

## Guardian demo

These three silent clips show what a custom six-leg pack can do. **The Guardian is not a built-in pet.** The pack, 3D models, textures and audio are not included in the repository or the app.

### Screen edge patrol

Watch the right edge of the desktop. The Guardian crawls down, rounds the corner and walks in front of the Dock.

<img src="docs/guardian-edge.gif" width="768" alt="The Guardian follows the right and bottom edges of a Mac desktop, passing in front of the Dock">

### Lake entrance

With the lake wallpaper on, the Guardian wades toward you behind the Dock. Each footstep sends ripples across the water.

<img src="docs/guardian-lake.gif" width="768" alt="The Guardian splashes through the lake behind the macOS Dock and a window">

### Palm parry

The first shot bounces off the shield and the Guardian explodes. In a second take, the beam gets through and cracks spread across the desktop. This clip uses simulated hand input and includes brief flashes.

<img src="docs/guardian-parry.gif" width="768" alt="Two takes on a Mac desktop, first a successful shield reflection, then a missed block with a simulated cracked screen">

*For privacy, these demos combine Qiiwu’s Metal animation with selected macOS interface elements captured separately.*

> Qiiwu is an independent project, unaffiliated with and not endorsed by Nintendo. The third-party character and shield artwork belong to their respective rights holders and are outside [Qiiwu’s MIT license](NOTICE.md#guardian-demo).

## Privacy

Your models and music stay on your Mac. Qiiwu requires no account and has no telemetry or upload service. Interactive wallpapers use click positions and window bounds to detect exposed desktop areas. Qiiwu doesn’t take screenshots or keep a click history.

**Eye closure detection** and **Palm parry** are separate switches, both off at launch. Turning either on checks camera permission. Frames stay in memory on your Mac. [Camera timing and local data](docs/PRIVACY.md#local-data)

- With **Palm parry** alone, click the entrance button to start the camera. **Aim** won’t trigger a parry.
- For hands-free summoning, enable **Eye closure detection**. Your pet hides while it waits. After calibration, close your eyes for half a second. To summon again, reopen your eyes and allow 20 seconds between triggers.

## How it runs

[Swift computes the joint poses](src/metal/Motion.swift) and [Metal draws the animated mesh](src/metal/MetalRenderer.swift). The pet moves inside a small transparent window. Qiiwu only shifts the window when the pet reaches its edge. The app runs without WebKit or JavaScript.

The [frame scheduler](src/native/FramePacing.swift) targets 18 fps near the notch, 24 fps for free roaming or an active wallpaper, and 30 fps during shows. A paused desktop pet stops drawing. A visible wallpaper can keep moving at 18 fps while the pet rests.

## Development

To create a local ZIP, run `python3 scripts/build.py --package`. Add `--universal` to build for Apple silicon and Intel. Only the test suite needs Node.js 22+ and npm. Run it from the repository root.

```sh
npm ci
npm test
npm run test:app
```

The app checks need a logged-in macOS desktop. They use an isolated library, muted audio and a simulated camera. Menus may appear briefly. FFmpeg enables extra MP3 and M4A checks.

<details>
<summary>Other build commands</summary>

The npm shortcuts are `npm run build`, `npm start` and `npm run package`. The JavaScript in `tests/reference/` is used only for comparison tests.

To regenerate the icon from the [original artwork](design/Qiiwu-house-v1.png), run these commands from the repository root.

```sh
swift scripts/icon.swift
iconutil -c icns -o assets/Qiiwu.icns build.noindex/Qiiwu.iconset
```

The [early Metal preview](docs/PACKS.en.md#metal-desktop-preview) is a separate app with its own preferences.

</details>

[Pack tests](docs/PACKS.en.md#test-a-pack) · [Signing and notarization](docs/RELEASE.md#local-builds) · [MIT code license](LICENSE) · [Asset credits](NOTICE.md)
