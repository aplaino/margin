import * as v from 'valibot';

// Bumped on any breaking change to the server or local protocol.
export const PROTOCOL = 2;

// Control and invisible formatting characters (Unicode Cc, Cf, Zl, Zp: escapes, bidi
// overrides and isolates, zero-width and direction marks, soft hyphens, line separators)
// can rewrite a terminal or disguise text in the drawer.
export const CONTROL = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/gu;
// A nudge travels as an ordinary encrypted message with this text: two invisible separators
// (format characters, which no typed message may contain) and a wave. A Margin that doesn't
// know nudges strips the separators and shows the wave.
export const NUDGE = '⁣⁣👋';
// A very large nudge (the wave held down): one more separator.
export const BIG_NUDGE = '⁣⁣⁣👋';
export const NoControl = v.regex(/^[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]*$/u);
// Chat also keeps newlines, tabs, and the zero-width (non-)joiners that emoji sequences
// and scripts like Persian and Hindi need.
export const NoControlText = v.regex(/^(?:[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]|[\t\n\u200c\u200d])*$/u);

// Lowercased GitHub login.
export const Handle = v.pipe(v.string(), v.regex(/^[a-z0-9](?:[a-z0-9-]{0,37}[a-z0-9])?$/));
export type Handle = v.InferOutput<typeof Handle>;

// Display name from GitHub, shown next to the handle.
export const Name = v.pipe(v.string(), v.minLength(1), v.maxLength(64), NoControl);

export const Tool = v.picklist([
  'claude-code',
  'codex',
  'opencode',
  'gemini-cli',
  'qwen-code',
  'factory',
  'codebuddy',
  'qoder',
  'kimi-code',
  'cursor',
  'ollama',
  'lm-studio',
  'shell',
]);
export type Tool = v.InferOutput<typeof Tool>;

export const Model = v.pipe(v.string(), v.regex(/^[A-Za-z0-9._:/@-]{1,80}$/));

// "owner/name" of a public GitHub repo.
export const Repo = v.pipe(v.string(), v.regex(/^[A-Za-z0-9-]{1,39}\/[A-Za-z0-9._-]{1,100}$/));

// Where a coding tool's turn is: running, finished and waiting for you, asking to use a tool,
// or just open (waiting for over 5 minutes, or not prompted yet).
export const TurnState = v.picklist(['working', 'waiting', 'approval', 'open']);
export type TurnState = v.InferOutput<typeof TurnState>;

// What the agent is doing, from the name of the tool it's using (never its input).
export const Work = v.picklist(['read', 'edit', 'run', 'web', 'browser', 'agents']);
export type Work = v.InferOutput<typeof Work>;

export const Timestamp = v.pipe(v.number(), v.integer(), v.minValue(0));
export const Count = v.pipe(
  v.number(),
  v.integer(),
  v.minValue(0),
  v.maxValue(Number.MAX_SAFE_INTEGER),
);

export const Status = v.picklist(['online', 'idle', 'offline']);
export type Status = v.InferOutput<typeof Status>;

