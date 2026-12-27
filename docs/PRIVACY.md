# Qiiwu · 本地数据

应用不需要账号，没有广告、遥测或上传服务。橘猫和翠鸟的 GLB 模型、贴图和预览图随应用提供，可以离线使用。应用不附带背景音乐。主应用使用 Swift 和 MetalKit 在本机绘制角色及壁纸，使用 AVFoundation 处理音频和摄像头采集。运行时不加载网页、WebKit 或 JavaScript。

启动时只恢复 Qiiwu 自己的宠物库和设置，不读取 Coory 的角色库或偏好。你可以手动导入旧版角色包。通过检查后，导入的模型和音乐的副本及文件名保存在本机的 `~/Library/Application Support/app.qiiwu.pet/`。单独导入的 GLB 会在本机生成缩略图，和朝向一起保存在宠物库中。切换宠物不会删除其他模型，换歌会替换上一首音乐。移除宠物会删除它的本机副本和缩略图，移除音乐只删除音乐副本。源文件不受影响。应用在本机偏好设置中记录上次选择的宠物、界面语言、壁纸偏好、贴图分辨率选项和静音状态。

导入的角色包保存在上述目录的 `Packs/` 子目录中。包内配乐和战斗音效随包保留，播放时在本机解码。更换或移除默认音乐不会改动包内音频。移除角色包时，包内的音频也会随之移出角色库。

壁纸开关按角色包单独保存在本机。六足角色的「活动范围」也按角色保存在本机。切换活动范围会停止摄像头检测。面板打开时监听鼠标按下以便点外部关闭，收起后移除这组监听。角色壁纸通过桌面层窗口临时覆盖一块屏幕。为了把点击投射到水面或树枝，应用监听鼠标左键，并读取窗口位置和层级等信息来判断遮挡，不截屏，不保存点击历史。关闭专属壁纸或退出会解除监听。「瞄准鼠标」演出会短暂读取指针位置。普通模型的可选光束配置和 WAV 音效只从应用数据目录的 `Effects/beam/` 读取。配置按模型内容的 SHA-256 匹配，多只宠物可共用音效。移除宠物不会删除这份独立的本地配置。

只有支持闭眼召唤的六足角色包提供「闭眼检测」和「手掌盾反」。两项开关相互独立，每次启动都关闭。打开任一开关时，Qiiwu 立即检查摄像头权限，必要时请求授权。已拒绝时，可通过提示进入「系统设置 → 隐私与安全性 → 摄像头」更改权限。若系统限制访问，Qiiwu 会单独提示。运行中移动或替换应用后，请退出并从最终安装位置重新打开。

仅启用盾反时，授权后摄像头保持关闭，登场时才启动，开炮或取消时关闭。应用会为手掌识别设置 13 秒超时。若没有收到开炮通知，超时任务会请求停止识别。这个任务在主线程执行，如果主线程阻塞，停止时间可能延后。两项都开启时，演出期间暂停闭眼检测，手掌识别结束后摄像头保持开启，演出结束后恢复闭眼检测。

本机 Vision 识别手部关键点。Qiiwu 根据掌心移动、指尖倾角和画面中手掌大小的变化判断手势。传给本机渲染器的手部数据只有掌心位置和手势类别（正面、左、右、下、前推）。开炮后就不再需要手部数据。碎屏和自愈由程序绘制，角色凑近破洞探看时不会重新启动摄像头。

原始画面、手部关键点与校准数据仅在本机内存中处理，不录制、不上传、不使用麦克风。切换宠物或模式、系统睡眠、退出应用时，检测会自动关闭。湖景加载失败并退回桌宠模式时也会关闭检测。可在系统设置的隐私与安全性中撤销授权。

模型和音乐的加载在本机完成。作者使用独立第三方服务 Tripo 制作内置模型。Qiiwu 不连接 Tripo，也不会代你提交图片或文字。

## Local data

The ginger cat and kingfisher come with the app, including their GLB models, textures and preview images. Both work offline. The app includes no background music. It uses Swift and MetalKit for local rendering and AVFoundation for audio and camera capture. It runs without web pages, WebKit or JavaScript.

