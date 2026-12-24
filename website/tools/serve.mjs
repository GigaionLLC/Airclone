// Shows website/out on this computer, with the headers of headers.txt, as a real server would send them:
//   node website/tools/serve.mjs [port]
// Only this computer can open it. Without a number it takes any free port.
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const site = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..'), out = path.join(site, 'out');
const TYPES = { html: 'text/html; charset=utf-8', css: 'text/css; charset=utf-8', js: 'text/javascript; charset=utf-8', svg: 'image/svg+xml', webp: 'image/webp', avif: 'image/avif', png: 'image/png', jpg: 'image/jpeg', woff2: 'font/woff2', txt: 'text/plain; charset=utf-8', xml: 'application/xml' };

// headers.txt: a line with a path, then lines with two spaces and "Name: value".
export function headersFor(url) {
  const all = {};
  let on = false;
  for (const line of fs.readFileSync(path.join(site, 'headers.txt'), 'utf8').split(/\r?\n/)) {
    if (!line.trim() || line.startsWith('#')) continue;
    if (!/^\s/.test(line)) { on = new RegExp(`^${line.trim().replace(/[.+?^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*')}$`).test(url); continue; }
    const at = line.indexOf(':'); if (on) all[line.slice(0, at).trim()] = line.slice(at + 1).trim();
  }
  return all;
}
export const server = http.createServer((req, res) => {
  let url;
  try { url = decodeURIComponent(new URL(req.url, 'http://x').pathname); if (url.includes('\0')) throw 0; } catch { res.writeHead(400, { 'Content-Type': 'text/plain' }).end('Not an address'); return; }
  let file = path.join(out, url);
  if (path.relative(out, file).startsWith('..')) { res.writeHead(403).end(); return; }
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) { if (!url.endsWith('/')) { res.writeHead(301, { Location: `${url.replace(/^\/+/, "/")}/` }).end(); return; } file = path.join(file, 'index.html'); }
  if (!fs.existsSync(file)) { res.writeHead(404, { ...headersFor(url), 'Content-Type': TYPES.html }); fs.createReadStream(path.join(out, '404.html')).pipe(res); return; }
  res.writeHead(200, { ...headersFor(url), 'Content-Type': TYPES[path.extname(file).slice(1)] ?? 'application/octet-stream' });
  fs.createReadStream(file).pipe(res);
});
if (path.resolve(process.argv[1] ?? '') === fileURLToPath(import.meta.url)) server.listen(+(process.argv[2] ?? 0), '127.0.0.1', () => console.log(`http://127.0.0.1:${server.address().port}/  (Ctrl+C ends it)`));
