import { afterEach, beforeEach, describe, expect, test } from 'bun:test';
import { PROTOCOL, type ServerFrame } from '@margin/protocol';
import { migrate, openDb } from '../src/db';
import { type Api, bundle, ciphertext, startApi, type User, uuid } from './harness';

let api: Api;
beforeEach(async () => {
  api = await startApi();
});
afterEach(async () => {
  await api.stop();
});

type Frame<T extends ServerFrame['t']> = Extract<ServerFrame, { t: T }>;
const presenceFrom =
  (handle: string) =>
  (f: ServerFrame): f is Frame<'presence'> =>
    f.t === 'presence' && f.from === handle;
const messageFrom =
  (handle: string) =>
  (f: ServerFrame): f is Frame<'message'> =>
    f.t === 'message' && f.from === handle;

describe('versions and auth', () => {
  test('reports its protocol and refuses clients on another one', async () => {
    expect((await api.call('/config')).body).toEqual({ protocol: PROTOCOL, githubClientId: null });
    const old = await api.call('/config', {
      headers: { 'x-margin-protocol': String(PROTOCOL + 1) },
    });
    expect(old.status).toBe(426);
    expect(old.body.error).toBe('Margin needs an update');
  });

  test('everything but config and sign-in needs a session', async () => {
    expect((await api.call('/friends')).status).toBe(401);
    expect((await api.call('/friends', { token: 'nope' })).status).toBe(401);
  });

  test('dev sign-in is off unless enabled', async () => {
    const prod = await startApi({ devAuth: false });
    expect((await prod.call('/auth/dev', { body: { handle: 'maya' } })).status).toBe(404);
    await prod.stop();
  });

  test('GitHub sign-in keeps one account per GitHub id and cleans the display name', async () => {
    const users: Record<string, { id: number; login: string; name: string | null }> = {
      good: { id: 7, login: 'Maya-Chen', name: '  Maya‮ Chen\u0007 ' },
      renamed: { id: 7, login: 'maya-chen', name: 'Maya C.' },
      squatter: { id: 8, login: 'maya-chen', name: null },
    };
    const gh = await startApi({ fetchGithubUser: async (token) => users[token] ?? null });

    const first = await gh.call('/auth/github', { body: { accessToken: 'good' } });
    expect(first.body).toMatchObject({ handle: 'maya-chen', name: 'Maya Chen' });
    const again = await gh.call('/auth/github', { body: { accessToken: 'renamed' } });
    expect((await gh.call('/me', { token: again.body.token })).body.handle).toBe('maya-chen');

    expect((await gh.call('/auth/github', { body: { accessToken: 'squatter' } })).status).toBe(409);
    expect((await gh.call('/auth/github', { body: { accessToken: 'unknown' } })).status).toBe(401);
    expect((await gh.call('/auth/github', { body: {} })).status).toBe(400);
    await gh.stop();
  });

  test('signing out ends that session and closes its socket', async () => {
    const maya = await api.user('maya');
    const socket = await maya.connect();
    expect((await maya.call('/auth/logout', { method: 'POST' })).status).toBe(200);
    expect((await socket.closed()).code).toBe(4001);
    expect((await maya.call('/me')).status).toBe(401);
  });
});

describe('friends', () => {
  test('request, accept, list with names, remove', async () => {
    const maya = await api.user('maya', 'Maya Chen');
    const leo = await api.user('leo');
    const leoSocket = await leo.connect();

    expect((await maya.call('/friends/requests', { body: { handle: 'leo' } })).body.status).toBe(
      'requested',
    );
    await leoSocket.next((f) => f.t === 'friends-changed');
    expect((await leo.call('/friends/requests')).body).toEqual({
      incoming: ['maya'],
      outgoing: [],
    });
    expect((await maya.call('/friends/requests')).body).toEqual({
      incoming: [],
      outgoing: ['leo'],
    });

    expect((await leo.call('/friends/requests/maya/accept', { method: 'POST' })).body.status).toBe(
      'friends',
    );
    expect((await leo.call('/friends')).body).toEqual({
      friends: [{ handle: 'maya', name: 'Maya Chen' }],
    });
    expect((await maya.call('/friends')).body).toEqual({ friends: [{ handle: 'leo' }] });

    await maya.call('/friends/leo', { method: 'DELETE' });
    expect((await leo.call('/friends')).body.friends).toEqual([]);
  });

  test('a mutual request makes friends at once', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await maya.call('/friends/requests', { body: { handle: 'leo' } });
    expect((await leo.call('/friends/requests', { body: { handle: 'maya' } })).body.status).toBe(
      'friends',
    );
    expect((await maya.call('/friends/requests')).body).toEqual({ incoming: [], outgoing: [] });
  });

  test('requests sent at the same moment make friends, not two crossed requests', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await Promise.all([
      maya.call('/friends/requests', { body: { handle: 'leo' } }),
      leo.call('/friends/requests', { body: { handle: 'maya' } }),
    ]);
    expect(
      (await maya.call('/friends')).body.friends.map((f: { handle: string }) => f.handle),
    ).toEqual(['leo']);
    expect((await maya.call('/friends/requests')).body).toEqual({ incoming: [], outgoing: [] });
    expect((await leo.call('/friends/requests')).body).toEqual({ incoming: [], outgoing: [] });
  });

  test('crossed requests left by the old race are made into friendships', async () => {
    const sql = openDb();
    await migrate(sql);
    const now = Date.now();
    await sql`INSERT INTO friend_requests ${sql([
      { from_id: 'a', to_id: 'b', created_at: now },
      { from_id: 'b', to_id: 'a', created_at: now },
      { from_id: 'a', to_id: 'c', created_at: now },
    ])}`;
    // Runs the migration that fixed them (the seventh) again.
    await sql`DELETE FROM schema_migrations WHERE version = 7`;
    await migrate(sql);
    const friendships: unknown = await sql`SELECT a_id, b_id FROM friendships ORDER BY a_id`;
    expect(friendships).toEqual([
      { a_id: 'a', b_id: 'b' },
      { a_id: 'b', b_id: 'a' },
    ]);
    const left: unknown = await sql`SELECT from_id, to_id FROM friend_requests`;
    expect(left).toEqual([{ from_id: 'a', to_id: 'c' }]);
    await sql.close();
  });

  test('declining clears the request for both', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await maya.call('/friends/requests', { body: { handle: 'leo' } });
    await leo.call('/friends/requests/maya', { method: 'DELETE' });
    expect((await maya.call('/friends/requests')).body.outgoing).toEqual([]);
    expect((await leo.call('/friends/requests/maya/accept', { method: 'POST' })).status).toBe(404);
  });

  test('a block looks exactly like an unknown handle', async () => {
    const maya = await api.user('maya');
    const troll = await api.user('troll');
    await api.befriend(maya, troll);
    await maya.call('/blocks/troll', { method: 'POST' });

    const blocked = await troll.call('/friends/requests', { body: { handle: 'maya' } });
    const unknown = await troll.call('/friends/requests', { body: { handle: 'nobody-here' } });
    expect(blocked).toEqual(unknown);
    expect((await troll.call('/friends')).body.friends).toEqual([]);
  });

  test('rejects malformed handles before touching the database', async () => {
    const maya = await api.user('maya');
    for (const handle of ['../admin', 'Maya', 'a b', '']) {
      expect((await maya.call('/friends/requests', { body: { handle } })).status).toBe(400);
    }
    expect((await maya.call('/friends/..%2Fadmin', { method: 'DELETE' })).status).toBe(404);
  });
});