At startup Qiiwu restores its own pet library and settings without reading Coory’s library or preferences. You can import older packs manually. Qiiwu stores the files you select and their names in `~/Library/Application Support/app.qiiwu.pet/`. For standalone GLB imports, it renders a thumbnail locally and saves it with that pet’s orientation. Removing a pet deletes its local copy and thumbnail. Changing the shared music replaces the previous track. Your original files stay intact. The app remembers your last pet, language, display mode, texture resolution and mute setting locally. It has no accounts, telemetry or upload service.

Imported packs live in the `Packs/` subfolder. Soundtracks and combat effects stay inside each pack and are decoded locally. Changing or removing the default track leaves pack audio intact. Removing a pack also removes its audio from the library.

Qiiwu stores each pack’s wallpaper setting and each six-leg pet’s **Roaming area** on this Mac. Changing the roaming area stops camera detection. Mouse-down monitoring for outside clicks ends when the popover closes. Interactive wallpaper mode uses left-click positions and window bounds to respond to exposed water or a perch. It does not record clicks or take screenshots. Pointer actions briefly read the cursor position. The optional beam effects use only the local profile and WAV files in `Effects/beam/`. The profile matches pets by file hash and stays on this Mac when a pet is removed.

Only compatible six-leg packs offer eye closure detection and palm parry. Each has its own switch, and both start off on every launch. Turning on either switch checks camera permission immediately and prompts you if needed. If you denied access, use the link in the prompt to change it in System Settings → Privacy & Security → Camera. Qiiwu shows a separate message if the system restricts access. If you move or replace the app while it’s running, quit Qiiwu and reopen it from its final location.

With only palm parry enabled, the camera stays off after you grant permission. It starts with an entrance and stops on firing or cancellation. Qiiwu schedules a 13-second timeout to stop hand tracking if the firing event never arrives. A blocked main thread can delay the timeout. With both features enabled, eye detection pauses during the show. The camera stays on after hand tracking stops, and eye detection resumes when the show ends.

Vision detects hand joints locally. Qiiwu recognizes gestures from palm motion, fingertip tilt and changes in the apparent size of the hand. The local renderer receives only a palm position and a gesture category (center, left, right, down or forward push). Hand tracking ends when the shot fires. Qiiwu draws the glass breaking and healing in code. The pet peering through the hole does not restart the camera.

Frames, hand joints and calibration data are processed only in memory. Qiiwu does not save or upload camera images or use the microphone. Switching pets or modes, putting your Mac to sleep, or quitting Qiiwu stops detection. Detection also stops if the lake fails to load and Qiiwu returns to pet mode. You can revoke camera access in System Settings at any time.

Models and music load locally. Qiiwu’s author created the built-in models with Tripo, an independent third-party service. Qiiwu does not connect to Tripo or send it images or text on your behalf.

## 独立 Metal 桌宠试用版

早期轻量试用版 `Qiiwu Metal` 使用独立标识 `app.qiiwu.pet.metal`。只读查看主应用的角色包目录、上次选择、语言和活动范围偏好。在试用版中选择的角色、语言、活动范围、湖景开关和贴图选项保存到试用版自己的本机偏好中。手动打开外部 ZIP 不会将它复制到主应用或修改原件。试用版只读取绘制需要的清单、角色模型和绑定文件，不加载包内配乐或战斗资源，不使用 WebKit、摄像头或麦克风。

启用湖景后，Metal 版通过桌面层窗口显示湖景，不更改系统壁纸。仅在启用期间监听鼠标左键按下和查询点击处的窗口遮挡，用于在空白桌面水面显示涟漪。不截取桌面，不保存或上传点击记录。关闭湖景或退出会移除监听。

The earlier lightweight `Qiiwu Metal` preview uses its own identifier, `app.qiiwu.pet.metal`. It can read the main app’s pack folder and initial selection, language and roaming preferences. It saves settings separately and does not import opened ZIPs into the main library or use camera or microphone input. While the lake is on, a desktop-level window displays the scene over the system wallpaper. Local and global left-click monitors and a window-occlusion check locate exposed water for ripples. The preview does not capture the desktop or store or upload clicks. Turning off the lake or quitting removes the monitors.
