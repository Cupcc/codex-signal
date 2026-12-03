import Darwin

/// The terminal agent process (Codex CLI or Claude Code) that reported a session's turn.
public struct AgentProcess: Codable, Sendable, Equatable {
    public var pid: Int32
    /// When a hook reported this process. The agent was alive then, so it had started.
    public var observedAt: Double

    public init(pid: Int32, observedAt: Double) {
        self.pid = pid
        self.observedAt = observedAt
    }

    init?(_ event: SignalEvent) {
        guard let pid = event.agentPID else { return nil }
        self.init(pid: pid, observedAt: event.occurredAt)
    }

    /// PIDs are reused, so only a process that had started by the observed hook is this agent.
    /// An unreadable process table is no evidence that the agent exited.
    public var isRunning: Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0 else { return true }
        guard size > 0, info.kp_proc.p_stat != CChar(SZOMB) else { return false }
        let start = info.kp_proc.p_un.__p_starttime
        return Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000 <= observedAt + 1
    }
}