describe('keys', () => {
  test('only friends get a bundle, and each fetch uses up one prekey', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const stranger = await api.user('stranger');
    expect((await maya.call('/keys', { method: 'PUT', body: bundle(3) })).body.remaining).toBe(3);

    expect((await stranger.call('/keys/maya')).status).toBe(404);
    await api.befriend(maya, leo);
    const ids = [];
    for (let i = 0; i < 4; i++) ids.push((await leo.call('/keys/maya')).body.preKeys[0]?.keyId);
    expect(ids).toEqual([1, 2, 3, undefined]);
    expect((await maya.call('/keys/count')).body.remaining).toBe(0);
  });

  test('warns the owner when prekeys run low', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    await maya.call('/keys', { method: 'PUT', body: bundle(20) });
    const socket = await maya.connect();
    await leo.call('/keys/maya');
    expect(await socket.next((f) => f.t === 'prekeys-low')).toEqual({
      t: 'prekeys-low',
      remaining: 19,
    });
  });

  test('top-ups are capped at 200', async () => {
    const maya = await api.user('maya');
    await maya.call('/keys', { method: 'PUT', body: bundle(150) });
    const more = bundle(100, 1000).preKeys;
    expect((await maya.call('/keys/prekeys', { body: { preKeys: more } })).body.remaining).toBe(
      200,
    );
    expect(
      (await maya.call('/keys/prekeys', { body: { preKeys: bundle(201).preKeys } })).status,
    ).toBe(400);
  });

  test('a new sign-in moves the account to its key; an older session cannot', async () => {
    const old = await api.user('maya');
    const first = bundle(3);
    await old.call('/keys', { method: 'PUT', body: first });
    await api.sql`UPDATE sessions SET created_at = ${Date.now() - 11 * 60_000}`;
    expect((await old.call('/keys', { method: 'PUT', body: bundle() })).status).toBe(409);
    expect(
      (await old.call('/keys', { method: 'PUT', body: bundle(5, 1, first.identityKey) })).status,
    ).toBe(200);

    // Waiting for the old key: a message and a receipt from Leo (online), a message from
    // Jules (offline by the time the account moves).
    const leo = await api.user('leo');
    const jules = await api.user('jules');
    await api.befriend(old, leo);
    await api.befriend(old, jules);
    const oldSocket = await old.connect();
    const [l, j] = [await leo.connect(), await jules.connect()];
    const [fromLeo, receipt, fromJules] = [uuid(), uuid(), uuid()];
    l.send({ t: 'send', id: fromLeo, to: 'maya', ciphertext });
    l.send({ t: 'send', id: receipt, to: 'maya', ciphertext, control: true });
    j.send({ t: 'send', id: fromJules, to: 'maya', ciphertext });
    await j.next((f) => f.t === 'accepted');
    j.ws.close();
    await j.closed();
    await Bun.sleep(50);

    const moved = await api.user('maya');
    const second = bundle(4, 100);
    expect((await moved.call('/keys', { method: 'PUT', body: second })).body.remaining).toBe(4);
    expect((await oldSocket.closed()).code).toBe(4003);
    expect((await old.call('/me')).status).toBe(401);
    expect((await moved.call('/me')).status).toBe(200);

    const fetched = (await leo.call('/keys/maya')).body;
    expect(fetched.identityKey).toBe(second.identityKey);
    expect(fetched.preKeys[0].keyId).toBeGreaterThanOrEqual(100);

    // Each unread message is asked for again; the receipt just goes.
    expect(await l.next((f) => f.t === 'reset')).toEqual({ t: 'reset', from: 'maya', id: fromLeo });
    expect(await l.unexpected((f) => f.t === 'reset')).toEqual([]);
    const julesBack = await jules.connect();
    expect(await julesBack.next((f) => f.t === 'reset')).toEqual({
      t: 'reset',
      from: 'maya',
      id: fromJules,
    });
    const m = await moved.connect();
    expect(await m.unexpected((f) => f.t === 'message' || f.t === 'control')).toEqual([]);
  });

  test('rejects malformed bundles', async () => {
    const maya = await api.user('maya');
    const bad = { ...bundle(), identityKey: 'not base64!' };
    expect((await maya.call('/keys', { method: 'PUT', body: bad })).status).toBe(400);
  });
});

