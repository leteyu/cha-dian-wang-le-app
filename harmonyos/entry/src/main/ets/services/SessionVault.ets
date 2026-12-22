import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { ChaoxingSessionSnapshot } from './ChaoxingService';

const PREFIX: string = 'chadianwang.cx.session.v2';
const META_ALIAS: string = `${PREFIX}.meta`;
const CHUNK_BYTES: number = 800;
const MAX_CHUNKS: number = 32;

function encode(text: string): Uint8Array {
  return new util.TextEncoder().encodeInto(text);
}

function decode(bytes: Uint8Array): string {
  return util.TextDecoder.create('utf-8').decodeToString(bytes);
}

function aliasFor(index: number): string {
  return `${PREFIX}.chunk.${index}`;
}

function aliasQuery(alias: string): asset.AssetMap {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, encode(alias));
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  return query;
}

async function readAssetBytes(alias: string): Promise<Uint8Array> {
  let rows: Array<asset.AssetMap> = [];
  try {
    rows = await asset.query(aliasQuery(alias));
  } catch (error) {
    const detail: string = error instanceof Error ? error.message : '安全资产服务返回未知错误';
    throw new Error(`读取设备安全存储失败：${detail}`);
  }
  if (rows.length === 0) {
    throw new Error('安全会话记录不存在');
  }
  const secret: Object | undefined = rows[0].get(asset.Tag.SECRET);
  if (!(secret instanceof Uint8Array)) {
    throw new Error('安全会话记录格式无效');
  }
  return secret as Uint8Array;
}

async function removeAlias(alias: string): Promise<void> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, encode(alias));
  try {
    await asset.remove(query);
  } catch (error) {
    // Missing aliases are normal during first-time save and clear.
  }
}

async function addSecret(alias: string, bytes: Uint8Array): Promise<void> {
  const attributes: asset.AssetMap = new Map();
  attributes.set(asset.Tag.SECRET, bytes);
  attributes.set(asset.Tag.ALIAS, encode(alias));
  attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
  try {
    await asset.add(attributes);
  } catch (error) {
    const detail: string = error instanceof Error ? error.message : '安全资产服务返回未知错误';
    throw new Error(`写入设备安全存储失败：${detail}`);
  }
}

/** Optional secure persistence for unattended WorkScheduler sync. Never saved in Preferences or JSON backup. */
export class SessionVault {
  static async save(snapshot: ChaoxingSessionSnapshot): Promise<void> {
    if (!snapshot.connected || snapshot.cookies.length === 0) {
      throw new Error('当前没有可保存的学习通登录会话');
    }
    const serialized: Uint8Array = encode(JSON.stringify(snapshot));
    const chunkCount: number = Math.ceil(serialized.length / CHUNK_BYTES);
    if (chunkCount < 1 || chunkCount > MAX_CHUNKS) {
      throw new Error('当前登录态超过系统安全存储容量，请关闭后台记住登录或重新扫码');
    }
    // Clear every reserved slot so an interrupted prior write cannot leave stale chunks.
    for (let index = 0; index < MAX_CHUNKS; index += 1) {
      await removeAlias(aliasFor(index));
    }
    await removeAlias(META_ALIAS);
    for (let index = 0; index < chunkCount; index += 1) {
      const start: number = index * CHUNK_BYTES;
      const end: number = Math.min(serialized.length, start + CHUNK_BYTES);
      await addSecret(aliasFor(index), serialized.slice(start, end));
    }
    const meta: Uint8Array = encode(JSON.stringify({ version: 2, count: chunkCount, savedAt: Date.now() }));
    await addSecret(META_ALIAS, meta);
  }

  static async load(): Promise<ChaoxingSessionSnapshot | undefined> {
    try {
      const metaBytes: Uint8Array = await readAssetBytes(META_ALIAS);
      const meta: Record<string, Object> = JSON.parse(decode(metaBytes)) as Record<string, Object>;
      const count: number = Math.floor(Number(meta['count']));
      if (!Number.isFinite(count) || count < 1 || count > MAX_CHUNKS) {
        return undefined;
      }
      const chunks: Uint8Array[] = [];
      let totalBytes: number = 0;
      for (let index = 0; index < count; index += 1) {
        const chunk: Uint8Array = await readAssetBytes(aliasFor(index));
        chunks.push(chunk);
        totalBytes += chunk.length;
      }
      const merged: Uint8Array = new Uint8Array(totalBytes);
      let offset: number = 0;
      for (const chunk of chunks) {
        merged.set(chunk, offset);
        offset += chunk.length;
      }
      return JSON.parse(decode(merged)) as ChaoxingSessionSnapshot;
    } catch (error) {
      return undefined;
    }
  }

  static async clear(): Promise<void> {
    await removeAlias(META_ALIAS);
    for (let index = 0; index < MAX_CHUNKS; index += 1) {
      await removeAlias(aliasFor(index));
    }
  }
}
