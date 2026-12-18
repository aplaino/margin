import { afterEach, expect, test } from 'bun:test';
import { Connection, type ConnectionState } from '../src/connection';

const cleanup: (() => void)[] = [];
afterEach(() => {
  for (const fn of cleanup.splice(0).reverse()) fn();
});

// Seen after a wake from sleep: the upgrade request goes out and the server never answers it.
test('a handshake that never finishes is given up and tried again', async () => {
  let attempts = 0;
  const silent = Bun.listen({
    hostname: '127.0.0.1',
    port: 0,
    socket: {
      open() {
        attempts++;
      },
      data() {},
    },
  });
  cleanup.push(() => silent.stop(true));

  const states: ConnectionState[] = [];
  const connection = new Connection(
    `http://127.0.0.1:${silent.port}`,
    'token',
    {
      beforeConnect: async () => true,
      onState: (state) => states.push(state),
      onFrame: () => {},
      onSessionEnded: () => {},
    },
    { openTimeoutMs: 200 },
  );
  cleanup.push(() => connection.stop());
  await connection.start();

  const deadline = Date.now() + 3000;
  while (attempts < 2 && Date.now() < deadline) await Bun.sleep(50);
  expect(attempts).toBeGreaterThanOrEqual(2);
  expect(states.slice(0, 3)).toEqual(['connecting', 'offline', 'connecting']);
});

test('a stopped connection doesn’t try again when its handshake times out', async () => {
  let attempts = 0;
  const silent = Bun.listen({
    hostname: '127.0.0.1',
    port: 0,
    socket: {
      open() {
        attempts++;
      },
      data() {},
    },
  });
  cleanup.push(() => silent.stop(true));

  const states: ConnectionState[] = [];
  const connection = new Connection(
    `http://127.0.0.1:${silent.port}`,
    'token',
    {
      beforeConnect: async () => true,
      onState: (state) => states.push(state),
      onFrame: () => {},
      onSessionEnded: () => {},
    },
    { openTimeoutMs: 100 },
  );
  await connection.start();
  while (attempts < 1) await Bun.sleep(10);
  connection.stop();
  await Bun.sleep(1500);
  expect(attempts).toBe(1);
  expect(states).toEqual(['connecting']);
});

// A WebSocket server counting connections; `answer` decides whether pings get a pong.
function wsServer(answer: boolean) {
  const server = {
    opened: 0,
    pings: 0,
    port: 0,
    srv: Bun.serve({
      hostname: '127.0.0.1',
      port: 0,
      fetch: (req, s) => (s.upgrade(req) ? undefined : new Response('no', { status: 400 })),
      websocket: {
        open() {
          server.opened++;
        },
        message(ws, raw) {
          if (JSON.parse(String(raw)).t !== 'ping') return;
          server.pings++;
          if (answer) ws.send(JSON.stringify({ t: 'pong' }));
        },
      },
    }),
  };
  cleanup.push(() => server.srv.stop(true));
  server.port = server.srv.port ?? 0;
  return server;
}

function connect(port: number, options: ConstructorParameters<typeof Connection>[3]) {
  const states: ConnectionState[] = [];
  const frames: unknown[] = [];
  const connection = new Connection(
    `http://127.0.0.1:${port}`,
    'token',
    {
      beforeConnect: async () => true,
      onState: (state) => states.push(state),
      onFrame: (frame) => frames.push(frame),
      onSessionEnded: () => {},
    },
    options,
  );
  cleanup.push(() => connection.stop());
  return { connection, states, frames };
}

async function until(done: () => boolean, ms = 3000) {
  const deadline = Date.now() + ms;
  while (!done() && Date.now() < deadline) await Bun.sleep(10);
}

test('a connection the server answers stays open, and pongs never reach the daemon', async () => {
  const server = wsServer(true);
  const { connection, frames } = connect(server.port, { tickMs: 10, pingMs: 30, deadMs: 100 });
  await connection.start();
  await Bun.sleep(400);
  expect(server.pings).toBeGreaterThanOrEqual(3);
  expect(server.opened).toBe(1);
  expect(connection.connected).toBe(true);
  expect(frames).toEqual([]);
});

// Across sleep or a network change the server can drop the socket without this end hearing.
test('a connection the server has gone silent on is given up and opened again', async () => {
  const server = wsServer(false);
  const { connection, states } = connect(server.port, { tickMs: 10, pingMs: 30, deadMs: 100 });
  await connection.start();
  await until(() => server.opened >= 2);
  expect(server.opened).toBeGreaterThanOrEqual(2);
  expect(states.slice(0, 3)).toEqual(['connecting', 'online', 'connecting']);
});

test('after a wake from sleep the connection starts again at once', async () => {
  const server = wsServer(true);
  let slept = 0;
  const { connection } = connect(server.port, {
    tickMs: 10,
    wakeGapMs: 1000,
    deadMs: 10 * 60_000,
    now: () => Date.now() + slept,
  });
  await connection.start();
  await until(() => connection.connected);
  slept = 60_000;
  await until(() => server.opened >= 2, 500);
  expect(server.opened).toBe(2);
  await until(() => connection.connected);
  expect(connection.connected).toBe(true);
});

test('a wake skips the backoff wait of a connection that was already down', async () => {
  let attempts = 0;
  const closed = Bun.listen({
    hostname: '127.0.0.1',
    port: 0,
    socket: {
      open(socket) {
        attempts++;
        socket.end();
      },
      data() {},
    },
  });
  cleanup.push(() => closed.stop(true));
  let slept = 0;
  const { connection } = connect(closed.port, {
    tickMs: 10,
    wakeGapMs: 1000,
    now: () => Date.now() + slept,
  });
  await connection.start();
  // 1 s, then 2 s: the third attempt would be 3 s away without a wake.
  await until(() => attempts >= 2);
  const before = attempts;
  slept = 60_000;
  await until(() => attempts > before, 500);
  expect(attempts).toBe(before + 1);
});
