# Bring your own model to Qiiwu

[Qiiwu](../README.md) · English · [简体中文](MODELS.zh-CN.md)

Have a `.glb` file? [Import it directly](#import-a-model). To create one, try the [optional Tripo tutorial](#make-a-model-with-tripo). You can also start with the built-in ginger cat and kingfisher.

## Import a model

1. Click the house in the Mac menu bar. The panel opens automatically on a fresh installation.
2. Choose **Add… → Add pets and music…**. Hold ⌘ to select multiple `.glb` files and optionally one music track. Click **Load**.
3. In **My pets**, select a thumbnail. A checkmark identifies the active pet. Qiiwu shows one pet at a time and six cards per page.
4. If the model faces away from you, click **Rotate 90°**. Qiiwu remembers the orientation of each model and restores your last selection on launch.
5. Select an **Animated model** and click **Enter from the notch** or **Make an entrance**. The 14-second show works with or without music. A **Static model** can also perform an entrance with a matching [beam profile](#optional-beam-effect).

**Which file should I open?** Unzip an ordinary model download and select the GLB inside. For a Qiiwu pet pack containing `manifest.json`, choose **Add… → Import pack…** and select the intact ZIP. A standalone GLB moves near the top of the screen and uses your system wallpaper. To add an interactive wallpaper or use a specialized driver, see the [pet pack guide](PACKS.en.md). Importing a GLB alone does not enable eye closure detection or palm parry.

### File requirements

| Item | Requirements |
| --- | --- |
| Model | One self-contained GLB 2.0 file, up to 30 MiB. Use triangle meshes, Y up and +Z forward. |
| Materials | Embed PNG, JPEG or WebP textures. Qiiwu uses base colors and base color textures. Bake important details into the base color texture because the renderer ignores vertex colors, normal maps and metallic-roughness maps. |
| Animation | Optional. For standalone GLBs, Qiiwu plays the first clip whose name contains `walk`, `run`, `swim`, `fly`, `走` or `跑`, ignoring case. If nothing matches, it plays the first clip. |
| Entrance music | Optional. Select one local MP3, M4A or WAV file up to 24 MiB. |

**Texture quality.** By default, Qiiwu limits the longest edge of character textures to 1024 pixels. Select a built-in pet or pet pack to change **Full-resolution texture**. This shared preference also applies to standalone GLBs the next time you load them, even though their cards have no switch. Higher resolutions can use more memory.

### Manage your pets and music

Qiiwu keeps copies in `~/Library/Application Support/app.qiiwu.pet/`. It skips identical model files and migrates models saved by earlier Qiiwu versions.

To delete a local copy, select its card and click **Remove**, or right-click the card and choose **Remove this pet**. If you remove the active GLB, Qiiwu tries another imported GLB. If none can load, the pet disappears until you choose a card. Your originals, built-in pets, packs and default music remain available.

Click the gear to select or remove **Default entrance music** in **General settings**. You can replace a track through **Add… → Add pets and music…**. Short tracks loop and fade out near the end of the entrance. For shows that support music, a pack’s own track takes priority.

## Make a model with Tripo

[Tripo Studio](https://studio.tripo3d.ai/) is an optional third-party service. Only submit material you have permission to use. Qiiwu does not upload your files or call Tripo.

1. **Create one character.** For [image to 3D](https://www.tripo3d.ai/product-doc/studio/model-generation/image-to-3d), use a full-body image with a plain background, visible feet and tail, and space between the limbs. For [multiple views](https://www.tripo3d.ai/product-doc/studio/model-generation/multi-view-to-3d), keep the pose and proportions consistent. For [text to 3D](https://www.tripo3d.ai/product-doc/studio/model-generation/text-to-3d), try this prompt.

   > A small red panda with a striped tail and soft auburn fur, standing naturally on all four paws. Full body, clear silhouette, legs slightly apart. One animal, no base, scenery, lettering or props.

2. **Inspect the preview.** Rotate the model to check the back, paws, tail and colors. Add [textures](https://www.tripo3d.ai/product-doc/studio/module-post-processing/texture-pbr) if the mesh looks gray. A good starting point is 10,000–50,000 triangles and 2K textures.
3. **Add a walk if needed.** Qiiwu moves, turns and bobs a static model as a whole. To make the legs move, [rig the model and add an animation](https://www.tripo3d.ai/product-doc/studio/module-post-processing/rigging-animation). Preview a single looping walk or run in place so its movement doesn’t add to Qiiwu’s patrol. Unusual body shapes may need manual adjustments.
4. **[Export](https://www.tripo3d.ai/product-doc/studio/export-and-integration/export-dcc) and download.** Choose GLB, enable embedded textures and include the rig and animation if you created them. Disable Draco and Meshopt compression where available. If the file exceeds 30 MiB, reduce the mesh or texture resolution and export again. [Import the file](#import-a-model) and check its thumbnail and model type.

## Optional beam effect

A standalone GLB with a movable head node can track the pointer and fire a beam. **The beam entrance includes a brief white flash.**

1. In Terminal, run `shasum -a 256 pet.glb` with the path to the exact GLB you imported. Copy the 64 lowercase hexadecimal characters before the filename.
2. Create `~/Library/Application Support/app.qiiwu.pet/Effects/beam/` if needed. Save the following as `models.json` in that folder. If you already have a file, add a key for the new model and keep the existing entries.

   ```json
   {
     "<sha256>": { "joint": "Pivot", "origin": [0.12, 0.06, 0] }
   }
   ```

3. Replace `<sha256>` with the hash and `Pivot` with the exact name of the head node. Its local +X axis points along the beam. Set `origin` to the emission point in the node’s local coordinates.
4. Quit and reopen Qiiwu, then select the model. **Aim** appears when the hash and node match. Re-exporting a model can change its hash.

You can add two optional WAV effects to the same folder. They apply only to standalone GLBs with a beam profile. Pet packs use their own audio settings.

| File | Action | Duration | Beam fires at |
| --- | --- | --- | --- |
| `attack.wav` | Aim | 5.55 s | 3.48 s |
| `entrance.wav` | Entrance | 14 s | 10.48 s |

## Troubleshooting

- **The model won’t load.** Check the file size and embed every resource. Qiiwu does not fetch external textures. Draco, Meshopt, KTX2 and GPU instancing are unsupported. For complex models, try fewer triangles or smaller textures.
- **Only some files imported.** Qiiwu checks models individually and keeps valid ones. Selecting multiple tracks stops the entire batch before import. Try again with at most one track.
- **The pet slides or faces sideways.** Check that the file includes an in-place clip and uses Y up and +Z forward. Use **Rotate 90°** to adjust the heading.
- **There’s no music.** Check **Mute all** and the default track in **General settings**. Try an entrance. Ordinary patrols and **Aim** do not play music. Muting also silences sound effects.
