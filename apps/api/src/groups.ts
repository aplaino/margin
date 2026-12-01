import { GROUP_MAX, GroupCreate, GroupId, type GroupList, Handle } from '@margin/protocol';
import * as v from 'valibot';
import { HttpError, json, notFound, param, parseBody } from './http';
import type { Account, Context } from './shared';

// Group chats as the server sees them: who's in which group, nothing else. Any member can add
// their own friends and remove anyone; the name and every change are encrypted among members.

const HandleBody = v.object({ handle: Handle });

export function groupRoutes({
  sql,
  limits,
  sendTo,
  accountByHandle,
  areFriends,
  inGroup,
}: Context) {
  async function memberIds(groupId: string): Promise<string[]> {
    const rows = await sql`SELECT account_id FROM group_members WHERE group_id = ${groupId}`;
    return rows.map((r: { account_id: string }) => r.account_id);
  }

  // A friend of `me` by handle; anyone else looks unknown, as in friend requests.
  async function friendOf(me: Account, handle: string) {
    const peer = await accountByHandle(handle);
    if (!peer || peer.id === me.id || !(await areFriends(me.id, peer.id))) throw notFound();
    return peer;
  }

  // A group `me` is in; any other id, real or not, is not found.
  async function groupOf(me: Account, id: string) {
    if (!v.is(GroupId, id) || !(await inGroup(id, me.id))) throw notFound();
    return id;
  }

  return async (req: Request, url: URL, me: Account): Promise<Response | null> => {
    const { method } = req;
    const path = url.pathname;

    if (method === 'GET' && path === '/groups') {
      const rows = await sql`
        SELECT o.group_id, a.handle FROM group_members m
        JOIN group_members o ON o.group_id = m.group_id
        JOIN accounts a ON a.id = o.account_id
        WHERE m.account_id = ${me.id} ORDER BY o.group_id, o.added_at, a.handle`;
      const groups = new Map<string, string[]>();
      for (const r of rows as { group_id: string; handle: string }[]) {
        groups.set(r.group_id, [...(groups.get(r.group_id) ?? []), r.handle]);
      }
      const list: GroupList = {
        groups: [...groups].map(([id, members]) => ({ id, members })),
      };
      return json(list);
    }
    if (method === 'POST' && path === '/groups') {
      if (!limits.groups(me.id)) throw new HttpError(429, 'rate limited');
      const { id, members } = await parseBody(GroupCreate, req);
      if (new Set(members).size !== members.length || members.includes(me.handle)) {
        throw new HttpError(400, 'invalid request');
      }
      const peers: Account[] = [];
      for (const handle of members) peers.push(await friendOf(me, handle));
      const now = Date.now();
      const created = await sql.begin(async (tx) => {
        const [inserted] = await tx`
          INSERT INTO groups ${tx({ id, created_at: now })} ON CONFLICT DO NOTHING RETURNING id`;
        if (!inserted) return false;
        for (const account of [me, ...peers]) {
          await tx`INSERT INTO group_members ${tx({ group_id: id, account_id: account.id, added_at: now })}`;
        }
        return true;
      });
      if (!created) throw new HttpError(409, 'group already exists');
      for (const account of [me, ...peers]) sendTo(account.id, { t: 'groups-changed' });
      return json({ ok: true });
    }

    const members = param(path, /^\/groups\/([^/]+)\/members$/);
    if (method === 'POST' && members !== null) {
      if (!limits.groups(me.id)) throw new HttpError(429, 'rate limited');
      const group = await groupOf(me, members);
      const { handle } = await parseBody(HandleBody, req);
      const peer = await friendOf(me, handle);
      const current = await memberIds(group);
      if (current.includes(peer.id)) throw new HttpError(409, 'already a member');
      if (current.length >= GROUP_MAX) throw new HttpError(409, 'group is full');
      await sql`INSERT INTO group_members ${sql({ group_id: group, account_id: peer.id, added_at: Date.now() })}
        ON CONFLICT DO NOTHING`;
      for (const id of [...current, peer.id]) sendTo(id, { t: 'groups-changed' });
      return json({ ok: true });
    }

    // Removes a member, or with your own handle, leaves.
    const member = path.match(/^\/groups\/([^/]+)\/members\/([^/]+)$/);
    if (method === 'DELETE' && member) {
      if (!limits.groups(me.id)) throw new HttpError(429, 'rate limited');
      const group = await groupOf(me, decodeURIComponent(member[1] ?? ''));
      const peer = await accountByHandle(decodeURIComponent(member[2] ?? ''));
      if (!peer || !(await inGroup(group, peer.id))) throw notFound();
      await sql.begin(async (tx) => {
        await tx`DELETE FROM group_members WHERE group_id = ${group} AND account_id = ${peer.id}`;
        await tx`DELETE FROM queued_messages WHERE group_id = ${group} AND to_id = ${peer.id}`;
        await tx`DELETE FROM groups WHERE id = ${group}
          AND NOT EXISTS (SELECT 1 FROM group_members WHERE group_id = ${group})`;
      });
      for (const id of [...(await memberIds(group)), peer.id]) sendTo(id, { t: 'groups-changed' });
      return json({ ok: true });
    }
    return null;
  };
}
