import * as v from 'valibot';
import {
  Ciphertext,
  Count,
  Emoji,
  GlobalMessage,
  GlobalText,
  GROUP_MAX,
  GroupId,
  GroupName,
  Handle,
  LinkPreview,
  MessageId,
  Name,
  NoControl,
  NoControlText,
  PublicPresence,
  Timestamp,
} from './common';

const Base64Key = v.pipe(v.string(), v.base64(), v.maxLength(64));
const KeyId = v.pipe(v.number(), v.integer(), v.minValue(1), v.maxValue(0xffffff));

export const PreKey = v.object({ keyId: KeyId, publicKey: Base64Key });

export const KeyBundle = v.object({
  registrationId: v.pipe(v.number(), v.integer(), v.minValue(1), v.maxValue(16_380)),
  identityKey: Base64Key,
  signedPreKey: v.object({
    keyId: KeyId,
    publicKey: Base64Key,
    signature: v.pipe(v.string(), v.base64(), v.maxLength(128)),
  }),
  preKeys: v.pipe(v.array(PreKey), v.maxLength(200)),
});
export type KeyBundle = v.InferOutput<typeof KeyBundle>;

// A friend's bundle as handed out by the server, with at most one one-time prekey.
export const PeerBundle = v.object({ ...KeyBundle.entries, handle: Handle });
export type PeerBundle = v.InferOutput<typeof PeerBundle>;

export const Requests = v.object({ incoming: v.array(Handle), outgoing: v.array(Handle) });
export type Requests = v.InferOutput<typeof Requests>;

// Find friends: people on Margin who let themselves be found, minus friends, anyone who has
// blocked you and anyone you've blocked. `requested` is true when you've already asked.
export const Directory = v.object({
  people: v.pipe(
    v.array(v.object({ handle: Handle, name: v.optional(Name), requested: v.boolean() })),
    v.maxLength(100),
  ),
});
export type Directory = v.InferOutput<typeof Directory>;

export const Findable = v.object({ findable: v.boolean() });

// Global's history, oldest first, and a new message or a report of one.
export const GlobalList = v.object({
  messages: v.pipe(v.array(GlobalMessage), v.maxLength(500)),
});
export type GlobalList = v.InferOutput<typeof GlobalList>;
export const GlobalPost = v.object({ id: v.pipe(v.string(), v.uuid()), text: GlobalText });
export const GlobalReport = v.object({ id: v.pipe(v.string(), v.uuid()) });
// Your reaction to a Global message, or null to take it back.
export const GlobalReact = v.object({ id: v.pipe(v.string(), v.uuid()), emoji: v.nullable(Emoji) });

// The handles you've blocked, for unblocking.
export const BlockList = v.object({ blocked: v.pipe(v.array(Handle), v.maxLength(10_000)) });
export type BlockList = v.InferOutput<typeof BlockList>;

// A crash or serious error, scrubbed on the Mac before it's sent. `install` is a random id
// per install, never tied to an account, so one Mac's reports can be told from many.
export const CrashReport = v.strictObject({
  install: v.pipe(v.string(), v.uuid()),
  version: v.pipe(v.string(), v.minLength(1), v.maxLength(40), NoControl),
  os: v.pipe(v.string(), v.maxLength(80), NoControl),
  component: v.picklist(['app', 'margind']),
  kind: v.picklist(['crash', 'error', 'hang']),
  what: v.pipe(v.string(), v.minLength(1), v.maxLength(200), NoControl),
  detail: v.pipe(v.string(), v.maxLength(48_000), NoControlText),
  at: Timestamp,
});
export type CrashReport = v.InferOutput<typeof CrashReport>;

export const Config = v.object({ protocol: v.number(), githubClientId: v.nullable(v.string()) });
export type Config = v.InferOutput<typeof Config>;

export const Session = v.object({ token: v.string(), handle: Handle, name: v.optional(Name) });
export type Session = v.InferOutput<typeof Session>;

export const FriendList = v.object({
  friends: v.array(v.object({ handle: Handle, name: v.optional(Name) })),
});
export type FriendList = v.InferOutput<typeof FriendList>;

// margind → api over the WebSocket. The server sets the sender from the session.
export const ClientFrame = v.variant('t', [
  // `to` limits this view to those friends (close friends); without it, everyone else.
  v.object({
    t: v.literal('presence'),
    presence: PublicPresence,
    to: v.optional(v.pipe(v.array(Handle), v.maxLength(1000))),
  }),
  // `control`: an encrypted instruction between the two margind (Control), not chat text.
  // With `group`, a copy of a group message for one member: the server lets members who
  // aren't friends reach each other, and counts it against the group budget.
  v.object({
    t: v.literal('send'),
    id: MessageId,
    to: Handle,
    ciphertext: Ciphertext,
    control: v.optional(v.literal(true)),
    group: v.optional(GroupId),
  }),
  v.object({ t: v.literal('ack'), id: MessageId }),
  // "I couldn't read your message `id`": the sender starts a new session and sends it again.
  v.object({ t: v.literal('reset'), to: Handle, id: MessageId }),
  // Answered with a pong, so margind can tell a live connection from one that died unnoticed.
  v.object({ t: v.literal('ping') }),
]);
export type ClientFrame = v.InferOutput<typeof ClientFrame>;

