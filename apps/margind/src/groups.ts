import {
  BIG_NUDGE,
  type ChatMessage,
  type ClientFrame,
  Control,
  GROUP_MAX,
  type GroupEvent,
  type GroupInfo,
  GroupList,
  type GroupMessage,
  groupPeer,
  type LinkPreview,
  messageBody,
  NUDGE,
  nudgeText,
  type Push,
  type ServerFrame,
} from '@margin/protocol';
import * as v from 'valibot';
import type { Api } from './api';
import type { Connection } from './connection';
import { DaemonError } from './errors';
import { changedKey, type Signal } from './signal';
import type { Group, GroupState, Store } from './store';

// Group chats. Each message is encrypted separately to every member over the 1:1 sessions.
// The server knows only who shares a group, to let members who aren't friends reach each
// other. Who's in a group, as far as this Mac is concerned, comes from the members' own
// encrypted changes: it encrypts only to that list, so a member the server added on its own
// never receives anything.

const UNSEND_MS = 24 * 60 * 60_000;
const PREVIEW_MS = 10 * 60_000;
// Messages from someone not (yet) in a group as this Mac knows it, held until a change
// that adds them arrives. Kept in memory only, a few per group.
const WAITING_PER_GROUP = 50;

// Text that's still there takes reactions; nudges, lines about the group, unsent messages and
// ones the server refused don't.
export const reactable = (m: ChatMessage) =>
  !m.kind && m.state !== 'unsent' && m.state !== 'failed';

type Frame = Extract<ServerFrame, { t: 'control' }>;

export type GroupsDeps = {
  store: Store;
  signal: Signal;
  api: () => Api;
  connection: () => Connection | undefined;
  push: (value: Push) => void;
  problem: (what: string, e?: unknown) => void;
  fetchBundle: (handle: string) => Promise<void>;
  chatChanged: (peer: string, id?: string) => void;
  cleanChat: (text: string) => string | null;
  keptNudge: (from: string, text: string) => string | null;
  linkIn: (text: string, url: string) => boolean;
  safePreview: (preview: LinkPreview) => LinkPreview;
};

