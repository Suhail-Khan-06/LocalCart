// Generates the Android launcher icons (legacy PNGs + adaptive-icon foreground) from an
// SVG drawn here, so no third-party artwork is involved. Uses sharp from the backend's
// devDependencies:  node tool/generate_launcher_icons.mjs   (run from mobile/)
import { createRequire } from 'node:module';
import { mkdirSync, writeFileSync } from 'node:fs';

const require = createRequire(new URL('../../backend/package.json', import.meta.url));
const sharp = require('sharp');

const BRAND = '#0E7C66';
const RES = 'android/app/src/main/res';

// A storefront: scalloped awning over a shop body with a door. 108 x 108 canvas, artwork kept
// inside the central 66 x 66 safe zone that adaptive-icon masks never crop.
const storefront = `
  <g fill="#FFFFFF">
    <path d="M33 37h42l5 12H28z"/>
    <path d="M28 48.5h52v3.5a6.5 6.5 0 0 1-13 0 6.5 6.5 0 0 1-13 0 6.5 6.5 0 0 1-13 0 6.5 6.5 0 0 1-13 0z"/>
    <path d="M32 58.5a9 9 0 0 0 9-1 9 9 0 0 0 13 0 9 9 0 0 0 13 0 9 9 0 0 0 9 1V74a3 3 0 0 1-3 3H35a3 3 0 0 1-3-3z"/>
  </g>
  <rect x="47" y="63" width="14" height="14" rx="2" fill="${BRAND}"/>`;

const svg = ({ background }) => Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108">
  ${background ? `<rect width="108" height="108" rx="24" fill="${BRAND}"/>` : ''}
  ${storefront}
</svg>`);

// Legacy icon: the 108 canvas cropped to its central 72 units (what a launcher shows).
const legacySvg = Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="18 18 72 72">
  <rect x="18" y="18" width="72" height="72" rx="16" fill="${BRAND}"/>
  ${storefront}
</svg>`);

const densities = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
for (const [name, scale] of Object.entries(densities)) {
  const dir = `${RES}/mipmap-${name}`;
  mkdirSync(dir, { recursive: true });
  await sharp(legacySvg).resize(Math.round(48 * scale)).png().toFile(`${dir}/ic_launcher.png`);
  await sharp(svg({ background: false })).resize(Math.round(108 * scale)).png().toFile(`${dir}/ic_launcher_foreground.png`);
}

mkdirSync(`${RES}/mipmap-anydpi-v26`, { recursive: true });
writeFileSync(
  `${RES}/mipmap-anydpi-v26/ic_launcher.xml`,
  `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
`,
);
writeFileSync(
  `${RES}/values/ic_launcher_background.xml`,
  `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">${BRAND}</color>
</resources>
`,
);
// A 512 px copy for the README and release page.
mkdirSync('../docs/images', { recursive: true });
await sharp(svg({ background: true })).resize(512).png().toFile('../docs/images/app-icon.png');
console.log('launcher icons written');
