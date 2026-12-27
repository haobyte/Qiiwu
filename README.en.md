# Qiiwu

[简体中文](README.md) · English

Keep a pet in your Mac’s menu bar. Watch a ginger cat peek around the notch, send a kingfisher to peck the Apple logo, or bring your own 3D model and music. Qiiwu draws both built-in pets in code and includes synthesized sound effects. You can start without downloading a model or choosing a soundtrack.

The main `Qiiwu.app` uses Swift, AppKit and SwiftUI. MetalKit renders the pets, wallpapers and shows in real time. AVFoundation handles audio and camera capture. The app runs without web pages, WebKit or JavaScript.

[Get started](#get-started) · [Import a model](#import-a-model) · [Pet packs](#pet-packs-and-wallpapers) · [Make a model with Tripo](#make-a-model-with-tripo) · [Troubleshooting](#troubleshooting) · [Build from source](#build-from-source)

## Get started

Qiiwu requires a Mac that supports Metal and runs macOS 13 or later. If you have a ZIP containing `Qiiwu.app`, unzip it, move the app to Applications, and open it. If you have the source code, follow the [build instructions](#build-from-source).

Click the little house in the menu bar and choose a card under **My pets**. The controls below the cards change with your selection.

- **Ginger cat** walks around the notch. On displays without a notch, the cat stays just below the center of the menu bar.
- **Kingfisher** can **Peck the Apple**. For a quieter scene, turn on the **Misty grove** wallpaper and click an empty spot on your desktop to send the bird to a nearby branch.

Click outside the panel to close it. Qiiwu remembers your last pet when you quit.

<img src="docs/menu-en.png" width="330" alt="Qiiwu menu with the built-in cat and kingfisher"> <img src="docs/loaded-en.png" width="330" alt="Kingfisher settings with wallpaper, texture quality and Peck the Apple controls">

## Import a model

1. Choose **Add… → Add pets and music…**. Hold ⌘ to select several `.glb` files and, optionally, one audio file.
2. Select a thumbnail in **My pets**. A checkmark identifies the active pet. The arrows let you browse six cards at a time.
3. If your pet faces the wrong way, click **Rotate 90°**. Qiiwu saves the orientation for each model.
4. With an animated model selected, click **Enter from the notch** or **Make an entrance** to try the show. Music is optional.

| File | What Qiiwu supports |
| --- | --- |
| Model | A single GLB 2.0 file up to 30 MiB. Embed triangle meshes and any PNG, JPEG, or WebP textures. The renderer uses base colors and base color textures. It ignores vertex colors, normal maps and metallic-roughness maps. |
| Animation | Optional. Qiiwu plays the first clip whose name contains `Walk`, `Run`, `Swim`, `Fly`, `走`, or `跑`. Otherwise it plays the first clip. In-place loops work best. |
| Default entrance music | One local MP3, M4A, or WAV file up to 24 MiB. A pet pack’s own track takes priority. |

Qiiwu keeps a local copy of each model and skips identical files. To remove one, right-click its card and choose **Remove this pet**, or select it and click **Remove**. Your original file stays intact. Removing the last model leaves the default music in place.

### Music and language

Click the gear to open **General settings**. Choose a default track, remove it, or turn on **Mute all**. To replace a track, you can also select a new audio file through **Add… → Add pets and music…**. Default music plays during entrances. A standard GLB or six-leg entrance lasts 14 seconds. With [palm parry](#palm-parry) enabled, the duration depends on the outcome. Short default tracks loop and fade out near the end.

Under **Language**, choose **System**, **中文**, or **English**. System mode follows the first supported language in your macOS preferences. Chinese variants use Simplified Chinese. If there’s no match, Qiiwu uses English. Changes take effect immediately and persist across launches. macOS controls the language of system dialogs.

## Pet packs and wallpapers

Choose **Add… → Import pack…** and select the pet pack’s `.zip` file without unzipping it. Older `.qiiwu` and `.coory` packs still work. You can also choose **Add… → Open packs folder**, copy the pack there, and reopen the menu. To remove a pack, switch to another pet first and then remove its file from that folder.

To update a pack’s audio, switch to another pet, replace the ZIP in the packs folder under the same name, then select the pet again. Importing a changed ZIP with the same name creates a second card.

**Texture quality.** Qiiwu limits the longest side of character textures to 1024 pixels by default. To see the original detail, select a pet pack and turn on **Full-resolution texture** in **Pet settings**. Changing texture quality keeps a paused pet paused and a hidden pet hidden. Full-resolution textures may use more memory. Qiiwu saves the setting locally and shares it across packs. Standalone GLB cards do not show this switch.

**Why are my old pets still here after reinstalling?** The public build includes only Ginger cat and Kingfisher. Reinstalling Qiiwu keeps your local Qiiwu library, including any older packs you already imported. Qiiwu does not automatically import packs or preferences from Coory. To use an older pack, choose **Add… → Import pack…** and select the file.

Each pack remembers its own wallpaper setting. Qiiwu draws the scene over one display without changing your macOS wallpaper. Click exposed water in a lake scene to make ripples. Switch to a standalone GLB or turn off **Wallpaper** to reveal your usual desktop.

**Roaming area for six-leg pets.** Select a six-leg pet and choose **Roaming area** under **Pet settings**. You can change it with the lake wallpaper on or off. Qiiwu remembers your choice for each pet.

- **Roam freely** (default). With the wallpaper off, your pet crawls slowly down from the upper right and patrols all four screen edges. In the lake scene, it also wades through the shallows, walks along the distant ridgeline, scales the sides and hangs upside down from the top edge.
- **Notch only.** Your pet walks beside the notch in desktop mode and clings to its lower edge in the lake scene. On a display without a notch, it stays at the top center of the screen.

This setting applies only to roaming and respawning. Entrances and palm parries still use the full screen. If the pack supports entrances, click **Enter from the edge** to see your pet crawl in from the side, or **Enter from the lake** with the lake wallpaper on to see it splash toward you.

![Lake wallpaper with rocks and shallow water](docs/lake.jpg)

To pair a model with a scene, see the [pack guide](docs/PACKS.md) and [Kingfisher manifest](packs/Kingfisher/manifest.json). Put `manifest.json` and its assets in `~/MyPet`. Run this command from the project root to create `~/MyPet.zip` alongside the folder.

```sh
python3 scripts/pack.py ~/MyPet
```

The `glb` pack driver can offer `pause`, `hide`, and `flip` through `features.actions`. It has no entrance or pointer show. A compatible `six-leg` pack can also offer `aim` and `entrance`. To support eye closure detection in a new six-leg pack, set `features.eyeSummon` to `true` and include `entrance` in `features.actions`.

Six-leg packs can provide a soundtrack in `music`, combat effects in a separate top-level `cues` object, and a parry shield in `shield`. All three are optional. Omit `cues` to use synthesized effects, and omit `shield` to use the built-in knight shield. Keep your audio and custom artwork in the external ZIP and outside the source tree.

Only `six-leg` packs support the top-level `shield` field. Use a transparent PNG or WebP image, or set `"shield": "shield.glb"` for a 3D shield. Export the shield separately from the pet as a self-contained GLB 2.0 file with embedded textures, front facing +Z and top pointing +Y. Use static triangle meshes without animations, skins or morph targets. Try about 50,000 triangles to start. Each GLB can be up to 30 MiB and may contain up to 2.4 million indices, counting vertices for unindexed meshes. The shield counts toward the eight-file ZIP limit and does not change audio timing.

For custom effects, add `"cues":{"charge":"charge.wav","parry":"parry.wav","miss":"miss.wav"}` to `manifest.json`. Include all three clips as 44.1 kHz stereo PCM16 WAVs. Give each clip and the soundtrack a distinct filename at the ZIP root.

- `charge` lasts 3.82 seconds. Align the shot with the 3.48-second mark.
- `parry` lasts 4.85 seconds, starting on shield contact.
- `miss` lasts 1.52 seconds, starting on an unblocked hit or a hit during **Aim**.

## Make a model with Tripo

If you already have a GLB, [import it directly](#import-a-model). [Tripo Studio](https://studio.tripo3d.ai/) is an optional third-party service. You decide what to submit on its website. Qiiwu never uploads files to Tripo.

1. **Generate a model.** For [image to 3D](https://www.tripo3d.ai/product-doc/studio/model-generation/image-to-3d), use a full-body image you have permission to share. Keep the feet and tail in frame and leave space between the limbs. For [multiple views](https://www.tripo3d.ai/product-doc/studio/model-generation/multi-view-to-3d), match the pose and proportions across images. For [text to 3D](https://www.tripo3d.ai/product-doc/studio/model-generation/text-to-3d), try a prompt like this one.

   > A small red panda with a striped tail and soft auburn fur, standing naturally on all four paws. Full body, clear silhouette, legs slightly apart. One animal, no base, scenery, lettering, or props.

2. **Check the preview.** Rotate the model to inspect its back, feet, and tail. Add [textures](https://www.tripo3d.ai/product-doc/studio/module-post-processing/texture-pbr) if the mesh is gray. For a desktop pet, try 10,000–50,000 triangles and 2K textures as a starting point.
3. **Add a walk if you want one.** Qiiwu moves and turns a static model as a whole. For moving legs, [rig the model and add an animation](https://www.tripo3d.ai/product-doc/studio/module-post-processing/rigging-animation). Start with one looping walk or run that stays in place so the pet doesn’t drift as it moves across the screen.
4. **[Export](https://www.tripo3d.ai/product-doc/studio/export-and-integration/export-dcc) a GLB** with embedded textures and any rig and animation you created. Disable Draco and Meshopt compression where available. If the file exceeds 30 MiB, reduce the mesh or texture resolution and export again.

## Palm parry

On a six-leg pet that supports eye summoning, turn on **Palm parry**. Start an entrance manually or by closing your eyes. **Aim** does not trigger a parry. During the charge, hold an open hand toward the camera with the wrist and four fingers visible until the shot. The shield tracks your palm and expands in front of you at firing. A 3D shield also tilts with your palm’s position, turns face-on just before a direct block and springs back on impact.

| Gesture before the shot | What happens at the lake |
| --- | --- |
| Hold your palm upright with your fingers pointing up | The beam goes straight back and hits your pet |
| Tilt your fingertips about 30° to the left of the screen and hold | The beam chips the rock, scattering fragments |
| Tilt your fingertips about 30° to the right of the screen and hold | The beam skips across the lake in a trail of splashes |
| Keep your palm upright, move it down about 12% of the camera frame height, then stop | A column of water shoots up |
| About 0.3 seconds before firing, push toward the camera so your palm looks noticeably larger | A perfect parry slows the impact down for about 0.7 seconds |

With the wallpaper off, deflecting left, right or down sends sparks to that edge of the screen.

**Direct hit.** The show lasts about 25 seconds. Blue-white shafts pierce the shell before fire and smoke billow out. Once the scattered parts fade, the screen stays empty for 2.5 seconds. With **Roam freely**, your pet peeks out from the side and crawls down the screen edge. With **Notch only**, it reappears near the notch or at the top center of a display without one.

**Miss.** If palm parry is on and Qiiwu cannot see an open hand when the shot fires, the glass appears to crack. Your pet peers through the hole, then the shards fly back into place. The effect lasts about five seconds and the whole show lasts about 16 seconds.

## Optional beam effect

For a standalone GLB with a movable head node, you can add a beam that follows the pointer. **The beam entrance includes a brief white flash.**

Run `shasum -a 256 pet.glb` on your model. In `~/Library/Application Support/app.qiiwu.pet/Effects/beam/`, create `models.json` and replace `<sha256>` with the lowercase hash. Replace `Pivot` with the head node’s name. The example assumes the node faces along its local +X axis. Adjust `origin` to position the light in that node’s coordinates.

```json
{
  "<sha256>": { "joint": "Pivot", "origin": [0.12, 0.06, 0] }
}
```

Reopen Qiiwu and select the model. **Aim** appears when the profile matches. You can place two optional WAV files in the same folder. Use `attack.wav` for the pointer effect (5.55 seconds, beam at 3.48 seconds) and `entrance.wav` for the entrance (14 seconds, beam at 10.48 seconds). Lake scenes use pack audio and do not load these local cues.

## Privacy

Qiiwu works locally without an account or telemetry. It stores imported files and thumbnails in `~/Library/Application Support/app.qiiwu.pet/`. Interactive wallpapers use click positions and window bounds to respond to clicks on the exposed desktop. Qiiwu takes no screenshots and keeps no click history.

**Camera access.** Compatible six-leg packs offer **Eye closure detection** and **Palm parry**. Both start off on every launch. Turning on either switch checks camera permission immediately and prompts you if needed. If you denied access, use the link in the prompt to allow Qiiwu in **System Settings → Privacy & Security → Camera**, then turn the switch on again. Qiiwu shows a separate message if the system restricts access. If you move or replace the app while it’s running, quit Qiiwu and reopen it from its final location.

**Palm parry.** With only palm parry enabled, the camera stays off after you grant permission. It starts with an entrance and stops on firing or cancellation. Qiiwu stops hand tracking within 13 seconds even if the scene freezes. The local renderer receives only a palm position and a gesture category.

**Eye closure detection.** After granting access, look at the camera with your eyes open for about two seconds to calibrate. Close your eyes for about half a second to summon your pet. With both features enabled, the camera stays on after hand tracking stops and eye detection resumes when the show ends. Camera frames stay in memory on your Mac. Qiiwu never saves or uploads them. See the [privacy notes](docs/PRIVACY.md#local-data).

## Troubleshooting

- **A model won’t load.** If you downloaded a compressed standalone model, unzip it and select the GLB. For a pet pack, use **Import pack…** on the ZIP directly. External files, Draco, Meshopt, KTX2, and GPU instancing are unsupported. For complex models, try a simpler mesh or fewer textures.
- **The pet slides or faces sideways.** Check that the export includes an in-place animation. Use Y up and +Z forward, then adjust the orientation with **Rotate 90°**.
- **There’s no music.** Check **Mute all** and try an entrance with a pet that supports one. The default track stays silent during ordinary movement and **Aim**.
- **Only part of a batch imported.** Qiiwu checks models individually and keeps valid ones. If you selected multiple audio files, retry with just one.

## Build from source

Install Xcode Command Line Tools and Python 3.9 or later on a Mac that supports Metal. Run these commands from the project root. Building and running the main app requires neither Node.js nor npm.

```sh
python3 scripts/build.py
open dist.noindex/Qiiwu.app
```

The default build targets your Mac’s architecture and uses an ad hoc signature. Run `python3 scripts/build.py --package` to also create a local ZIP marked `adhoc`. If you already use npm, the equivalent commands are `npm run build`, `npm start` and `npm run package`.

Keep builds, tests and extra copies in directories ending in `.noindex` to avoid duplicate Spotlight results. See the [release guide](docs/RELEASE.md) for Universal builds, signing and notarization.

### Run tests

Development tests also require Node.js 22 or later and npm. Run `npm ci` to install dependencies for tests and fixture generation. The original JavaScript rendering logic lives under `tests/reference/` for comparison and stays outside the app bundle.

```sh
npm ci
npm test
npm run test:app
```

`npm test` checks native asset loading, skeletal animation, movement, show timing and gesture recognition. It also runs the reference tests.

Run `npm run test:app` in a logged-in desktop session to exercise the menu, imports, thumbnails, pet switching, shows, removal, migration, camera permissions and timeouts. The test app uses its own identity, a library under `build.noindex/check/`, muted audio and a simulated camera. Install FFmpeg to include MP3 and M4A imports.

The default tests need no external packs. To test the full six-leg summoning sequence, use a separate copy of the source in a `.noindex` directory outside the repository. The test library copies the pack. Run `npm ci` there, set `QIIWU_TEST_PACK` to the absolute path of your test pack, then run `npm run test:app`. The pack needs a soundtrack and support for pause, hide, flip, aim, entrance and eye closure detection.

To regenerate the app icon from [the original artwork](design/Qiiwu-house-v1.png), run the following commands.

```sh
swift scripts/icon.swift
iconutil -c icns -o assets/Qiiwu.icns build.noindex/Qiiwu.iconset
```

### Early lightweight desktop preview

`python3 scripts/build_metal.py --package` builds the earlier standalone `Qiiwu Metal.app`. It has its own menu and preferences for trying everyday movement and the lake wallpaper. Use the main app above for the full import, sound, camera and show features. Running both apps at once displays two pets. See the [preview guide](docs/PACKS.md#metal-桌宠试用版).

## License

Qiiwu’s own code and icon are available under the [MIT License](LICENSE). See [NOTICE](NOTICE.md) for third-party software, artwork, and lake assets. Only import models, reference images, and audio you have permission to use. Your files stay outside the public build.
