import { afterAll, beforeAll, describe, expect, spyOn, test } from 'bun:test';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { connect, type Socket } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import {
  BIG_NUDGE,
  DEFAULT_SETTINGS,
  type Friend,
  NUDGE,
  type Push,
  Request,
} from '@margin/protocol';
import { SQL } from 'bun';
import * as v from 'valibot';
import { createApp } from '../../api/src/app';
import { migrate } from '../../api/src/db';
import { type Daemon, startDaemon } from '../src/daemon';
import { type KeyProvider, memoryKeys } from '../src/keychain';
import { onLines, write } from '../src/net';
import { paths } from '../src/paths';

// Two users, each with their own margind and encrypted store, talking through a real
// server on this machine. Everything either one's app is told is recorded, so the test
// can check that nothing private ever reached the other side.

let root: string;
let server: ReturnType<typeof Bun.serve>;
let sql: SQL;
let app: ReturnType<typeof createApp>;
const keys: KeyProvider = memoryKeys();

beforeAll(async () => {
  root = mkdtempSync(join(tmpdir(), 'margin-e2e-'));
  sql = new SQL('sqlite://:memory:');
  await migrate(sql);
  app = createApp(sql, { devAuth: true });
  server = Bun.serve({
    port: 0,
    hostname: '127.0.0.1',
    fetch: app.fetch,
    websocket: app.websocket,
  });
});
afterAll(async () => {
  server.stop(true);
  await app.drain();
  await sql.close();
  rmSync(root, { recursive: true, force: true });
});

const publicRepos = new Set(['maya/tidepool-ui']);

function project(user: string, name: string, origin: string) {
  const dir = join(root, user, 'home', 'code', name);
  mkdirSync(join(dir, '.git'), { recursive: true });
  writeFileSync(
    join(dir, '.git', 'config'),
    `[remote "origin"]\n\turl = https://github.com/${origin}.git\n`,
  );
  return dir;
}

function claudeTranscript(user: string, outputTokens: number) {
  const dir = join(root, user, 'home', '.claude', 'projects', 'p');
  mkdirSync(dir, { recursive: true });
  const line = {
    type: 'assistant',
    message: { id: `msg_${user}`, usage: { output_tokens: outputTokens } },
  };
  writeFileSync(join(dir, 's.jsonl'), `${JSON.stringify(line)}\n`);
}

type User = Awaited<ReturnType<typeof startUser>>;

// `data` is the data folder: another one is another Mac.
async function startUser(handle: string, data = 'data') {
  const home = join(root, handle, 'home');
  mkdirSync(join(home, '.claude'), { recursive: true });
  const where = paths(join(root, handle, data));
  const daemon: Daemon = await startDaemon({
    paths: where,
    keys,
    server: server.url.href.replace(/\/$/, ''),
    devHandle: handle,
    tools: { home, dataHome: where.home, socket: where.socket, self: ['/usr/bin/true'] },
    tokenSources: {
      claudeProjects: join(home, '.claude', 'projects'),
      codexSessions: [],
      opencodeDb: join(home, 'none.db'),
    },
    fetchRepo: async (repo) => (publicRepos.has(repo) ? { private: false, full_name: repo } : null),
    idle: async () => 0,
    isAlive: () => true,
    heartbeatMs: 300,
    tokenScanMs: 300,
    burstMs: 50,
  });
  const app = await connectApp(where.socket);
  return { handle, daemon, app, where };
}

// Stands in for Margin.app: subscribes, records every push, sends requests.
async function connectApp(path: string) {
  const socket: Socket = connect(path);
  await new Promise((resolve) => socket.once('connect', resolve));
  const seen: Push[] = [];
  const waiters: { match: (p: Push) => boolean; resolve: (p: Push) => void }[] = [];
  onLines(socket, (value) => {
    const push = value as Push;
    seen.push(push);
    for (const w of waiters.splice(0)) {
      if (w.match(push)) w.resolve(push);
      else waiters.push(w);
    }
  });
  write(socket, { op: 'subscribe' });
  const until = <T extends Push>(match: (p: Push) => boolean, timeoutMs = 5000): Promise<T> => {
    const found = seen.findLast(match);
    if (found) return Promise.resolve(found as T);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('timed out waiting for a push')), timeoutMs);
      waiters.push({
        match,
        resolve: (p) => {
          clearTimeout(timer);
          resolve(p as T);
        },
      });
    });
  };
  return {
    seen,
    until,
    // Waits for the next matching push only (ignores what was already received).
    next: <T extends Push>(match: (p: Push) => boolean, timeoutMs = 5000): Promise<T> =>
      new Promise((resolve, reject) => {
        const timer = setTimeout(
          () => reject(new Error('timed out waiting for a push')),
          timeoutMs,
        );
        waiters.push({
          match,
          resolve: (p) => {
            clearTimeout(timer);
            resolve(p as T);
          },
        });
      }),
    async request(request: Record<string, unknown>) {
      const result = this.next<Extract<Push, { type: 'result' }>>(
        (p) => p.type === 'result' && p.op === request.op,
      );
      write(socket, request);
      const reply = await result;
      if (!reply.ok) throw new Error(reply.error);
      return reply.data;
    },
    // Fire and forget, like a tool's hook.
    notify: (request: Record<string, unknown>) => write(socket, request),
    close: () => socket.destroy(),
  };
}

// The error a request failed with, or "ok".
const failure = (request: Promise<unknown>) =>
  request.then(
    () => 'ok',
    (e: Error) => e.message,
  );
const friendIn = (handle: string, match: (f: Friend) => boolean) => (p: Push) =>
  p.type === 'roster' && p.friends.some((f) => f.handle === handle && match(f));
const friendOf = (p: Push, handle: string) =>
  p.type === 'roster' ? p.friends.find((f) => f.handle === handle) : undefined;

let maya: User;
let leo: User;

