/**
 * Downloads the demo product photos used by the seed from Wikimedia Commons and
 * regenerates docs/ATTRIBUTION.md from each file's licence metadata.
 *
 *   npm run seed:images            # download missing images, rewrite attribution
 *   npm run seed:images -- --force # re-download everything
 *
 * The photos are pinned by Commons file title in scripts/seed-images.json, so runs are
 * reproducible. Only freely reusable licences are accepted (CC0, public domain,
 * CC BY / CC BY-SA); anything else stops the script. No account or API key is needed.
 * Afterwards run `npm run db:seed` so products point at /static/products/<key>.jpg.
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import sharp from 'sharp';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const OUT_DIR = path.join(ROOT, 'public', 'products');
const MANIFEST = path.join(ROOT, 'scripts', 'seed-images.json');
const ATTRIBUTION = path.join(ROOT, '..', 'docs', 'ATTRIBUTION.md');
const API = 'https://commons.wikimedia.org/w/api.php';
// Wikimedia asks automated clients for a descriptive User-Agent.
const USER_AGENT = 'LocalCart-seed-images/1.0 (local development script)';
const WIDTH = 800; // thumbnail requested from Commons
const SIZE = 600; // stored as a square SIZE x SIZE JPEG
const FREE_LICENCE = /^(CC0( 1\.0)?|Public domain|CC BY(-SA)? (2\.0|2\.5|3\.0|4\.0))$/i;

type Manifest = Record<string, string>; // image key -> "File:..."
interface CommonsImageInfo {
  url: string;
  thumburl?: string;
  descriptionurl: string;
  extmetadata?: Record<string, { value?: string } | undefined>;
}
interface ImageInfo {
  key: string;
  title: string;
  pageUrl: string;
  thumbUrl: string;
  licence: string;
  licenceUrl: string | null;
  author: string;
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const stripHtml = (html = '') =>
  html.replace(/<[^>]*>/g, '').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/\s+/g, ' ').trim();

/** GET with backoff on 429/5xx, honouring Retry-After. */
async function politeFetch(url: string): Promise<Response> {
  for (let attempt = 0; attempt < 6; attempt++) {
    const res = await fetch(url, { headers: { 'user-agent': USER_AGENT }, signal: AbortSignal.timeout(30_000) });
    if (res.ok) return res;
    if (res.status !== 429 && res.status < 500) throw new Error(`${res.status} for ${url}`);
    const wait = Number(res.headers.get('retry-after') ?? 0) * 1000 || 5000 * (attempt + 1);
    console.warn(`  ${res.status}, retrying in ${wait / 1000}s`);
    await sleep(wait);
  }
  throw new Error(`Gave up on ${url}`);
}

/** Licence + thumbnail metadata for up to 50 titles in one request. */
async function lookup(manifest: Manifest): Promise<ImageInfo[]> {
  const entries = Object.entries(manifest);
  const infos: ImageInfo[] = [];
  for (let i = 0; i < entries.length; i += 50) {
    const batch = entries.slice(i, i + 50);
    const url = new URL(API);
    Object.entries({
      action: 'query',
      format: 'json',
      formatversion: '2',
      prop: 'imageinfo',
      iiprop: 'url|extmetadata',
      iiurlwidth: String(WIDTH),
      titles: batch.map(([, title]) => title).join('|'),
    }).forEach(([k, v]) => url.searchParams.set(k, v));
    const body = (await (await politeFetch(url.toString())).json()) as {
      query: { normalized?: { from: string; to: string }[]; pages: { title: string; missing?: boolean; imageinfo?: CommonsImageInfo[] }[] };
    };
    const normalized = new Map((body.query.normalized ?? []).map((n) => [n.from, n.to]));
    for (const [key, requested] of batch) {
      const title = normalized.get(requested) ?? requested;
      const page = body.query.pages.find((p) => p.title === title);
      const info = page?.imageinfo?.[0];
      if (!page || page.missing || !info) throw new Error(`${key}: "${requested}" not found on Commons`);
      const meta = info.extmetadata ?? {};
      infos.push({
        key,
        title,
        pageUrl: info.descriptionurl,
        thumbUrl: info.thumburl ?? info.url,
        licence: stripHtml(meta.LicenseShortName?.value),
        licenceUrl: meta.LicenseUrl?.value ?? null,
        author: stripHtml(meta.Artist?.value) || 'Unknown author',
      });
    }
  }
  return infos;
}

function attributionMarkdown(infos: ImageInfo[]): string {
  const rows = infos
    .sort((a, b) => a.key.localeCompare(b.key))
    .map((i) => {
      const licence = i.licenceUrl ? `[${i.licence}](${i.licenceUrl})` : i.licence;
      const name = i.title.replace(/^File:/, '').replace(/\|/g, '\\|');
      return `| \`${i.key}.jpg\` | [${name}](${i.pageUrl}) | ${i.author.replace(/\|/g, '\\|')} | ${licence} |`;
    });
  return `# Image attribution

The demo product photos in \`backend/public/products/\` come from [Wikimedia Commons](https://commons.wikimedia.org/)
and are used under the licences below. **Changes:** each photo was cropped to a square and resized to ${SIZE} x ${SIZE} px;
nothing else was altered. This file is generated by \`npm run seed:images\` (\`backend/scripts/fetch-seed-images.ts\`); do not edit it by hand.

| File | Source | Author | Licence |
|---|---|---|---|
${rows.join('\n')}

The Inter font is used under the SIL Open Font License 1.1 (see \`mobile/assets/fonts/\`).
`;
}

async function main() {
  const force = process.argv.includes('--force');
  const manifest = JSON.parse(readFileSync(MANIFEST, 'utf8')) as Manifest;
  mkdirSync(OUT_DIR, { recursive: true });

  const infos = await lookup(manifest);
  const notFree = infos.filter((i) => !FREE_LICENCE.test(i.licence));
  if (notFree.length) {
    throw new Error(`Refusing non-free licences:\n${notFree.map((i) => `  ${i.key}: ${i.title} (${i.licence})`).join('\n')}`);
  }

  let downloaded = 0;
  for (const info of infos) {
    const file = path.join(OUT_DIR, `${info.key}.jpg`);
    if (existsSync(file) && !force) continue;
    const res = await politeFetch(info.thumbUrl);
    if (!res.headers.get('content-type')?.startsWith('image/')) throw new Error(`${info.key}: expected an image`);
    // Square centre crop keeps product cards uniform and files small (~50 KB).
    await sharp(Buffer.from(await res.arrayBuffer()))
      .rotate()
      .resize(SIZE, SIZE, { fit: 'cover', position: 'attention' })
      .jpeg({ quality: 80, mozjpeg: true })
      .toFile(file);
    downloaded++;
    console.log(`  ${info.key}.jpg  ← ${info.title} (${info.licence})`);
    await sleep(1000); // be gentle with upload.wikimedia.org
  }

  writeFileSync(ATTRIBUTION, attributionMarkdown(infos));
  console.log(`Downloaded ${downloaded}, kept ${infos.length - downloaded}. Wrote docs/ATTRIBUTION.md. Run "npm run db:seed" next.`);
}

main().catch((err) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
