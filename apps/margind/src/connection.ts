import { type ClientFrame, PROTOCOL, ServerFrame } from '@margin/protocol';
import * as v from 'valibot';

export type ConnectionState = 'connecting' | 'online' | 'offline';

export type ConnectionHandlers = {
  // Called before each attempt; false means don't connect (e.g. the app needs an update).
  beforeConnect(): Promise<boolean>;
  onState(state: ConnectionState): void;
  onFrame(frame: ServerFrame): void;
  // The server ended this session (signed out elsewhere or account deleted).
  // `elsewhere`: the account signed in on another Mac.
  onSessionEnded(elsewhere: boolean): void;
};

export type ConnectionOptions = {
  // A handshake that never finishes is given up after this and tried again. After a wake
  // from sleep one was seen waiting forever for the server's answer, with every message
  // sent meanwhile left in the outbox.
  openTimeoutMs?: number;
  // An open connection pings the server this often, and is given up when nothing at all has
  // come from the server for deadMs: across sleep or a network change the server can drop
  // it without this end ever hearing, and sends keep succeeding into nowhere.
  pingMs?: number;
  deadMs?: number;
  // How often the connection is looked at. A wall-clock jump of more than wakeGapMs between
  // two looks means the Mac slept: whatever was open or pending then starts again at once.
  tickMs?: number;
  wakeGapMs?: number;
  // Tests: a clock that can jump, as the wall clock does across sleep.
  now?: () => number;
};

// One authenticated WebSocket to the server, reconnecting with backoff (1 s up to 30 s).
export class Connection {
  private ws?: WebSocket;
  private open = false;
  private stopped = false;
  private backoff = 1000;
  private retry?: Timer;
  private opening?: Timer;
  private watch?: Timer;
  private attempt = 0;
  private lastHeard = 0;
  private lastPing = 0;
  private lastTick = 0;
  private clock: () => number;

  constructor(
    private server: string,
    private token: string,
    private handlers: ConnectionHandlers,
    private options: ConnectionOptions = {},
  ) {
    this.clock = options.now ?? Date.now;
  }

  get connected() {
    return this.open;
  }

  async start() {
    if (this.stopped) return;
    this.watch ??= this.startWatch();
    const attempt = ++this.attempt;
    this.handlers.onState('connecting');
    if (!(await this.handlers.beforeConnect().catch(() => true)) || this.stopped) return;
    // Started again while waiting (a wake): that attempt goes on, not this one.
    if (attempt !== this.attempt) return;
    clearTimeout(this.retry);
    clearTimeout(this.opening);
    const ws = new WebSocket(`${this.server.replace(/^http/, 'ws')}/ws?protocol=${PROTOCOL}`, {
      headers: { authorization: `Bearer ${this.token}` },
    } as unknown as string[]);
    this.ws = ws;
    let ended = false;
    const reconnect = () => {
      if (ended) return;
      ended = true;
      clearTimeout(opening);
      if (this.ws !== ws || this.stopped) return;
      this.open = false;
      this.handlers.onState('offline');
      this.retry = setTimeout(() => void this.start(), this.backoff);
      this.backoff = Math.min(this.backoff * 2, 30_000);
    };
    const opening = setTimeout(() => {
      reconnect();
      ws.close();
    }, this.options.openTimeoutMs ?? 15_000);
    this.opening = opening;
    ws.onopen = () => {
      // Too late: this attempt was already given up.
      if (ended || this.ws !== ws || this.stopped) return ws.close();
      clearTimeout(opening);
      this.open = true;
      this.backoff = 1000;
      this.lastHeard = this.lastPing = this.clock();
      this.handlers.onState('online');
    };
    ws.onmessage = (event) => {
      if (this.ws !== ws) return;
      this.lastHeard = this.clock();
      let input: unknown;
      try {
        input = JSON.parse(String(event.data));
      } catch {
        return;
      }
      const parsed = v.safeParse(ServerFrame, input);
      if (parsed.success && parsed.output.t !== 'pong') this.handlers.onFrame(parsed.output);
    };
    ws.onclose = (event) => {
      if (this.ws !== ws || this.stopped) return;
      this.open = false;
      if (event.code === 4001 || event.code === 4002 || event.code === 4003) {
        clearTimeout(opening);
        this.stopped = true;
        clearInterval(this.watch);
        this.handlers.onSessionEnded(event.code === 4003);
        return;
      }
      reconnect();
    };
    ws.onerror = () => {};
  }

  private startWatch() {
    const deadMs = this.options.deadMs ?? 45_000;
    const pingMs = this.options.pingMs ?? 15_000;
    const wakeGapMs = this.options.wakeGapMs ?? 15_000;
    this.lastTick = this.clock();
    return setInterval(() => {
      const now = this.clock();
      const gap = now - this.lastTick;
      this.lastTick = now;
      if (gap > wakeGapMs) return this.restart();
      if (!this.open) return;
      if (now - this.lastHeard > deadMs) return this.restart();
      if (now - this.lastPing >= pingMs) {
        this.lastPing = now;
        this.send({ t: 'ping' });
      }
    }, this.options.tickMs ?? 5000);
  }

  // Drops the socket (and any attempt or wait in progress) and connects again now.
  private restart() {
    if (this.stopped) return;
    const ws = this.ws;
    this.ws = undefined;
    this.open = false;
    this.backoff = 1000;
    clearTimeout(this.retry);
    clearTimeout(this.opening);
    ws?.close();
    void this.start();
  }

  send(frame: ClientFrame) {
    if (!this.open || !this.ws) return false;
    this.ws.send(JSON.stringify(frame));
    return true;
  }

  stop() {
    this.stopped = true;
    clearInterval(this.watch);
    clearTimeout(this.retry);
    clearTimeout(this.opening);
    this.ws?.close();
    this.open = false;
  }
}
