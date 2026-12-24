// Makes small WebP copies of the pictures in the guide. Run it by hand after a picture in docs/screenshots changed:
//   node website/tools/pictures.mjs
// It needs ffmpeg with libwebp. The copies and the list (pictures/pictures.json) are checked in, so the build itself
// needs neither. The list holds a checksum of each original: when it no longer fits, the build uses the original.
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const site = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..'), repo = path.resolve(site, '..');
const guide = path.join(repo, 'docs/guide'), to = path.join(site, 'pictures');
// Pictures of an older version say so below them, until docs/screenshots has new ones. "crop" shows only the part that the
// text is about (x, y, width, height in the original) at the width "shown"; a click opens the whole picture.
const OLD = 'This picture is from an older version.';
const special = {
  'sync-dry-run.png': { note: OLD, crop: [434, 208, 718, 558], shown: 560 },
  'conflict-guard.png': { note: OLD, crop: [540, 358, 506, 258], shown: 506 },
  'thumbnails-grid.png': { note: OLD }, 'webui-desktop.png': { note: OLD }, 'webui-login.png': { note: OLD }, 'webui-phone.png': { note: OLD },
};
const wanted = new Map();
for (const f of fs.readdirSync(guide).filter(f => f.endsWith('.md'))) {
  for (const [tag] of fs.readFileSync(path.join(guide, f), 'utf8').matchAll(/<img\b[^>]*>/g)) {
    const src = tag.match(/src="([^"]*)"/)[1], width = +(tag.match(/width="(\d+)"/) ?? [0, 0])[1];
    wanted.set(path.resolve(guide, src), Math.max(width, wanted.get(path.resolve(guide, src)) ?? 0));
  }
}
fs.rmSync(to, { recursive: true, force: true }); fs.mkdirSync(to, { recursive: true });
const list = {};
for (const [file, asked] of [...wanted].sort()) {
  const data = fs.readFileSync(file), name = path.basename(file, '.png'), { note, crop, shown = asked || 760 } = special[path.basename(file)] ?? {};
  const [x, y, width, height] = crop ?? [0, 0, data.readUInt32BE(16), data.readUInt32BE(20)];
  const make = (w, out, cut) => {
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', file, '-vf', `${cut ? `crop=${width}:${height}:${x}:${y},` : ''}scale=${w}:-1:flags=lanczos`, '-c:v', 'libwebp', '-quality', '84', '-compression_level', '6', '-map_metadata', '-1', path.join(to, out)]);
    return { width: w, file: out };
  };
  list[path.basename(file)] = {
    sha256: createHash('sha256').update(data).digest('hex'), width, height, note, ...(crop ? { shown, full: make(data.readUInt32BE(16), `${name}-full.webp`, false).file } : {}),
    sizes: [...new Set([Math.min(shown, width), Math.min(2 * shown, width)])].map(w => make(w, `${name}-${w}.webp`, Boolean(crop))),
  };
}
fs.writeFileSync(path.join(to, 'pictures.json'), JSON.stringify(list, null, 1) + '\n');
console.log(`${wanted.size} pictures, ${fs.readdirSync(to).reduce((n, f) => n + fs.statSync(path.join(to, f)).size, 0) >> 10} KB`);
