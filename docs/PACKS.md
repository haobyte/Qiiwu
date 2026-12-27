# Qiiwu 角色包 v1

[Qiiwu](../README.zh-CN.md) · 简体中文 · [English](PACKS.en.md)

角色包是一个 ZIP，用 `manifest.json` 告诉 Qiiwu 如何展示模型、播放动作，以及可以使用哪些壁纸、音乐和交互。主应用用 Swift 读取 ZIP 和 GLB，用 MetalKit 绘制，用 AVFoundation 播放音频。角色包不执行脚本，读取时不会把包内文件解压到磁盘。

**公开版内置程序生成的橘猫和翠鸟。** 体验山林壁纸和「啄苹果」可以直接选翠鸟。闭眼召唤和手掌盾反需要另备支持这些功能的六足角色包。仓库不附带六足模型、私人 GLB 或角色配乐。

[制作和安装](#制作和安装) · [常规模型示例](#常规模型示例) · [内置驱动](#内置驱动) · [壁纸](#壁纸) · [手掌盾反](#手掌盾反) · [本地绑定模型](#本地绑定模型v06)

## 制作和安装

想先试试打包流程？在项目根目录运行下面的命令，把[翠鸟清单](../packs/Kingfisher/manifest.json)单独打成一个可导入的角色包。它会使用应用生成的翠鸟，无需模型文件。显式指定输出文件时脚本会覆盖同名 ZIP，请选一个未使用的路径。

```sh
python3 scripts/pack.py packs/Kingfisher ~/MyBird.zip
```

制作自己的包时，在仓库外建立 `~/MyPet`，把 `manifest.json` 和清单引用的文件放在同一层。在项目根目录运行以下命令，默认生成 `~/MyPet.zip`。已有同名 ZIP 时，默认命令会停止。确认需要替换时可运行 `python3 scripts/pack.py ~/MyPet ~/MyPet.zip`。

```sh
python3 scripts/pack.py ~/MyPet
```

- **导入**　点击菜单栏的小屋图标，选择「添加… → 导入包…」，直接选 ZIP，无需解压。也可手动导入旧版 `.qiiwu` 和 `.coory`。Qiiwu 不会自动读取 Coory 的角色或偏好。
- **查看**　「添加… → 打开角色包目录」会打开 `~/Library/Application Support/app.qiiwu.pet/Packs/`。也可把包复制到这里再重新打开菜单。卡片按文件名列出，选中后显示清单中的名称。重启时恢复上次选择。
- **更新或移除**　先切换到其他角色，再替换或移走库中的 ZIP。替换时保留原文件名，选回角色即可载入新版本。壁纸和六足角色的活动范围按文件名保存。重复导入完全相同的文件不会增加副本，同名但内容不同的包会获得数字后缀。

### 文件与大小限制

| 项目 | 限制 |
| --- | --- |
| ZIP | 最多 50 MiB，解压后合计最多 48 MiB，最多 8 个文件。使用普通 ZIP32，存储或 Deflate 压缩 |
| 路径 | ZIP 顶层直接放 `manifest.json` 和资源，无子目录。包内文件名主体只用英文字母、数字、连字符和下划线，扩展名小写 |
| 清单 | `version` 为 `1`，`name` 为非空名称，最多 32 个 UTF-16 码元。每个 JSON 最多 64 KiB |
| GLB | 每个最多 30 MiB。只用自包含的 GLB 2.0、三角网格和嵌入的 PNG、JPEG 或 WebP。关闭 Draco、Meshopt、KTX2 和 GPU 实例化 |
| 几何 | 每个 GLB 最多 100 万个顶点、240 万个索引，无索引图元按顶点数计。骨骼和独立刚性网格节点共用 256 个变换槽 |
| 形变 | 各图元的形变目标合计最多 64 个，按每个目标的顶点数累加，最多 160 万 |
| 贴图与图片 | GLB 内每张基础色贴图最多 16 MiB，照片壁纸最多 24 MiB，图片盾牌最多 30 MiB。每张图单边最多 8192 像素，总像素数不超过 4096 × 4096 |
| 配乐 | 单个 MP3、M4A 或 WAV，最多 24 MiB |

建议把外观烘焙到基础色贴图。当前渲染器使用材质基础色和基础色贴图，暂不读取顶点色、法线贴图或金属度与粗糙度贴图。只打包可信且有权使用的素材。

## 常规模型示例

将下列清单保存为 `~/MyPet/manifest.json`，把 `otter.glb` 和 `river.webp` 放在旁边。模型用 Y 向上、+Z 朝前的姿态，动画建议原地循环。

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

想用互动湖景时，把整个 `wallpaper` 对象换成 `{"type":"lake","name":"Lake"}`，即可省去照片文件。省略 `wallpaper` 时只显示桌宠。

**为什么同一个模型导入后播放的动作不同？**

- **[直接导入 GLB](MODELS.zh-CN.md)**　选择名称包含 `Walk`、`Run`、`Swim`、`Fly`、`走` 或 `跑` 的第一段动画，英文忽略大小写。没有匹配就播放第一段。
- **通过 ZIP 导入的 `glb` 驱动**　可用 `animations` 分别指定 `walk`、`idle`、`fly`。每个状态先精确匹配指定的片段名，例如 `Trot`，区分大小写。未指定或找不到时，再按状态名完整匹配，忽略大小写。仍无匹配则用第一段动画。如果行走片段名为 `WalkCycle`，建议显式写入 `"walk":"WalkCycle"`。

没有动画时，模型会整体移动。导入不会自动生成骨骼、关节约束或逐脚踩水动作。

## 内置驱动

| `driver` | 资源和功能 |
| --- | --- |
| `glb` | 指定 `model`。可巡游并使用湖景、山林或照片壁纸。普通 GLB 角色包不提供登场、瞄准或演出配乐 |
| `cat` | 橘猫在刘海两侧活动，无刘海时在菜单栏下方走动。忽略壁纸、音乐和全屏演出，不显示操作栏 |
| `avian` | 可用 `grove` 或 `photo` 壁纸。程序生成的鸟用四个 `#RRGGBB` 颜色，依次设置背、翼、胸、颊。需要 `show.type` 为 `peck`。参见[翠鸟示例](../packs/Kingfisher/manifest.json) |
| `six-leg` | 必须指定 `model`、`rig` 和 `lake` 壁纸。兼容的六足绑定可以逐脚涉水、沿屏幕边缘巡游、瞄准和登场 |

翠鸟的 `show.hits` 指定三次啄击时间，单位为秒。首次晚于 2.7 秒，相邻两次间隔大于 0.54 秒，最后一次早于 12 秒。`show.reach` 控制弧线高度，取值大于 0.15 且小于 0.8。第三次啄击在鸟嘴投影处产生裂纹。目标位置根据菜单栏高度估算，隐藏菜单栏时可能看不到苹果图标。

六足驱动适用于特定骨架。参考绑定使用一个带纹理网格、14 个关节和名为 `head-turn` 的头部关节。单独的 `rig` JSON 需要 `ground`、`eye`、`headPivot` 和正好六条 `legs`。每条腿提供 `hip`、`knee`、`foot`、`phase`、`hipBone` 和 `kneeBone`。同一条腿的两个骨骼必须不同且共享父节点。坐标使用 Blender 的 Z 向上约定，`ground` 介于 −1 和 −0.1 之间，不含边界。只更改驱动名称无法让任意 GLB 获得六足步态。新增骨骼算法、演出或交互场景需要在引擎中实现。

## 宠物设置

角色包通过 `features.actions` 提供 `pause`、`hide` 和 `flip`。关闭壁纸后，六足角色和在实体刘海旁活动的角色可以翻跟头。六足角色还可提供 `aim` 和 `entrance`。翠鸟的啄击动作由 `show` 配置。

角色贴图默认按最长边 1024 像素加载。在角色包卡片上打开「原始分辨率贴图」可恢复源文件的细节。切换时保留暂停、隐藏和壁纸状态。设置会影响后续加载的角色，包括直接导入的 GLB。只有角色包卡片显示此开关。齿轮菜单可切换语言、静音和默认登场音乐。

## 壁纸

![角色包可选的互动湖景，浅水区分布着岩石](lake.jpg)

- `lake` 使用实时水面、湖床、岩石和倒影。点击露出的水面会产生波纹。六足驱动还会根据脚的位置产生水花。
- `grove` 绘制山林和树枝，`photo` 使用包内的 JPG、PNG 或 WebP，居中裁切铺满屏幕。两者都需要 2–16 个 `perches`。每个落点是一个 `[x, y]`，以可见画面的左上角为原点，每轴取值为 0.05–0.95。角色定时换落点，点击露出的桌面可选择附近另一处。
- 壁纸开关按包保存。关闭壁纸或退出 Qiiwu 后会露出原来的系统壁纸。直接导入的 GLB 没有壁纸开关。

### 六足角色的活动范围

「宠物设置 → 活动范围」在湖景打开和关闭时都可用，无需更改绑定文件。

- **自由活动（默认）**　桌宠从右上角爬下来，沿屏幕四边巡游。开启湖景后还会涉过浅滩、沿远山的山脊行走、爬上画面两侧，在上沿倒挂。
- **仅刘海**　桌宠在刘海两侧活动，湖景中沿刘海下沿爬行。屏幕没有刘海时，停留在顶部中央区域。

活动范围控制日常巡游和重生位置。支持登场的角色在桌宠模式下显示「沿边登场」，在湖景模式下显示「踏水登场」。登场和盾反仍会使用全屏。

## 手掌盾反

要在兼容的六足包中显示「闭眼检测」和「手掌盾反」，请将以下配置合并入清单。两个开关都要求 `features.actions` 含 `entrance`，且 `features.eyeSummon` 为 `true`。

```json
{
  "features": {
    "actions": ["pause", "hide", "flip", "aim", "entrance"],
    "eyeSummon": true
  }
}
```

旧版六足包的 `rig` 文件若包含以 `guardian-` 开头的 `model`，省略这些字段时默认支持上述五项操作和闭眼召唤。写入 `"eyeSummon":false` 可关闭这两项相机功能。

1. 打开「手掌盾反」，在 macOS 提示时授权，然后点击登场按钮。盾反只在登场时生效，「瞄准鼠标」不会触发。
2. 想用闭眼启动演出，还需单独打开「闭眼检测」。睁眼看镜头约 2 秒以校准，再闭眼约半秒。等待时桌宠会隐藏。再次召唤前需经过约 20 秒冷却并重新睁眼至少 0.3 秒。
3. 看到角色蓄力时向镜头张开手掌，让手腕和四指留在画面中。开炮时识别到的手势决定结果。三种盾牌都支持下列动作。

| 手势 | 湖景中的效果 |
| --- | --- |
| 手掌竖直，指尖朝上 | 光束反弹击中角色，过载、爆炸、解体，画面留空约 2.5 秒后按活动范围重生。整场约 25 秒 |
| 指尖向画面左侧倾约 30° 并保持 | 光束击中岩石，碎石飞溅 |
| 指尖向画面右侧倾约 30° 并保持 | 光束扫过水面，激起一串水花 |
| 手掌竖直，下移约画面高度的 12% 并停住 | 湖面腾起一道水柱 |
| 开炮前约 0.3 秒向镜头推掌，使手掌明显变大 | 完美盾反，撞盾时进入约 0.7 秒的慢动作 |
| 发射时未检测到张开的手掌 | 屏幕出现裂纹，角色凑近破洞，随后碎片飞回原位。碎屏约 5 秒，整场约 16 秒 |

关闭湖景时，向左、右或下反射会在对应的屏幕边缘迸出火花。

**摄像头行为**　两个开关每次启动都关闭。开启任一项会立即检查权限。仅开启盾反时，摄像头在登场时启动，开炮或取消时关闭。应用会在主线程安排 13 秒超时，即使没有收到开炮回调，主线程能响应时也会请求停止手掌识别。两项都开启时，摄像头在手掌识别结束后仍保持开启，演出结束后恢复闭眼检测。切换角色、壁纸模式或活动范围会停止检测。详见[隐私说明](PRIVACY.md)。

## 六足角色的盾牌

在 `manifest.json` 顶层指定 `shield`，省略时使用内置骑士盾。只有 `six-leg` 支持自定义盾牌。

- **图片**　设置 `"shield":"shield.png"` 或 `"shield":"shield.webp"`，建议使用透明背景。
- **三维模型**　设置 `"shield":"shield.glb"`。与主模型分开导出，正面朝 +Z，顶部朝 +Y，贴图嵌入文件。只使用静态三角网格，不带动画、蒙皮或形变目标。建议先试约 5 万个三角面。盾牌也受每个 GLB 的大小、顶点和索引限制。

蓄力时，盾牌跟随掌心，三维盾牌还会随手掌位置倾斜。发射时盾牌移到画面中央，正面格挡时在光束触盾前转正，撞击时回弹。更换盾牌不会改变音频时间。清单、主模型、绑定文件、配乐、三段战斗音效和盾牌正好占满 8 个文件。

## 演出音乐与六足角色音效

翠鸟的啄苹果演出和六足角色的登场可以使用 `music` 指定配乐。包内曲目优先，缺省时使用默认登场音乐。「瞄准鼠标」不播放配乐。六足角色还可以用 `cues` 提供战斗录音。两个字段都可省略，也可以独立使用。下面是清单片段。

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

声明 `cues` 时，三段录音都必须是独立的双声道、44.1 kHz、16 位 PCM WAV。三段录音和配乐使用不同的文件，放在 ZIP 顶层。省略 `cues` 时使用合成音效。

| 字段 | 时长 | 同步位置 |
| --- | --- | --- |
| `charge` | 3.82 秒 | 从锁定开始，第 3.48 秒发射 |
| `parry` | 4.85 秒 | 撞盾开始，普通正面反击在第 0.43 秒命中，第 2.59 秒爆炸。定向反射使用合成音效 |
| `miss` | 1.52 秒 | 从未格挡的命中点开始，「瞄准鼠标」命中时也会播放 |

更换录音时重新打包并替换库中的 ZIP，无需重新编译应用。

## 本地绑定模型（v0.6）

`cat` 和 `avian` 角色包可同时声明 `"skin":"qiiwu-v1"` 和 `"model":"pet.glb"`，由 Qiiwu 逐帧驱动蒙皮。直接加载 GLB 不会调用专属动作。交换已绑定的角色时请使用 ZIP。

- 猫和鸟都用 Y 向上、+X 向前的静止姿态，关节初始旋转为单位四元数。参考绑定包含 `Body`、`Head` 和 `Blink` 表情。猫的四条腿为 `Upper → Lower → Paw`，尾巴为六节串联，`Muzzle` 提供定位。鸟的双翼为 `Wing → Fan → Tip`，`BeakTip` 标注喙尖。关节命名和约束见 [Motion.swift](../src/metal/Motion.swift)。
- [rig_pets.py](../scripts/rig_pets.py) 为两份原始扫描专用，依赖 NumPy 和 SciPy。输入为减面后、未压缩、单材质且内嵌贴图的 `Ginger-Qiiwu.glb` 和 `Kingfisher-Qiiwu.glb`。其他模型需要重新标定关节和权重。输出带骨骼、蒙皮和眨眼形变。
- 将 `Ginger.glb`、`Kingfisher.glb` 和两个同名 PNG 预览图放在同一目录。执行 `python3 scripts/build.py --package --rigged-pets DIR`，把 `DIR` 换成这个目录。产物在 `private/local-release.noindex/`，保留内置卡片和偏好键。常规 `python3 scripts/build.py --package` 不读取这些素材。请勿向公开仓库提交个人资源。

## 代码入口

- [Packs.swift](../src/native/Packs.swift) 和 [PackPayload.swift](../src/native/PackPayload.swift) 加载角色包、清单和音频资源。[QiiwuApp.swift](../src/native/QiiwuApp.swift) 协调窗口和摄像头，[PalmGate.swift](../src/native/PalmGate.swift) 判断手势，[Score.swift](../src/native/Score.swift) 调度本机音频。
- [Archive.swift](../src/metal/Archive.swift)、[MetalAsset.swift](../src/metal/MetalAsset.swift) 和 [GLTF.swift](../src/metal/GLTF.swift) 读取 ZIP 和 GLB。[Motion.swift](../src/metal/Motion.swift) 更新骨骼，[DesktopPet.swift](../src/metal/DesktopPet.swift) 驱动桌宠窗口，[MetalRenderer.swift](../src/metal/MetalRenderer.swift) 提交绘制命令。
- [LakeScene.swift](../src/metal/LakeScene.swift)、[LakeJourney.swift](../src/metal/LakeJourney.swift) 和 [Grove.swift](../src/metal/Grove.swift) 管理壁纸和路线。[Battle.swift](../src/metal/Battle.swift) 管理演出时间线，[BattleFX.swift](../src/metal/BattleFX.swift) 等文件实现屏幕特效。

## 测试角色包

主应用用 `python3 scripts/build.py` 构建。开发测试先运行 `npm ci`，再用 `npm test` 检查原生解析、动作、演出和手势。旧版 JavaScript 逻辑保留在 `tests/reference/`，只用于测试对照。在已登录的桌面会话运行 `npm run test:app` 可检查导入、权限和摄像头超时，测试使用模拟检测器。

要额外验证六足角色的闭眼召唤、盾反和重启恢复，请在仓库外的 `.noindex` 目录准备独立源码副本。测试会将包复制到测试库。测试包需包含配乐、支持上述全部五个动作并启用闭眼召唤。准备好测试依赖后，从该副本的根目录运行下列命令，将路径换成本机 ZIP 的绝对路径。

```sh
QIIWU_TEST_PACK="/path/to/MyPet.zip" npm run test:app
```

## Metal 桌宠试用版

`python3 scripts/build_metal.py --package` 构建早期独立试用版 `Qiiwu Metal.app`。它有独立的菜单和偏好设置，可只读打开本机六足 ZIP。默认不附带个人模型，不会把打开的 ZIP 复制到主应用。完整的导入、音频、相机和演出功能见主应用 `Qiiwu.app`。

在试用版的 Metal 菜单中开启「湖景壁纸」，每只角色首次默认关闭。无需修改清单或绑定文件。湖面、礁石、倒影和脚步水花由原生 Metal 绘制。湖景开启时不能翻跟头，切换到本地绑定的猫或鸟会退出湖景。

如有本地绑定模型和 PNG 预览图，可用 `python3 scripts/build_metal.py --rigged-pets DIR --package` 打包私人版本。独立的桌面检查使用 `python3 scripts/build_metal.py --check --rigged-pets DIR`，请在仓库外的 `.noindex` 源码副本中运行。将 `QIIWU_TEST_PACK` 设为六足测试 ZIP 的绝对路径，再运行生成的检查应用内的可执行文件。

给该程序添加 `--measure`，可依次测量桌宠、自由涉水、仅刘海、隐藏角色和关闭湖景后的占用。添加 `--full-size` 可复测原始分辨率。请保持桌面可见。输出包括进程物理内存、CPU、Metal 命令缓冲区执行时间和完成帧率。
