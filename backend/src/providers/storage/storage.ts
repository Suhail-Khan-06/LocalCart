import { randomUUID } from 'node:crypto';
import { mkdir, unlink, writeFile } from 'node:fs/promises';
import path from 'node:path';

export interface ImageStorage {
  /** Stores bytes and returns the public URL (relative URLs are resolved against the API origin by clients). */
  save(bytes: Buffer, contentType: string): Promise<string>;
  remove(url: string): Promise<void>;
}

const EXT: Record<string, string> = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };

/** Detects the real image type from magic bytes (the client's MIME type and filename are untrusted). */
export function sniffImageType(b: Buffer): 'image/jpeg' | 'image/png' | 'image/webp' | null {
  if (b.length >= 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'image/jpeg';
  if (b.length >= 8 && b.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) return 'image/png';
  if (b.length >= 12 && b.toString('ascii', 0, 4) === 'RIFF' && b.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
  return null;
}

/** Stores files on local disk under UPLOAD_DIR, served at /uploads. */
export class LocalImageStorage implements ImageStorage {
  constructor(private readonly dir: string) {}

  async save(bytes: Buffer, contentType: string): Promise<string> {
    const ext = EXT[contentType];
    if (!ext) throw new Error(`Unsupported content type ${contentType}`);
    await mkdir(this.dir, { recursive: true });
    const name = `${randomUUID()}.${ext}`;
    await writeFile(path.join(this.dir, name), bytes);
    return `/uploads/${name}`;
  }

  async remove(url: string): Promise<void> {
    if (!url.startsWith('/uploads/')) return; // seed images and external URLs are not ours to delete
    const name = path.basename(url);
    await unlink(path.join(this.dir, name)).catch(() => undefined);
  }
}
