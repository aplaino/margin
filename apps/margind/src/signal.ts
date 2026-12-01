import { createHash } from 'node:crypto';
import type { Ciphertext, KeyBundle, PeerBundle } from '@margin/protocol';
// libsignal (the JS port: X3DH + Double Ratchet) ships without types; see libsignal.d.ts.
// A static import, so it's bundled into the compiled margind.
import libsignal from 'libsignal';
import type { Store } from './store';

const {
  keyhelper,
  ProtocolAddress,
  SessionBuilder,
  SessionCipher,
  SessionRecord,
  SessionError,
  MessageCounterError,
  UntrustedIdentityKeyError,
} = libsignal;

// A message that failed because a session was lost (theirs or ours) heals by starting a new
// one. A replay or a different identity key never does.
export const healable = (e: unknown) =>
  e instanceof SessionError && !(e instanceof MessageCounterError);

type KeyPair = { pubKey: Buffer; privKey: Buffer };
type Saved = {
  identity: { pub: string; priv: string };
  registrationId: number;
  signed: { keyId: number; pub: string; priv: string; signature: string };
};

export const PREKEY_BATCH = 50;
export const PREKEY_CAP = 200;
const b64 = (b: Buffer) => b.toString('base64');
const buf = (s: string) => Buffer.from(s, 'base64');

// The new identity key a message or bundle arrived with, when it isn't the one pinned.
export const changedKey = (e: unknown): string | undefined =>
  e instanceof UntrustedIdentityKeyError
    ? b64(Buffer.from((e as { identityKey: Buffer }).identityKey))
    : undefined;

// Signal's numeric fingerprint: 30 digits per person from 5200 rounds of SHA-512 over their
// identity key and handle.
function fingerprint(key: Buffer, id: string) {
  let hash = Buffer.concat([Buffer.from([0, 0]), key, Buffer.from(id)]);
  for (let i = 0; i < 5200; i++) hash = createHash('sha512').update(hash).update(key).digest();
  return Array.from({ length: 6 }, (_, i) =>
    String(hash.readUIntBE(i * 5, 5) % 100_000).padStart(5, '0'),
  ).join('');
}

// 1:1 end-to-end encryption (a group message is a copy for each member). Identity keys are
// pinned per friend, or per group member who isn't a friend, in the store; a message from
// anyone presenting a different identity key is rejected.
export class Signal {
  private identity: KeyPair;
  private registrationId: number;
  private signed: { keyId: number; keyPair: KeyPair; signature: Buffer };

  constructor(private store: Store) {
    const saved = store.getJson<Saved>('signal:self');
    if (saved) {
      this.identity = { pubKey: buf(saved.identity.pub), privKey: buf(saved.identity.priv) };
      this.registrationId = saved.registrationId;
      this.signed = {
        keyId: saved.signed.keyId,
        keyPair: { pubKey: buf(saved.signed.pub), privKey: buf(saved.signed.priv) },
        signature: buf(saved.signed.signature),
      };
      return;
    }
    this.identity = keyhelper.generateIdentityKeyPair();
    this.registrationId = keyhelper.generateRegistrationId();
    this.signed = keyhelper.generateSignedPreKey(this.identity, 1);
    store.setJson('signal:self', {
      identity: { pub: b64(this.identity.pubKey), priv: b64(this.identity.privKey) },
      registrationId: this.registrationId,
      signed: {
        keyId: this.signed.keyId,
        pub: b64(this.signed.keyPair.pubKey),
        priv: b64(this.signed.keyPair.privKey),
        signature: b64(this.signed.signature),
      },
    } satisfies Saved);
    this.replenish();
  }

  identityKey() {
    return b64(this.identity.pubKey);
  }

  bundle(): KeyBundle {
    const preKeys = [];
    for (const id of this.store.preKeyIds()) {
      const pk = this.store.loadPreKey(id);
      if (pk) preKeys.push({ keyId: id, publicKey: b64(pk.pubKey) });
    }
    return {
      registrationId: this.registrationId,
      identityKey: this.identityKey(),
      signedPreKey: {
        keyId: this.signed.keyId,
        publicKey: b64(this.signed.keyPair.pubKey),
        signature: b64(this.signed.signature),
      },
      preKeys,
    };
  }

