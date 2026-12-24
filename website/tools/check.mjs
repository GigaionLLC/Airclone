// Looks at the finished site: every link, anchor and file must exist, nothing may come from another server,
// and nothing may need a weaker security policy than headers.txt.
import fs from 'node:fs';
import path from 'node:path';

const walk = dir => fs.readdirSync(dir, { withFileTypes: true }).flatMap(e => e.isDirectory() ? walk(path.join(dir, e.name)) : [path.join(dir, e.name)]);
// A tag without what stands between its double quotes, so that words in a description are not taken for attributes.
const bare = tag => tag.replace(/="[^"]*"/g, '="" ');
const decode = s => s.replace(/&quot;/g, '"').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');

export function check(out, { hosts, address, protection }) {
  const errors = [], notes = [], used = new Set(), outside = new Set();
  const files = walk(out), names = new Set(files.map(f => path.relative(out, f).replaceAll('\\', '/')));
  const html = new Map([...names].filter(n => n.endsWith('.html')).map(n => [n, fs.readFileSync(path.join(out, n), 'utf8')]));
  const ids = new Map();
  for (const [n, text] of html) {
    const all = [...text.matchAll(/\sid="([^"]*)"/g)].map(m => decode(m[1]));
    ids.set(n, new Set(all));
    for (const id of new Set(all.filter((x, i) => all.indexOf(x) !== i))) errors.push(`${n}: the id "${id}" is there more than once`);
  }
  let links = 0, anchors = 0;
  const known = url => hosts.includes(new URL(url).host);
  // kind "link": something a person follows. kind "part": something the browser loads by itself.
  const target = (from, ref, kind) => {
    ref = decode(ref).trim();
    // The page for a wrong address has full addresses when the address of the site is known.
    if (address && ref.startsWith(address)) ref = path.posix.relative(path.posix.dirname(from), ref.slice(address.length).replace(/^(?=#|$)/, 'index.html'));
    if (/^(?:https?:)?\/\//i.test(ref)) {
      const url = ref.startsWith('//') ? `https:${ref}` : ref;
      if (kind === 'part' && !known(url)) errors.push(`${from}: loads from another server: ${ref}`);
      else if (/^http:/i.test(ref)) errors.push(`${from}: a link without https: ${ref}`);
      else outside.add(new URL(url).host);
      return;
    }
    if (/^[a-z][\w+.-]*:/i.test(ref)) return void errors.push(`${from}: a link of this kind is not allowed: ${ref}`);
    if (ref.startsWith('/')) return void errors.push(`${from}: not relative, so it breaks in a sub-folder: ${ref}`);
    const [file, hash] = ref.split('#'), name = file.split('?')[0];
    const to = name ? path.posix.normalize(path.posix.join(path.posix.dirname(from), decodeURI(name))) : from;
    links++;
    if (!names.has(to)) return void errors.push(`${from}: ${ref} does not exist`);
    used.add(to);
    if (hash !== undefined) { anchors++; if (hash && html.has(to) && !ids.get(to).has(decodeURIComponent(hash))) errors.push(`${from}: ${ref}: there is no such place on that page`); }
  };
  for (const [n, raw] of html) {
    used.add(n);
    let text = raw.replace(/<!--[\s\S]*?-->/g, '');
    // The one meta http-equiv that is allowed: the policy of headers.txt, exactly once and before anything is loaded.
    if (protection) {
      const at = text.indexOf(protection);
      if (at < 0 || at !== text.lastIndexOf(protection) || at > text.search(/<(?:link|script|img)\b/i)) errors.push(`${n}: the security policy must be there once, at the top`);
      text = text.replace(protection, '');
    }
    if (/<script(?![^>]*\ssrc=)/i.test(text) || /<script[^>]*>[^<]/i.test(text)) errors.push(`${n}: a script inside the page`);
    if (/<style\b/i.test(text)) errors.push(`${n}: a <style> inside the page`);
    if (/<(?:iframe|object|embed|base|meta http-equiv)\b/i.test(text)) errors.push(`${n}: iframe, object, embed, base or meta http-equiv`);
    for (const [tag] of text.matchAll(/<[a-z][^>]*>/gi)) {
      const name = tag.match(/^<([a-z][\w-]*)/i)[1].toLowerCase();
      if (/\sstyle\s*=/i.test(bare(tag))) errors.push(`${n}: a style in the page: ${tag.slice(0, 90)}`);
      if (/\son[a-z]+\s*=/i.test(bare(tag))) errors.push(`${n}: a script in an attribute: ${tag.slice(0, 90)}`);
      for (const [, a, v] of tag.matchAll(/\s(href|src|srcset|poster|action|data-words)="([^"]*)"/gi)) {
        const isLink = name === 'a' || (name === 'link' && /rel="canonical"/.test(tag));
        if (name === 'link' && isLink && address) continue;
        if (a.toLowerCase() === 'srcset') v.split(',').forEach(p => target(n, p.trim().split(/\s+/)[0], 'part'));
        else target(n, v, isLink ? 'link' : 'part');
      }
      if (name === 'img') {
        if (!/\salt="/.test(tag)) errors.push(`${n}: a picture without alt: ${tag.slice(0, 90)}`);
        if (!/\swidth="\d/.test(tag) || !/\sheight="\d/.test(tag)) errors.push(`${n}: a picture without width and height: ${tag.slice(0, 90)}`);
      }
    }
    if (!/<title>[^<]+<\/title>/.test(text) || !/<html lang="/.test(text) || (text.match(/<h1\b/g) ?? []).length !== 1) errors.push(`${n}: needs a title, a language and exactly one <h1>`);
  }
  for (const n of [...names].filter(n => n.endsWith('.css'))) {
    const text = fs.readFileSync(path.join(out, n), 'utf8').replace(/\/\*[\s\S]*?\*\//g, '');
    for (const [, ref] of text.matchAll(/url\(\s*["']?([^"')]+)["']?\s*\)/g)) if (!ref.startsWith('#')) target(n, ref, 'part');
    if (/@import/.test(text)) errors.push(`${n}: @import`);
  }
  for (const n of [...names].filter(n => n.endsWith('.js') && !n.endsWith('search-index.js'))) {
    const text = fs.readFileSync(path.join(out, n), 'utf8');
    if (/\beval\(|new Function\(|document\.write/.test(text)) errors.push(`${n}: eval, new Function or document.write`);
    if (/\bfetch\(|XMLHttpRequest|sendBeacon|WebSocket|EventSource|document\.cookie|https?:\/\/(?!www\.w3\.org)/.test(text)) errors.push(`${n}: talks to a server or sets a cookie`);
    for (const m of text.matchAll(/assets\/[\w./-]+\.\w+/g)) if (names.has(m[0])) used.add(m[0]); else errors.push(`${n}: ${m[0]} does not exist`);
  }
  const loose = [...names].filter(n => !used.has(n) && !/\.txt$|\.xml$/.test(n));
  if (loose.length) notes.push(`copied, but nothing links to: ${loose.join(', ')}`);
  notes.push(`links lead to: ${[...outside].sort().join(', ')}`);
  return { errors, notes, links, anchors, files: files.length, bytes: files.reduce((n, f) => n + fs.statSync(f).size, 0) };
}
