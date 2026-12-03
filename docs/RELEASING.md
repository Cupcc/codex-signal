# 发布 Codex Signal

## 版本

- `VERSION`：三段式版本号，如 `0.1.0`，写入 `CFBundleShortVersionString`。
- `BUILD_NUMBER`：递增正整数，如 `1`，写入 `CFBundleVersion`。
- Git 标签：`v` 加 `VERSION`，如 `v0.1.0`。
- 发布资产：`CodexSignal-<VERSION>-arm64.dmg`、同名 ZIP 和 `SHA256SUMS.txt`。仅支持 Apple Silicon，不发布 x86_64。

每次发布前更新版本文件、README 版本入口与 CHANGELOG，并提交所有源码及发布脚本变更。即使只修复同一版本的构建，也应递增 Build；已发布的版本使用新版本号和标签。

## 构建和验证

### 测试机

回归测试、发布包检查和启动、打包运行回归，优先在 Mac mini 真机上运行（`ssh mini`）。连不上 Mac mini 时，改用 tart 虚拟机。开发机上运行着日常使用的 Codex Signal 和 Agent 配置，不要在上面启动发布包。

- Mac mini：缺少的开发环境直接下载安装。将待测提交导出到临时目录，在该目录中构建和测试，完成后删除。

  ```sh
  git archive HEAD | ssh mini 'd=$(mktemp -d) && tar -xf - -C "$d" && echo "$d"'
  ```

  `ssh mini '<命令>'` 不加载登录配置，PATH 中没有 Homebrew。Homebrew 安装的工具用完整路径，或用 `zsh -lc '<命令>'` 包一层。

  构建和 Swift 测试需要完整 Xcode。只有 Command Line Tools 时，27.2 SDK 缺少 SwiftUI 宏插件，Swift 测试也找不到 `TestingMacros`。从 App Store 安装 Xcode 需要输入 sudo 密码：

  ```sh
  ssh -t mini '/opt/homebrew/bin/mas get 497799835 && sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept'
  ```

  Xcode 装好前，构建时设置 `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`；Swift 测试按 `script/test.sh` 的参数直接运行 `swift test`，并加上 `--build-system native`。
- tart：`tart clone tahoe-base <名称>`，在克隆中测试，完成后删除克隆，保留 `tahoe-base`。

验证记录写明测试机和 macOS 版本。

### 回归测试

发布前默认执行最小回归测试。先检查本次发布相对上一发布标签的差异，再选择改动及直接受影响行为的测试。只改文档或版本号时，跳过功能测试；版本号变更仍检查最终包的版本信息。

Swift 可按套件或用例筛选，筛选模式只运行匹配的 Swift 测试，不运行 Python 测试。没有匹配用例时脚本失败。示例：

```sh
./script/test.sh --filter 'AppModelTests|SessionNavigatorTests'
./script/test.sh --filter 'AppModelTests/openingAndFilteringSelectNewestAtBottom'
```

按实际影响范围选择以下测试；同一行中的套件也可继续缩小到相关用例：

| 改动范围 | 回归入口 |
| --- | --- |
| 会话状态、请求、持久化或来源 | 对应的 `SessionStoreTests`、`PendingRequestTests`、`RuntimeStatusTests`、`SessionMetadataTests`、`SessionSourceTests`；跨到提醒时加相关 `AppModelTests` 或 `MessageIntakeTests` 用例 |
| 列表、筛选、导航或提醒 | 对应的 `AppModelTests`、`SessionNavigatorTests`、`IslandNoticeTests`、`MessageIntakeTests` 用例 |
| 窗口、浮层或布局 | `IslandPanelTests`、`IslandLayoutTests` 的相关用例；过程检查见 [排查手册](playbooks/README.md) |
| 角色素材（蓝色伙伴与小螃蟹）、动画或语音 | 对应的 `MascotAnimationTests`、`VoicePolicyTests` 用例；角色按来源或汇总状态选择时加 `IslandNoticeTests`。重新生成素材后运行 `./scripts/export_mascot_gifs.sh`，它会校验两个角色的图层覆盖与 GIF |
| Hooks 配置、桥接或请求关联 | `python3 scripts/test_configure_hooks.py`、`python3 scripts/test_bridge.py`、`python3 scripts/test_correlation.py` 中受影响的测试文件；接入生命周期变更加相关 `CodexConnectionTests` 用例 |
| Claude Code 接入、映射、导航或语音 | `python3 scripts/test_configure_hooks.py -k Claude`、`python3 scripts/test_bridge.py -k claude`；Swift 用 `./script/test.sh --filter 'claude'` 运行 Claude Code 相关用例，共用逻辑变更时再加上面对应行 |
| 自动更新 | 相关 `UpdateTests` 用例；安装器变更运行 `python3 scripts/test_update_installer.py` |

仅在用户明确要求，或跨模块改动无法确定影响范围时运行全量 `./script/test.sh`，并说明原因。记录本次选择的测试、结果和未验证项。

### 最终发布包

回归通过后构建最终发布包。`release.sh` 只构建和打包，不自动运行测试：

```sh
./script/release.sh
lipo -archs dist/CodexSignal.app/Contents/MacOS/CodexSignal
codesign --verify --deep --strict dist/CodexSignal.app
```

发布脚本需要 macOS 工具链，只构建 arm64；`lipo -archs` 必须只输出 `arm64`，否则脚本停止。

另需将 ZIP 解压到临时目录验证其签名和启动，并挂载 DMG 检查应用和“应用程序”快捷方式。对外发布的文件必须来自最终提交中的源码。

启动最终包，确认设置中的版本及构建号。图标、资源或“关于”变更时，再检查对应图标、信息与第三方许可入口。事件接收、提醒、语音或启动恢复变更时，运行隔离的打包运行回归：

```sh
python3 scripts/verify_runtime.py --check-speech
```

## 上传 GitHub Release

确认 `main` 工作区干净、检查通过后：

```sh
git push origin main
git tag -a "v$(cat VERSION)" -m "Codex Signal $(cat VERSION)"
git push origin "v$(cat VERSION)"
gh release create "v$(cat VERSION)" \
  dist/releases/"CodexSignal-$(cat VERSION)-arm64.dmg" \
  dist/releases/"CodexSignal-$(cat VERSION)-arm64.zip" \
  dist/releases/SHA256SUMS.txt \
  --verify-tag --title "Codex Signal $(cat VERSION)" \
  --notes-file docs/releases/"v$(cat VERSION).md"
```

发布前创建对应的 `docs/releases/v<版本>.md`。首版发布说明已包含安装、接入与签名状态。

## 签名状态

当前脚本使用 `codesign --sign -` 进行 ad-hoc 签名，验证包内文件完整性。没有 Developer ID 签名或 Apple 公证。DMG 和 ZIP 同样没有 Developer ID 签名。

未来使用 Developer ID 发布时，需在打包前配置适用的 hardened runtime 和 Apple Events 权限，完成 Developer ID 签名、`notarytool` 公证与 stapling，并再次验证最终下载包。不要将签名证书、私钥或公证凭据提交到仓库。
