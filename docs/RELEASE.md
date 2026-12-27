# macOS 发布指南

本指南面向主应用 `Qiiwu.app`。主应用用 Swift、MetalKit 和 AVFoundation 构建，目标设备需要 macOS 13+ 和 Metal 支持。单独编译可直接运行 `python3 scripts/build.py`，仅需 Xcode 命令行工具和 Python 3.9+。发布前的测试、测试素材生成和依赖审计另需 Node.js 22+ 和 npm。

发布签名使用 Xcode 和本机钥匙串中的证书及私钥。签名身份参数只接受证书指纹。用户素材、签名文件、Apple 凭据请保存在源码目录之外。

## 公开版检查

在干净的源码副本中执行以下命令。`npm ci` 安装开发测试依赖，`scripts/release.py` 也会执行 `npm audit` 和 `npm test`。原生应用测试需要登录桌面会话，会短暂显示测试菜单并使用模拟摄像头。公开版测试不需要任何外部角色包。

```sh
npm ci
npm audit --audit-level=moderate
npm test
npm run test:app
python3 scripts/build.py --universal --package
```

常规构建输出为本机架构，`--universal` 同时编译 arm64 和 x86_64。应用和带 `adhoc` 标记的本地测试 ZIP 写入 `dist.noindex/`。测试应用、编译缓存和签名暂存文件放在 `build.noindex/`。保留构建副本时也请使用以 `.noindex` 结尾的目录，避免 Spotlight 索引多个同名应用。

本地构建和公开版使用相同的两只内置桌宠。作者用 Tripo 生成模型并在本地绑定骨骼。[构建和发布脚本](../scripts/bundled_pets.py)会将模型的 SHA-256 与预先记录的值比对，防止误替换。发布前核对 `Qiiwu.app/Contents/Resources/` 中的文件。

- 角色包仅有 `Ginger.zip` 和 `Kingfisher.zip`。每个 ZIP 只含 `manifest.json` 和 `pet.glb`，清单使用 `"skin":"qiiwu-v1"`。逐项比对仓库中对应的 `packs/Ginger/` 和 `packs/Kingfisher/` 文件。
- `Ginger.png` 和 `Kingfisher.png` 分别来自对应目录下的 `preview.png`。检查菜单中的两张卡片以及切换后的实际造型。
- 保留湖景素材、合成音效和[素材说明](../NOTICE.md)。不要分发其他 GLB、六足角色包、角色配乐、`private/`、`build.noindex/`、素材参考图、用户角色库或本机配置。

构建脚本用 `otool` 检查主程序链接 MetalKit，且未链接 WebKit 或 JavaScriptCore。发布脚本还检查应用包中没有 HTML 或 JavaScript。`tests/reference/` 中的旧版渲染代码仅用于测试。

## 签名

用 `security find-identity -v -p codesigning` 检查可用身份。开发测试使用 Apple Development。输出在 `private/development.noindex/`，包含开发者证书身份信息，仅供本地测试。

```sh
python3 scripts/release.py --development --identity "$QIIWU_IDENTITY"
```

## 站外分发

使用 Developer ID Application 证书指纹。先通过 `xcrun notarytool store-credentials Qiiwu-Notary` 交互配置本机钥匙串。下面的命令会把签名后的公开应用提交给 Apple 进行公证，不会发布到代码托管平台。

```sh
python3 scripts/release.py --identity "$QIIWU_IDENTITY" --notary-profile Qiiwu-Notary
```

脚本启用 Hardened Runtime，声明摄像头能力，使用安全时间戳。仅在 Apple 接受公证后装订票据，再解压复查正式应用的签名、票据和 Gatekeeper。默认输出 `dist.noindex/Qiiwu-<version>-universal.zip` 和对应的 `.sha256`。

若还需磁盘映像，在上面的站外分发命令末尾加 `--include-dmg`。脚本会把复验过的应用和「应用程序」快捷方式装入 DMG，给映像单独签名，再向 Apple 提交一次公证。映像必须通过签名、装订票据和 Gatekeeper 检查。该选项不能和 `--development` 同用。

只分发本次成功输出的文件及同名校验文件。可在输出目录运行 `shasum -a 256 -c 文件名.sha256` 核对。失败时检查终端状态和 Apple 记录，避免使用旧产物。详见 [Apple 封装指南](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution)。

官方说明见 [Developer ID 证书](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) 和 [自定义公证流程](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)。

## Local builds

These instructions cover the native `Qiiwu.app` target. For a local build, use `python3 scripts/build.py` with Xcode Command Line Tools and Python 3.9 or later. Release checks also use Node.js 22 or later and npm for tests, fixtures and auditing. Run the public build checks above from a clean source tree. The release script checks for MetalKit and rejects WebKit, JavaScriptCore, web pages and JavaScript in the app bundle. Local ad hoc and Apple Development builds are for testing. For distribution outside the Mac App Store, use a Developer ID Application fingerprint and a locally configured notarytool Keychain profile. The distribution command submits the public app to Apple. Only share the ZIP and matching checksum after notarization, stapling and Gatekeeper verification succeed.

Local and public builds use the same two Tripo models, rigged locally. The [build and release checks](../scripts/bundled_pets.py) compare each model’s SHA-256 with its expected value. Before signing, check the files in `Qiiwu.app/Contents/Resources/`.

- The only pet packs should be `Ginger.zip` and `Kingfisher.zip`. Each ZIP contains only `manifest.json` and `pet.glb`. Each manifest specifies the `qiiwu-v1` skin. Compare the files with those in `packs/Ginger/` and `packs/Kingfisher/`.
- The separate `Ginger.png` and `Kingfisher.png` previews each come from `preview.png` in the corresponding folder. Check the menu cards and the appearance of both pets after selection.
- Keep the lake assets, synthesized effects and [asset credits](../NOTICE.md) with the app. Exclude extra GLBs, six-leg packs, soundtracks, user libraries, reference images and local configuration.

Public builds go to `dist.noindex/`. Tests and signing use `build.noindex/` for intermediate files. Apple Development packages go to `private/development.noindex/`. Keep extra app copies in directories ending in `.noindex` to avoid duplicate Spotlight results.

Add `--include-dmg` to the distribution command to also build a disk image. This signs the DMG and makes a second notarization submission to Apple. It checks the image signature, stapled ticket and Gatekeeper assessment before writing the DMG and its checksum to `dist.noindex/`.
