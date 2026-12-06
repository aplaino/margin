import { afterEach, describe, expect, test } from 'bun:test';
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import {
  DEFAULT_SETTINGS,
  ProjectName,
  type PublicPresence,
  type ReporterEvent,
  type Settings,
} from '@margin/protocol';
import * as v from 'valibot';
import {
  assertPublic,
  buildView,
  LeakError,
  localSecrets,
  publicModel,
  shareable,
  withoutLocalDetails,
} from '../src/presence';
import { originRepo, repoClassifier } from '../src/repo';
import { type LocalSession, Sessions, turnState, WAITING_MS } from '../src/sessions';

const dirs: string[] = [];
afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

function repoDir(config: string | null, gitFile = false) {
  const dir = mkdtempSync(join(tmpdir(), 'margind-repo-'));
  dirs.push(dir);
  if (gitFile) writeFileSync(join(dir, '.git'), 'gitdir: /elsewhere');
  else if (config !== null) {
    mkdirSync(join(dir, '.git'));
    writeFileSync(join(dir, '.git', 'config'), config);
  }
  mkdirSync(join(dir, 'src', 'deep'), { recursive: true });
  return join(dir, 'src', 'deep');
}

const origin = (url: string) =>
  `[core]\n\tbare = false\n[remote "origin"]\n\turl = ${url}\n\tfetch = +refs/heads/*\n`;

const session = (overrides: Partial<LocalSession> = {}): LocalSession => ({
  tool: 'claude-code',
  sessionId: 'sess-7f3a9c',
  model: 'claude-opus-5-5',
  cwd: '/Users/me/clients/acme-secret',
  startedAt: 1_700_000_123_456,
  lastEventAt: 1_700_000_200_000,
  order: 1,
  ...overrides,
});

const settings = (overrides: Partial<Settings> = {}): Settings => ({
  ...DEFAULT_SETTINGS,
  ...overrides,
});

describe('repo', () => {
  test('reads the GitHub origin from any subfolder, over https or ssh', () => {
    expect(originRepo(repoDir(origin('https://github.com/maya-chen/tidepool-ui.git')))).toBe(
      'maya-chen/tidepool-ui',
    );
    expect(originRepo(repoDir(origin('git@github.com:samr/glyphs.git')))).toBe('samr/glyphs');
  });

  test('only github.com itself counts, not hosts that merely contain it', () => {
    for (const url of [
      'https://evilgithub.com/maya/app.git',
      'https://github.com.example.org/maya/app.git',
      'https://example.org/github.com/maya/app.git',
      'git@gitlab.com:github.com/maya.git',
    ]) {
      expect(originRepo(repoDir(origin(url)))).toBeNull();
    }
    expect(originRepo(repoDir(origin('ssh://git@github.com/maya/app.git')))).toBe('maya/app');
    expect(originRepo(repoDir(origin('https://token@github.com/maya/app')))).toBe('maya/app');
  });

  test('anything unusual is no repo at all', () => {
    expect(originRepo(repoDir(origin('https://gitlab.com/a/b.git')))).toBeNull();
    expect(originRepo(repoDir(null, true))).toBeNull();
    expect(originRepo(repoDir(origin('https://github.com/a/b;rm -rf ~.git')))).toBeNull();
    expect(originRepo('/')).toBeNull();
  });

  test('a config that is a pipe, a device or huge is skipped without reading it', () => {
    const pipe = repoDir(null);
    mkdirSync(join(pipe, '../../.git'));
    Bun.spawnSync(['mkfifo', join(pipe, '../../.git/config')]);
    expect(originRepo(pipe)).toBeNull();
    const device = repoDir(null);
    mkdirSync(join(device, '../../.git'));
    symlinkSync('/dev/zero', join(device, '../../.git/config'));
    expect(originRepo(device)).toBeNull();
    const huge = 'https://github.com/maya/app.git'.padEnd(70_000, ' ');
    expect(originRepo(repoDir(origin(huge)))).toBeNull();
  });

  test('only a repo GitHub confirms as public is public, and failures are not cached', async () => {
    let calls = 0;
    const responses: Record<string, unknown> = {
      'maya/open': { private: false, full_name: 'maya/open' },
      'maya/closed': { private: true, full_name: 'maya/closed' },
      'maya/weird': { private: false, full_name: '../../etc' },
    };
    const classify = repoClassifier(async (repo) => {
      calls++;
      if (repo === 'maya/down') throw new Error('offline');
      return (responses[repo] as never) ?? null;
    });
    expect(await classify('maya/open')).toEqual({ visibility: 'public', repo: 'maya/open' });
    expect(await classify('maya/closed')).toEqual({ visibility: 'private' });
    expect(await classify('maya/weird')).toEqual({ visibility: 'private' });
    expect(await classify('maya/gone')).toEqual({ visibility: 'private' });
    expect(await classify(null)).toEqual({ visibility: 'private' });
    await classify('maya/down');
    await classify('maya/down');
    const before = calls;
    await classify('maya/open');
    expect(calls).toBe(before);
  });
});

