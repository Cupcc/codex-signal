# 2026-12-05：截图工具抢走键盘焦点，展开的面板被收起

状态：用户复验确认问题消失。修复版在真实实例上用 HapiGo 截图，得到的是展开的面板。

## 现象与复现条件

用户报告：面板展开、键盘焦点在面板上时，用第三方截图工具（HapiGo，直接出图、不需要拖选）截图，得到的图是收起态。面板没有焦点时截图正常。

## 已证实的原因

面板把“失去键盘焦点”（`NSWindow.didResignKeyNotification`）当作收起信号。截图工具的浮层窗口会抢走键盘焦点，但不激活应用、也不产生鼠标按下，于是只有这一条入口触发，面板在截图完成前就收起了。

## 证据

真实实例的只读外部观察（记录面板尺寸、前台应用、应用激活事件、系统截图界面状态）：

```text
13:14:22.853 PANEL 349x33 → 展开动画开始
13:14:23.146 PANEL 404x531
13:14:23.537 PANEL 366x180 → 开始收起
13:14:23.705 PANEL 349x33
```

整个过程前台应用未变、没有应用被激活、系统截图界面没有运行。

应用内临时埋点（取证后已删除）。面板持有焦点时，另一个进程弹出不激活应用的浮层并抢走键盘焦点：

```text
13:27:30.287 resignKey keyWindow=nil contains=false
13:27:30.287 collapse source=resignKey key=false appActive=false front=com.apple.finder
```

同一过程中没有 `otherApp`、没有 `globalMouseDown`、没有 `appResignActive`。面板没有焦点时，同一工具截图不产生任何收起入口。

## 排查经过与无效尝试

| 阶段 | 观察或尝试 | 结论与处理 |
| --- | --- | --- |
| 排除渲染陈旧 | 用 `screencapture -l`、`-R` 截展开的面板 | 图像是完整展开态，不是内容陈旧 |
| 排除系统截图的鼠标按下 | `screencapture -i` 配合 HID 级拖拽 | 截图期间鼠标按下不会到达全局监听 |
| 合成按键触发系统截图 | 用 System Events 发送 ⌘⇧4 | 触发不了系统快捷键，改用模拟浮层 |
| 触发真实工具 | 需要面板持有焦点，而用户自己的操作会随时收起面板 | 多次复现失败，最终用模拟浮层取得决定性证据 |

## 最终保留的实现

[IslandPanel.swift](../../Sources/SignalApp/IslandPanel.swift) 不再订阅 `NSWindow.didResignKeyNotification` 作为收起入口。点击别处（全局鼠标监听）、切换应用（`NSWorkspace.didActivateApplicationNotification`）、应用失活（`NSApplication.didResignActiveNotification`）、Escape、收起按钮和菜单栏切换仍然收起面板。

## 回归检查及其证据

`IslandPanelTests.focusStolenWithoutAppSwitchKeepsPanelExpanded`：向面板投递失焦通知，断言面板保持展开。

```text
修复前：失败，expanded → false
修复后：通过
```

完整 `IslandPanelTests` 套件通过（9 个测试，含 45 组参数化用例）。

实机：修复版演示实例持有焦点时被另一个进程抢走焦点，面板保持 404×367；修复前同样的操作记录到 `collapse source=resignKey` 并收起。

## 验证范围

已验证：失焦不再收起面板；切换应用、应用失活、收起按钮、菜单栏切换、提醒预览仍然收起；构建、签名与启动正常；用户用同一工具在修复版真实实例上复验通过。

未验证：需要拖选区域的第三方截图工具（其鼠标按下仍会触发收起）；系统截图界面（⌘⇧4、⌘⇧5）下工具浮层是否同样抢焦点；其他显示器、全屏空间与不同 macOS 版本。

## 发布验证记录（0.8.3 / Build 15）

回归、发布包构建与启动都在 Mac mini 上完成（macOS 27.2.1，Command Line Tools 27.2，使用 26.5 SDK），源码来自最终提交 `d22d065` 的 `git archive`。开发机没有启动发布包。

选择范围：按 `docs/RELEASING.md` 中“窗口、浮层或布局”一行，只运行 `IslandPanelTests` 与 `IslandLayoutTests`，没有运行全量 `./script/test.sh`。

| 项目 | 结果 |
| --- | --- |
| 回归测试 | 20 个测试、2 个套件通过 |
| 发布构建 | `script/release.sh` 产出 DMG（4459295 B）、ZIP（4222557 B）与 `SHA256SUMS.txt` |
| 架构 | `lipo -archs` 为 `arm64` |
| 签名 | `codesign --verify --deep --strict` 通过（ad-hoc 签名，未公证） |
| 版本 | 0.8.3 / Build 15 |
| ZIP 启动 | 解压后签名校验通过；用隔离数据目录加 `--demo` 启动成功，面板窗口为 404×367 |
| DMG | 挂载后含 `Applications → /Applications` 符号链接，签名校验通过，与 ZIP 内的应用内容一致 |
| 上传 | tag `v0.8.3` 与 GitHub Release 已发布，三个附件的 SHA-256 与 `SHA256SUMS.txt` 一致 |

未验证项：全量测试套件；Intel 或 universal 架构；Apple 公证与首次启动的 Gatekeeper 提示；从 0.8.2 通过应用内检查更新升级的路径。
