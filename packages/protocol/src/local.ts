import * as v from 'valibot';
import {
  BIG_NUDGE,
  Count,
  Emoji,
  GlobalMessage,
  GlobalText,
  GROUP_MAX,
  GroupId,
  GroupName,
  Handle,
  LinkPreview,
  Listening,
  MessageId,
  Name,
  NoControl,
  NoControlText,
  NUDGE,
  ProjectName,
  PublicPresence,
  Reactions,
  Repo,
  Timestamp,
  Tool,
  Work,
} from './common';
import { Requests } from './server';

// Newline-delimited JSON over margind's Unix socket: the app and reporters send
// requests ({op}), margind sends pushes ({type}).

const Pid = v.pipe(v.number(), v.integer(), v.minValue(1));

export const ReporterEvent = v.object({
  tool: Tool,
  event: v.picklist([
    'start',
    'prompt',
    'stop',
    'end',
    'model',
    'tool',
    'tool-done',
    'approval',
    'agent-start',
    'agent-stop',
  ]),
  sessionId: v.pipe(v.string(), v.regex(/^[A-Za-z0-9._-]{1,128}$/)),
  model: v.optional(v.pipe(v.string(), v.maxLength(80), NoControl)),
  // Local only: used to find the git remote, never sent.
  cwd: v.optional(v.pipe(v.string(), v.maxLength(4096), NoControl)),
  pid: v.optional(Pid),
  work: v.optional(Work),
});
export type ReporterEvent = v.InferOutput<typeof ReporterEvent>;

export const Settings = v.object({
  invisible: v.boolean(),
  share: v.object({
    tool: v.boolean(),
    model: v.boolean(),
    repo: v.boolean(),
    time: v.boolean(),
    tokens: v.boolean(),
    prompts: v.boolean(),
    state: v.boolean(),
    work: v.boolean(),
    agents: v.boolean(),
    listening: v.boolean(),
    // Which players' songs are shared, with listening on.
    spotify: v.boolean(),
    music: v.boolean(),
  }),
  repos: v.record(Repo, v.picklist(['hidden', 'private'])),
  // Names for private projects, by GitHub repo or, without one, the project's folder (which
  // stays on this Mac). Friends see the name instead of "private project".
  projectNames: v.record(
    v.pipe(v.string(), v.minLength(1), v.maxLength(4096), NoControl),
    ProjectName,
  ),
  // "close": only closeFriends see activity; everyone else sees online/idle.
  audience: v.picklist(['everyone', 'close']),
  closeFriends: v.array(Handle),
  // Others on Margin can find you in Find friends.
  findable: v.boolean(),
  // Tell friends when you've read their messages; off also hides when they've read yours.
  readReceipts: v.boolean(),
  // Fetch a preview of links you send (on this Mac) and send it with the message.
  linkPreviews: v.boolean(),
});
export type Settings = v.InferOutput<typeof Settings>;

export const DEFAULT_SETTINGS: Settings = {
  invisible: false,
  share: {
    tool: true,
    model: true,
    repo: true,
    time: true,
    tokens: true,
    prompts: true,
    state: true,
    work: true,
    agents: true,
    listening: true,
    spotify: true,
    music: true,
  },
  repos: {},
  projectNames: {},
  audience: 'everyone',
  closeFriends: [],
  findable: true,
  readReceipts: true,
  linkPreviews: true,
};

export const ChatText = v.pipe(v.string(), v.minLength(1), v.maxLength(4000), NoControlText);

// A chat: a friend's handle, or a group as "g:<id>" (a colon is never in a handle).
export const GroupPeer = v.pipe(
  v.string(),
  v.regex(/^g:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i),
);
export const ChatPeer = v.union([Handle, GroupPeer]);
export const groupPeer = (id: string) => `g:${id}`;

// A line in a group's chat about the group itself: "Leo added Sam", "Maya renamed the group".
export const GroupEvent = v.object({
  t: v.picklist(['created', 'added', 'removed', 'left', 'renamed']),
  // Missing when the server told you you'd been removed before any member's Mac did.
  by: v.optional(Handle),
  who: v.optional(v.pipe(v.array(Handle), v.maxLength(GROUP_MAX))),
  name: v.optional(GroupName),
});
export type GroupEvent = v.InferOutput<typeof GroupEvent>;

export const GroupInfo = v.object({
  id: GroupId,
  name: v.optional(GroupName),
  // Everyone in it, you included. Empty once you've left or been removed.
  members: v.pipe(v.array(Handle), v.maxLength(GROUP_MAX)),
  active: v.boolean(),
  unread: Count,
});
export type GroupInfo = v.InferOutput<typeof GroupInfo>;

const GroupOp = <T extends string>(op: T) => v.object({ op: v.literal(op), group: GroupId });

const HandleOp = <T extends string>(op: T) => v.object({ op: v.literal(op), handle: Handle });

