// The coal bunker of the old brick plants' yards (Map3DSceneryProp
// .coalBunker): rebuilt in the local studio (old-port-coal-bunker-2026-11
// revision-2: 6-bay pierced brick arcade, 1:8 ramp, continuous timber cartway,
// 3 steel hoppers and +X track-side coal chutes) and converted by
// tools/glb-to-m3dmodel/bridge.mjs.
//
//   node tools/coal-bunker/build.mjs \
//     [--output RailwayGameApp/Resources/Models/coal-bunker.m3dmodel]
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { convertStatic } from '../glb-to-m3dmodel/bridge.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const args = process.argv.slice(2);
const output = args[0] === '--output' && args[1] ? resolve(args[1])
  : join(root, 'RailwayGameApp/Resources/Models/coal-bunker.m3dmodel');

// The source's materials are named by their Map3DPalette slots; each writes
// its exact sRGB hex into baseColorFactor for glb-to-m3dmodel.
export const colours = {
  brick: 0xB8735A,        // Map3DPalette.brick (6-bay pierced brick arcade)
  stone: 0xBFBBB2,        // Map3DPalette.stone (base plinth)
  concrete: 0xCFCBC2,     // Map3DPalette.concrete (deck coping and 1:8 ramp)
  dark: 0x2B2F36,         // Map3DPalette.dark (coal heaps and chute troughs)
  steel: 0x8A9099,        // Map3DPalette.steel (hoppers, chutes, braces, hoist portals)
  timber: 0x9A7657,       // Map3DPalette.timber (continuous cartway floor)
  timberSiding: 0x4E392F, // Map3DPalette.timberSiding (cartway side boards)
};

export function recoloured(glb) {
  const length = glb.readUInt32LE(12);
  const json = JSON.parse(glb.toString('utf8', 20, 20 + length));
  for (const material of json.materials) {
    const hex = colours[material.name];
    if (hex === undefined) throw new Error(`coal-bunker: no colour for material ${material.name}`);
    delete material.extensions;
    material.pbrMetallicRoughness = { ...material.pbrMetallicRoughness,
      baseColorFactor: [hex >> 16, (hex >> 8) & 255, hex & 255].map(n => n / 255).concat(1) };
  }
  delete json.extensionsUsed;
  delete json.extensionsRequired;
  let text = Buffer.from(JSON.stringify(json));
  text = Buffer.concat([text, Buffer.alloc((4 - text.length % 4) % 4, 0x20)]);
  const rest = glb.subarray(20 + length);
  const head = Buffer.alloc(20);
  head.writeUInt32LE(0x46546c67, 0); head.writeUInt32LE(2, 4); head.writeUInt32LE(20 + text.length + rest.length, 8);
  head.writeUInt32LE(text.length, 12); head.writeUInt32LE(0x4e4f534a, 16);
  return Buffer.concat([head, text, rest]);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const work = mkdtempSync(join(tmpdir(), 'coal-bunker-'));
  try {
    writeFileSync(join(work, 'coal-bunker.glb'), recoloured(readFileSync(join(here, 'source/old-port-coal-bunker.glb'))));
    const manifest = JSON.parse(readFileSync(join(here, 'manifest.json'), 'utf8'));
    writeFileSync(join(work, 'manifest.json'), JSON.stringify({ ...manifest, input: 'coal-bunker.glb' }));
    const result = await convertStatic(join(work, 'manifest.json'));
    writeFileSync(output, result.output);
    process.stdout.write(`${result.triangles} triangles, ${result.colors} colors -> ${output}\n`);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}