describe('presence', () => {
  test('friends see it, strangers do not, and extra fields are dropped', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const stranger = await api.user('stranger');
    await api.befriend(maya, leo);
    const [m, l, s] = [await maya.connect(), await leo.connect(), await stranger.connect()];

    m.send({
      t: 'presence',
      presence: {
        status: 'online',
        at: 1,
        tokens: 42,
        cwd: '/Users/maya/secret',
        activity: { tool: 'codex' },
      },
    });
    expect(await l.next(presenceFrom('maya'))).toEqual({
      t: 'presence',
      from: 'maya',
      presence: { status: 'online', at: 1, tokens: 42, activity: { tool: 'codex' } },
    });
    expect(await s.unexpected(presenceFrom('maya'))).toEqual([]);
  });

  test('a friend who connects later gets the current presence', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const m = await maya.connect();
    const sentinel = await leo.connect();
    m.send({ t: 'presence', presence: { status: 'idle', at: 5 } });
    await sentinel.next(presenceFrom('maya'));

    const later = await leo.connect();
    expect((await later.next(presenceFrom('maya'))).presence).toEqual({ status: 'idle', at: 5 });
  });

  test('close friends see activity, others only the basic view, even when sent back to back', async () => {
    const maya = await api.user('maya');
    const close = await api.user('close');
    const other = await api.user('other');
    await api.befriend(maya, close);
    await api.befriend(maya, other);
    const m = await maya.connect();
    const [c, o] = [await close.connect(), await other.connect()];

    const full = { status: 'online' as const, at: 2, activity: { tool: 'claude-code' as const } };
    m.send({ t: 'presence', presence: full, to: ['close'] });
    m.send({ t: 'presence', presence: { status: 'online', at: 2 } });

    expect((await c.next(presenceFrom('maya'))).presence).toEqual(full);
    expect((await o.next(presenceFrom('maya'))).presence).toEqual({ status: 'online', at: 2 });
    expect(await c.unexpected(presenceFrom('maya'))).toEqual([]);
  });

  test('an invisible friend is never seen connecting, staying or leaving', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const l = await leo.connect();
    const m = await maya.connect();

    // Invisible from the start, with the 30-second repeats: nothing reaches Leo.
    m.send({ t: 'presence', presence: { status: 'offline', at: 1 } });
    m.send({ t: 'presence', presence: { status: 'offline', at: 2 } });
    expect(await l.unexpected(presenceFrom('maya'))).toEqual([]);
    const later = await leo.connect();
    expect(await later.unexpected(presenceFrom('maya'))).toEqual([]);

    // Going online and then invisible is news once.
    m.send({ t: 'presence', presence: { status: 'online', at: 3 } });
    expect((await l.next(presenceFrom('maya'))).presence).toEqual({ status: 'online', at: 3 });
    m.send({ t: 'presence', presence: { status: 'offline', at: 4 } });
    expect((await l.next(presenceFrom('maya'))).presence).toEqual({ status: 'offline', at: 4 });
    m.send({ t: 'presence', presence: { status: 'offline', at: 5 } });
    m.ws.close();
    expect(await l.unexpected(presenceFrom('maya'))).toEqual([]);
  });

  test('an empty close-friends list ends their view, so they see invisible too', async () => {
    const maya = await api.user('maya');
    const close = await api.user('close');
    await api.befriend(maya, close);
    const m = await maya.connect();
    const c = await close.connect();

    const full = { status: 'online' as const, at: 2, activity: { tool: 'claude-code' as const } };
    m.send({ t: 'presence', presence: full, to: ['close'] });
    m.send({ t: 'presence', presence: { status: 'online', at: 2 } });
    expect((await c.next(presenceFrom('maya'))).presence).toEqual(full);

    m.send({ t: 'presence', presence: { status: 'offline', at: 3 }, to: [] });
    m.send({ t: 'presence', presence: { status: 'offline', at: 3 } });
    expect((await c.next(presenceFrom('maya'))).presence).toEqual({ status: 'offline', at: 3 });
    const later = await close.connect();
    expect(await later.unexpected(presenceFrom('maya'))).toEqual([]);
  });

  test('friends see offline when the last socket closes', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const l = await leo.connect();
    const m = await maya.connect();
    m.send({ t: 'presence', presence: { status: 'online', at: 1 } });
    await l.next(presenceFrom('maya'));
    m.ws.close();
    const frame = await l.next(presenceFrom('maya'));
    expect(frame.t === 'presence' && frame.presence.status).toBe('offline');
  });

  test('invalid frames get an error, not a crash', async () => {
    const maya = await api.user('maya');
    const m = await maya.connect();
    m.send({ t: 'presence', presence: { status: 'dancing', at: 1 } });
    expect(await m.next((f) => f.t === 'error')).toEqual({ t: 'error', error: 'invalid frame' });
    m.ws.send('not json');
    m.send({ t: 'presence', presence: { status: 'online', at: 1 } });
    expect(await m.unexpected((f) => f.t === 'error')).toEqual([]);
  });

  test('a ping is answered with a pong', async () => {
    const maya = await api.user('maya');
    const m = await maya.connect();
    m.send({ t: 'ping' });
    expect(await m.next((f) => f.t === 'pong')).toEqual({ t: 'pong' });
  });
});