export const Request = v.variant('op', [
  v.object({ op: v.literal('event'), event: ReporterEvent }),
  // The app gives its pid, so margind can tell when its main thread stops answering.
  v.object({ op: v.literal('subscribe'), pid: v.optional(Pid) }),
  v.object({ op: v.literal('ping') }),
  // The app's answer to a ping push, sent from its main thread, with what it was showing.
  v.object({
    op: v.literal('pong'),
    n: Count,
    menuBar: v.optional(v.boolean()),
    expanded: v.optional(v.boolean()),
    // An alert is up (it blocks the drawer), and whether any of it is on screen.
    modal: v.optional(v.boolean()),
    modalHidden: v.optional(v.boolean()),
  }),
  // Quitting or relaunching for an update: not a hang.
  v.object({ op: v.literal('app.quitting') }),
  // Crash and error reports waiting on this Mac: send them, throw them away, or show exactly
  // what would be sent.
  v.object({ op: v.literal('reports.send') }),
  v.object({ op: v.literal('reports.discard') }),
  v.object({ op: v.literal('reports.list') }),
  v.object({ op: v.literal('login') }),
  v.object({ op: v.literal('logout') }),
  v.object({ op: v.literal('send'), to: ChatPeer, text: ChatText }),
  // What Spotify or Music is playing on this Mac, from the app; none when nothing is.
  v.object({ op: v.literal('listening'), listening: v.optional(Listening) }),
  // A nudge to a friend or a group: at most one to each every 10 seconds; a very large one
  // (`big`) at most every 2 minutes.
  v.object({ op: v.literal('nudge'), to: ChatPeer, big: v.optional(v.boolean()) }),
  // Delete a message from this Mac; Undo Send one of yours (within a day) for both of you;
  // delete a whole conversation from this Mac.
  v.object({ op: v.literal('delete'), id: MessageId }),
  v.object({ op: v.literal('unsend'), id: MessageId }),
  // Your reaction to a message, or null to take it back.
  v.object({ op: v.literal('react'), id: MessageId, emoji: v.nullable(Emoji) }),
  // Try Again on a message the server refused.
  v.object({ op: v.literal('retry'), id: MessageId }),
  // The preview the app fetched for a link in a message you just sent `to` someone.
  v.object({ op: v.literal('preview'), to: ChatPeer, preview: LinkPreview }),
  v.object({
    op: v.literal('history'),
    with: ChatPeer,
    before: v.optional(Timestamp),
    limit: v.optional(v.pipe(v.number(), v.integer(), v.minValue(1), v.maxValue(200))),
    // Opens the chat at this message (a search result) instead of the latest page.
    around: v.optional(MessageId),
  }),
  // Messages on this Mac containing `query`, for search on the Chats tab. Never leaves the Mac.
  v.object({
    op: v.literal('search'),
    query: v.pipe(v.string(), v.minLength(1), v.maxLength(100), NoControlText),
  }),
  v.object({ op: v.literal('read'), handle: ChatPeer }),
  v.object({ op: v.literal('chat.delete'), handle: ChatPeer }),
  // Group chats: start one with 2 to 15 friends; add one of your friends; remove anyone
  // (yourself is leaving); rename.
  v.object({
    op: v.literal('group.create'),
    members: v.pipe(v.array(Handle), v.minLength(2), v.maxLength(GROUP_MAX - 1)),
    name: v.optional(GroupName),
  }),
  v.object({ op: v.literal('group.add'), group: GroupId, handle: Handle }),
  v.object({ op: v.literal('group.remove'), group: GroupId, handle: Handle }),
  GroupOp('group.leave'),
  v.object({ op: v.literal('group.rename'), group: GroupId, name: GroupName }),
  HandleOp('friend.request'),
  HandleOp('friend.accept'),
  HandleOp('friend.decline'),
  HandleOp('friend.remove'),
  HandleOp('block'),
  HandleOp('unblock'),
  // The safety number to compare with a friend, in person or on a call.
  HandleOp('safety'),
  v.object({ op: v.literal('blocks') }),
  v.object({
    op: v.literal('directory'),
    query: v.optional(v.pipe(v.string(), v.maxLength(40), NoControl)),
  }),
  v.object({
    op: v.literal('report'),
    handle: Handle,
    reason: v.pipe(v.string(), v.maxLength(500)),
  }),
  // Any subset, down to single sharing switches; an app older than a switch leaves it alone.
  v.object({
    op: v.literal('settings.set'),
    settings: v.partial(
      v.object({ ...Settings.entries, share: v.partial(Settings.entries.share) }),
    ),
  }),
  // Private projects open now, to name them in Settings.
  v.object({ op: v.literal('projects') }),
  // Global: its history (also brings its live messages), a message, and reporting one.
  v.object({ op: v.literal('global.history') }),
  v.object({ op: v.literal('global.send'), text: GlobalText }),
  v.object({ op: v.literal('global.report'), id: v.pipe(v.string(), v.uuid()) }),
  v.object({
    op: v.literal('global.react'),
    id: v.pipe(v.string(), v.uuid()),
    emoji: v.nullable(Emoji),
  }),
  v.object({ op: v.literal('tools.connect'), tool: Tool }),
  v.object({ op: v.literal('tools.disconnect'), tool: Tool }),
  v.object({ op: v.literal('account.export') }),
  v.object({ op: v.literal('account.delete') }),
]);
export type Request = v.InferOutput<typeof Request>;