export function createGroups({
  store,
  signal,
  api,
  connection,
  push,
  problem,
  fetchBundle,
  chatChanged,
  cleanChat,
  keptNudge,
  linkIn,
  safePreview,
}: GroupsDeps) {
  const me = () => store.account()?.handle ?? '';
  const waiting = new Map<string, { frame: Frame; message: GroupMessage }[]>();

  function infos(): GroupInfo[] {
    return store.groups().map((g) => ({
      id: g.id,
      ...(g.name ? { name: g.name } : {}),
      members: g.active ? g.members : [],
      active: g.active,
      unread: store.unread(groupPeer(g.id)),
    }));
  }

  const pushGroups = () => push({ type: 'groups', groups: infos() });

  function activeGroup(id: string): Group {
    const group = store.group(id);
    if (!group?.active) throw new DaemonError('You’re not in this group');
    return group;
  }

  // One member's copy, kept in the outbox until the server has it. `message` ties copies of
  // the same message together, so it counts as sent once every copy has gone.
  async function sendCopy(group: string, to: string, message: GroupMessage, copyOf?: string) {
    if (!signal.hasSession(to) && !store.bundle(to)) await fetchBundle(to);
    const control: Control = { t: 'group', group, message };
    const ciphertext = await signal.encrypt(to, JSON.stringify(control), store.bundle(to));
    const frame: ClientFrame = {
      t: 'send',
      id: crypto.randomUUID(),
      to,
      ciphertext,
      control: true,
      group,
    };
    store.enqueue(frame.id, to, frame, 'group', copyOf);
    connection()?.send(frame);
  }

  // To each of `members` but you. Returns those it couldn't encrypt for (no keys yet).
  async function fanOut(group: string, members: string[], message: GroupMessage, copyOf?: string) {
    const missed: string[] = [];
    for (const to of members.filter((m) => m !== me())) {
      try {
        await sendCopy(group, to, message, copyOf);
      } catch (e) {
        problem('could not encrypt a group message for a member', e);
        missed.push(to);
      }
    }
    return missed;
  }

  function saveEvent(group: string, event: GroupEvent, at: number) {
    const message: ChatMessage = {
      id: crypto.randomUUID(),
      peer: groupPeer(group),
      direction: 'in',
      text: '',
      kind: 'event',
      event,
      sentAt: at,
    };
    store.saveMessage(message);
    push({ type: 'message', message });
  }

  // What changed between two states of a group, as lines in its chat.
  function events(by: string | undefined, before: GroupState | undefined, after: GroupState) {
    const out: GroupEvent[] = [];
    if (!before) {
      const created = after.version === 1;
      out.push(
        created
          ? { t: 'created', ...(by ? { by } : {}), ...(after.name ? { name: after.name } : {}) }
          : { t: 'added', ...(by ? { by } : {}), who: [me()] },
      );
      return out;
    }
    const added = after.members.filter((m) => !before.members.includes(m));
    const removed = before.members.filter((m) => !after.members.includes(m));
    if (added.length) out.push({ t: 'added', ...(by ? { by } : {}), who: added });
    if (removed.length === 1 && removed[0] === by) out.push({ t: 'left', by });
    else if (removed.length) out.push({ t: 'removed', ...(by ? { by } : {}), who: removed });
    if (after.name && after.name !== before.name) {
      out.push({ t: 'renamed', ...(by ? { by } : {}), name: after.name });
    }
    return out;
  }

  // A change you made: saved here, then sent to everyone in the group before or after it.
  async function change(id: string, next: GroupState, before?: Group) {
    const state: GroupState = { ...next, by: me() };
    store.saveGroup(id, state, next.members.includes(me()));
    for (const event of events(me(), before, next)) saveEvent(id, event, Date.now());
    const everyone = [...new Set([...(before?.members ?? []), ...next.members])];
    const copyOf = crypto.randomUUID();
    await fanOut(
      id,
      everyone,
      {
        t: 'state',
        version: next.version,
        ...(next.name ? { name: next.name } : {}),
        members: next.members,
      },
      copyOf,
    );
    pushGroups();
    chatChanged(groupPeer(id));
    return copyOf;
  }

  async function create(members: string[], name?: string) {
    const others = [...new Set(members)].filter((m) => m !== me());
    if (others.length < 2) throw new DaemonError('Pick at least two friends');
    if (others.length > GROUP_MAX - 1) throw new DaemonError('A group has at most 16 people');
    for (const m of others) {
      if (!store.friend(m)) throw new DaemonError(`${m} isn’t your friend`);
    }
    const id = crypto.randomUUID();
    await api().call(null, 'POST', '/groups', { id, members: others });
    await change(id, { version: 1, ...(name ? { name } : {}), members: [me(), ...others] });
    return { group: id };
  }

  async function add(id: string, handle: string) {
    const group = activeGroup(id);
    if (group.members.includes(handle)) return;
    if (!store.friend(handle)) throw new DaemonError(`${handle} isn’t your friend`);
    if (group.members.length >= GROUP_MAX) throw new DaemonError('A group has at most 16 people');
    await api().call(null, 'POST', `/groups/${id}/members`, { handle });
    await change(
      id,
      { ...group, version: group.version + 1, members: [...group.members, handle] },
      group,
    );
  }

  async function remove(id: string, handle: string) {
    if (handle === me()) return leave(id);
    const group = activeGroup(id);
    if (!group.members.includes(handle)) return;
    await api().call(null, 'DELETE', `/groups/${id}/members/${handle}`);
    await change(
      id,
      { ...group, version: group.version + 1, members: group.members.filter((m) => m !== handle) },
      group,
    );
  }

  // The others hear first: once you've left, the server no longer lets you reach them.
  async function leave(id: string) {
    const group = activeGroup(id);
    const copyOf = await change(
      id,
      { ...group, version: group.version + 1, members: group.members.filter((m) => m !== me()) },
      group,
    );
    for (let i = 0; i < 50 && store.copiesWaiting(copyOf) > 0; i++) await Bun.sleep(100);
    await api().call(null, 'DELETE', `/groups/${id}/members/${me()}`);
  }

  async function rename(id: string, name: string) {
    const group = activeGroup(id);
    if (group.name === name) return;
    await change(id, { ...group, version: group.version + 1, name }, group);
  }

  async function send(id: string, text: string) {
    const group = activeGroup(id);
    const message: ChatMessage = {
      id: crypto.randomUUID(),
      peer: groupPeer(id),
      direction: 'out',
      ...messageBody(text),
      sentAt: Date.now(),
      state: 'queued',
      readBy: [],
    };
    store.saveMessage(message);
    push({ type: 'message', message });
    const missed = await fanOut(id, group.members, { t: 'text', id: message.id, text }, message.id);
    if (missed.length) store.setMessageState(message.id, 'failed');
    if (store.copiesWaiting(message.id) === 0 && !missed.length) {
      store.setMessageState(message.id, 'sent');
    }
    chatChanged(message.peer, message.id);
    return store.message(message.id) ?? message;
  }

  // Try Again: copies go again to every member who hasn't got it; they keep one each.
  async function retry(id: string) {
    const message = store.message(id);
    const group = message && store.group(message.peer.slice(2));
    if (!message || !group) return;
    activeGroup(group.id);
    store.setMessageState(id, 'queued');
    const missed = await fanOut(
      group.id,
      store.undelivered(
        id,
        group.members.filter((m) => m !== me()),
      ),
      { t: 'text', id, text: message.kind === 'nudge' ? nudgeText(message) : message.text },
      id,
    );
    if (missed.length) store.setMessageState(id, 'failed');
    chatChanged(message.peer, id);
  }

  async function unsend(id: string) {
    const message = store.message(id);
    const group = message && store.group(message.peer.slice(2));
    if (!message || !group) return;
    activeGroup(group.id);
    store.unsend(id);
    await fanOut(group.id, group.members, { t: 'unsend', id });
    chatChanged(message.peer, id);
  }

  async function react(message: ChatMessage, emoji: string | null) {
    const group = activeGroup(message.peer.slice(2));
    store.react(message.id, me(), emoji, Date.now());
    await fanOut(group.id, group.members, { t: 'react', id: message.id, emoji });
    chatChanged(message.peer, message.id);
  }

  // Someone's reaction to a message in their chat or a group you share, as of the server's
  // `at`. One on your message counts as unread and alerts, as a message does.
  function onReaction(original: ChatMessage, from: string, emoji: string | null, at: number) {
    if (!reactable(original)) return;
    const mine = original.direction === 'out';
    if (!store.react(original.id, from, emoji, at, mine)) return;
    chatChanged(original.peer, original.id);
    if (original.peer.startsWith('g:')) pushGroups();
    const message = store.message(original.id);
    if (mine && emoji && message) push({ type: 'reacted', message, by: from, emoji });
  }

  async function attachPreview(id: string, messageId: string, preview: LinkPreview) {
    const group = activeGroup(id);
    store.setPreview(messageId, preview);
    await fanOut(id, group.members, { t: 'preview', id: messageId, preview });
    chatChanged(groupPeer(id), messageId);
  }

  // Opening the chat: each member whose messages you've now seen hears you've read up to
  // their newest one, if you send read receipts.
  function markRead(id: string) {
    const peer = groupPeer(id);
    const since = store.readAt(peer);
    const unread = store
      .history(peer, Number.MAX_SAFE_INTEGER, 200)
      .filter((m) => m.direction === 'in' && m.kind !== 'event' && m.sentAt > since && m.from);
    store.markRead(peer);
    pushGroups();
    const group = store.group(id);
    if (!group?.active || !store.settings().readReceipts || store.settings().invisible) return;
    const newest = new Map(unread.map((m) => [m.from as string, m.id]));
    for (const [from, messageId] of newest) {
      if (!group.members.includes(from)) continue;
      sendCopy(id, from, { t: 'read', id: messageId }).catch((e) =>
        problem('could not send a group read receipt', e),
      );
    }
  }

  // A change from a member (or, for a group this Mac doesn't know, from a friend adding you).
  // The newest version wins; between two changes made at once, the one by the earlier handle.
  function onState(frame: Frame, state: Extract<GroupMessage, { t: 'state' }>) {
    const current = store.group(frame.group ?? '');
    const id = frame.group as string;
    const from = frame.from;
    const fromMember = !!current?.active && current.members.includes(from);
    const invited =
      !!store.friend(from) && state.members.includes(me()) && state.members.includes(from);
    if (!fromMember && !invited) return;
    if (current?.active) {
      const newer =
        state.version > current.version ||
        (state.version === current.version && from < (current.by ?? from));
      if (!newer) return;
    }
    const next: GroupState = {
      version: state.version,
      ...(state.name ? { name: state.name } : {}),
      members: [...new Set(state.members)],
      by: from,
    };
    store.saveGroup(id, next, next.members.includes(me()));
    for (const event of events(from, current?.active ? current : undefined, next)) {
      saveEvent(id, event, frame.sentAt);
    }
    pushGroups();
    chatChanged(groupPeer(id));
    // Messages from someone this change added, held until now.
    const held = waiting.get(id) ?? [];
    waiting.delete(id);
    for (const h of held) handle(h.frame, h.message);
  }

  function handle(frame: Frame, message: GroupMessage) {
    const id = frame.group as string;
    if (message.t === 'state') return onState(frame, message);
    const group = store.group(id);
    if (!group?.active || !group.members.includes(frame.from)) {
      const held = waiting.get(id) ?? [];
      if (held.length < WAITING_PER_GROUP) waiting.set(id, [...held, { frame, message }]);
      return;
    }
    const peer = groupPeer(id);
    if (message.t === 'text') {
      if (store.hasMessage(message.id)) return;
      // A nudge counts against each member in each group separately.
      const nudge = message.text === NUDGE || message.text === BIG_NUDGE;
      const text = nudge
        ? keptNudge(`${peer}:${frame.from}`, message.text)
        : cleanChat(message.text);
      if (!text) return;
      const saved: ChatMessage = {
        id: message.id,
        peer,
        from: frame.from,
        direction: 'in',
        ...messageBody(text),
        sentAt: frame.sentAt,
      };
      store.saveMessage(saved);
      push({ type: 'message', message: saved });
      pushGroups();
      if (!store.settings().invisible) {
        sendCopy(id, frame.from, { t: 'delivered', id: message.id }).catch((e) =>
          problem('could not send a group delivery receipt', e),
        );
      }
      return;
    }
    const original = store.message(message.id);
    if (original?.peer !== peer) return;
    if (message.t === 'react') return onReaction(original, frame.from, message.emoji, frame.sentAt);
    if (message.t === 'delivered' || message.t === 'read') {
      if (original.direction !== 'out') return;
      const changed =
        message.t === 'read'
          ? store.groupReadUpTo(peer, frame.from, message.id, frame.sentAt).length > 0
          : store.receipt(message.id, frame.from, 'delivered', frame.sentAt);
      store.delivered(peer, message.id);
      if (changed) chatChanged(peer, message.t === 'read' ? undefined : message.id);
      return;
    }
    if (
      original.direction !== 'in' ||
      original.from !== frame.from ||
      original.state === 'unsent'
    ) {
      return;
    }
    if (message.t === 'unsend' && frame.sentAt - original.sentAt <= UNSEND_MS + 5 * 60_000) {
      store.unsend(message.id);
      chatChanged(peer, message.id);
    }
    if (
      message.t === 'preview' &&
      !original.preview &&
      frame.sentAt - original.sentAt <= PREVIEW_MS &&
      linkIn(original.text, message.preview.url)
    ) {
      store.setPreview(message.id, safePreview(message.preview));
      chatChanged(peer, message.id);
    }
  }

  // A control frame that came through a group. Decrypted with the sender's pinned key,
  // fetched first if they're a member who isn't a friend.
  async function onFrame(frame: Frame) {
    const ack = () => connection()?.send({ t: 'ack', id: frame.id });
    if (!store.identityKey(frame.from)) await fetchBundle(frame.from).catch(() => {});
    let control: Control;
    try {
      control = v.parse(Control, JSON.parse(await signal.decrypt(frame.from, frame.ciphertext)));
    } catch (e) {
      // A member who isn't a friend has a new identity key (a new Mac): trusted if it's the
      // key the server has for them now, as a friend's is. This message is lost; the next
      // ones arrive on a new session.
      const key = changedKey(e);
      if (key && !store.friend(frame.from)) {
        await fetchBundle(frame.from).catch(() => {});
        if (store.bundle(frame.from)?.identityKey === key) {
          store.repinPeer(frame.from, key);
          store.removeSignalSessions(frame.from);
        }
      }
      problem('dropped a group message that could not be read', e);
      return ack();
    }
    if (control.t === 'group' && control.group === frame.group) handle(frame, control.message);
    ack();
  }

  // The server's list says you're no longer in a group whose change hasn't reached this
  // Mac (the member who removed you sent it after the server stopped relaying to you).
  async function sync() {
    const { groups } = await api().call(GroupList, 'GET', '/groups');
    const listed = new Set(groups.map((g) => g.id));
    for (const group of store.groups()) {
      if (!group.active || listed.has(group.id)) continue;
      store.saveGroup(
        group.id,
        { ...group, members: group.members.filter((m) => m !== me()) },
        false,
      );
      saveEvent(group.id, { t: 'removed', who: [me()] }, Date.now());
      chatChanged(groupPeer(group.id));
    }
    pushGroups();
  }

  return {
    infos,
    pushGroups,
    create,
    add,
    remove,
    leave,
    rename,
    send,
    retry,
    unsend,
    react,
    onReaction,
    attachPreview,
    markRead,
    onFrame,
    sync,
  };
}
