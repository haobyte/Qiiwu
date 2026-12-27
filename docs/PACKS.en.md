# Qiiwu pet packs v1

[Qiiwu](../README.md) · English · [简体中文](PACKS.md)

A pet pack is a ZIP with a `manifest.json` file. The manifest selects a driver for the pet and defines its model, animations, wallpaper, sound and interactions. The main app reads ZIP and GLB files in Swift, renders with MetalKit and plays audio with AVFoundation. It never runs scripts from a pack or extracts the archive to disk.

**The public build includes a procedurally generated ginger cat and kingfisher.** Choose the kingfisher to try the grove wallpaper and **Peck the Apple**. Eye summoning and palm parry require a separate, compatible six-leg pack. The repository includes no six-leg model, private GLB files or pet soundtracks.

[Create a pack](#create-and-install-a-pack) · [GLB example](#standard-glb-example) · [Drivers](#drivers) · [Wallpapers](#wallpapers) · [Palm parry](#palm-parry) · [Custom rigs](#local-rigged-models-v06)

## Create and install a pack

To try the packer without a model, run this command from the project root. It packages the [kingfisher manifest](../packs/Kingfisher/manifest.json). The app generates the bird when you import the ZIP. Choose an unused output path because an explicit path replaces any file at that location.

```sh
python3 scripts/pack.py packs/Kingfisher ~/MyBird.zip
```

For your own pet, create `~/MyPet` outside the repository. Put `manifest.json` and all referenced files together in that folder. From the project root, run the following command to create `~/MyPet.zip`. The default command stops if the ZIP already exists. To replace it deliberately, run `python3 scripts/pack.py ~/MyPet ~/MyPet.zip`.

```sh
python3 scripts/pack.py ~/MyPet
```

- **Import.** Click the house in the menu bar, choose **Add… → Import pack…** and select the ZIP without unzipping it. Older `.qiiwu` and `.coory` files can be imported manually. Qiiwu does not read Coory’s library or settings on startup.
- **Find a pack.** Choose **Add… → Open packs folder** to open `~/Library/Application Support/app.qiiwu.pet/Packs/`. You can also copy a pack there and reopen the menu. Cards use the filenames. Selecting a pet shows its manifest name. Qiiwu restores the last selection on launch.
- **Update or remove.** Switch to another pet first, then replace or move the ZIP out of the folder. To update a pet, keep the same filename and select it again. The app remembers wallpaper and six-leg roaming settings by filename. Importing an identical file skips the duplicate. Importing a different file with the same name adds a number to the filename.

### Files and limits

| Item | Requirements |
| --- | --- |
| Archive | ZIP32, stored or Deflate, up to 50 MiB compressed, 48 MiB uncompressed and 8 files |
| Paths | Keep `manifest.json` and every asset at the ZIP root. Use ASCII letters, digits, hyphens and underscores in the filename stem. Use lowercase extensions |
| Manifest | Set `version` to `1`. The `name` must be nonblank and at most 32 UTF-16 code units. Each JSON file may be up to 64 KiB |
| GLB | Up to 30 MiB each. Use a self-contained GLB 2.0 with triangle meshes and embedded PNG, JPEG or WebP images. Disable Draco, Meshopt, KTX2 and GPU instancing |
| Geometry | Up to 1 million vertices and 2.4 million indices per GLB. Unindexed primitives count one index per vertex. Joints and rigid mesh nodes share 256 transform slots |
| Morphs | Up to 64 targets across all primitives and 1.6 million vertices summed over the targets |
| Textures and images | Up to 16 MiB per embedded base color texture, 24 MiB per photo wallpaper and 30 MiB per shield image. Limit each image to 8192 pixels per side and 4096 × 4096 pixels in total |
| Music | One MP3, M4A or WAV file up to 24 MiB |

Bake the appearance into a base color texture where possible. Qiiwu uses material base colors and base color textures. It ignores vertex colors, normal maps and metallic-roughness maps. Only use trusted assets you have permission to include.

## Standard GLB example

Save this as `~/MyPet/manifest.json` alongside `otter.glb` and `river.webp`. Use a Y-up, +Z-forward model. In-place animation loops work best.

```json
{
  "version": 1,
  "name": "Otter",
  "driver": "glb",
  "model": "otter.glb",
  "features": {"actions": ["pause", "hide", "flip"]},
  "animations": {"walk": "Trot"},
  "wallpaper": {
    "type": "photo",
    "name": "Riverbank",
    "image": "river.webp",
    "perches": [[0.25, 0.73], [0.61, 0.65], [0.8, 0.77]]
  }
}
```

For an interactive lake, replace the entire `wallpaper` object with `{"type":"lake","name":"Lake"}` and leave out the photo. Omit `wallpaper` to keep the pet on the desktop.

**Why does the same model play a different animation in a pack?**

- **[Standalone GLB](MODELS.md).** Qiiwu selects the first clip whose name contains `Walk`, `Run`, `Swim`, `Fly`, `走` or `跑`, ignoring case. Otherwise it plays the first clip.
- **ZIP with the `glb` driver.** You can map `walk`, `idle` and `fly` independently in `animations`. For each state, Qiiwu looks for an exact, case-sensitive match for the configured clip, such as `Trot`. If the mapping is missing or unmatched, it looks for the full state name, ignoring case, then falls back to the first clip. For a clip named `WalkCycle`, specify `"walk":"WalkCycle"` explicitly.

With no clips, the model moves as a whole. Importing it does not create bones, joint constraints or per-foot water contact.

## Drivers

| `driver` | Assets and behavior |
| --- | --- |
| `glb` | Set `model`. The pet can roam and use lake, grove or photo wallpapers. Standard GLB packs do not offer entrances, pointer shows or music |
| `cat` | The cat walks beside the notch or below the menu bar on displays without one. This driver ignores wallpaper and music, has no full-screen show and hides the action bar |
| `avian` | Supports `grove` or `photo`. For a generated bird, provide four `#RRGGBB` colors for the back, wings, chest and cheeks, in that order. Set `show.type` to `peck`. See the [kingfisher example](../packs/Kingfisher/manifest.json) |
| `six-leg` | Requires `model`, `rig` and a `lake` wallpaper. Compatible rigs support individual foot contacts, screen-edge walks, aiming and entrances |

For birds, `show.hits` gives the times of three pecks in seconds. The first must come after 2.7 seconds, successive hits must be more than 0.54 seconds apart, and the last must come before 12 seconds. The arc height `show.reach` must be greater than 0.15 and less than 0.8. The third peck cracks the glass at the projected beak position. Qiiwu estimates the target from the menu bar height. The Apple logo may be out of sight when the menu bar is hidden.

The six-leg driver expects a specific skeleton. The reference rig uses a textured mesh, 14 joints and a head joint named `head-turn`. The separate `rig` JSON must specify `ground`, `eye`, `headPivot` and exactly six entries in `legs`. Each leg provides `hip`, `knee`, `foot`, `phase`, `hipBone` and `kneeBone`. The two bones for a leg must be distinct siblings. Use Blender’s Z-up coordinates and a `ground` value strictly between −1 and −0.1. Changing the driver name alone cannot give an arbitrary GLB this gait. New rig algorithms, shows and interactive scenes require engine changes.

## Pet settings

Packs can offer `pause`, `hide` and `flip` through `features.actions`. With wallpaper off, six-leg pets and pets beside a physical notch can flip. Six-leg packs may also add `aim` and `entrance`. A bird’s pecking action comes from `show`.

By default, the longest side of each character texture is capped at 1024 pixels. Turn on **Full-resolution texture** on a pack card to load the original detail. A texture change preserves pause, visibility and wallpaper state. The setting also applies to models loaded later, including standalone GLBs. Only pack cards show the switch. Use the gear menu to choose a language, mute all sounds or set default entrance music.

## Wallpapers

![Optional interactive lake wallpaper with rocks in the shallows](lake.jpg)

- `lake` draws real-time water, the lake bed, rocks and reflections. Click exposed water to create ripples. Six-leg pets also splash where their feet touch the water.
- `grove` draws a forest and branches. `photo` uses a JPG, PNG or WebP from the pack, centered and cropped to fill the screen. Both require 2–16 `perches`. Each `[x, y]` uses the top-left of the visible image as the origin, with both values in the range 0.05–0.95. The pet changes perches periodically. Click the exposed desktop to choose another nearby perch.
- Qiiwu saves the wallpaper switch for each pack. Turn it off or quit the app to reveal your usual desktop. Standalone GLBs have no wallpaper switch.

### Roaming area for six-leg pets

You can change **Pet settings → Roaming area** with the lake on or off. No rig edits are required.

- **Roam freely** (default). The pet crawls down from the upper right and patrols all four edges. On the lake it also wades through the shallows, walks the distant ridge, scales the sides and hangs from the top edge.
- **Notch only.** The pet walks beside the notch on the desktop and along its lower edge on the lake. On a display without a notch, it stays near the top center.

This setting controls roaming and respawning. Packs with entrances show **Enter from the edge** on the desktop and **Enter from the lake** on the lake. Entrances and parries still use the full screen.

## Palm parry

To expose **Eye closure detection** and **Palm parry** on a compatible six-leg pet, merge this fragment into the manifest. Both switches require `entrance` in `features.actions` and `features.eyeSummon` set to `true`.

```json
{
  "features": {
    "actions": ["pause", "hide", "flip", "aim", "entrance"],
    "eyeSummon": true
  }
}
```

For legacy six-leg packs whose `rig` file has a `model` starting with `guardian-`, omitted fields default to all five actions and eye summoning. Use `"eyeSummon":false` to disable both camera features.

1. Turn on **Palm parry**, grant camera access if macOS asks, and click the entrance button. Only an entrance can trigger a parry. **Aim** cannot.
2. To start the entrance by closing your eyes, also turn on **Eye closure detection**. Look at the camera with both eyes open for about 2 seconds to calibrate, then close them for about half a second. The pet hides while it waits. To summon it again, allow about 20 seconds of cooldown and reopen your eyes for at least 0.3 seconds.
3. During the charge, hold an open hand toward the camera with your wrist and four fingers visible. The gesture at firing determines the result. All three shield styles support these gestures.

| Gesture | Effect on the lake |
| --- | --- |
| Hold your hand upright, fingertips up | The beam reflects back. The pet overloads, explodes and breaks apart. After about 2.5 seconds of empty space, it respawns according to the roaming setting. The show lasts about 25 seconds |
| Tilt fingertips about 30° screen-left and hold | The beam hits a rock and scatters debris |
| Tilt fingertips about 30° screen-right and hold | The beam skims the surface and kicks up spray |
| Keep your hand upright, move it down about 12% of the camera view and hold | A column of water shoots up |
| Push toward the camera about 0.3 seconds before firing so your palm looks noticeably larger | A perfect parry slows the impact down for about 0.7 seconds |
| No open hand at firing | The glass cracks, the pet peers through the hole, and the shards fly back into place. The glass effect lasts about 5 seconds and the show about 16 seconds |

With the lake off, deflecting left, right or down sends sparks to that edge of the screen.

**Camera behavior.** Both switches start off on every launch. Turning either one on immediately checks permission. With only palm parry enabled, the camera starts at the entrance and stops on firing or cancellation. The app schedules a 13-second timeout on its main thread. If the firing callback never arrives, the timeout requests that hand tracking stop when the main thread can run it. With both switches enabled, the camera stays on after hand tracking ends and eye detection resumes after the show. Switching pets, wallpaper mode or roaming area stops detection. See the [privacy notes](PRIVACY.md#local-data).

## Shields for six-leg pets

Use the top-level `shield` field in `manifest.json`. Omit it for the built-in knight shield. Only `six-leg` supports custom shields.

- **Image.** Set `"shield":"shield.png"` or `"shield":"shield.webp"`. A transparent background works best.
- **3D model.** Set `"shield":"shield.glb"`. Export it separately from the pet, front facing +Z and top facing +Y, with embedded textures. Use static triangle meshes without animations, skins or morph targets. Try about 50,000 triangles to start. The same file size, vertex and index limits apply to the shield GLB.

The shield follows your palm during the charge. A 3D shield also tilts with your hand. At firing, the shield expands toward the center. For a direct block, it turns face-on before impact and recoils on contact. Changing shields does not change audio timing. The manifest, model, rig, music, three combat recordings and shield use all eight file slots.

## Music and six-leg combat sounds

Set `music` for a bird’s pecking show or a six-leg pet’s entrance. The pack soundtrack takes priority. Without one, Qiiwu uses the default entrance track. **Aim** plays no music. Six-leg packs can also supply combat recordings through `cues`. Both fields are optional and can be used independently. This is a manifest fragment.

```json
{
  "music": "theme.m4a",
  "cues": {
    "charge": "charge.wav",
    "parry": "parry.wav",
    "miss": "miss.wav"
  }
}
```

If you specify `cues`, include all three clips as separate stereo, 44.1 kHz, 16-bit PCM WAV files. Use a different file for each clip and the music. Put them at the ZIP root. Omit `cues` for synthesized sound effects.

| Key | Duration | Timing |
| --- | --- | --- |
| `charge` | 3.82 s | Starts at lock-on. The shot fires at 3.48 s |
| `parry` | 4.85 s | Starts on shield contact. A normal direct hit lands at 0.43 s and the explosion at 2.59 s. Directional deflections use synthesized sounds |
| `miss` | 1.52 s | Starts at an unblocked impact. **Aim** also plays it on impact |

To replace recordings, rebuild the pack and replace the ZIP in the library. No app rebuild is needed.

## Local rigged models (v0.6)

The `cat` and `avian` drivers accept a custom rig when you set both `"skin":"qiiwu-v1"` and `"model":"pet.glb"`. Qiiwu animates the skin every frame. Importing a standalone GLB does not activate these behaviors. Share rigged pets as ZIPs.

- Use a Y-up, +X-forward rest pose and identity joint rotations. The reference rigs have `Body`, `Head` and a `Blink` morph. The cat has four `Upper → Lower → Paw` chains, six linked tail joints and a `Muzzle` anchor. Each wing uses `Wing → Fan → Tip`, and `BeakTip` marks the tip of the beak. See [Motion.swift](../src/metal/Motion.swift) for exact names and constraints.
- [rig_pets.py](../scripts/rig_pets.py) targets two specific source scans and requires NumPy and SciPy. It expects simplified, uncompressed, single-material `Ginger-Qiiwu.glb` and `Kingfisher-Qiiwu.glb` with embedded textures. Other models require recalibrating the joints and weights. The outputs include a skeleton, skin and blink morph.
- Put `Ginger.glb`, `Kingfisher.glb` and matching PNG previews in one folder. Run `python3 scripts/build.py --package --rigged-pets DIR`, replacing `DIR` with that folder. The result goes to `private/local-release.noindex/` and preserves the built-in cards and preference keys. The standard `python3 scripts/build.py --package` never reads those assets. Keep personal assets outside the public repository.

## Code map

- [Packs.swift](../src/native/Packs.swift) and [PackPayload.swift](../src/native/PackPayload.swift) load packs, manifests and audio resources. [QiiwuApp.swift](../src/native/QiiwuApp.swift) coordinates windows and camera access. [PalmGate.swift](../src/native/PalmGate.swift) interprets gestures. [Score.swift](../src/native/Score.swift) schedules local audio.
- [Archive.swift](../src/metal/Archive.swift), [MetalAsset.swift](../src/metal/MetalAsset.swift) and [GLTF.swift](../src/metal/GLTF.swift) read ZIPs and GLBs. [Motion.swift](../src/metal/Motion.swift) updates bones. [DesktopPet.swift](../src/metal/DesktopPet.swift) manages the pet window. [MetalRenderer.swift](../src/metal/MetalRenderer.swift) submits draw calls.
- [LakeScene.swift](../src/metal/LakeScene.swift), [LakeJourney.swift](../src/metal/LakeJourney.swift) and [Grove.swift](../src/metal/Grove.swift) handle wallpapers and routes. [Battle.swift](../src/metal/Battle.swift) controls show timing. [BattleFX.swift](../src/metal/BattleFX.swift) and related files draw the effects.

## Test a pack

Build the main app with `python3 scripts/build.py`. For development tests, run `npm ci`, then `npm test` to check native parsing, movement, shows and gestures. The legacy JavaScript modules in `tests/reference/` are for test comparisons only. Run `npm run test:app` in a logged-in desktop session to check imports, permissions and camera timeouts with a simulated detector.

For optional six-leg tests covering eye summoning, parry and restart, use an isolated source copy inside a `.noindex` directory outside the repository. The test copies the pack to its own library. Supply a pack with music, all five actions and eye summoning enabled. Install the test dependencies and run the following command from the isolated project root, replacing the sample path with the absolute path to your ZIP.

```sh
QIIWU_TEST_PACK="/path/to/MyPet.zip" npm run test:app
```

## Metal desktop preview

Run `python3 scripts/build_metal.py --package` for the early standalone `Qiiwu Metal.app` preview. It has a separate menu and preferences and can open local six-leg ZIPs read-only. It ships without personal models by default and does not import the opened ZIP into the main library. For full import, audio, camera and show support, use the main `Qiiwu.app`.

Turn on **Lake wallpaper** in the Metal menu. It starts off for each pet. No manifest or rig edits are required. Metal draws the surface, rocks, reflections and splashes. Flips are unavailable while the lake is on. Switching to a locally rigged cat or bird exits the lake.

To package a private preview with your own rigged models and PNG previews, run `python3 scripts/build_metal.py --rigged-pets DIR --package`. For the standalone desktop checks, run `python3 scripts/build_metal.py --check --rigged-pets DIR` in an isolated source copy inside a `.noindex` directory outside the repository. Set `QIIWU_TEST_PACK` to the absolute path of a six-leg test ZIP, then run the executable inside the generated check app.

Append `--measure` to that executable to sample desktop roaming, wading, notch only, the lake with the pet hidden and the return to the desktop, in that order. Add `--full-size` to repeat at source texture resolution. Keep the desktop visible. The report includes process memory, CPU usage, Metal command buffer execution time and completed frame rate.