describe('resend requests', () => {
  const resetFrom = (handle: string) => (f: ServerFrame) => f.t === 'reset' && f.from === handle;

  test('reach the sender at once, or when they next connect, and only between friends', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const stranger = await api.user('stranger');
    await api.befriend(maya, leo);
    const [m, l, s] = [await maya.connect(), await leo.connect(), await stranger.connect()];
    const [live, later] = [uuid(), uuid()];

    l.send({ t: 'reset', to: 'maya', id: live });
    expect(await m.next(resetFrom('leo'))).toEqual({ t: 'reset', from: 'leo', id: live });

    m.ws.close();
    await m.closed();
    l.send({ t: 'reset', to: 'maya', id: later });
    s.send({ t: 'reset', to: 'maya', id: uuid() });
    await Bun.sleep(50);
    const back = await maya.connect();
    expect(await back.next(resetFrom('leo'))).toEqual({ t: 'reset', from: 'leo', id: later });
    expect(await back.unexpected((f) => f.t === 'reset')).toEqual([]);
    // Delivered once.
    const again = await maya.connect();
    expect(await again.unexpected((f) => f.t === 'reset')).toEqual([]);
  });
});

describe('messages', () => {
  test('delivered live, with the sender set by the server', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const [m, l] = [await maya.connect(), await leo.connect()];
    const id = uuid();

    m.send({ t: 'send', id, to: 'leo', ciphertext, from: 'someone-else' });
    expect(await m.next((f) => f.t === 'accepted')).toEqual({ t: 'accepted', id });
    const delivered = await l.next(messageFrom('maya'));
    expect(delivered).toMatchObject({ t: 'message', id, from: 'maya', ciphertext });
  });

  test('queued while offline, delivered on connect, kept until acked', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const m = await maya.connect();
    const id = uuid();
    m.send({ t: 'send', id, to: 'leo', ciphertext });
    await m.next((f) => f.t === 'accepted');

    const first = await leo.connect();
    expect((await first.next(messageFrom('maya'))).t === 'message').toBe(true);
    first.ws.close();
    await first.closed();

    // Not acked: delivered again.
    const second = await leo.connect();
    await second.next(messageFrom('maya'));
    second.send({ t: 'ack', id });
    await Bun.sleep(50);
    second.ws.close();
    await second.closed();

    const third = await leo.connect();
    expect(await third.unexpected(messageFrom('maya'))).toEqual([]);
  });

  test('a flood of messages is cut off at 60 a minute, while receipts keep their own budget', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const m = await maya.connect();
    for (let i = 0; i < 60; i++) {
      const id = uuid();
      m.send({ t: 'send', id, to: 'leo', ciphertext });
      await m.next((f) => f.t === 'accepted' && f.id === id);
    }
    const over = uuid();
    m.send({ t: 'send', id: over, to: 'leo', ciphertext });
    expect(await m.next((f) => f.t === 'rejected' && f.id === over)).toMatchObject({
      error: 'rate limited',
    });
    const receipt = uuid();
    m.send({ t: 'send', id: receipt, to: 'leo', ciphertext, control: true });
    expect(await m.next((f) => f.t === 'accepted' && f.id === receipt)).toBeTruthy();
  });

  test('a friend can only queue so much while you are away', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const [{ id: from }] = await api.sql`SELECT id FROM accounts WHERE handle = 'maya'`;
    const [{ id: to }] = await api.sql`SELECT id FROM accounts WHERE handle = 'leo'`;
    for (let i = 0; i < 500; i++) {
      await api.sql`INSERT INTO queued_messages ${api.sql({
        id: uuid(),
        to_id: to,
        from_id: from,
        sent_at: Date.now(),
        ciphertext: JSON.stringify(ciphertext),
        control: false,
      })}`;
    }
    const m = await maya.connect();
    const id = uuid();
    m.send({ t: 'send', id, to: 'leo', ciphertext });
    expect(await m.next((f) => f.t === 'rejected' && f.id === id)).toMatchObject({
      error: 'queue full',
    });
  });

  test('an account can hold only so many connections at once', async () => {
    const maya = await api.user('maya');
    for (let i = 0; i < 10; i++) await maya.connect();
    await expect(maya.connect()).rejects.toBeDefined();
  });

  test('a control is delivered as its own frame, live and from the queue', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    const m = await maya.connect();
    const queued = uuid();
    m.send({ t: 'send', id: queued, to: 'leo', ciphertext, control: true });
    await m.next((f) => f.t === 'accepted');
    const l = await leo.connect();
    expect(await l.next((f) => f.t === 'control')).toMatchObject({ id: queued, from: 'maya' });
    const live = uuid();
    m.send({ t: 'send', id: live, to: 'leo', ciphertext, control: true });
    expect(await l.next((f) => f.t === 'control' && f.id === live)).toMatchObject({ from: 'maya' });
    expect(await l.unexpected(messageFrom('maya'))).toEqual([]);
  });

  test('a retry of the same id is accepted once; someone else reusing it is rejected', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const sam = await api.user('sam');
    await api.befriend(maya, leo);
    await api.befriend(sam, leo);
    const [m, s] = [await maya.connect(), await sam.connect()];
    const id = uuid();

    m.send({ t: 'send', id, to: 'leo', ciphertext });
    m.send({ t: 'send', id, to: 'leo', ciphertext });
    await m.next((f) => f.t === 'accepted');
    await m.next((f) => f.t === 'accepted');
    s.send({ t: 'send', id, to: 'leo', ciphertext });
    expect(await s.next((f) => f.t === 'rejected')).toEqual({
      t: 'rejected',
      id,
      error: 'duplicate id',
    });

    const l = await leo.connect();
    await l.next(messageFrom('maya'));
    expect(await l.unexpected((f) => f.t === 'message')).toEqual([]);
  });

  test('only friends can be messaged, and acks only touch your own queue', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const stranger = await api.user('stranger');
    await api.befriend(maya, leo);
    const s = await stranger.connect();
    const strangerId = uuid();
    s.send({ t: 'send', id: strangerId, to: 'leo', ciphertext });
    expect(await s.next((f) => f.t === 'rejected')).toMatchObject({ error: 'not a friend' });

    const m = await maya.connect();
    const id = uuid();
    m.send({ t: 'send', id, to: 'leo', ciphertext });
    await m.next((f) => f.t === 'accepted');
    s.send({ t: 'ack', id });
    await Bun.sleep(50);
    const l = await leo.connect();
    expect((await l.next(messageFrom('maya'))).t).toBe('message');
  });

  test('blocking drops what the blocked person queued', async () => {
    const maya = await api.user('maya');
    const troll = await api.user('troll');
    await api.befriend(maya, troll);
    const t = await troll.connect();
    t.send({ t: 'send', id: uuid(), to: 'maya', ciphertext });
    await t.next((f) => f.t === 'accepted');
    await maya.call('/blocks/troll', { method: 'POST' });
    const m = await maya.connect();
    expect(await m.unexpected(messageFrom('troll'))).toEqual([]);
  });

  test('undelivered ciphertext expires', async () => {
    const short = await startApi({ retentionMs: 50 });
    const maya = await short.user('maya');
    const leo = await short.user('leo');
    await short.befriend(maya, leo);
    const m = await maya.connect();
    m.send({ t: 'send', id: uuid(), to: 'leo', ciphertext });
    await m.next((f) => f.t === 'accepted');
    await Bun.sleep(100);
    const l = await leo.connect();
    expect(await l.unexpected(messageFrom('maya'))).toEqual([]);
    await short.stop();
  });
});

