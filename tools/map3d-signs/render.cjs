// Decision 352: draws RailwayGameApp/Resources/Map3D/Map3DSigns.png from
// atlas.html and words.json in headless Chromium (the session's own;
// Playwright, Apache-2.0, only on the developer's machine).
//
//   node tools/map3d-signs/render.cjs <Noto Sans TC folder> <out.png> [words.json]
//
// The font folder is @fontsource/noto-sans-tc 5.1.0's package (SIL Open
// Font License 1.1), unpacked: `npm pack @fontsource/noto-sans-tc@5.1.0`.
// Only its pictures of the words go into the atlas, not the font.
// Decision 2388: Japan's atlas (Map3DSignsJapan.png) is words-japan.json with
// @fontsource/noto-sans-jp 5.1.0's folder (the same licence). MAP3D_CHROME=1
// draws in the installed Google Chrome when Playwright has no browser of its own.
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
(async () => {
  const [fonts, out, list = 'words.json'] = process.argv.slice(2);
  const here = __dirname;
  const words = JSON.parse(fs.readFileSync(path.join(here, list), 'utf8'));
  const browser = await chromium.launch(process.env.MAP3D_CHROME ? { channel: 'chrome' } : {});
  const page = await browser.newPage();
  page.on('pageerror', e => console.log('pageerror:', e.message));
  await page.route('http://local/**', route => {
    const name = new URL(route.request().url()).pathname;
    const file = name.startsWith('/font/') ? path.join(fonts, name.slice(6)) : path.join(here, name);
    route.fulfill({ path: file });
  });
  await page.goto('http://local/atlas.html');
  const url = await page.evaluate(w => window.drawAtlas(w), words);
  fs.writeFileSync(out, Buffer.from(url.split(',')[1], 'base64'));
  await browser.close();
  console.log('wrote', out);
})();