describe('two users, two daemons, one server', () => {
  test('both sign in and become friends', async () => {
    claudeTranscript('maya', 48_100);
    maya = await startUser('maya');
    leo = await startUser('leo');
    for (const u of [maya, leo]) {
      await u.app.request({ op: 'login' });
      await u.app.until(
        (p) => p.type === 'self' && p.connection === 'online' && p.handle === u.handle,
      );
    }

    await maya.app.request({ op: 'friend.request', handle: 'leo' });
    // Her own Add tab knows straight away, not only his.
    await maya.app.until((p) => p.type === 'requests' && p.requests.outgoing.includes('leo'));
    await leo.app.until((p) => p.type === 'requests' && p.requests.incoming.includes('maya'));
    await leo.app.request({ op: 'friend.accept', handle: 'maya' });
    await maya.app.until(friendIn('leo', () => true));
    await leo.app.until(friendIn('maya', () => true));
    expect(maya.daemon.store.friend('leo')?.identityKey).toBe(leo.daemon.signal.identityKey());
    expect(leo.daemon.store.friend('maya')?.identityKey).toBe(maya.daemon.signal.identityKey());
  });

  test('a friend sees the tool, model, public repo and token total', async () => {
    maya.app.notify({
      op: 'event',
      event: {
        tool: 'claude-code',
        event: 'start',
        sessionId: 'abc',
        model: 'claude-opus-5-5[1m]',
        cwd: project('maya', 'tidepool-ui', 'maya/tidepool-ui'),
      },
    });
    const roster = await leo.app.until(
      friendIn('maya', (f) => f.presence.activity?.tool === 'claude-code'),
    );
    expect(friendOf(roster, 'maya')?.presence).toMatchObject({
      status: 'online',
      tokens: 48_100,
      activity: {
        tool: 'claude-code',
        model: 'claude-opus-5-5',
        project: { visibility: 'public', repo: 'maya/tidepool-ui' },
      },
      // Her history from before Margin isn't today's, and the session has only just begun.
      stats: { today: 0, week: 0, minutes: 0, days: 1, sessions: 1, promptsToday: 0 },
    });
  });

  test('a prompt in a repo you have hidden is not counted in stats', async () => {
    const total = () => maya.daemon.store.getJson<number>('promptsTotal') ?? 0;
    const start = total();
    await maya.app.request({
      op: 'settings.set',
      settings: { repos: { 'acme/stealth-launch': 'hidden' } },
    });
    const prompt = (sessionId: string, cwd: string) =>
      maya.app.notify({
        op: 'event',
        event: { tool: 'claude-code', event: 'prompt', sessionId, cwd },
      });
    prompt('hidden', project('maya', 'stealth', 'acme/stealth-launch'));
    prompt('abc', project('maya', 'tidepool-ui', 'maya/tidepool-ui'));
    for (let i = 0; i < 40 && total() === start; i++) await Bun.sleep(25);
    await Bun.sleep(150);
    expect(total()).toBe(start + 1);
    await maya.app.request({ op: 'settings.set', settings: { repos: {} } });
    maya.app.notify({
      op: 'event',
      event: { tool: 'claude-code', event: 'end', sessionId: 'hidden' },
    });
  });

  test('a private project shows as "private project" and nothing from it leaks', async () => {
    const secret = project('maya', 'acme-secret-client', 'acme/stealth-launch');
    maya.app.notify({
      op: 'event',
      event: { tool: 'codex', event: 'prompt', sessionId: 'priv', cwd: secret },
    });
    await leo.app.until(friendIn('maya', (f) => f.presence.activity?.tool === 'codex'));
    const roster = await leo.app.until(
      friendIn('maya', (f) => f.presence.activity?.tool === 'codex'),
    );
    expect(friendOf(roster, 'maya')?.presence.activity?.project).toEqual({ visibility: 'private' });
    const everything = JSON.stringify(leo.app.seen).toLowerCase();
    for (const leak of [
      'acme',
      'stealth',
      'secret-client',
      '/code/',
      'priv"',
      root.toLowerCase(),
    ]) {
      expect(everything).not.toContain(leak);
    }
    // Named in Settings, it goes by that name, and still nothing else about it is sent.
    const listed = (await maya.app.request({ op: 'projects' })) as {
      projects: { key: string; label: string; open: boolean }[];
    };
    expect(listed.projects).toContainEqual({
      key: 'acme/stealth-launch',
      label: 'acme/stealth-launch',
      open: true,
    });
    await maya.app.request({
      op: 'settings.set',
      settings: { projectNames: { 'acme/stealth-launch': 'Client app' } },
    });
    await leo.app.until(
      friendIn(
        'maya',
        (f) =>
          f.presence.activity?.project?.visibility === 'private' &&
          f.presence.activity.project.name === 'Client app',
      ),
    );
    expect(JSON.stringify(leo.app.seen).toLowerCase()).not.toContain('stealth');
    await maya.app.request({ op: 'settings.set', settings: { projectNames: {} } });
    maya.app.notify({ op: 'event', event: { tool: 'codex', event: 'end', sessionId: 'priv' } });
  });

  test('a friend follows a turn: working on an edit with subagents, approval, then waiting', async () => {
    const turn = (event: string, extra: Record<string, unknown> = {}) =>
      maya.app.notify({
        op: 'event',
        event: { tool: 'claude-code', event, sessionId: 'abc', ...extra },
      });
    const activity = (match: (a: NonNullable<Friend['presence']['activity']>) => boolean) =>
      leo.app.until(friendIn('maya', (f) => !!f.presence.activity && match(f.presence.activity)));

    turn('prompt');
    turn('tool', { work: 'edit' });
    turn('agent-start');
    turn('agent-start');
    let roster = await activity((a) => a.work === 'edit' && a.agents === 2);
    expect(friendOf(roster, 'maya')?.presence.activity).toMatchObject({
      tool: 'claude-code',
      state: 'working',
      work: 'edit',
      agents: 2,
    });
    turn('approval');
    await activity((a) => a.state === 'approval');
    turn('agent-stop');
    turn('agent-stop');
    turn('stop');
    roster = await activity((a) => a.state === 'waiting');
    expect(friendOf(roster, 'maya')?.presence.activity?.work).toBeUndefined();
    expect(friendOf(roster, 'maya')?.presence.activity?.agents).toBeUndefined();
  });

  test('several projects: the others are listed, a hidden repo is skipped, approval comes first', async () => {
    await maya.app.request({
      op: 'settings.set',
      settings: { repos: { 'acme/stealth-launch': 'hidden' } },
    });
    const prompt = (tool: string, sessionId: string, cwd: string) =>
      maya.app.notify({ op: 'event', event: { tool, event: 'prompt', sessionId, cwd } });
    const tidepool = project('maya', 'tidepool-ui', 'maya/tidepool-ui');
    prompt('codex', 'other', project('maya', 'quill', 'maya/quill'));
    prompt('claude-code', 'abc', tidepool);
    prompt('claude-code', 'stealth', project('maya', 'stealth', 'acme/stealth-launch'));
    // The hidden one is newest, so it would be in front; friends see the next one instead.
    let roster = await leo.app.next(
      friendIn(
        'maya',
        (f) =>
          f.presence.activity?.project?.visibility === 'public' &&
          f.presence.activity.project.repo === 'maya/tidepool-ui' &&
          !!f.presence.others?.some((o) => o.tool === 'codex'),
      ),
    );
    const seen = JSON.stringify(friendOf(roster, 'maya')?.presence).toLowerCase();
    expect(seen).not.toContain('stealth');

    maya.app.notify({
      op: 'event',
      event: { tool: 'codex', event: 'approval', sessionId: 'other' },
    });
    roster = await leo.app.next(
      friendIn(
        'maya',
        (f) => f.presence.activity?.state === 'approval' && f.presence.activity.tool === 'codex',
      ),
    );
    expect(friendOf(roster, 'maya')?.presence.others?.[0]?.tool).toBe('claude-code');
    maya.app.notify({ op: 'event', event: { tool: 'codex', event: 'end', sessionId: 'other' } });
    maya.app.notify({
      op: 'event',
      event: { tool: 'claude-code', event: 'end', sessionId: 'stealth' },
    });
    await maya.app.request({ op: 'settings.set', settings: { repos: {} } });
    prompt('claude-code', 'abc', tidepool);
  });

  test('a friend sees the song you’re playing, until it stops or you switch it off', async () => {
    const song = {
      title: 'Midnight City',
      artist: 'M83',
      app: 'spotify' as const,
      spotify: '6GyFP1nfCDB8lbD2bG0Hq9',
    };
    // Each wait starts before the change, since Leo can hear of it before the request returns.
    const change = async (request: Record<string, unknown>, playing: boolean) => {
      const seen = leo.app.next(friendIn('maya', (f) => !!f.presence.listening === playing));
      await maya.app.request(request);
      return friendOf(await seen, 'maya')?.presence;
    };
    expect((await change({ op: 'listening', listening: song }, true))?.listening).toEqual(song);
    // A title with control characters is refused before it reaches margind.
    expect(
      v.safeParse(Request, { op: 'listening', listening: { title: 'a\u202Eb' } }).success,
    ).toBe(false);
    const off = { share: { ...DEFAULT_SETTINGS.share, listening: false } };
    await change({ op: 'settings.set', settings: off }, false);
    await change({ op: 'settings.set', settings: { share: DEFAULT_SETTINGS.share } }, true);
    expect((await change({ op: 'listening' }, false))?.status).toBe('online');
  });

  test('hiding tokens and going invisible take effect on the other machine', async () => {
    await maya.app.request({
      op: 'settings.set',
      settings: { share: { tool: true, model: true, repo: true, time: true, tokens: false } },
    });
    await leo.app.next(
      friendIn('maya', (f) => f.presence.status === 'online' && f.presence.tokens === undefined),
    );

    await maya.app.request({ op: 'settings.set', settings: { invisible: true } });
    const roster = await leo.app.next(friendIn('maya', (f) => f.presence.status === 'offline'));
    expect(friendOf(roster, 'maya')?.presence.activity).toBeUndefined();

    await maya.app.request({
      op: 'settings.set',
      settings: {
        invisible: false,
        share: { tool: true, model: true, repo: true, time: true, tokens: true },
      },
    });
    await leo.app.next(
      friendIn('maya', (f) => f.presence.status === 'online' && f.presence.tokens === 48_100),
    );
  });

  test('close friends stop seeing activity the moment you go invisible', async () => {
    await maya.app.request({
      op: 'settings.set',
      settings: { audience: 'close', closeFriends: ['leo'] },
    });
    await leo.app.until(friendIn('maya', (f) => f.presence.activity?.tool === 'claude-code'));

    await maya.app.request({ op: 'settings.set', settings: { invisible: true } });
    const roster = await leo.app.next(friendIn('maya', (f) => f.presence.status === 'offline'));
    expect(friendOf(roster, 'maya')?.presence.activity).toBeUndefined();
    // Staying invisible doesn't refresh when Leo last saw her.
    const seen = friendOf(roster, 'maya')?.lastSeenAt ?? 0;
    expect(seen).toBeGreaterThan(0);
    await Bun.sleep(1000);
    const later = await leo.app.next(friendIn('maya', (f) => f.presence.status === 'offline'));
    expect(friendOf(later, 'maya')?.lastSeenAt).toBe(seen);

    await maya.app.request({
      op: 'settings.set',
      settings: { invisible: false, audience: 'everyone', closeFriends: [] },
    });
    await leo.app.until(friendIn('maya', (f) => f.presence.status === 'online'));
  });

  test('end-to-end encrypted chat both ways, with unread counts', async () => {
    const sent = (await maya.app.request({
      op: 'send',
      to: 'leo',
      text: 'shipped the new parser!',
    })) as {
      id: string;
    };
    const received = await leo.app.until(
      (p) => p.type === 'message' && p.message.direction === 'in' && p.message.id === sent.id,
    );
    expect(received.type === 'message' && received.message.text).toBe('shipped the new parser!');
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'sent',
    );
    await leo.app.until(friendIn('maya', (f) => f.unread === 1));

    // The server only ever held ciphertext.
    const queued = await sql`SELECT ciphertext FROM queued_messages`;
    expect(JSON.stringify(queued)).not.toContain('parser');

    await leo.app.request({ op: 'read', handle: 'maya' });
    await leo.app.until(friendIn('maya', (f) => f.unread === 0));
    await leo.app.request({
      op: 'send',
      to: 'maya',
      text: 'nice, how fast is it now?\nbenchmarks?',
    });
    await maya.app.until(
      (p) => p.type === 'message' && p.message.text === 'nice, how fast is it now?\nbenchmarks?',
    );
    // Read the moment it arrives, as the app does with the chat open (#4): the count clears
    // and nothing brings it back.
    const cleared = maya.app.next(friendIn('leo', (f) => f.unread === 0));
    await maya.app.request({ op: 'read', handle: 'leo' });
    await cleared;
    expect(
      await failure(
        maya.app.next(
          friendIn('leo', (f) => f.unread > 0),
          1500,
        ),
      ),
    ).toBe('timed out waiting for a push');

    // Search on the Chats tab finds it on this Mac, and the chat opens at it.
    const found = (await leo.app.request({ op: 'search', query: 'PARSER' })) as {
      query: string;
      messages: { id: string; peer: string }[];
    };
    expect(found.query).toBe('PARSER');
    expect(found.messages.map((m) => [m.id, m.peer])).toEqual([[sent.id, 'maya']]);
    const opened = leo.app.next((p) => p.type === 'history' && p.with === 'maya');
    await leo.app.request({ op: 'history', with: 'maya', around: sent.id });
    const history = await opened;
    expect(history.type === 'history' && history.messages.some((m) => m.id === sent.id)).toBe(true);
  });

  test('a message the friend can’t read is sent again under a new session', async () => {
    // As after switching servers or losing Margin's data: Leo's side of the session is gone,
    // Maya's isn't.
    leo.daemon.store.removeSignalSessions('maya');
    const sent = (await maya.app.request({ op: 'send', to: 'leo', text: 'are you there?' })) as {
      id: string;
    };
    const received = await leo.app.until(
      (p) =>
        p.type === 'message' && p.message.direction === 'in' && p.message.text === 'are you there?',
    );
    expect(received.type === 'message' && received.message.id).not.toBe(sent.id);
    // Maya's chat still has it once, and Leo's reply goes through on the new session.
    expect(
      maya.daemon.store.history('leo').filter((m) => m.text === 'are you there?'),
    ).toHaveLength(1);
    await leo.app.request({ op: 'send', to: 'maya', text: 'yes, back now' });
    await maya.app.until(
      (p) =>
        p.type === 'message' && p.message.direction === 'in' && p.message.text === 'yes, back now',
    );
  });

  test('a message sent while the friend is offline arrives after their daemon restarts', async () => {
    leo.app.close();
    await leo.daemon.stop();
    const offline = await maya.app.until(friendIn('leo', (f) => f.presence.status === 'offline'));
    // Leo's last known count stays visible while he's offline.
    expect(friendOf(offline, 'leo')?.presence.tokens).toBe(0);

    const sent = (await maya.app.request({ op: 'send', to: 'leo', text: 'see you tomorrow' })) as {
      id: string;
    };
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'sent',
    );

    leo = await startUser('leo');
    await leo.app.until(
      (p) =>
        p.type === 'message' && p.message.id === sent.id && p.message.text === 'see you tomorrow',
    );
    const history = await new Promise<Push>((resolve) => {
      leo.app.next((p) => p.type === 'history').then(resolve);
      void leo.app.request({ op: 'history', with: 'maya' });
    });
    expect(history.type === 'history' && history.messages.map((m) => m.text)).toEqual([
      'shipped the new parser!',
      'nice, how fast is it now?\nbenchmarks?',
      'are you there?',
      'yes, back now',
      'see you tomorrow',
    ]);
    // Once Maya's Mac has acknowledged the delivery receipt, nothing is left on the server.
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'delivered',
    );
    const queued = async () => Number((await sql`SELECT COUNT(*) AS n FROM queued_messages`)[0].n);
    for (let i = 0; i < 40 && (await queued()) > 0; i++) await Bun.sleep(25);
    expect(await queued()).toBe(0);
  });

  test('when a friend was last online survives a restart', async () => {
    leo.app.close();
    await leo.daemon.stop();
    const offline = await maya.app.until(friendIn('leo', (f) => f.presence.status === 'offline'));
    const seen = friendOf(offline, 'leo')?.lastSeenAt ?? 0;
    expect(seen).toBeGreaterThan(Date.now() - 60_000);

    maya.app.close();
    await maya.daemon.stop();
    maya = await startUser('maya');
    const roster = await maya.app.until(friendIn('leo', (f) => f.presence.status === 'offline'));
    expect(friendOf(roster, 'leo')?.lastSeenAt).toBe(seen);

    leo = await startUser('leo');
    await maya.app.until(friendIn('leo', (f) => f.presence.status === 'online'));
  });

  test('safety numbers match on both Macs', async () => {
    const mine = (await maya.app.request({ op: 'safety', handle: 'leo' })) as { safety: string };
    const theirs = (await leo.app.request({ op: 'safety', handle: 'maya' })) as { safety: string };
    expect(mine.safety).toMatch(/^\d{5}( \d{5}){11}$/);
    expect(mine.safety).toBe(theirs.safety);
  });

  test('signing in on another Mac moves the account there, and messaging carries on both ways', async () => {
    const before = (await maya.app.request({ op: 'safety', handle: 'leo' })) as { safety: string };
    // Leo's Mac is off; Maya writes to him on the session with his old key.
    leo.app.close();
    await leo.daemon.stop();
    await maya.app.until(friendIn('leo', (f) => f.presence.status === 'offline'));
    const waiting = (await maya.app.request({ op: 'send', to: 'leo', text: 'you around?' })) as {
      id: string;
    };
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === waiting.id && p.message.state === 'sent',
    );

    // Leo signs in on a new Mac (a new data folder, new keys). What Maya queued for the old
    // key is sent again, readable there.
    leo = await startUser('leo', 'new-mac');
    await leo.app.request({ op: 'login' });
    await leo.app.until(
      (p) =>
        p.type === 'message' && p.message.direction === 'in' && p.message.text === 'you around?',
      10_000,
    );

    // Both ways, without anyone accepting anything.
    await leo.app.request({ op: 'send', to: 'maya', text: 'new laptop, who dis' });
    await maya.app.until(
      (p) =>
        p.type === 'message' &&
        p.message.direction === 'in' &&
        p.message.text === 'new laptop, who dis',
    );
    await maya.app.request({ op: 'send', to: 'leo', text: 'is that you?' });
    await leo.app.until(
      (p) =>
        p.type === 'message' && p.message.direction === 'in' && p.message.text === 'is that you?',
    );

    const now = (await maya.app.request({ op: 'safety', handle: 'leo' })) as { safety: string };
    const leos = (await leo.app.request({ op: 'safety', handle: 'maya' })) as { safety: string };
    expect(now.safety).toBe(leos.safety);
    expect(now.safety).not.toBe(before.safety);
  }, 20_000);

  test('the old Mac, back on, is signed out and keeps its chats', async () => {
    const old = await startUser('leo');
    await old.app.until((p) => p.type === 'self' && p.connection === 'signed-out');
    expect(old.daemon.store.history('maya').length).toBeGreaterThan(0);
    old.app.close();
    await old.daemon.stop();
  });

  test('Undo Send removes a message for both; Delete removes it only here', async () => {
    const sent = (await maya.app.request({ op: 'send', to: 'leo', text: 'wrong chat, sorry' })) as {
      id: string;
    };
    await leo.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.text !== '',
    );
    await maya.app.request({ op: 'unsend', id: sent.id });
    const gone = await leo.app.until<Extract<Push, { type: 'message' }>>(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'unsent',
    );
    expect(gone.message.text).toBe('');
    expect(maya.daemon.store.message(sent.id)).toMatchObject({ text: '', state: 'unsent' });
    expect(JSON.stringify(leo.daemon.store.history('maya'))).not.toContain('wrong chat');
    expect(await failure(maya.app.request({ op: 'unsend', id: sent.id }))).toContain(
      'own messages',
    );

    // Older than a day: only Delete is left.
    const old = crypto.randomUUID();
    maya.daemon.store.saveMessage({
      id: old,
      peer: 'leo',
      direction: 'out',
      text: 'from last week',
      sentAt: Date.now() - 7 * 24 * 60 * 60_000,
      state: 'sent',
    });
    expect(await failure(maya.app.request({ op: 'unsend', id: old }))).toContain('24 hours');

    // Delete: gone from Leo's Mac, still on Maya's; then the whole conversation, Leo's only.
    const kept = (await maya.app.request({ op: 'send', to: 'leo', text: 'keep this one' })) as {
      id: string;
    };
    await leo.app.until((p) => p.type === 'message' && p.message.id === kept.id);
    await leo.app.request({ op: 'delete', id: kept.id });
    expect(leo.daemon.store.message(kept.id)).toBeUndefined();
    expect(maya.daemon.store.message(kept.id)?.text).toBe('keep this one');
    await leo.app.request({ op: 'chat.delete', handle: 'maya' });
    expect(leo.daemon.store.history('maya')).toEqual([]);
    expect(maya.daemon.store.history('leo').length).toBeGreaterThan(0);
  });

  test('reactions: one each, on both Macs; one on your message is unread and alerts', async () => {
    const sent = (await maya.app.request({ op: 'send', to: 'leo', text: 'tests pass' })) as {
      id: string;
    };
    await leo.app.until((p) => p.type === 'message' && p.message.id === sent.id);
    for (const [u, other] of [
      [leo, 'maya'],
      [maya, 'leo'],
    ] as const) {
      await u.app.request({ op: 'read', handle: other });
    }
    const alerted = maya.app.until<Extract<Push, { type: 'reacted' }>>(
      (p) => p.type === 'reacted' && p.message.id === sent.id,
    );
    await leo.app.request({ op: 'react', id: sent.id, emoji: '🎉' });
    expect(await alerted).toMatchObject({ by: 'leo', emoji: '🎉' });
    expect(maya.daemon.store.message(sent.id)?.reactions).toEqual([{ by: 'leo', emoji: '🎉' }]);
    expect(leo.daemon.store.message(sent.id)?.reactions).toEqual([{ by: 'leo', emoji: '🎉' }]);
    expect(maya.daemon.store.unread('leo')).toBe(1);
    await maya.app.request({ op: 'read', handle: 'leo' });
    expect(maya.daemon.store.unread('leo')).toBe(0);

    // Maya reacts to her own message too; Leo's replaced by another, then taken back.
    await maya.app.request({ op: 'react', id: sent.id, emoji: '❤️' });
    await leo.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.reactions?.length === 2,
    );
    await leo.app.request({ op: 'react', id: sent.id, emoji: '🔥' });
    await maya.app.until((p) => p.type === 'reacted' && p.emoji === '🔥');
    const takenBack = maya.app.next(
      (p) =>
        p.type === 'message' &&
        p.message.id === sent.id &&
        !p.message.reactions?.some((r) => r.by === 'leo'),
    );
    await leo.app.request({ op: 'react', id: sent.id, emoji: null });
    await takenBack;
    expect(maya.daemon.store.message(sent.id)?.reactions).toEqual([{ by: 'maya', emoji: '❤️' }]);
    // Taken back before she looked: nothing left unread.
    expect(maya.daemon.store.unread('leo')).toBe(0);

    // A reaction on Leo's message to Maya shows, but isn't unread for anyone.
    const reply = (await leo.app.request({ op: 'send', to: 'maya', text: 'nice' })) as {
      id: string;
    };
    await maya.app.until((p) => p.type === 'message' && p.message.id === reply.id);
    await maya.app.request({ op: 'read', handle: 'leo' });
    await maya.app.request({ op: 'react', id: reply.id, emoji: '👍' });
    await leo.app.until(
      (p) => p.type === 'message' && p.message.id === reply.id && !!p.message.reactions,
    );
    expect(maya.daemon.store.unread('leo')).toBe(0);
    expect(
      await failure(maya.app.request({ op: 'react', id: reply.id, emoji: 'ok' })),
    ).toBeTruthy();

    // Undo Send takes its reactions with it.
    await maya.app.request({ op: 'unsend', id: sent.id });
    await leo.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'unsent',
    );
    expect(leo.daemon.store.message(sent.id)?.reactions).toBeUndefined();
    expect(await failure(leo.app.request({ op: 'react', id: sent.id, emoji: '😂' }))).toContain(
      'can’t react',
    );
  }, 20_000);

  test('read receipts: delivered, then read once they open the chat, unless they turn them off', async () => {
    const sent = (await maya.app.request({
      op: 'send',
      to: 'leo',
      text: 'did you see the PR?',
    })) as {
      id: string;
    };
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'delivered',
    );
    await leo.app.request({ op: 'read', handle: 'maya' });
    await maya.app.until(
      (p) =>
        p.type === 'history' &&
        p.with === 'leo' &&
        p.messages.some((m) => m.id === sent.id && m.state === 'read'),
    );
    expect(maya.daemon.store.message(sent.id)?.readAt).toBeGreaterThan(0);

    // Off: Leo's Mac still says delivered, never read.
    await leo.app.request({ op: 'settings.set', settings: { readReceipts: false } });
    const quiet = (await maya.app.request({ op: 'send', to: 'leo', text: 'no rush' })) as {
      id: string;
    };
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === quiet.id && p.message.state === 'delivered',
    );
    await leo.app.request({ op: 'read', handle: 'maya' });
    // Anything Leo sends after reading arrives after a receipt would have.
    const reply = (await leo.app.request({ op: 'send', to: 'maya', text: 'looking now' })) as {
      id: string;
    };
    await maya.app.until((p) => p.type === 'message' && p.message.id === reply.id);
    expect(maya.daemon.store.message(quiet.id)?.state).toBe('delivered');
    await leo.app.request({ op: 'settings.set', settings: { readReceipts: true } });

    // Invisible: no delivery or read receipt says Leo's Mac is here.
    await leo.app.request({ op: 'settings.set', settings: { invisible: true } });
    const hidden = (await maya.app.request({ op: 'send', to: 'leo', text: 'you there?' })) as {
      id: string;
    };
    await leo.app.until((p) => p.type === 'message' && p.message.id === hidden.id);
    await leo.app.request({ op: 'read', handle: 'maya' });
    const after = (await leo.app.request({ op: 'send', to: 'maya', text: 'brb' })) as {
      id: string;
    };
    await maya.app.until((p) => p.type === 'message' && p.message.id === after.id);
    expect(maya.daemon.store.message(hidden.id)?.state).toBe('sent');
    await leo.app.request({ op: 'settings.set', settings: { invisible: false } });
  });

  test('a link preview from the sender reaches the friend, only for a link in the message', async () => {
    const url = 'https://open.spotify.com/track/0UqKPaKqC3tWU4o8BB7owl';
    const preview = { url, title: 'Midnight City', detail: 'M83 · Song · 2011', site: 'Spotify' };
    const sent = (await maya.app.request({ op: 'send', to: 'leo', text: `listen ${url}` })) as {
      id: string;
    };
    await leo.app.until((p) => p.type === 'message' && p.message.id === sent.id);
    await maya.app.request({ op: 'preview', to: 'leo', preview });
    const got = await leo.app.until<Extract<Push, { type: 'message' }>>(
      (p) => p.type === 'message' && p.message.id === sent.id && !!p.message.preview,
    );
    expect(got.message.preview).toEqual(preview);
    expect(maya.daemon.store.message(sent.id)?.preview).toEqual(preview);

    // A preview for a link that isn't in a recent message goes nowhere.
    await maya.app.request({
      op: 'preview',
      to: 'leo',
      preview: { url: 'https://example.com/elsewhere', title: 'Not this' },
    });
    expect(JSON.stringify(maya.daemon.store.history('leo'))).not.toContain('Not this');
  });

  test('a nudge arrives as a nudge, at most one every 10 seconds', async () => {
    const sent = (await maya.app.request({ op: 'nudge', to: 'leo' })) as {
      id: string;
      kind?: string;
    };
    expect(sent.kind).toBe('nudge');
    const got = await leo.app.until<Extract<Push, { type: 'message' }>>(
      (p) => p.type === 'message' && p.message.id === sent.id,
    );
    expect(got.message).toMatchObject({ kind: 'nudge', text: '', direction: 'in' });
    expect(got.message.big).toBeUndefined();
    expect(leo.daemon.store.message(sent.id)?.kind).toBe('nudge');
    expect(await failure(maya.app.request({ op: 'nudge', to: 'leo' }))).toContain('that often');
    expect(await failure(maya.app.request({ op: 'nudge', to: 'leo', big: true }))).toContain(
      'that often',
    );
    // Nudges aren't text to search, and typed text can't pass for one.
    expect(leo.daemon.store.search('👋').some((m) => m.id === sent.id)).toBe(false);
    for (const text of [NUDGE, BIG_NUDGE]) {
      expect(v.safeParse(Request, { op: 'send', to: 'leo', text }).success).toBe(false);
    }
  });

  test('a very large nudge arrives as one, and stays one on both Macs', async () => {
    const sent = (await leo.app.request({ op: 'nudge', to: 'maya', big: true })) as {
      id: string;
      big?: boolean;
    };
    expect(sent.big).toBe(true);
    const got = await maya.app.until<Extract<Push, { type: 'message' }>>(
      (p) => p.type === 'message' && p.message.id === sent.id,
    );
    expect(got.message).toMatchObject({ kind: 'nudge', big: true, text: '', direction: 'in' });
    expect(maya.daemon.store.message(sent.id)?.big).toBe(true);
    expect(leo.daemon.store.message(sent.id)?.big).toBe(true);
    expect(await failure(leo.app.request({ op: 'nudge', to: 'maya', big: true }))).toContain(
      'that often',
    );
  });

  test('a message the server refuses ends Not Delivered, and Try Again sends it', async () => {
    // Leo removed Maya on the server, and her margind hasn't heard yet.
    const pair = await sql`
      SELECT f.* FROM friendships f JOIN accounts a ON a.id = f.a_id JOIN accounts b ON b.id = f.b_id
      WHERE a.handle IN ('maya', 'leo') AND b.handle IN ('maya', 'leo')`;
    for (const row of pair) {
      await sql`DELETE FROM friendships WHERE a_id = ${row.a_id} AND b_id = ${row.b_id}`;
    }

    const errors = spyOn(console, 'error');
    const sent = (await maya.app.request({
      op: 'send',
      to: 'leo',
      text: 'still on for friday?',
    })) as {
      id: string;
    };
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'failed',
    );
    await maya.app.until(
      (p) => p.type === 'chats' && p.chats.some((m) => m.id === sent.id && m.state === 'failed'),
    );
    expect(maya.daemon.store.outbox()).toEqual([]);
    const logged = errors.mock.calls.map((c) => String(c[0]));
    errors.mockRestore();
    expect(logged).toContain('[margind] the server refused a message (not a friend)');
    expect(logged.join('\n')).not.toMatch(new RegExp(`friday|leo|${sent.id}`));

    // Friends again: Try Again sends it under the same id.
    for (const row of pair) await sql`INSERT INTO friendships ${sql(row)}`;
    await maya.app.request({ op: 'retry', id: sent.id });
    await leo.app.until(
      (p) =>
        p.type === 'message' &&
        p.message.id === sent.id &&
        p.message.text === 'still on for friday?',
    );
    await maya.app.until(
      (p) => p.type === 'message' && p.message.id === sent.id && p.message.state === 'delivered',
    );
    expect(await failure(maya.app.request({ op: 'retry', id: sent.id }))).toContain(
      'wasn’t delivered',
    );
  });

  test('removing a friend clears them on both sides', async () => {
    const gone = (user: User, handle: string) =>
      user.app.next((p) => p.type === 'roster' && !p.friends.some((f) => f.handle === handle));
    // One still waiting to leave Maya's Mac when she removes Leo won't go: it failed.
    const waiting = crypto.randomUUID();
    maya.daemon.store.transaction(() => {
      maya.daemon.store.saveMessage({
        id: waiting,
        peer: 'leo',
        direction: 'out',
        text: 'never sent',
        sentAt: Date.now(),
        state: 'queued',
      });
      maya.daemon.store.enqueue(waiting, 'leo', {}, 'message');
    });
    const removed = Promise.all([gone(maya, 'leo'), gone(leo, 'maya')]);
    await maya.app.request({ op: 'friend.remove', handle: 'leo' });
    await removed;
    expect(maya.daemon.store.message(waiting)?.state).toBe('failed');
    expect(maya.daemon.store.outbox()).toEqual([]);
    const error = await maya.app.request({ op: 'send', to: 'leo', text: 'hello?' }).then(
      () => 'sent',
      (e: Error) => e.message,
    );
    expect(error).toBe('leo isn’t your friend');
  });

  test('a blocked person can’t find you, and unblocking undoes it', async () => {
    const find = async (who: typeof maya, handle: string) =>
      (
        (await who.app.request({ op: 'directory', query: handle })) as {
          people: { handle: string }[];
        }
      ).people.map((p) => p.handle);
    expect(await find(leo, 'maya')).toEqual(['maya']);
    await maya.app.request({ op: 'block', handle: 'leo' });
    expect(await find(leo, 'maya')).toEqual([]);
    expect(await maya.app.request({ op: 'blocks' })).toEqual({ blocked: ['leo'] });
    expect(await maya.app.request({ op: 'unblock', handle: 'leo' })).toEqual({ blocked: [] });
    expect(await find(leo, 'maya')).toEqual(['maya']);
  });

  test('Global: a message reaches everyone, as text, with slow mode', async () => {
    const arrived = leo.app.until(
      (p) => p.type === 'global' && p.message.from === 'maya' && p.message.text === 'hi all',
    );
    const sent = (await maya.app.request({ op: 'global.send', text: 'hi all' })) as {
      id: string;
    };
    await arrived;
    expect(await failure(maya.app.request({ op: 'global.send', text: 'again' }))).toBe('slow down');
    const history = (await leo.app.request({ op: 'global.history' })) as {
      global: { text: string }[];
    };
    expect(history.global.map((m) => m.text)).toContain('hi all');
    expect(await leo.app.request({ op: 'global.report', id: sent.id })).toBeDefined();
  });

  test('stop both', async () => {
    for (const u of [maya, leo]) {
      u.app.close();
      await u.daemon.stop();
    }
  });
});