describe('groups', () => {
  const create = async (owner: User, members: string[]) => {
    const id = uuid();
    const reply = await owner.call('/groups', { body: { id, members } });
    if (reply.status !== 200) throw new Error(`create group: ${JSON.stringify(reply.body)}`);
    return id;
  };
  const membersOf = async (user: User, id: string) =>
    (await user.call('/groups')).body.groups
      .find((g: { id: string }) => g.id === id)
      ?.members.toSorted();
  const controlFrom =
    (handle: string) =>
    (f: ServerFrame): f is Frame<'control'> =>
      f.t === 'control' && f.from === handle;

  // Maya is friends with Leo and Sam, who aren't friends with each other.
  async function trio() {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const sam = await api.user('sam');
    await api.befriend(maya, leo);
    await api.befriend(maya, sam);
    return { maya, leo, sam };
  }

  test('made with your friends, listed for every member, who are each told', async () => {
    const { maya, leo, sam } = await trio();
    const [l, s] = [await leo.connect(), await sam.connect()];
    const id = await create(maya, ['leo', 'sam']);
    await l.next((f) => f.t === 'groups-changed');
    await s.next((f) => f.t === 'groups-changed');
    for (const user of [maya, leo, sam]) {
      expect(await membersOf(user, id)).toEqual(['leo', 'maya', 'sam']);
    }

    expect((await maya.call('/groups', { body: { id, members: ['leo', 'sam'] } })).status).toBe(
      409,
    );
    const again = { id: uuid(), members: ['leo', 'leo'] };
    expect((await maya.call('/groups', { body: again })).status).toBe(400);
    const self = { id: uuid(), members: ['leo', 'maya'] };
    expect((await maya.call('/groups', { body: self })).status).toBe(400);
  });

  test('only with friends', async () => {
    const { leo } = await trio();
    await api.user('stranger');
    const id = uuid();
    const reply = await leo.call('/groups', { body: { id, members: ['maya', 'stranger'] } });
    expect(reply.status).toBe(404);
    expect((await leo.call('/groups')).body.groups).toEqual([]);
  });

  test('any member adds their own friends', async () => {
    const { maya, leo, sam } = await trio();
    const kai = await api.user('kai');
    const stranger = await api.user('stranger');
    await api.befriend(leo, kai);
    const id = await create(maya, ['leo', 'sam']);
    const k = await kai.connect();

    expect((await leo.call(`/groups/${id}/members`, { body: { handle: 'kai' } })).status).toBe(200);
    await k.next((f) => f.t === 'groups-changed');
    expect(await membersOf(kai, id)).toEqual(['kai', 'leo', 'maya', 'sam']);
    expect((await leo.call(`/groups/${id}/members`, { body: { handle: 'kai' } })).status).toBe(409);

    // Sam can only add his own friends, and nobody outside the group can add to it.
    await api.befriend(stranger, kai);
    expect((await sam.call(`/groups/${id}/members`, { body: { handle: 'stranger' } })).status).toBe(
      404,
    );
    const outside = await stranger.call(`/groups/${id}/members`, { body: { handle: 'kai' } });
    expect(outside.status).toBe(404);
  });

  test('holds at most 16', async () => {
    const maya = await api.user('maya');
    const handles = [];
    for (let i = 0; i < 16; i++) {
      const friend = await api.user(`friend-${i}`);
      await api.befriend(maya, friend);
      handles.push(friend.handle);
    }
    const tooMany = { id: uuid(), members: handles };
    expect((await maya.call('/groups', { body: tooMany })).status).toBe(400);
    const id = await create(maya, handles.slice(0, 15));
    const add = await maya.call(`/groups/${id}/members`, { body: { handle: handles[15] } });
    expect(add).toEqual({ status: 409, body: { error: 'group is full' } });
  });

  test('members who are not friends reach each other only through the group, while both are in it', async () => {
    const { maya, leo, sam } = await trio();
    await sam.call('/keys', { method: 'PUT', body: bundle(3) });
    const id = await create(maya, ['leo', 'sam']);
    const [l, s] = [await leo.connect(), await sam.connect()];

    const direct = uuid();
    l.send({ t: 'send', id: direct, to: 'sam', ciphertext, control: true });
    expect(await l.next((f) => f.t === 'rejected' && f.id === direct)).toMatchObject({
      error: 'not a friend',
    });
    const asChat = uuid();
    l.send({ t: 'send', id: asChat, to: 'sam', ciphertext, group: id });
    expect(await l.next((f) => f.t === 'rejected' && f.id === asChat)).toMatchObject({
      error: 'invalid frame',
    });

    const live = uuid();
    l.send({ t: 'send', id: live, to: 'sam', ciphertext, control: true, group: id });
    await l.next((f) => f.t === 'accepted' && f.id === live);
    expect(await s.next(controlFrom('leo'))).toMatchObject({ id: live, group: id, ciphertext });
    expect((await leo.call('/keys/sam')).status).toBe(200);
    s.send({ t: 'reset', to: 'leo', id: live });
    expect(await l.next((f) => f.t === 'reset')).toEqual({ t: 'reset', from: 'sam', id: live });

    // Queued for Sam while he's away, then he's removed: it never arrives.
    s.ws.close();
    await s.closed();
    const queued = uuid();
    l.send({ t: 'send', id: queued, to: 'sam', ciphertext, control: true, group: id });
    await l.next((f) => f.t === 'accepted' && f.id === queued);
    expect((await maya.call(`/groups/${id}/members/sam`, { method: 'DELETE' })).status).toBe(200);
    const back = await sam.connect();
    expect(await back.unexpected(controlFrom('leo'))).toEqual([]);

    const after = uuid();
    l.send({ t: 'send', id: after, to: 'sam', ciphertext, control: true, group: id });
    expect(await l.next((f) => f.t === 'rejected' && f.id === after)).toMatchObject({
      error: 'not a member',
    });
    expect((await leo.call('/keys/sam')).status).toBe(404);
  });

  test('queued group copies are delivered with their group', async () => {
    const { maya, leo } = await trio();
    const id = await create(maya, ['leo', 'sam']);
    const m = await maya.connect();
    const message = uuid();
    m.send({ t: 'send', id: message, to: 'leo', ciphertext, control: true, group: id });
    await m.next((f) => f.t === 'accepted');
    const l = await leo.connect();
    expect(await l.next(controlFrom('maya'))).toMatchObject({ id: message, group: id });
  });

  test('leaving, and the group goes when the last member does', async () => {
    const { maya, leo, sam } = await trio();
    const id = await create(maya, ['leo', 'sam']);
    const m = await maya.connect();
    expect((await sam.call(`/groups/${id}/members/sam`, { method: 'DELETE' })).status).toBe(200);
    await m.next((f) => f.t === 'groups-changed');
    expect((await sam.call('/groups')).body.groups).toEqual([]);
    expect(await membersOf(maya, id)).toEqual(['leo', 'maya']);
    expect((await sam.call(`/groups/${id}/members/leo`, { method: 'DELETE' })).status).toBe(404);

    await leo.call(`/groups/${id}/members/leo`, { method: 'DELETE' });
    await maya.call(`/groups/${id}/members/maya`, { method: 'DELETE' });
    const [row] = await api.sql`SELECT COUNT(*) AS n FROM groups`;
    expect(Number(row.n)).toBe(0);
  });

  test('a block between members drops what they send, without either being told', async () => {
    const { maya, leo, sam } = await trio();
    await leo.call('/keys', { method: 'PUT', body: bundle(3) });
    const id = await create(maya, ['leo', 'sam']);
    await leo.call('/blocks/sam', { method: 'POST' });
    const [l, s] = [await leo.connect(), await sam.connect()];

    const blocked = uuid();
    s.send({ t: 'send', id: blocked, to: 'leo', ciphertext, control: true, group: id });
    expect(await s.next((f) => f.t === 'accepted' && f.id === blocked)).toBeTruthy();
    const back = uuid();
    l.send({ t: 'send', id: back, to: 'sam', ciphertext, control: true, group: id });
    expect(await l.next((f) => f.t === 'accepted' && f.id === back)).toBeTruthy();
    expect(await l.unexpected(controlFrom('sam'))).toEqual([]);
    expect(await s.unexpected(controlFrom('leo'))).toEqual([]);
    expect((await sam.call('/keys/leo')).status).toBe(200);

    // Both stay members, and nothing waits for Leo either.
    expect(await membersOf(sam, id)).toEqual(['leo', 'maya', 'sam']);
    const later = await leo.connect();
    expect(await later.unexpected(controlFrom('sam'))).toEqual([]);
  });

  test('keys only for friends and fellow members', async () => {
    const { maya, leo, sam } = await trio();
    const stranger = await api.user('stranger');
    await sam.call('/keys', { method: 'PUT', body: bundle(3) });
    expect((await leo.call('/keys/sam')).status).toBe(404);
    await create(maya, ['leo', 'sam']);
    expect((await leo.call('/keys/sam')).status).toBe(200);
    expect((await stranger.call('/keys/sam')).status).toBe(404);
    expect((await sam.call('/keys/sam')).status).toBe(404);
  });

  test('a message to the group counts once: copies have their own budget', async () => {
    const { maya, leo } = await trio();
    const id = await create(maya, ['leo', 'sam']);
    const l = await leo.connect();
    // 60 messages to each of 16 members a minute.
    let last = '';
    for (let i = 0; i < 960; i++) {
      last = uuid();
      l.send({
        t: 'send',
        id: last,
        to: i % 2 ? 'sam' : 'maya',
        ciphertext,
        control: true,
        group: id,
      });
    }
    await l.next((f) => f.t === 'accepted' && f.id === last, 10_000);
    const over = uuid();
    l.send({ t: 'send', id: over, to: 'maya', ciphertext, control: true, group: id });
    expect(await l.next((f) => f.t === 'rejected' && f.id === over)).toMatchObject({
      error: 'rate limited',
    });
    expect(await l.unexpected((f) => f.t === 'rejected' && f.id !== over)).toEqual([]);

    const direct = uuid();
    l.send({ t: 'send', id: direct, to: 'maya', ciphertext });
    expect(await l.next((f) => f.t === 'accepted' && f.id === direct)).toBeTruthy();
  });

  test('deleting an account takes it out of its groups', async () => {
    const { maya, leo } = await trio();
    const id = await create(maya, ['leo', 'sam']);
    const l = await leo.connect();
    await maya.call('/me', { method: 'DELETE' });
    await l.next((f) => f.t === 'groups-changed');
    expect(await membersOf(leo, id)).toEqual(['leo', 'sam']);
  });
});