// A name you gave a private project ("School"), shown instead of "private project". Letters,
// marks and digits in any script, spaces and a little plain punctuation, nothing else: no slash
// or look-alike, so it can't pass for an owner/repo, and no dot or bullet of any kind, so it
// can't fake the next part of a line.
export const PROJECT_NAME = /^[\p{L}\p{M}\p{N} '&+()\-_,!?]*$/u;
export const ProjectName = v.pipe(
  v.string(),
  v.minLength(1),
  v.maxLength(40),
  NoControl,
  v.regex(PROJECT_NAME),
);

export const PublicProject = v.variant('visibility', [
  v.object({ visibility: v.literal('private'), name: v.optional(ProjectName) }),
  v.object({ visibility: v.literal('public'), repo: Repo }),
]);

// The only shape of activity that may leave the machine. Every field is optional
// because the user can turn each one off.
export const PublicActivity = v.object({
  // A tool added in a later version is dropped rather than failing the whole presence.
  tool: v.optional(v.fallback(v.optional(Tool), undefined)),
  model: v.optional(Model),
  project: v.optional(PublicProject),
  // Session start, rounded down to the minute.
  since: v.optional(Timestamp),
  // Values added in a later version are dropped, like a newer tool.
  state: v.optional(v.fallback(v.optional(TurnState), undefined)),
  // When the turn reached that state, rounded down to the minute ("waiting 3m").
  stateAt: v.optional(Timestamp),
  work: v.optional(v.fallback(v.optional(Work), undefined)),
  // Subagents running in this session.
  agents: v.optional(v.pipe(Count, v.maxValue(99))),
});
export type PublicActivity = v.InferOutput<typeof PublicActivity>;

// The song playing in Spotify or Music on the sender's Mac, as the app announced it. Only a
// Spotify track has a link, built on the receiving Mac from its id alone.
export const Player = v.picklist(['spotify', 'music']);
export const SongText = v.pipe(v.string(), v.minLength(1), v.maxLength(100), NoControl);
export const Listening = v.object({
  title: SongText,
  artist: v.optional(SongText),
  // A player added in a later version is dropped, like a newer tool.
  app: v.optional(v.fallback(v.optional(Player), undefined)),
  spotify: v.optional(v.pipe(v.string(), v.regex(/^[0-9A-Za-z]{22}$/))),
});
export type Listening = v.InferOutput<typeof Listening>;

// Global: one public room for everyone on Margin. Not end-to-end encrypted; the server keeps
// the last GLOBAL_KEEP messages. One line of up to 500 characters, at most one every 5 seconds.
export const GLOBAL_KEEP = 500;
export const GLOBAL_EVERY_MS = 5_000;
// One line, with the zero-width (non-)joiners that emoji like 😵‍💫 and some scripts need.
export const GlobalText = v.pipe(
  v.string(),
  v.minLength(1),
  v.maxLength(500),
  v.regex(/^(?:[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]|[\u200c\u200d])*$/u),
);
// A reaction: one emoji (skin tones and joined ones like 🧑‍💻 included), one per person on
// each message; picking another replaces it.
export const Emoji = v.pipe(
  v.string(),
  v.minLength(1),
  v.maxLength(32),
  v.emoji(),
  v.maxGraphemes(1),
);
export const Reaction = v.object({ by: Handle, emoji: Emoji });
export type Reaction = v.InferOutput<typeof Reaction>;
export const Reactions = v.pipe(v.array(Reaction), v.maxLength(1000));

export const GlobalMessage = v.object({
  id: v.pipe(v.string(), v.uuid()),
  from: Handle,
  name: v.optional(Name),
  text: GlobalText,
  sentAt: v.pipe(v.number(), v.integer(), v.minValue(0)),
  reactions: v.optional(Reactions),
});
export type GlobalMessage = v.InferOutput<typeof GlobalMessage>;

// Recent totals, worked out on the sender's Mac by its local day. Each group follows its
// sharing switch: tokens (today, week, daily), prompts, time (minutes, days, sessions,
// longest), tool and model.
export const PublicStats = v.object({
  today: v.optional(Count),
  week: v.optional(Count),
  // Tokens on each of the last 14 days, oldest first.
  daily: v.optional(v.pipe(v.array(Count), v.maxLength(14))),
  // Minutes in a tool, not idle, over the last 7 days.
  minutes: v.optional(Count),
  // Days with any tool use among the last 14.
  days: v.optional(v.pipe(Count, v.maxValue(14))),
  // Prompts sent to coding tools: today, over the last 7 days, and since counting began.
  promptsToday: v.optional(Count),
  promptsWeek: v.optional(Count),
  prompts: v.optional(Count),
  // Coding sessions started over the last 7 days, and the longest one's minutes in a tool.
  sessions: v.optional(Count),
  longest: v.optional(Count),
  // The tool and model with the most time over the last 7 days.
  tool: v.optional(v.fallback(v.optional(Tool), undefined)),
  model: v.optional(Model),
});
export type PublicStats = v.InferOutput<typeof PublicStats>;

export const PublicPresence = v.object({
  status: Status,
  activity: v.optional(PublicActivity),
  // Other coding sessions open at the same time, after the sharing settings ("+2 more").
  others: v.optional(v.pipe(v.array(PublicActivity), v.maxLength(8))),
  listening: v.optional(Listening),
  // All-time input + output + cache-write tokens across connected tools.
  tokens: v.optional(Count),
  stats: v.optional(PublicStats),
  at: Timestamp,
});
export type PublicPresence = v.InferOutput<typeof PublicPresence>;

export const Ciphertext = v.object({
  type: v.pipe(v.number(), v.integer(), v.minValue(1), v.maxValue(3)),
  body: v.pipe(v.string(), v.base64(), v.maxLength(65_536)),
});
export type Ciphertext = v.InferOutput<typeof Ciphertext>;

export const MessageId = v.pipe(v.string(), v.uuid());

// A group chat, named by the Mac that made it.
export const GroupId = v.pipe(v.string(), v.uuid());
export const GroupName = v.pipe(v.string(), v.minLength(1), v.maxLength(64), NoControl);
// You and up to 15 others.
export const GROUP_MAX = 16;

// A link's preview, fetched on the sender's Mac and sent encrypted after the message, so the
// receiving Mac never contacts the site. Its address must appear in the message's text.
export const LinkPreview = v.object({
  url: v.pipe(v.string(), v.maxLength(2048), v.url(), v.startsWith('https://')),
  title: v.pipe(v.string(), v.minLength(1), v.maxLength(200), NoControl),
  detail: v.optional(v.pipe(v.string(), v.maxLength(300), NoControl)),
  site: v.optional(v.pipe(v.string(), v.maxLength(80), NoControl)),
  // A small JPEG, base64; it has to fit in one encrypted control.
  image: v.optional(v.pipe(v.string(), v.base64(), v.maxLength(24_000))),
});
export type LinkPreview = v.InferOutput<typeof LinkPreview>;
