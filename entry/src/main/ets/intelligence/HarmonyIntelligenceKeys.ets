import { huks } from '@kit.UniversalKeystoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import { SqlDatabase, PendingDecisionFingerprint } from '@personal-intelligence/core';
import { IntelligenceCrypto } from './IntelligenceMemory';
import { VerifiedIntelligenceIdentity, IntelligenceSession } from './IntelligenceSession';
import { encodeUtf8Compat } from '../utils/TextEncodingCompat';
import { intelligenceKeyExists } from './IntelligenceKeyExistence';

interface IntelligenceKeyRow { version: number; }
class HarmonyIntelligenceCrypto implements IntelligenceCrypto {
  readonly fingerprint: PendingDecisionFingerprint;
  constructor(fingerprint: PendingDecisionFingerprint) { this.fingerprint = fingerprint; }
  nextId(): string { return util.generateRandomUUID(true); }
  hash(content: string): string { return intelligenceHash(content); }
}

export function intelligenceHex(bytes: Uint8Array): string {
  let result = '';
  for (let index = 0; index < bytes.length; index++) result += bytes[index].toString(16).padStart(2, '0');
  return result;
}
export function intelligenceHash(content: string): string {
  const hash = cryptoFramework.createMd('SHA256');
  hash.updateSync({ data: encodeUtf8Compat(content) });
  return intelligenceHex(hash.digestSync().data);
}

export class HarmonyIntelligenceKeys {
  static async open(db: SqlDatabase, identity: VerifiedIntelligenceIdentity, session: IntelligenceSession): Promise<IntelligenceCrypto> {
    const generation = session.capture();
    const alias = 'dongni-pi-' + intelligenceHash(JSON.stringify([identity.subjectGroupId, identity.subjectId, identity.keyVersion]));
    const properties: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_HMAC },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: 256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_MAC },
      { tag: huks.HuksTag.HUKS_TAG_DIGEST, value: huks.HuksKeyDigest.HUKS_DIGEST_SHA256 }
    ];
    await db.execute('CREATE TABLE IF NOT EXISTS dongni_pi_key_version (version INTEGER NOT NULL)', []);
    const rows = await db.query<IntelligenceKeyRow>('SELECT version FROM dongni_pi_key_version', []);
    if (rows.length > 1 || (rows.length === 1 && rows[0].version !== identity.keyVersion)) throw new Error('个人记忆密钥版本不匹配');
    const exists = await intelligenceKeyExists((): Promise<boolean> => huks.isKeyItemExist(alias, { properties: [] }));
    if (!exists && rows.length > 0) throw new Error('个人记忆密钥不可用，请恢复原密钥');
    if (!exists) await huks.generateKeyItem(alias, { properties });
    session.assert(generation);
    if (rows.length === 0) await db.execute('INSERT INTO dongni_pi_key_version VALUES (?)', [identity.keyVersion]);
    const fingerprint: PendingDecisionFingerprint = { digest: async (user: string, content: string): Promise<string> => {
        session.assert(generation, user);
        const handle = await huks.initSession(alias, { properties });
        try {
          const result = await huks.finishSession(handle.handle, { properties,
            inData: encodeUtf8Compat(JSON.stringify(['dongnilife-decision-v1', user, identity.keyVersion, content])) });
          session.assert(generation, user);
          if (result.outData === undefined) throw new Error('Missing HMAC output');
          return intelligenceHex(result.outData);
        } catch (error) {
          try { await huks.abortSession(handle.handle, { properties: [] }); } catch (_) {}
          throw error as Error;
        }
      } };
    return new HarmonyIntelligenceCrypto(fingerprint);
  }
}