  // Fresh one-time prekeys, numbered after the highest ever used (used ones are deleted locally).
  // Never holds more than the server will (200), however often it's asked.
  replenish(count = PREKEY_BATCH) {
    count = Math.min(count, PREKEY_CAP - this.store.preKeyIds().length);
    if (count <= 0) return [];
    const highest = Number(this.store.get('signal:maxPreKey')?.toString() ?? 0);
    const start = Math.max(highest, ...this.store.preKeyIds()) + 1;
    const preKeys = [];
    for (let id = start; id < start + count; id++) {
      const pk = keyhelper.generatePreKey(id);
      this.store.addPreKey(id, pk.keyPair.pubKey, pk.keyPair.privKey);
      preKeys.push({ keyId: id, publicKey: b64(pk.keyPair.pubKey) });
    }
    this.store.set('signal:maxPreKey', String(start + count - 1));
    return preKeys;
  }

  // 60 digits from both identity keys and handles, the same on both Macs, for comparing in
  // person or on a call.
  safetyNumber(ourHandle: string, theirHandle: string, theirKey: string): string {
    const digits = [
      fingerprint(this.identity.pubKey, ourHandle),
      fingerprint(buf(theirKey), theirHandle),
    ]
      .sort()
      .join('');
    return (digits.match(/.{5}/g) ?? []).join(' ');
  }

  private storage() {
    const store = this.store;
    return {
      loadSession: async (id: string) => {
        const bytes = store.loadSignalSession(id);
        return bytes ? SessionRecord.deserialize(JSON.parse(bytes.toString())) : undefined;
      },
      // serialize() returns a plain object, not bytes.
      storeSession: async (id: string, record: { serialize(): object }) =>
        store.storeSignalSession(id, JSON.stringify(record.serialize())),
      // Called with "handle" or "handle.<deviceId>" depending on the code path.
      isTrustedIdentity: (address: string, key: Buffer) => {
        const pinned = store.identityKey(address.replace(/\.\d+$/, ''));
        return pinned !== undefined && pinned === b64(key);
      },
      loadPreKey: async (id: number | string) => store.loadPreKey(Number(id)),
      removePreKey: (id: number) => store.removePreKey(id),
      loadSignedPreKey: () => this.signed.keyPair,
      getOurRegistrationId: () => this.registrationId,
      getOurIdentity: () => this.identity,
    };
  }

  hasSession(handle: string) {
    const bytes = this.store.loadSignalSession(`${handle}.1`);
    return !!bytes && SessionRecord.deserialize(JSON.parse(bytes.toString())).haveOpenSession();
  }

  // Starts a session from the friend's bundle the first time; after that the bundle isn't needed.
  async encrypt(handle: string, plaintext: string, bundle?: PeerBundle): Promise<Ciphertext> {
    const address = new ProtocolAddress(handle, 1);
    const storage = this.storage();
    if (!this.hasSession(handle)) {
      if (!bundle) throw new Error('no session and no bundle to start one');
      const preKey = bundle.preKeys[0];
      await new SessionBuilder(storage, address).initOutgoing({
        registrationId: bundle.registrationId,
        identityKey: buf(bundle.identityKey),
        signedPreKey: {
          keyId: bundle.signedPreKey.keyId,
          publicKey: buf(bundle.signedPreKey.publicKey),
          signature: buf(bundle.signedPreKey.signature),
        },
        ...(preKey ? { preKey: { keyId: preKey.keyId, publicKey: buf(preKey.publicKey) } } : {}),
      });
    }
    const message = await new SessionCipher(storage, address).encrypt(Buffer.from(plaintext));
    const body =
      typeof message.body === 'string'
        ? Buffer.from(message.body, 'binary')
        : Buffer.from(message.body);
    return { type: message.type as number, body: b64(body) };
  }

  async decrypt(from: string, ciphertext: Ciphertext): Promise<string> {
    const cipher = new SessionCipher(this.storage(), new ProtocolAddress(from, 1));
    const plain =
      ciphertext.type === 3
        ? await cipher.decryptPreKeyWhisperMessage(buf(ciphertext.body))
        : await cipher.decryptWhisperMessage(buf(ciphertext.body));
    return Buffer.from(plain).toString();
  }
}