// api → margind over the WebSocket.
export const ServerFrame = v.variant('t', [
  v.object({ t: v.literal('presence'), from: Handle, presence: PublicPresence }),
  v.object({
    t: v.literal('message'),
    id: MessageId,
    from: Handle,
    sentAt: Timestamp,
    ciphertext: Ciphertext,
  }),
  // A Control from a friend or a fellow group member (then with the group it came through).
  // Its own frame, so a Margin too old to know it never shows it as chat.
  v.object({
    t: v.literal('control'),
    id: MessageId,
    from: Handle,
    sentAt: Timestamp,
    ciphertext: Ciphertext,
    group: v.optional(GroupId),
  }),
  // The server has stored a sent message (it is now safe to drop from the outbox), or refused it.
  v.object({ t: v.literal('accepted'), id: MessageId }),
  v.object({
    t: v.literal('rejected'),
    id: MessageId,
    error: v.pipe(v.string(), v.maxLength(200)),
  }),
  // A friend couldn't read message `id`: start a new session with them and send it again.
  v.object({ t: v.literal('reset'), from: Handle, id: MessageId }),
  v.object({ t: v.literal('friends-changed') }),
  // A new message in Global, sent to everyone online. A Margin too old to know it drops it.
  v.object({ t: v.literal('global'), message: GlobalMessage }),
  // Someone's reaction to a Global message changed (null: taken back).
  v.object({
    t: v.literal('global-reaction'),
    id: v.pipe(v.string(), v.uuid()),
    by: Handle,
    emoji: v.nullable(Emoji),
  }),
  // Someone joined or left one of your groups, or you were added or removed: fetch /groups.
  v.object({ t: v.literal('groups-changed') }),
  v.object({ t: v.literal('prekeys-low'), remaining: Count }),
  v.object({ t: v.literal('error'), error: v.pipe(v.string(), v.maxLength(200)) }),
  v.object({ t: v.literal('pong') }),
]);
export type ServerFrame = v.InferOutput<typeof ServerFrame>;

// What happens in a group, sent to each member inside a Control. Only margind reads it.
export const GroupMessage = v.variant('t', [
  // Chat text; the same id on every member's copy.
  v.object({ t: v.literal('text'), id: MessageId, text: v.pipe(v.string(), v.maxLength(4000)) }),
  // The group as the sender now has it, after they made a change (created it, added,
  // removed, renamed or left). A higher version wins; the change shown is the difference.
  v.object({
    t: v.literal('state'),
    version: Count,
    name: v.optional(GroupName),
    members: v.pipe(v.array(Handle), v.minLength(1), v.maxLength(GROUP_MAX)),
  }),
  v.object({ t: v.literal('unsend'), id: MessageId }),
  v.object({ t: v.literal('delivered'), id: MessageId }),
  v.object({ t: v.literal('read'), id: MessageId }),
  v.object({ t: v.literal('preview'), id: MessageId, preview: LinkPreview }),
  v.object({ t: v.literal('react'), id: MessageId, emoji: v.nullable(Emoji) }),
]);
export type GroupMessage = v.InferOutput<typeof GroupMessage>;

// The server's side of a group: who's in it, nothing else.
export const GroupCreate = v.object({
  id: GroupId,
  members: v.pipe(v.array(Handle), v.minLength(2), v.maxLength(GROUP_MAX - 1)),
});
export const GroupList = v.object({
  groups: v.array(v.object({ id: GroupId, members: v.array(Handle) })),
});
export type GroupList = v.InferOutput<typeof GroupList>;

// What a control frame carries once decrypted. Only the two margind ever read it.
export const Control = v.variant('t', [
  v.object({ t: v.literal('group'), group: GroupId, message: GroupMessage }),
  // Undo Send: remove a message you sent, for both of you.
  v.object({ t: v.literal('unsend'), id: MessageId }),
  // Read receipts: your message `id` reached their Mac; or they've read up to and including it.
  v.object({ t: v.literal('delivered'), id: MessageId }),
  v.object({ t: v.literal('read'), id: MessageId }),
  // The preview for a link in your message `id`.
  v.object({ t: v.literal('preview'), id: MessageId, preview: LinkPreview }),
  // Your reaction to message `id` (theirs or yours), or null to take it back.
  v.object({ t: v.literal('react'), id: MessageId, emoji: v.nullable(Emoji) }),
]);
export type Control = v.InferOutput<typeof Control>;
