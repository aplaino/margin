import type { ReporterEvent, Tool, TurnState, Work } from '@margin/protocol';

export type LocalSession = {
  tool: Tool;
  sessionId: string;
  model?: string;
  cwd?: string;
  pid?: number;
  // Where the current turn is, what it's doing (only while working) and its subagents.
  state?: TurnState;
  work?: Work;
  agents?: number;
  // The main turn has stopped; subagents in the background may still be running.
  done?: boolean;
  startedAt: number;
  lastEventAt: number;
  // Which session reported most recently, even within the same millisecond.
  order: number;
};

// Tools whose process outlives your use of them (Codex's app-server, OpenCode's server,
// a shell) end after a quiet spell. Claude Code ends when its process exits, or after an
// hour without events if its process couldn't be found. A local model server counts only
// while it's answering requests.
const QUIET_MS: Record<Tool, number> = {
  'claude-code': 60 * 60_000,
  codex: 15 * 60_000,
  opencode: 15 * 60_000,
  'gemini-cli': 15 * 60_000,
  'qwen-code': 15 * 60_000,
  factory: 15 * 60_000,
  codebuddy: 15 * 60_000,
  qoder: 15 * 60_000,
  'kimi-code': 15 * 60_000,
  cursor: 15 * 60_000,
  ollama: 10 * 60_000,
  'lm-studio': 10 * 60_000,
  shell: 10 * 60_000,
};

// What friends see when several are active: a coding tool, then a local model, then a shell.
const RANK: Partial<Record<Tool, number>> = { shell: 0, ollama: 1, 'lm-studio': 1 };

const alive = (pid: number) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return (e as NodeJS.ErrnoException).code === 'EPERM';
  }
};

// Claude Code runs subagents in the background: its turn can stop while they work on, and
// they report tool calls and their own stop afterwards. The session counts as working until
// the last one ends.
function turn(
  event: ReporterEvent,
  existing?: LocalSession,
): Pick<LocalSession, 'state' | 'work' | 'agents' | 'done'> {
  const agents = existing?.agents ?? 0;
  const done = existing?.done;
  switch (event.event) {
    case 'start':
      return { agents: 0 };
    case 'prompt':
      return { state: 'working', agents, done: false };
    case 'tool':
      return { state: 'working', work: event.work, agents, done };
    case 'tool-done':
      return { state: 'working', work: existing?.work, agents, done };
    case 'approval':
      return { state: 'approval', work: existing?.work, agents, done };
    case 'agent-start':
      return { state: 'working', work: existing?.work, agents: agents + 1, done };
    case 'agent-stop':
      if (agents <= 1 && done) return { state: 'waiting', agents: 0, done };
      return {
        state: existing?.state,
        work: existing?.work,
        agents: Math.max(0, agents - 1),
        done,
      };
    case 'stop':
      return agents > 0
        ? { state: 'working', agents, done: true }
        : { state: 'waiting', agents: 0, done: true };
    default:
      return { state: existing?.state, work: existing?.work, agents, done };
  }
}

export class Sessions {
  private sessions = new Map<string, LocalSession>();
  private events = 0;

  constructor(private isAlive: (pid: number) => boolean = alive) {}

  list() {
    return [...this.sessions.values()];
  }

  // True when this is a session not seen before.
  onEvent(event: ReporterEvent, now = Date.now()) {
    const key = `${event.tool}:${event.sessionId}`;
    if (event.event === 'end') {
      this.sessions.delete(key);
      return false;
    }
    const existing = this.sessions.get(key);
    // Only what you do (a new session, a prompt) brings a session to the front; tool calls
    // in a background session shouldn't take over what friends see.
    const yours = event.event === 'start' || event.event === 'prompt' || !existing;
    this.sessions.set(key, {
      tool: event.tool,
      sessionId: event.sessionId,
      model: event.model ?? existing?.model,
      cwd: event.cwd ?? existing?.cwd,
      pid: event.pid ?? existing?.pid,
      ...turn(event, existing),
      startedAt: existing?.startedAt ?? now,
      lastEventAt: now,
      order: yours ? ++this.events : (existing?.order ?? 0),
    });
    return !existing;
  }

  // Drops sessions whose tool exited or went quiet. Returns true if any ended.
  expire(now = Date.now()) {
    let changed = false;
    for (const [key, s] of this.sessions) {
      const exited = s.tool === 'claude-code' && s.pid !== undefined && !this.isAlive(s.pid);
      if (exited || now - s.lastEventAt > QUIET_MS[s.tool]) {
        this.sessions.delete(key);
        changed = true;
      }
    }
    return changed;
  }

  // In the order friends see them: a coding tool waiting for your approval first (that's
  // when a friend's nudge helps most), then by rank, then the most recently prompted.
  ordered(): LocalSession[] {
    const rank = (s: LocalSession) =>
      (RANK[s.tool] ?? 2) + (s.state === 'approval' && RANK[s.tool] === undefined ? 1 : 0);
    return this.list().toSorted((a, b) => rank(b) - rank(a) || b.order - a.order);
  }

  current(): LocalSession | undefined {
    return this.ordered()[0];
  }
}
