# 会话一直显示运行中：收不到 Stop 的会话

2026-12-03 在 macOS 26.6、Codex Signal 0.8.2、Codex CLI 0.173.0 上取证。列表中有 40 多条会话长期显示运行中，实际早已结束。原因是 Codex 不向这些会话发送用户级 Stop Hook，而应用的 5 秒状态核对只覆盖共享服务会话。修复提交为 `1c8ba8d`（后台记忆整理），以及其后隐藏子代理、按进程判断退出的提交。

## 现象

折叠区的运行数量一直偏高。卡住的会话集中在三类：项目名为 `memories_v2` 的会话，标题为 “Review the code changes against the base branch…” 的会话，以及少数中途被结束的 `codex exec`。

## 排查步骤

### 1. 先按会话类型统计，再追单条事件

逐条追事件很慢。先列出未结束、未关闭的记录：

```sh
cd ~/Library/Application\ Support/Codex\ Signal
jq -r '.records[] | .session | select(.dismissedAt == null and (.phase | IN("completed","failed","stopped") | not))
  | [.source, .phase, .project, (.updatedAt | todate), .sessionId] | @tsv' state.json | sort -k4
```

再把记录与 Codex 线程库对上，按 `threads.source` 和 `originator` 统计。线程库只读打开，只取来源字段：

```sh
python3 - <<'EOF'
import collections, json, os, sqlite3
state = json.load(open(os.path.expanduser("~/Library/Application Support/Codex Signal/state.json")))
db = sqlite3.connect("file:" + os.path.expanduser("~/.codex/state_5.sqlite") + "?mode=ro", uri=True)
tally = collections.Counter()
for record in state["records"].values():
    session = record["session"]
    if session["source"] == "claude":
        continue
    row = db.execute("SELECT source, originator FROM threads WHERE id = ?", (session["sessionId"],)).fetchone()
    kind = "/".join(row) if row else "not-in-db:" + session["project"]
    tally[(kind, session["phase"] in ("completed", "failed", "stopped"))] += 1
for (kind, ended), count in sorted(tally.items()):
    print(kind, "ended" if ended else "open", count)
EOF
```

某一类会话全部或大半停在运行中，说明这类会话没有发出结束 Hook，不是状态模型的问题。本次结果：交互 CLI 与桌面端全部正常结束；`memories_v2` 17 条中 16 条运行中，且不在线程库中；`exec` 64 条中 35 条运行中，其中 30 条是内置代码审查。

### 2. 确认结束 Hook 是否到达

查看生命周期日志。它保留约一周，记录每个生命周期 Hook 及跳过原因：

```sh
rg '<session-id>' ~/Library/Application\ Support/Codex\ Signal/diagnostics/lifecycle*.jsonl
```

只有 `UserPromptSubmit`、没有 `Stop` 或 `Interrupt` 时，问题在 Codex 一侧。逐条诊断（`diagnostics/*.json`）只保留约 20 分钟，不要依赖它回查。

没有生命周期日志的旧版本，可以用 `state.json` 的 `eventOrder` 核对。它保留最近 4096 个 `记录ID\0eventId`，`eventId` 是 `[source, sessionId, turnId, kind, requestId]` 的 SHA-256，算法见 `scripts/signal_bridge.py` 的 `digest`。

### 3. 对照 Codex 源码确认原因

按已安装的版本检出源码，例如 `rust-v0.173.0`。在 `codex-rs/core/src/hook_runtime.rs` 的 `run_turn_stop_hooks` 中可以看到：

- `SessionSource::Internal(MemoryConsolidation)` 走 `StopHookTarget::MemoryConsolidation`，`codex-rs/hooks/src/engine/mod.rs` 的 `runs_for_memory_consolidation` 排除了用户和项目来源的 Hook。后台记忆整理能收到开始和工具 Hook，收不到我们的 Stop。
- `SessionSource::SubAgent(ThreadSpawn)` 只发 `SubagentStop`，其他 `SubAgent(_)`（含代码审查）直接返回，不发任何结束 Hook。审查任务本身（`core/src/tasks/review.rs`）也不运行 Stop。

`core/src/session/session.rs` 注明 `session_id` 等于根线程 ID：子代理继承根会话的 `session_id`，Hook 却带着子代理自己的 `turn_id` 和 `transcript_path`。所以这些事件挂在父会话名下，状态停在子代理的轮次上。

### 4. 用本机数据验证判定规则

确定规则前，先用真实记录检验，避免误伤正常会话。每个记录文件第一行的 `session_meta` 同时含线程 ID 和 `session_id`：

```sh
cd ~/.codex/sessions && fd -e jsonl --changed-within 30d . | while read -r f; do head -1 "$f"; done \
  | jq -r 'select(.type == "session_meta") | .payload | [.id, (.session_id // .id), ((.source | tostring) | test("subagent"))] | @tsv' \
  | awk -F'\t' '{print ($3 == "true" ? "subagent" : "root") "/" ($1 == $2 ? "same" : "diff")}' | sort | uniq -c
```

本次结果为 201 个根会话全部 `same`，140 个子代理全部 `diff`。

## 修复

- 桥接跳过三类 Hook：会话目录为 `CODEX_HOME/memories` 或 `memories_v<N>`；带 `agent_id`；`transcript_path` 中的线程 ID 与 `session_id` 不同。跳过时不写事件、关联数据和逐条诊断，只在生命周期日志中记录原因。[桥接](../../scripts/signal_bridge.py)
- 应用加载状态时移除旧版桥接留下的后台记忆整理记录，接收时也拦截。旧的子代理记录无法从事件中识别，只能手动关闭或等待保留期清理。[应用模型](../../Sources/SignalApp/AppModel.swift)
- CLI 与 Claude Code 事件携带代理进程 PID。应用每 5 秒检查一次：进程已退出，或该 PID 已被 Hook 之后启动的进程复用，就把本轮记为已停止并隐藏，不播报。[进程判断](../../Sources/SignalCore/AgentProcess.swift)
- 新增 `diagnostics/lifecycle.jsonl`，两份各 1 MiB 轮换，约保留一周。

## 验证范围

- 桥接、配置器和关联测试 82 项通过。会话存储、来源、消息接收、状态核对和应用模型等 7 个 Swift 套件 93 项通过。其中包括用真实已退出进程检查 PID 判断。
- 用本机 `state.json` 核对，17 条后台记忆整理记录全部命中目录规则，没有其他记录被误判。
- 在 Mac mini（macOS 27.2.1，只有 Command Line Tools 27.2，使用 26.5 SDK）上复核 `857d4b8`：桥接 40 项、关联 22 项通过；会话存储、请求、状态核对、元数据、来源和消息接收 6 个套件共 72 项通过，含新增的记忆整理和进程退出用例。发布包为 arm64，ZIP 与 DMG 签名完整、内容一致，用 ZIP 中的应用运行 `verify_runtime.py --check-speech`，13 项检查通过。
- 未验证：新桥接在真实 Codex 审查运行中的端到端表现。审查子代理的 `transcript_path` 指向子代理自己的记录文件，这一点依据源码和线程库推断（审查子代理线程 `01a22da2-54e3…` 比父会话晚 1 秒创建），未截获实际 Hook 输入。发布前应在[测试机](../RELEASING.md#测试机)上运行一次 `codex exec review`，确认生命周期日志出现 `codex-subagent`。Mac mini 上的 Codex 尚未登录，这一项仍未运行。
