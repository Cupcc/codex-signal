# UI设计规范

### 文案减法：让状态和控件承担说明，帮助按需出现

页面自解释；只有用户无法从界面推断时提供帮助，并按需披露。

`控件名称 → 当前状态 → 操作结果`

设计原则：

1. Self-explanatory UI: 自解释界面
2. Progressive disclosure: 渐进式披露
3. Recognition over recall: 让用户识别，而不是记忆规则
4. Aesthetic and minimalist design: 审美且极简的界面
5. Content design / UX writing: 内容即交互的一部分

参考范例

- Apple HIG 要求“清晰、直接、简洁”，并明确说：如果需要大量文字解释一个控件，应重新简化界面；帮助提示也应短而按需出现。Apple Design Principles、Offering Help
- Material 的 Tooltip 要求短、临时、不要重复界面上已经可见的文字。Material Tooltips
- GitHub Primer 建议控件标签尽量简洁，只有需要额外上下文时才添加 caption。Primer Forms
- Microsoft 建议谨慎使用补充说明，把只对部分用户有用的信息放进 InfoTip，并且不要重复主界面已经表达的内容。Visual Studio UI Text
- Atlassian 也强调清晰、简洁；频繁出现的成功提示应更短，并避免重复标题内容。Atlassian Success Messages

视觉简化不等于隐藏语义，应该保留文字的情况：

- 有用户无法推断的权限、范围、风险或不可逆后果；
- 错误、失败和恢复方式；
- 新概念、陌生术语或不明显的控件；
- 空状态需要告诉用户下一步；
- 键盘焦点、无障碍名称和状态信息，仍须通过可访问的控件语义与辅助技术可获得。

# 产品参考项目

- https://github.com/wxtsky/CodeIsland
- https://github.com/Louis-CFM/coucou
- https://github.com/sk-ruban/notchi

# 排查手册

会话一直显示运行中、状态不更新或提醒缺失时，先阅读 [会话状态卡住案例](docs/playbooks/2026-12-03-stale-running-sessions.md)：先按会话类型统计，再追单条事件。

处理窗口跳位、失焦、浮层关闭或动画中途异常时，先阅读 [排查手册](docs/playbooks/README.md) 和 [设置失焦后折叠跳位案例](docs/playbooks/2026-11-10-popover-collapse.md)，按其中的复现、取证和过程验证步骤定位原因。

# 发布验证

每次发布默认执行最小回归测试：覆盖本次改动及直接受影响的行为，再检查最终发布包的构建、签名和启动。按 [发布指南](docs/RELEASING.md) 选择测试，Swift 使用 `./script/test.sh --filter '<测试套件或用例正则>'`，Python 只运行相关测试文件。仅在用户明确要求，或跨模块改动无法确定影响范围时运行全量 `./script/test.sh`，并说明原因。验证记录写明选择范围、结果及未验证项。
