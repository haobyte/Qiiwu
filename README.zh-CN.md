# Qiiwu

[English](README.md) · **简体中文** · **[下载 Mac 版](https://github.com/haobyte/Qiiwu/releases/download/v0.6.3/Qiiwu-0.6.3-universal.zip)** · [安装说明](#在-mac-上运行) · [导入桌宠](#导入桌宠) · [守护者演示](#守护者演示) · [隐私](#隐私)

让橘猫在 Mac 刘海两侧散步，让翠鸟在桌面的树枝间飞来飞去。**Qiiwu** 是一款用 Swift 和 Metal 实时绘制的 macOS 菜单栏桌宠应用，也能加载你自己的 3D 模型。

![内置翠鸟从树枝上飞起，啄了三下菜单栏的苹果标志，飞回原来的树枝](docs/kingfisher.gif)

*选中「翠鸟」，打开「专属壁纸」，再点击「啄苹果」。第三下啄击会触发短暂的碎屏特效。*

## 在 Mac 上运行

**[下载 Qiiwu 0.6.3 通用版](https://github.com/haobyte/Qiiwu/releases/download/v0.6.3/Qiiwu-0.6.3-universal.zip)** · [发布说明](https://github.com/haobyte/Qiiwu/releases/tag/v0.6.3) · [SHA-256 校验文件](https://github.com/haobyte/Qiiwu/releases/download/v0.6.3/Qiiwu-0.6.3-universal.zip.sha256)

通用版支持 Apple 芯片和 Intel Mac，需要 macOS 13 或更高版本及 Metal 支持。应用已使用 Developer ID 签名并通过 Apple 公证。

解压 `Qiiwu-0.6.3-universal.zip`，退出正在运行的旧版 Qiiwu，再将 `Qiiwu.app` 拖入「应用程序」。打开应用，点击菜单栏的小屋图标即可选择桌宠。

### 从源码构建

GitHub 的 **Code → Download ZIP** 下载的是项目源码。要自行编译，请先安装 Xcode 命令行工具（`xcode-select --install`）和 Python 3.9+。

```sh
git clone https://github.com/haobyte/Qiiwu.git
cd Qiiwu
python3 scripts/build.py
open dist.noindex/Qiiwu.app
```

如果已经下载了源码 ZIP，解压后在包含 `scripts/` 的目录打开终端，执行最后两行即可。默认构建使用本机架构和临时签名。可以把 `dist.noindex/` 里的 `Qiiwu.app` 拖进「应用程序」。

## 认识内置桌宠

点击菜单栏的小屋图标即可选择桌宠。作者用 Tripo 生成了[橘猫和翠鸟的模型](NOTICE.md#内置桌宠)，在本地为它们绑定了骨骼。模型和贴图都随应用提供，可以离线使用，无需 Tripo 账号、音乐或摄像头权限。

- **橘猫**会在刘海两侧散步，偶尔动动耳朵、摇摇尾巴。没有刘海的屏幕上，它会在菜单栏下方走动。
- **翠鸟**可以飞去「啄苹果」，也可以栖息在「晨雾山林」里。点击桌面上没有被窗口挡住的树枝附近，翠鸟就会飞过去。关闭「专属壁纸」就能看到原来的桌面，macOS 的壁纸设置保持不变。

<img src="docs/menu.png" width="330" alt="我的宠物中的两只内置角色"> <img src="docs/loaded.png" width="330" alt="选中翠鸟后的专属壁纸、原始分辨率贴图和啄苹果选项">

一次显示一只桌宠。Qiiwu 会记住上次选中的角色和每个角色包的壁纸开关。点击齿轮打开「全局设置」，可以切换语言、选择默认登场音乐或打开「全部静音」。

## 导入桌宠

| 手里的文件 | 打开方式 | 可以体验什么 |
| --- | --- | --- |
| 单个 `.glb` 模型 | **添加… → 添加宠物和音乐…** | 桌宠在屏幕顶部活动。有行走动画的模型可以迈步，静态模型会整体移动。 |
| Qiiwu 角色包（`.zip`） | **添加… → 导入包…** | 直接选 ZIP，无需解压。包内清单决定模型、动作和可选的互动壁纸。 |
| 兼容的六足角色包 | **添加… → 导入包…** | 根据角色包支持的功能，沿屏幕边缘巡游、踏水登场，或用手掌把光束反弹回去。 |

**找不到手掌盾反？** 要使用盾反，需要另备带有专用骨骼绑定和相应动作的[六足角色包](docs/PACKS.md#内置驱动)。内置猫鸟和单独导入的 GLB 都没有摄像头开关。仓库提供动作驱动代码，六足模型和可选配乐需自行准备。

[GLB 与 Tripo 指南](docs/MODELS.zh-CN.md) · [制作角色包](docs/PACKS.md) · [盾反手势与盾牌](docs/PACKS.md#手掌盾反) · [常见问题](docs/MODELS.zh-CN.md#常见问题)

## 守护者演示

以下三段无声动图展示了自定义六足角色包的玩法。**守护者并非内置桌宠。** 仓库和应用均不附带该角色包、三维模型、贴图或音频。

### 沿屏幕边缘巡游

看桌面右侧。守护者沿屏幕边缘爬下来，绕过右下角，再从程序坞（Dock）前方走过。

<img src="docs/guardian-edge.gif" width="768" alt="守护者沿 Mac 桌面右侧爬下，转弯后从程序坞图标前方经过">

### 踏水登场

打开湖景壁纸，守护者会在程序坞后方踏水而来，每一步都激起涟漪。

<img src="docs/guardian-lake.gif" width="768" alt="守护者在 macOS 程序坞和窗口后方的湖景中涉水，脚边溅起水花">

### 手掌盾反

第一回合举盾反击，光束反弹击中守护者，引发爆炸。第二回合没能挡住，裂纹从光束击中的位置蔓延到整个桌面。演示使用模拟手势，画面含短暂闪光。

<img src="docs/guardian-parry.gif" width="768" alt="Mac 桌面上先展示成功盾反，再展示漏挡时的模拟碎屏效果">

*为保护隐私，演示将 Qiiwu 的 Metal 动画与单独采集的 macOS 界面元素合成。*

> Qiiwu 是独立项目，与任天堂无关联，未获其背书。演示中的第三方角色及盾牌美术归各自权利人所有，不在 [Qiiwu 的 MIT 许可范围](NOTICE.md#守护者演示)内。

## 隐私

模型和音乐保存在你的 Mac 上。Qiiwu 无需账号，没有遥测或上传服务。互动壁纸会根据点击位置和窗口范围判断桌面是否被遮挡，不截屏、不记录点击历史。

「闭眼检测」和「手掌盾反」是两个独立开关，每次启动时都关闭。打开任一开关会检查摄像头权限。摄像头画面只在本机内存中处理。[摄像头使用时机与本地数据](docs/PRIVACY.md)

- 只开「手掌盾反」时，点击登场按钮才会启动摄像头。「瞄准鼠标」不会触发盾反。
- 想闭眼召唤，请打开「闭眼检测」。等待召唤时，桌宠会暂时隐藏。校准后闭眼半秒即可召唤。再次召唤前需重新睁眼，两次触发至少间隔 20 秒。

## 运行原理与性能

[Swift 计算骨骼姿态](src/metal/Motion.swift)，[Metal 绘制动态模型](src/metal/MetalRenderer.swift)。桌宠在一个小型透明窗口内移动，快到边界时才挪动窗口。应用运行时不依赖 WebKit 或 JavaScript。

[帧率调度](src/native/FramePacing.swift)在刘海活动时以 18 帧/秒为目标，自由巡游或开启互动壁纸时为 24 帧/秒，演出时为 30 帧/秒。单独的桌宠暂停后停止绘制。壁纸可见时，即使宠物暂停，背景也可以继续以 18 帧/秒更新。

## 开发与测试

运行 `python3 scripts/build.py --package` 可生成本地 ZIP。加上 `--universal` 可以同时构建 Apple 芯片和 Intel 版本。只有测试需要 Node.js 22+ 和 npm。在项目根目录执行以下命令。

```sh
npm ci
npm test
npm run test:app
```

应用测试需要已登录的 macOS 桌面会话，可能短暂显示菜单。它使用独立测试库、静音音频和模拟摄像头。安装 FFmpeg 后还会验证 MP3 和 M4A。

<details>
<summary>其他构建命令</summary>

也可以使用 `npm run build`、`npm start` 和 `npm run package` 构建、启动和打包。`tests/reference/` 里的 JavaScript 只用于对照测试。

要从[设计原图](design/Qiiwu-house-v1.png)重新生成图标，请在项目根目录运行以下命令。

```sh
swift scripts/icon.swift
iconutil -c icns -o assets/Qiiwu.icns build.noindex/Qiiwu.iconset
```

[早期 Metal 试用版](docs/PACKS.md#metal-桌宠试用版)是单独的应用，使用独立的偏好设置。

</details>

[角色包测试](docs/PACKS.md#测试角色包) · [签名与公证](docs/RELEASE.md) · [MIT 代码许可](LICENSE) · [素材与致谢](NOTICE.md)