describe('sessions', () => {
  test('ends on an end event, when Claude Code exits, or after going quiet', () => {
    const living = new Set([100]);
    const sessions = new Sessions((pid) => living.has(pid));
    sessions.onEvent({ tool: 'claude-code', event: 'start', sessionId: 'a', pid: 100 }, 0);
    sessions.onEvent({ tool: 'codex', event: 'prompt', sessionId: 'b' }, 0);
    sessions.onEvent({ tool: 'shell', event: 'prompt', sessionId: 'c' }, 0);
    sessions.onEvent({ tool: 'opencode', event: 'start', sessionId: 'd' }, 0);
    sessions.onEvent({ tool: 'opencode', event: 'end', sessionId: 'd' }, 0);
    expect(sessions.list().length).toBe(3);

    expect(sessions.expire(11 * 60_000)).toBe(true);
    expect(sessions.list().map((s) => s.tool)).toEqual(['claude-code', 'codex']);
    expect(sessions.expire(16 * 60_000)).toBe(true);
    expect(sessions.list().map((s) => s.tool)).toEqual(['claude-code']);
    living.clear();
    sessions.expire(16 * 60_000);
    expect(sessions.list()).toEqual([]);
  });

  test('the session that reported last wins, even in the same millisecond', () => {
    const sessions = new Sessions(() => true);
    sessions.onEvent({ tool: 'claude-code', event: 'start', sessionId: 'a' }, 1000);
    sessions.onEvent({ tool: 'codex', event: 'prompt', sessionId: 'b' }, 1000);
    expect(sessions.current()?.tool).toBe('codex');
    sessions.onEvent({ tool: 'claude-code', event: 'prompt', sessionId: 'a' }, 1000);
    expect(sessions.current()?.tool).toBe('claude-code');
  });

  test('a turn: working while prompting and using tools, approval, then waiting', () => {
    const sessions = new Sessions(() => true);
    const on = (event: Partial<ReporterEvent>) =>
      sessions.onEvent({ tool: 'claude-code', sessionId: 'a', event: 'prompt', ...event }, 1000);
    const now = () => sessions.current();
    on({ event: 'start' });
    expect(now()?.state).toBeUndefined();
    on({ event: 'prompt' });
    expect(now()).toMatchObject({ state: 'working', agents: 0 });
    on({ event: 'tool', work: 'edit' });
    expect(now()).toMatchObject({ state: 'working', work: 'edit' });
    on({ event: 'approval' });
    expect(now()).toMatchObject({ state: 'approval', work: 'edit' });
    on({ event: 'tool-done' });
    expect(now()).toMatchObject({ state: 'working', work: 'edit' });
    on({ event: 'agent-start' });
    on({ event: 'agent-start' });
    on({ event: 'agent-stop' });
    expect(now()?.agents).toBe(1);
    on({ event: 'tool' });
    expect(now()?.work).toBeUndefined();
    on({ event: 'agent-stop' });
    on({ event: 'stop' });
    expect(now()).toMatchObject({ state: 'waiting', agents: 0 });
    expect(now()?.work).toBeUndefined();
    on({ event: 'agent-stop' });
    expect(now()?.agents).toBe(0);
  });

  test('a turn that stops while background subagents work stays working until the last ends', () => {
    const sessions = new Sessions(() => true);
    const on = (event: Partial<ReporterEvent>) =>
      sessions.onEvent({ tool: 'claude-code', sessionId: 'a', event: 'prompt', ...event }, 1000);
    const now = () => sessions.current();
    on({ event: 'prompt' });
    on({ event: 'agent-start' });
    on({ event: 'agent-start' });
    on({ event: 'stop' });
    expect(now()).toMatchObject({ state: 'working', agents: 2 });
    expect(now()?.work).toBeUndefined();
    // A subagent's own tool calls after the turn stopped.
    on({ event: 'tool', work: 'run' });
    on({ event: 'agent-stop' });
    expect(now()).toMatchObject({ state: 'working', work: 'run', agents: 1 });
    on({ event: 'agent-stop' });
    expect(now()).toMatchObject({ state: 'waiting', agents: 0 });
    expect(now()?.work).toBeUndefined();
  });

  test('tool calls in a background session don’t take over what friends see', () => {
    const sessions = new Sessions(() => true);
    sessions.onEvent({ tool: 'claude-code', event: 'prompt', sessionId: 'bg' }, 1000);
    sessions.onEvent({ tool: 'codex', event: 'prompt', sessionId: 'front' }, 2000);
    sessions.onEvent({ tool: 'claude-code', event: 'tool', sessionId: 'bg', work: 'run' }, 3000);
    sessions.onEvent({ tool: 'claude-code', event: 'agent-start', sessionId: 'bg' }, 3000);
    expect(sessions.current()?.sessionId).toBe('front');
    sessions.onEvent({ tool: 'claude-code', event: 'prompt', sessionId: 'bg' }, 4000);
    expect(sessions.current()?.sessionId).toBe('bg');
  });

  test('a session waiting for approval comes first, even in the background', () => {
    const sessions = new Sessions(() => true);
    sessions.onEvent({ tool: 'claude-code', event: 'prompt', sessionId: 'bg' }, 1000);
    sessions.onEvent({ tool: 'codex', event: 'prompt', sessionId: 'front' }, 2000);
    sessions.onEvent({ tool: 'shell', event: 'prompt', sessionId: 'sh' }, 3000);
    expect(sessions.ordered().map((s) => s.sessionId)).toEqual(['front', 'bg', 'sh']);
    sessions.onEvent({ tool: 'claude-code', event: 'approval', sessionId: 'bg' }, 4000);
    expect(sessions.ordered().map((s) => s.sessionId)).toEqual(['bg', 'front', 'sh']);
    sessions.onEvent({ tool: 'claude-code', event: 'tool-done', sessionId: 'bg' }, 5000);
    expect(sessions.current()?.sessionId).toBe('front');
  });

  test('waiting turns into open after 5 minutes, and open sessions go behind the rest', () => {
    const sessions = new Sessions(() => true);
    sessions.onEvent({ tool: 'claude-code', event: 'start', sessionId: 'new' }, 0);
    expect(turnState(sessions.current(0) as LocalSession, 0)).toBe('open');
    sessions.onEvent({ tool: 'claude-code', event: 'prompt', sessionId: 'a' }, 1000);
    sessions.onEvent({ tool: 'claude-code', event: 'stop', sessionId: 'a' }, 2000);
    sessions.onEvent({ tool: 'codex', event: 'prompt', sessionId: 'b' }, 3000);
    sessions.onEvent({ tool: 'codex', event: 'stop', sessionId: 'b' }, 4000);
    const a = () => sessions.list().find((s) => s.sessionId === 'a') as LocalSession;
    expect(a().stateAt).toBe(2000);
    expect(turnState(a(), 2000 + WAITING_MS - 1)).toBe('waiting');
    expect(turnState(a(), 2000 + WAITING_MS)).toBe('open');
    // Both waiting: the one prompted last. Only b still waiting: b.
    expect(sessions.current(5000)?.sessionId).toBe('b');
    sessions.onEvent({ tool: 'claude-code', event: 'prompt', sessionId: 'a' }, 6000);
    expect(sessions.current(6000)?.sessionId).toBe('a');
    sessions.onEvent({ tool: 'claude-code', event: 'stop', sessionId: 'a' }, 7000);
    expect(sessions.current(4000 + WAITING_MS + 1)?.sessionId).toBe('a');
    // A tool call keeps the time the turn started working.
    sessions.onEvent({ tool: 'codex', event: 'prompt', sessionId: 'b' }, 8000);
    sessions.onEvent({ tool: 'codex', event: 'tool', sessionId: 'b', work: 'run' }, 9000);
    expect(sessions.list().find((s) => s.sessionId === 'b')?.stateAt).toBe(8000);
  });

  test('keeps the model and start time across events, and an AI tool beats the shell', () => {
    const sessions = new Sessions(() => true);
    sessions.onEvent(
      { tool: 'claude-code', event: 'start', sessionId: 'a', model: 'claude-opus-5-5' },
      1000,
    );
    sessions.onEvent({ tool: 'claude-code', event: 'prompt', sessionId: 'a' }, 2000);
    sessions.onEvent({ tool: 'shell', event: 'prompt', sessionId: 'z' }, 3000);
    expect(sessions.current()).toMatchObject({
      tool: 'claude-code',
      model: 'claude-opus-5-5',
      startedAt: 1000,
    });
  });
});