describe('account', () => {
  test('export lists what the server holds, without message contents or private keys', async () => {
    const maya = await api.user('maya', 'Maya Chen');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    await maya.call('/keys', { method: 'PUT', body: bundle(3) });
    await maya.call('/reports', { body: { handle: 'leo', reason: 'spam' } });

    const { body } = await maya.call('/me/export');
    expect(body).toMatchObject({
      account: { handle: 'maya', name: 'Maya Chen', githubId: null },
      friends: ['leo'],
      requests: { incoming: [], outgoing: [] },
      blocked: [],
      reports: [{ handle: 'leo', reason: 'spam' }],
      keys: { oneTimePrekeys: 3 },
      sessions: 1,
      queuedMessages: 0,
    });
  });

  test('deleting removes everything and frees the handle', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    await api.befriend(maya, leo);
    await maya.call('/keys', { method: 'PUT', body: bundle(3) });
    const l = await leo.connect();
    const m = await maya.connect();
    m.send({ t: 'send', id: uuid(), to: 'leo', ciphertext });
    await m.next((f) => f.t === 'accepted');
    await l.next(messageFrom('maya'));

    expect((await maya.call('/me', { method: 'DELETE' })).status).toBe(200);
    expect((await m.closed()).code).toBe(4002);
    await l.next((f) => f.t === 'friends-changed');
    expect((await leo.call('/friends')).body.friends).toEqual([]);
    expect((await maya.call('/me')).status).toBe(401);

    for (const table of [
      'accounts',
      'sessions',
      'key_bundles',
      'one_time_prekeys',
      'friendships',
      'queued_messages',
    ]) {
      const [row] = await api.sql.unsafe(`SELECT COUNT(*) AS n FROM ${table}`);
      expect([table, Number(row.n)]).toEqual([
        table,
        table === 'accounts' || table === 'sessions' ? 1 : 0,
      ]);
    }
    expect((await api.user('maya')).handle).toBe('maya');
  });
});

