import { randomUUID } from 'node:crypto';
import {
  GLOBAL_KEEP,
  type GlobalList,
  type GlobalMessage,
  GlobalPost,
  GlobalReport,
} from '@margin/protocol';
import { HttpError, json, notFound, parseBody } from './http';
import type { Account, Context } from './shared';

// Global: one public room for everyone on Margin. Unlike chats it isn't end-to-end encrypted:
// the server keeps the last GLOBAL_KEEP messages as text and relays each new one to everyone
// online. Someone you've blocked, or who has blocked you, is left out both ways.

type Row = { id: string; handle: string; name: string | null; text: string; sent_at: number };

const message = (r: Row): GlobalMessage => ({
  id: r.id,
  from: r.handle,
  ...(r.name ? { name: r.name } : {}),
  text: r.text,
  sentAt: Number(r.sent_at),
});

export function globalRoutes({ sql, online, limits }: Context) {
  // Accounts that have blocked `id` or that `id` has blocked.
  async function blockedWith(id: string): Promise<Set<string>> {
    const rows = await sql`
      SELECT blocker_id AS id FROM blocks WHERE blocked_id = ${id}
      UNION SELECT blocked_id AS id FROM blocks WHERE blocker_id = ${id}`;
    return new Set(rows.map((r: { id: string }) => r.id));
  }

  function broadcast(
    from: string,
    skip: Set<string>,
    frame: { t: 'global'; message: GlobalMessage },
  ) {
    const data = JSON.stringify(frame);
    for (const [accountId, entry] of online) {
      if (accountId !== from && skip.has(accountId)) continue;
      for (const socket of entry.sockets) socket.send(data);
    }
  }

  return async (req: Request, url: URL, me: Account): Promise<Response | null> => {
    const { method } = req;
    const path = url.pathname;

    if (method === 'GET' && path === '/global') {
      const rows = await sql`
        SELECT * FROM (
          SELECT g.id, a.handle, a.name, g.text, g.sent_at FROM global_messages g
          JOIN accounts a ON a.id = g.account_id
          WHERE NOT EXISTS (
            SELECT 1 FROM blocks b
            WHERE (b.blocker_id = ${me.id} AND b.blocked_id = g.account_id)
              OR (b.blocked_id = ${me.id} AND b.blocker_id = g.account_id))
          ORDER BY g.sent_at DESC LIMIT ${GLOBAL_KEEP}) recent
        ORDER BY sent_at`;
      const list: GlobalList = { messages: rows.map(message) };
      return json(list);
    }

    if (method === 'POST' && path === '/global') {
      // Checked first, so a message that's refused anyway doesn't use up the slow-mode wait.
      const { id, text } = await parseBody(GlobalPost, req);
      if (!limits.global(me.id)) throw new HttpError(429, 'slow down');
      if (!limits.globalHour(me.id)) throw new HttpError(429, 'rate limited');
      const sentAt = Date.now();
      const [inserted] = await sql`
        INSERT INTO global_messages ${sql({ id, account_id: me.id, text, sent_at: sentAt })}
        ON CONFLICT DO NOTHING RETURNING id`;
      if (!inserted) throw new HttpError(409, 'already sent');
      // Only the newest GLOBAL_KEEP stay.
      await sql`
        DELETE FROM global_messages WHERE sent_at < (
          SELECT sent_at FROM global_messages ORDER BY sent_at DESC LIMIT 1 OFFSET ${GLOBAL_KEEP - 1})`;
      const [account] = await sql`SELECT name FROM accounts WHERE id = ${me.id}`;
      const sent = message({
        id,
        handle: me.handle,
        name: account?.name ?? null,
        text,
        sent_at: sentAt,
      });
      broadcast(me.id, await blockedWith(me.id), { t: 'global', message: sent });
      return json(sent);
    }

    // A report keeps the message's words as they were, in case it's gone by the time it's read.
    if (method === 'POST' && path === '/global/reports') {
      if (!limits.request(me.id)) throw new HttpError(429, 'rate limited');
      const { id } = await parseBody(GlobalReport, req);
      const [row] = await sql`SELECT account_id, text FROM global_messages WHERE id = ${id}`;
      if (!row) throw notFound();
      await sql`INSERT INTO reports ${sql({
        id: randomUUID(),
        reporter_id: me.id,
        reported_id: row.account_id,
        reason: `Global message: ${row.text}`,
        created_at: Date.now(),
      })}`;
      return json({ ok: true });
    }

    return null;
  };
}