describe('what friends see', () => {
  const publicRepo = { visibility: 'public' as const, repo: 'maya/open' };

  test('a local model shows its name and no project, and ranks between a coding tool and a shell', () => {
    const model: LocalSession = {
      tool: 'lm-studio',
      sessionId: 'lm-studio',
      model: 'qwen/qwen3-coder-30b',
      startedAt: 0,
      lastEventAt: 0,
      order: 1,
    };
    expect(shareable(model, { visibility: 'private' }, null, settings())).toEqual({
      tool: 'lm-studio',
      model: 'qwen3-coder-30b',
      since: 0,
    });
    const sessions = new Sessions(() => true);
    sessions.onEvent({ tool: 'ollama', event: 'prompt', sessionId: 'ollama' }, 1000);
    sessions.onEvent({ tool: 'shell', event: 'prompt', sessionId: 'z' }, 2000);
    expect(sessions.current()?.tool).toBe('ollama');
    sessions.onEvent({ tool: 'gemini-cli', event: 'start', sessionId: 'g' }, 500);
    expect(sessions.current()?.tool).toBe('gemini-cli');
  });

  test('a public repo is named; a private one never is', () => {
    expect(shareable(session(), publicRepo, 'maya/open', settings())?.project).toEqual({
      visibility: 'public',
      repo: 'maya/open',
    });
    expect(
      shareable(session(), { visibility: 'private' }, 'acme/secret', settings())?.project,
    ).toEqual({
      visibility: 'private',
    });
  });

  test('each sharing switch removes its field', () => {
    const off = (key: keyof Settings['share']) =>
      shareable(
        session(),
        publicRepo,
        'maya/open',
        settings({ share: { ...DEFAULT_SETTINGS.share, [key]: false } }),
      );
    expect(off('tool')?.tool).toBeUndefined();
    expect(off('model')?.model).toBeUndefined();
    expect(off('repo')?.project).toBeUndefined();
    expect(off('time')?.since).toBeUndefined();
    const busy = session({ state: 'working', work: 'edit', agents: 3 });
    const without = (key: keyof Settings['share']) =>
      shareable(
        busy,
        publicRepo,
        'maya/open',
        settings({ share: { ...DEFAULT_SETTINGS.share, [key]: false } }),
      );
    expect(shareable(busy, publicRepo, 'maya/open', settings())).toMatchObject({
      state: 'working',
      work: 'edit',
      agents: 3,
    });
    expect(without('state')?.state).toBeUndefined();
    expect(without('work')?.work).toBeUndefined();
    expect(without('agents')?.agents).toBeUndefined();
  });

  test('the kind of work shows only while working, and a shell or local model has no turns', () => {
    const waiting = session({ state: 'waiting', work: 'edit' });
    const at = waiting.lastEventAt;
    expect(shareable(waiting, publicRepo, 'maya/open', settings(), at)).toMatchObject({
      state: 'waiting',
    });
    expect(shareable(waiting, publicRepo, 'maya/open', settings(), at)?.work).toBeUndefined();
    const shell = session({ tool: 'shell', state: 'working', work: 'run', agents: 2 });
    const shared = shareable(shell, publicRepo, 'maya/open', settings());
    expect(shared?.state).toBeUndefined();
    expect(shared?.work).toBeUndefined();
    expect(shared?.agents).toBeUndefined();
  });

  test('a private project goes by the name you gave it, a public repo never does', () => {
    const dir = repoDir(origin('git@github.com:acme/secret.git'));
    const named = settings({ projectNames: { 'acme/secret': 'Client app' } });
    expect(
      shareable(session({ cwd: dir }), { visibility: 'private' }, 'acme/secret', named)?.project,
    ).toEqual({ visibility: 'private', name: 'Client app' });
    expect(shareable(session({ cwd: dir }), publicRepo, 'acme/secret', named)?.project).toEqual({
      visibility: 'public',
      repo: 'maya/open',
    });
    // Without a remote, by the folder holding .git, from any folder inside it.
    const local = repoDir('[core]\n');
    const root = join(local, '../..');
    const school = settings({ projectNames: { [root]: 'School' } });
    expect(
      shareable(session({ cwd: local }), { visibility: 'private' }, null, school)?.project,
    ).toEqual({ visibility: 'private', name: 'School' });
  });

  test('the time a turn reached its state goes with it, to the minute', () => {
    const working = session({ state: 'working', stateAt: 1_700_000_190_000 });
    expect(
      shareable(working, publicRepo, 'maya/open', settings(), 1_700_000_200_000),
    ).toMatchObject({ state: 'working', stateAt: 1_700_000_160_000 });
    const off = settings({ share: { ...DEFAULT_SETTINGS.share, state: false } });
    expect(shareable(working, publicRepo, 'maya/open', off)?.stateAt).toBeUndefined();
    // Without the time switch, the state goes but not when it began.
    const noTime = settings({ share: { ...DEFAULT_SETTINGS.share, time: false } });
    expect(shareable(working, publicRepo, 'maya/open', noTime)).toMatchObject({ state: 'working' });
    expect(shareable(working, publicRepo, 'maya/open', noTime)?.stateAt).toBeUndefined();
    expect(
      shareable(session({ state: 'waiting' }), publicRepo, 'maya/open', settings())?.stateAt,
    ).toBeUndefined();
  });

  test('a project name can’t pass for a repo or fake another part of the line', () => {
    expect(v.is(ProjectName, 'School')).toBe(true);
    expect(v.is(ProjectName, 'maya/tidepool')).toBe(false);
    expect(v.is(ProjectName, 'School · Claude Code')).toBe(false);
    for (const lookalike of [
      'maya∕tidepool',
      'maya／tidepool',
      'maya⁄tidepool',
      'a•b',
      'a⋅b',
      'a・b',
      'a.b',
    ])
      expect(v.is(ProjectName, lookalike)).toBe(false);
    for (const fine of [
      'CS 3331',
      'Client app (v2)',
      'Escuela',
      '学校',
      'Σχολή',
      'R&D',
      'Sam’s'.replace('’', "'"),
    ])
      expect(v.is(ProjectName, fine)).toBe(true);
  });

  test('repo overrides hide a repo entirely or keep it private, ignoring case', () => {
    expect(
      shareable(session(), publicRepo, 'Maya/Open', settings({ repos: { 'maya/open': 'hidden' } })),
    ).toBeUndefined();
    expect(
      shareable(session(), publicRepo, 'maya/open', settings({ repos: { 'Maya/Open': 'private' } }))
        ?.project,
    ).toEqual({ visibility: 'private' });
  });

  test('a renamed repo honours an override under either name; hidden wins', () => {
    const renamed = { visibility: 'public' as const, repo: 'maya/new-name' };
    expect(
      shareable(
        session(),
        renamed,
        'maya/old-name',
        settings({ repos: { 'maya/new-name': 'hidden' } }),
      ),
    ).toBeUndefined();
    expect(
      shareable(
        session(),
        renamed,
        'maya/old-name',
        settings({ repos: { 'maya/old-name': 'private' } }),
      )?.project,
    ).toEqual({ visibility: 'private' });
    expect(
      shareable(
        session(),
        renamed,
        'maya/old-name',
        settings({ repos: { 'maya/old-name': 'private', 'maya/new-name': 'hidden' } }),
      ),
    ).toBeUndefined();
  });

  test('the session start is rounded down to the minute', () => {
    expect(shareable(session(), publicRepo, null, settings())?.since).toBe(1_700_000_100_000);
  });

  test('model names lose suffixes, or are dropped if odd', () => {
    expect(publicModel('claude-opus-5-5[1m]')).toBe('claude-opus-5-5');
    expect(publicModel('anthropic/claude-sonnet-5-5')).toBe('anthropic/claude-sonnet-5-5');
    expect(publicModel('my model (local)')).toBeUndefined();
    expect(publicModel('acme-proxy/internal-finetune')).toBe('internal-finetune');
    expect(publicModel('ollama-at-work/llama4')).toBe('llama4');
    expect(publicModel(undefined)).toBeUndefined();
  });

  test('close friends get the full view, everyone else just status and tokens', () => {
    const activity = shareable(session(), publicRepo, null, settings());
    const view = buildView({
      status: 'online',
      activity,
      tokens: 42,
      settings: settings({ audience: 'close', closeFriends: ['leo'] }),
      now: 5,
    });
    expect(view.close).toEqual(['leo']);
    expect(view.full.activity).toEqual(activity);
    expect(view.basic).toEqual({ status: 'online', tokens: 42, at: 5 });
  });

  test('what you’re listening to goes where activity does, and follows its switch', () => {
    const listening = { title: 'Midnight City', artist: 'M83', app: 'spotify' as const };
    const on = (overrides: Partial<Settings> = {}) =>
      buildView({ status: 'idle', listening, tokens: 42, settings: settings(overrides), now: 5 });
    // Even with nothing else going on, and while idle.
    expect(on().full).toEqual({ status: 'idle', listening, tokens: 42, at: 5 });
    expect(on().basic.listening).toEqual(listening);
    const close = on({ audience: 'close', closeFriends: ['leo'] });
    expect(close.full.listening).toEqual(listening);
    expect(close.basic.listening).toBeUndefined();
    expect(
      on({ share: { ...DEFAULT_SETTINGS.share, listening: false } }).full.listening,
    ).toBeUndefined();
    expect(on({ invisible: true }).full).toEqual({ status: 'offline', at: 5 });
    // Each player has its own switch; a song from an unknown player needs both on.
    const noSpotify = { share: { ...DEFAULT_SETTINGS.share, spotify: false } };
    expect(on(noSpotify).full.listening).toBeUndefined();
    const music = { title: 'Dreams', app: 'music' as const };
    expect(
      buildView({ status: 'online', listening: music, tokens: 0, settings: settings(noSpotify) })
        .full.listening,
    ).toEqual(music);
    const unknown = { title: 'Dreams' };
    expect(
      buildView({ status: 'online', listening: unknown, tokens: 0, settings: settings(noSpotify) })
        .full.listening,
    ).toBeUndefined();
    // A song can't carry anything but its title, artist, player and Spotify id.
    expect(() =>
      assertPublic({ ...on().full, listening: { ...listening, path: '/Users/me' } } as never, []),
    ).toThrow(LeakError);
  });

  test('invisible is indistinguishable from offline, and tokens can be hidden', () => {
    const invisible = buildView({
      status: 'online',
      tokens: 42,
      settings: settings({ invisible: true }),
      now: 5,
    });
    expect(invisible).toEqual({
      full: { status: 'offline', at: 5 },
      basic: { status: 'offline', at: 5 },
      close: [],
    });
    const hidden = buildView({
      status: 'idle',
      tokens: 42,
      settings: settings({ share: { ...DEFAULT_SETTINGS.share, tokens: false } }),
      now: 5,
    });
    expect(hidden.full).toEqual({ status: 'idle', at: 5 });
  });

  test('each stat follows its switch, and only token and prompt counts reach everyone', () => {
    const tokens = { today: 10, week: 70, daily: [0, 10] };
    const prompts = { promptsToday: 3, promptsWeek: 21, prompts: 400 };
    const time = { minutes: 840, days: 9, sessions: 6, longest: 192 };
    const stats = { ...tokens, ...prompts, ...time, tool: 'codex' as const, model: 'gpt-6.1-sol' };
    const off = (...keys: (keyof Settings['share'])[]) => ({
      share: { ...DEFAULT_SETTINGS.share, ...Object.fromEntries(keys.map((k) => [k, false])) },
    });
    const view = (s: Partial<Settings>) =>
      buildView({ status: 'online', tokens: 42, stats, settings: settings(s), now: 5 });
    expect(view({}).full.stats).toEqual(stats);
    expect(view(off('tokens')).full.stats).toEqual({
      ...prompts,
      ...time,
      tool: 'codex',
      model: 'gpt-6.1-sol',
    });
    expect(view(off('prompts')).full.stats).toEqual({
      ...tokens,
      ...time,
      tool: 'codex',
      model: 'gpt-6.1-sol',
    });
    expect(view(off('time', 'tool', 'model')).full.stats).toEqual({ ...tokens, ...prompts });
    expect(view(off('tokens', 'prompts', 'time', 'tool', 'model')).full.stats).toBeUndefined();
    const close = view({ audience: 'close', closeFriends: ['leo'] });
    expect(close.full.stats).toEqual(stats);
    expect(close.basic).toEqual({
      status: 'online',
      tokens: 42,
      stats: { ...tokens, ...prompts },
      at: 5,
    });
    expect(view({ invisible: true }).full.stats).toBeUndefined();
  });

  test('a most-used model named like a local folder is dropped, not sent', () => {
    const presence: PublicPresence = {
      status: 'online',
      at: 1,
      stats: { model: 'acme-secret-v2', today: 1 },
    };
    const secrets = ['acme-secret'];
    expect(() => assertPublic(presence, secrets)).toThrow(LeakError);
    expect(withoutLocalDetails(presence, secrets)).toEqual({
      status: 'online',
      at: 1,
      stats: { today: 1 },
    });
  });

  test('nothing from a private project leaves the machine', () => {
    const s = session();
    const activity = shareable(s, { visibility: 'private' }, 'acme/secret-thing', settings());
    const view = buildView({ status: 'online', activity, tokens: 1, settings: settings() });
    const sent = JSON.stringify(view).toLowerCase();
    for (const secret of ['acme', 'secret', 'clients', '/users', 'sess-7f3a9c'])
      expect(sent).not.toContain(secret);
    expect(() => assertPublic(view.full, localSecrets([s]))).not.toThrow();
  });

  test('every folder name in a project path counts as local, and only the model is dropped for it', () => {
    const secrets = localSecrets([session({ cwd: '/Users/me/clients/acme-secret/web' })]);
    expect(secrets).toEqual(expect.arrayContaining(['clients', 'acme-secret', 'web', 'Users']));
    const presence: PublicPresence = {
      status: 'online',
      at: 1,
      activity: { tool: 'opencode', model: 'acme-secret-v2', project: { visibility: 'private' } },
    };
    expect(withoutLocalDetails(presence, secrets)).toEqual({
      status: 'online',
      at: 1,
      activity: { tool: 'opencode', project: { visibility: 'private' } },
    });
    const clean: PublicPresence = {
      status: 'online',
      at: 1,
      activity: { model: 'claude-opus-5-5' },
    };
    expect(withoutLocalDetails(clean, secrets)).toBe(clean);
  });

  test('the final check refuses extra fields and local details in the model', () => {
    const extra = { status: 'online', at: 1, cwd: '/Users/me' } as unknown as PublicPresence;
    expect(() => assertPublic(extra, [])).toThrow(LeakError);
    const leaky: PublicPresence = {
      status: 'online',
      at: 1,
      activity: { model: 'acme-secret-finetune' },
    };
    expect(() => assertPublic(leaky, localSecrets([session()]))).toThrow(LeakError);
  });
});