describe('global', () => {
  const said =
    (text: string) =>
    (f: ServerFrame): f is Frame<'global'> =>
      f.t === 'global' && f.message.text === text;

  test('a message reaches everyone online, friends or not, and stays in the history', async () => {
    const maya = await api.user('maya', 'Maya Chen');
    const stranger = await api.user('stranger');
    const socket = await stranger.connect();
    const own = await maya.connect();
    const sent = await maya.call('/global', { body: { id: uuid(), text: 'hello everyone' } });
    expect(sent.status).toBe(200);
    expect(sent.body).toMatchObject({ from: 'maya', name: 'Maya Chen', text: 'hello everyone' });
    expect((await socket.next(said('hello everyone'))).message.from).toBe('maya');
    await own.next(said('hello everyone'));
    const history = (await stranger.call('/global')).body.messages;
    expect(history.map((m: { text: string }) => m.text)).toEqual(['hello everyone']);
  });

  test('slow mode: one message every 5 seconds', async () => {
    const maya = await api.user('maya');
    expect((await maya.call('/global', { body: { id: uuid(), text: 'one' } })).status).toBe(200);
    const again = await maya.call('/global', { body: { id: uuid(), text: 'two' } });
    expect(again.status).toBe(429);
    expect(again.body.error).toBe('slow down');
  });

  test('one line of up to 500 characters', async () => {
    const maya = await api.user('maya');
    for (const text of ['', 'a\nb', 'x'.repeat(501), 'a‮b']) {
      expect((await maya.call('/global', { body: { id: uuid(), text } })).status).toBe(400);
    }
    // Emoji joined with a zero-width joiner are fine.
    expect((await maya.call('/global', { body: { id: uuid(), text: '😵‍💫 ❤️‍🔥' } })).status).toBe(
      200,
    );
  });

  test('blocking hides messages both ways, live and in the history', async () => {
    const maya = await api.user('maya');
    const troll = await api.user('troll');
    await maya.call('/blocks/troll', { method: 'POST' });
    const mayaSocket = await maya.connect();
    const trollSocket = await troll.connect();
    await troll.call('/global', { body: { id: uuid(), text: 'from troll' } });
    await maya.call('/global', { body: { id: uuid(), text: 'from maya' } });
    expect(await mayaSocket.unexpected(said('from troll'))).toEqual([]);
    expect(await trollSocket.unexpected(said('from maya'))).toEqual([]);
    const texts = (who: typeof maya) =>
      who.call('/global').then((r) => r.body.messages.map((m: { text: string }) => m.text));
    expect(await texts(maya)).toEqual(['from maya']);
    expect(await texts(troll)).toEqual(['from troll']);
  });

  test('only the newest 500 are kept', async () => {
    const maya = await api.user('maya');
    const account = (await api.sql`SELECT id FROM accounts WHERE handle = 'maya'`)[0].id;
    for (let i = 0; i < 500; i++) {
      await api.sql`INSERT INTO global_messages ${api.sql({ id: uuid(), account_id: account, text: `old ${i}`, sent_at: i + 1 })}`;
    }
    await maya.call('/global', { body: { id: uuid(), text: 'newest' } });
    const messages = (await maya.call('/global')).body.messages;
    expect(messages.length).toBe(500);
    expect(messages[0].text).toBe('old 1');
    expect(messages.at(-1).text).toBe('newest');
  });

  test('a report keeps the words; deleting your account deletes what you said', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const id = uuid();
    await maya.call('/global', { body: { id, text: 'something rude' } });
    expect((await leo.call('/global/reports', { body: { id } })).status).toBe(200);
    expect((await leo.call('/global/reports', { body: { id: uuid() } })).status).toBe(404);
    const [report] = await api.sql`SELECT reason FROM reports`;
    expect(report.reason).toBe('Global message: something rude');
    await maya.call('/me', { method: 'DELETE' });
    expect((await leo.call('/global')).body.messages).toEqual([]);
  });

  test('reactions: one each, live to everyone, kept in the history, hidden by a block', async () => {
    const maya = await api.user('maya');
    const leo = await api.user('leo');
    const troll = await api.user('troll');
    const id = uuid();
    await maya.call('/global', { body: { id, text: 'shipped it' } });
    const socket = await maya.connect();
    const reacted =
      (emoji: string | null) =>
      (f: ServerFrame): f is Frame<'global-reaction'> =>
        f.t === 'global-reaction' && f.id === id && f.emoji === emoji;
    const react = (who: typeof maya, emoji: string | null) =>
      who.call('/global/reactions', { body: { id, emoji } });

    expect((await react(leo, '🔥')).status).toBe(200);
    expect((await socket.next(reacted('🔥'))).by).toBe('leo');
    // Another replaces it; the same person never has two.
    await react(leo, '👍🏽');
    await socket.next(reacted('👍🏽'));
    await react(troll, '❤️');
    const reactions = async (who: typeof maya) =>
      (await who.call('/global')).body.messages.find((m: { id: string }) => m.id === id).reactions;
    expect(await reactions(maya)).toEqual([
      { by: 'leo', emoji: '👍🏽' },
      { by: 'troll', emoji: '❤️' },
    ]);
    // Taken back.
    await react(leo, null);
    await socket.next(reacted(null));
    expect(await reactions(maya)).toEqual([{ by: 'troll', emoji: '❤️' }]);

    // Only one emoji, and only on a message that's there.
    for (const emoji of ['ok', '🔥🔥', '']) expect((await react(leo, emoji)).status).toBe(400);
    expect(
      (await leo.call('/global/reactions', { body: { id: uuid(), emoji: '🔥' } })).status,
    ).toBe(404);

    // Blocked: their reaction is gone from your history, and you can't react to their messages.
    await maya.call('/blocks/troll', { method: 'POST' });
    expect(await reactions(maya)).toBeUndefined();
    expect((await react(troll, '😂')).status).toBe(404);

    // They go with the account that made them.
    await react(leo, '😮');
    await leo.call('/me', { method: 'DELETE' });
    expect(await reactions(maya)).toBeUndefined();
  });
});