export const Friend = v.object({
  handle: Handle,
  name: v.optional(Name),
  presence: PublicPresence,
  lastSeenAt: Timestamp,
  unread: Count,
});
export type Friend = v.InferOutput<typeof Friend>;

export const ChatMessage = v.object({
  id: MessageId,
  peer: ChatPeer,
  // Who sent it, in a group.
  from: v.optional(Handle),
  direction: v.picklist(['in', 'out']),
  // Empty once unsent.
  text: v.union([ChatText, v.literal('')]),
  sentAt: Timestamp,
  // Outgoing: "queued" until the server has it, "delivered" once it's on their Mac, "read"
  // once they've opened the chat (if they send read receipts), "failed" if the server refused
  // it. Either way: "unsent" once Undo Send removed it.
  state: v.optional(v.picklist(['queued', 'sent', 'delivered', 'read', 'unsent', 'failed'])),
  readAt: v.optional(Timestamp),
  preview: v.optional(LinkPreview),
  // A nudge, or a line about the group (`event`); either way the text is empty.
  kind: v.optional(v.picklist(['nudge', 'event'])),
  // A very large nudge.
  big: v.optional(v.literal(true)),
  event: v.optional(GroupEvent),
  // Your message in a group: who has read it so far.
  readBy: v.optional(v.array(Handle)),
  // Who reacted with what, yours included, oldest first.
  reactions: v.optional(Reactions),
});
export type ChatMessage = v.InferOutput<typeof ChatMessage>;

// What a message's decrypted or stored text is: a nudge, a very large one, or text.
export function messageBody(text: string): Pick<ChatMessage, 'text' | 'kind' | 'big'> {
  if (text === BIG_NUDGE) return { text: '', kind: 'nudge', big: true };
  if (text === NUDGE) return { text: '', kind: 'nudge' };
  return { text };
}

// The text a nudge travels and is stored as.
export const nudgeText = (message: Pick<ChatMessage, 'big'>) => (message.big ? BIG_NUDGE : NUDGE);

export const Push = v.variant('type', [
  v.object({
    type: v.literal('self'),
    handle: v.optional(Handle),
    name: v.optional(Name),
    // What close friends see (everyone, without close friends), and what everyone else sees.
    presence: v.optional(PublicPresence),
    basic: v.optional(PublicPresence),
    tokens: Count,
    connection: v.picklist(['signed-out', 'connecting', 'online', 'offline', 'update-required']),
    protocol: v.number(),
  }),
  v.variant('state', [
    v.object({
      type: v.literal('login'),
      state: v.literal('code'),
      userCode: v.string(),
      verificationUri: v.pipe(v.string(), v.url()),
    }),
    v.object({ type: v.literal('login'), state: v.literal('done') }),
    v.object({ type: v.literal('login'), state: v.literal('failed'), error: v.string() }),
    // Signed out because the account signed in on another Mac.
    v.object({ type: v.literal('login'), state: v.literal('elsewhere') }),
  ]),
  v.object({ type: v.literal('settings'), settings: Settings }),
  // How many reports are waiting, whether one is a crash (the app asks after a crash), and
  // when the oldest was kept (the app asks about errors once they've waited a while).
  v.object({
    type: v.literal('reports'),
    count: Count,
    crash: v.boolean(),
    since: v.optional(Timestamp),
  }),
  // Answered with a pong from the app's main thread (hang detection).
  v.object({ type: v.literal('ping'), n: Count }),
  v.object({
    type: v.literal('tools'),
    tools: v.array(v.object({ tool: Tool, found: v.boolean(), connected: v.boolean() })),
  }),
  v.object({ type: v.literal('roster'), friends: v.array(Friend) }),
  v.object({ type: v.literal('requests'), requests: Requests }),
  // A new message in Global, unless it's from someone you've blocked.
  v.object({ type: v.literal('global'), message: GlobalMessage }),
  // Someone's reaction to a Global message changed (null: taken back).
  v.object({
    type: v.literal('global.reaction'),
    id: v.pipe(v.string(), v.uuid()),
    by: Handle,
    emoji: v.nullable(Emoji),
  }),
  v.object({ type: v.literal('message'), message: ChatMessage }),
  // Someone reacted to your message `message`: alerts like a message does.
  v.object({ type: v.literal('reacted'), message: ChatMessage, by: Handle, emoji: Emoji }),
  v.object({ type: v.literal('history'), with: ChatPeer, messages: v.array(ChatMessage) }),
  v.object({ type: v.literal('groups'), groups: v.array(GroupInfo) }),
  // The newest message in each chat, most recent first.
  v.object({ type: v.literal('chats'), chats: v.array(ChatMessage) }),
  v.object({
    type: v.literal('result'),
    op: v.string(),
    ok: v.boolean(),
    data: v.optional(v.unknown()),
    error: v.optional(v.string()),
  }),
]);
export type Push = v.InferOutput<typeof Push>;