describe('group chat across friends who aren’t all friends', () => {
  type User = Awaited<ReturnType<typeof startUser>>;
  let ana: User;
  let ben: User;
  let cy: User;
  let group = '';
  const peer = () => `g:${group}`;
  const groupIn = (
    u: User,
    match: (g: { active: boolean; members: string[]; name?: string }) => boolean,
  ) => u.app.until((p) => p.type === 'groups' && p.groups.some((g) => g.id === group && match(g)));
  const messageIn = (
    u: User,
    match: (m: Extract<Push, { type: 'message' }>['message']) => boolean,
  ) =>
    u.app.until<Extract<Push, { type: 'message' }>>(
      (p) => p.type === 'message' && p.message.peer === peer() && match(p.message),
    );

  test('three sign in; Ana is friends with Ben and Cy, who don’t know each other', async () => {
    ana = await startUser('ana');
    ben = await startUser('ben');
    cy = await startUser('cy');
    for (const u of [ana, ben, cy]) {
      await u.app.request({ op: 'login' });
      await u.app.until((p) => p.type === 'self' && p.connection === 'online');
    }
    for (const u of [ben, cy]) {
      await ana.app.request({ op: 'friend.request', handle: u.handle });
      await u.app.until((p) => p.type === 'requests' && p.requests.incoming.includes('ana'));
      await u.app.request({ op: 'friend.accept', handle: 'ana' });
      await ana.app.until(friendIn(u.handle, () => true));
    }
  });

  test('Ana starts a group; everyone sees it and who made it', async () => {
    const created = (await ana.app.request({
      op: 'group.create',
      members: ['ben', 'cy'],
      name: 'Weekend hack',
    })) as { group: string };
    group = created.group;
    for (const u of [ben, cy]) {
      await groupIn(u, (g) => g.active && g.members.length === 3 && g.name === 'Weekend hack');
      const line = await messageIn(u, (m) => m.kind === 'event');
      expect(line.message.event).toMatchObject({ t: 'created', by: 'ana', name: 'Weekend hack' });
    }
  });

  test('Cy and Ben reach each other without being friends; receipts come back', async () => {
    const sent = (await cy.app.request({ op: 'send', to: peer(), text: 'hi both' })) as {
      id: string;
    };
    for (const u of [ana, ben]) {
      const got = await messageIn(u, (m) => m.id === sent.id);
      expect(got.message).toMatchObject({ from: 'cy', direction: 'in', text: 'hi both' });
    }
    await messageIn(cy, (m) => m.id === sent.id && m.state === 'delivered');
    await ben.app.request({ op: 'read', handle: peer() });
    const read = await cy.app.until(
      (p) =>
        (p.type === 'history' &&
          p.with === peer() &&
          p.messages.some((m) => m.readBy?.includes('ben'))) ||
        (p.type === 'message' && p.message.id === sent.id && !!p.message.readBy?.includes('ben')),
    );
    expect(read).toBeTruthy();
    expect(ben.daemon.store.friend('cy')).toBeUndefined();
  });

  test('a nudge reaches the whole group, a member who isn’t a friend included', async () => {
    const sent = (await cy.app.request({ op: 'nudge', to: peer(), big: true })) as {
      id: string;
      kind?: string;
      big?: boolean;
    };
    expect(sent).toMatchObject({ kind: 'nudge', big: true });
    for (const u of [ana, ben]) {
      const got = await messageIn(u, (m) => m.id === sent.id);
      expect(got.message).toMatchObject({ from: 'cy', kind: 'nudge', big: true, text: '' });
    }
    expect(await failure(cy.app.request({ op: 'nudge', to: peer() }))).toContain('that often');
    // A group's limit is its own: Ben can still nudge the group right away.
    const ben1 = (await ben.app.request({ op: 'nudge', to: peer() })) as { id: string };
    const got = await messageIn(ana, (m) => m.id === ben1.id);
    expect(got.message).toMatchObject({ from: 'ben', kind: 'nudge' });
    expect(got.message.big).toBeUndefined();
  });

  test('a reaction reaches every member; only the author is alerted', async () => {
    const sent = (await cy.app.request({ op: 'send', to: peer(), text: 'demo at 5' })) as {
      id: string;
    };
    await messageIn(ben, (m) => m.id === sent.id);
    const alerted = cy.app.until((p) => p.type === 'reacted' && p.message.id === sent.id);
    await ben.app.request({ op: 'react', id: sent.id, emoji: '👍' });
    expect(await alerted).toMatchObject({ by: 'ben', emoji: '👍' });
    await messageIn(ana, (m) => m.id === sent.id && m.reactions?.[0]?.by === 'ben');
    expect(cy.daemon.store.unread(peer())).toBeGreaterThan(0);
    expect(ana.daemon.store.message(sent.id)?.reactions).toEqual([{ by: 'ben', emoji: '👍' }]);
  });

  test('Ben removes Cy: everyone sees it, and Cy can no longer send', async () => {
    await ben.app.request({ op: 'group.remove', group, handle: 'cy' });
    const line = await messageIn(ana, (m) => m.event?.t === 'removed');
    expect(line.message.event).toMatchObject({ by: 'ben', who: ['cy'] });
    await groupIn(cy, (g) => !g.active);
    const refused = await cy.app.request({ op: 'send', to: peer(), text: 'still here?' }).then(
      () => 'sent',
      (e: Error) => e.message,
    );
    expect(refused).toContain('not in this group');
    await groupIn(ana, (g) => g.members.length === 2);
  });

  test('Ben leaves, and Ana sees it', async () => {
    await ben.app.request({ op: 'group.leave', group });
    const line = await messageIn(ana, (m) => m.event?.t === 'left');
    expect(line.message.event).toMatchObject({ by: 'ben' });
    await groupIn(ben, (g) => !g.active);
  });

  test('stop all three', async () => {
    for (const u of [ana, ben, cy]) {
      u.app.close();
      await u.daemon.stop();
    }
  });
});
