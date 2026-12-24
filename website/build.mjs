// Writes the whole website to website/out. No packages needed, only Node 20 or newer:
//   node website/build.mjs                                   works in any folder, on any address, and from the disk
//   node website/build.mjs --address=https://example.org/    also writes the canonical address, sitemap.xml and robots.txt
//   node website/build.mjs --texts=DIR                       takes the guide and the downloads from another checkout, such as
//                                                           the one of the newest release. The privacy page stays that of this one
// It never goes to the internet. It stops with a list of what is wrong when a link, an anchor or a picture is missing.
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { render, readTable, escapeHtml, plain } from './tools/markdown.mjs';
import { check } from './tools/check.mjs';

const site = path.dirname(fileURLToPath(import.meta.url)), here = path.resolve(site, '..'), out = path.join(site, 'out');
const option = name => (process.argv.find(a => a.startsWith(`--${name}=`)) ?? '').slice(name.length + 3);
const repo = option('texts') ? path.resolve(option('texts')) : here;
const read = (...p) => fs.readFileSync(path.join(...p), 'utf8').replace(/\r\n/g, '\n');
const json = (...p) => JSON.parse(read(...p));
const write = (name, text) => { const f = path.join(out, name); fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, protection && name.endsWith('.html') ? text.replace('<meta charset="utf-8">', m => `${m}\n${protection}\n<meta name="referrer" content="no-referrer">`) : text); };
const fail = text => { throw new Error(text); };
const notes = [];

// Sentences of the guide that are known to be wrong, until they are put right in docs/guide. See pages/corrections.json.
const corrections = json(site, 'pages/corrections.json');
const source = file => corrections.filter(c => c.file === file).reduce((text, c) => {
  if (!text.includes(c.wrong)) { notes.push(`${file} no longer says "${c.wrong.slice(0, 60)}": take that correction out of pages/corrections.json`); return text; }
  notes.push(`corrected here, still wrong in ${file}: ${c.why}`);
  return text.replaceAll(c.wrong, c.right);
}, read(repo, file));

const settings = json(site, 'site.json');
let address = option('address') || settings.address;
if (address && !/^https:\/\/[^\s"'<>?#]+$/.test(address)) fail(`the address must begin with https:// and be plain: ${address}`);
if (address && !address.endsWith('/')) address += '/';
const blob = `${settings.repo}/blob/main/`;
const version = read(repo, 'app/pubspec.yaml').match(/^version:\s*([\d.]+)/m)[1];
const release = json(site, 'pages/release.json');
if (release.version !== version) notes.push(`the app here is ${version}, but pages/release.json is about ${release.version}: run node website/tools/release.mjs after a release`);

// Online, the pages carry the security policy of headers.txt themselves: GitHub Pages can't send headers of our own.
// frame-ancestors is left out, a browser ignores it there.
const policy = (read(site, 'headers.txt').match(/^\s+Content-Security-Policy: (.+)$/m) ?? fail('headers.txt has no Content-Security-Policy'))[1].replace(/;\s*frame-ancestors [^;]*/, '').trim();
const protection = address ? `<meta http-equiv="Content-Security-Policy" content="${policy}">` : '';

fs.rmSync(out, { recursive: true, force: true });

// ---------- Where a link goes ----------
// Files of the repo that are a page here. Everything else in the repo goes to GitHub.
const guideFiles = fs.readdirSync(path.join(repo, 'docs/guide')).filter(f => f.endsWith('.md'));
const pageOf = new Map([['PRIVACY.md', 'privacy.html'], ...guideFiles.map(f => [`docs/guide/${f}`, `guide/${f === 'README.md' ? 'index' : f.slice(0, -3)}.html`])]);
const relative = (from, to) => path.posix.relative(path.posix.dirname(from), to) || path.posix.basename(to);

// source: the file in the repo that holds the link. page: the page it is written to.
const inRepo = (source, ref, file) => { const r = path.relative(repo, file); if (r.startsWith('..') || path.isAbsolute(r)) fail(`${source}: ${ref} leads out of the repo`); return file; };
const linker = (source, page) => (href, text) => {
  if (/^https?:/.test(href)) {
    const own = href.startsWith(blob) ? href.slice(blob.length).split('#') : null;
    return { href: own && pageOf.has(own[0]) ? relative(page, pageOf.get(own[0])) + (own[1] ? `#${own[1]}` : '') : href };
  }
  if (/^[a-z][\w+.-]*:/i.test(href)) fail(`${source}: a link of this kind is not allowed: ${href}`);
  const [file, anchor] = href.split('#');
  if (!file) return { href };
  const target = path.posix.normalize(path.posix.join(path.posix.dirname(source), file));
  const hash = anchor ? `#${anchor}` : '';
  if (target === 'README.md' && anchor === 'downloads-and-price') return { href: relative(page, 'downloads.html'), text: text === 'README' ? 'downloads page' : undefined };
  if (pageOf.has(target)) return { href: relative(page, pageOf.get(target)) + hash };
  if (!fs.existsSync(inRepo(source, href, path.join(repo, target)))) fail(`${source}: ${href} is not in the repo`);
  return { href: `${settings.repo}/${fs.statSync(path.join(repo, target)).isDirectory() ? 'tree' : 'blob'}/main/${target}${hash}` };
};

// ---------- Pictures and signs in the guide ----------
const copies = json(site, 'pictures/pictures.json');
const pictures = (source, page) => ({ src, alt, width }) => {
  if (/^[a-z]+:/i.test(src)) fail(`${source}: a picture from another server: ${src}`);
  const file = inRepo(source, src, path.join(repo, path.dirname(source), src)), name = path.basename(file);
  if (!fs.existsSync(file)) fail(`${source}: the picture ${src} is missing`);
  if (!alt) fail(`${source}: the picture ${src} has no description`);
  const data = fs.readFileSync(file), entry = copies[name];
  let sizes, w, h, note = '', full, best;
  if (entry?.sha256 === createHash('sha256').update(data).digest('hex')) {
    ({ sizes, width: w, height: h, full, shown: best } = entry);
    if (entry.note) note = `<span class="d-old">${escapeHtml(entry.note)}</span>`;
  }
  else {
    if (!name.endsWith('.png')) fail(`${source}: only PNG pictures are known: ${src}`);
    notes.push(`${name} changed or is new, the original is used: run node website/tools/pictures.mjs`);
    w = data.readUInt32BE(16); h = data.readUInt32BE(20); sizes = [{ width: w, file: name }];
  }
  for (const s of [...sizes, ...(full ? [{ file: full }] : [])]) { fs.mkdirSync(path.join(out, 'guide/pictures'), { recursive: true }); fs.copyFileSync(s.file === name ? file : path.join(site, 'pictures', s.file), path.join(out, 'guide/pictures', s.file)); }
  const at = f => relative(page, `guide/pictures/${f}`), shown = best || width || Math.min(w, 760);
  return `<a class="d-shot" href="${at(full ?? sizes.at(-1).file)}"><img src="${at(sizes[0].file)}"${sizes.length > 1 ? ` srcset="${sizes.map(s => `${at(s.file)} ${s.width}w`).join(', ')}" sizes="(max-width: ${shown + 40}px) calc(100vw - 40px), ${shown}px"` : ''} width="${shown}" height="${Math.round(shown * h / w)}" alt="${alt}" loading="lazy" decoding="async"></a>${note}`;
};
const signs = chapter => char => {
  const s = settings.signs[chapter]?.[char] ?? settings.signs.default[char];
  return s ? `<svg class="d-sign d-${s[0]}" role="img" aria-label="${s[1]}"><use href="#k-${s[0]}"/></svg>` : null;
};
const hooks = (source, page) => ({ link: linker(source, page), image: pictures(source, page), sign: signs(path.basename(source, '.md')) });

// ---------- The frame: header and foot come from the home page, so there is one source ----------
const home = read(site, 'index.html');
const cut = (re, what) => (home.match(re) ?? fail(`index.html has no ${what}`))[0];
const header = cut(/<header class="nav"[\s\S]*?<\/header>/, '<header class="nav">'), footer = cut(/<footer[\s\S]*?<\/footer>/, '<footer>');
const shared = [...new Set([...(header + footer).matchAll(/<use href="#([\w-]+)"/g)].map(m => m[1]))].map(id => cut(new RegExp(`<symbol id="${id}"[\\s\\S]*?</symbol>`), `symbol #${id}`));
const icons = [...home.matchAll(/<link rel="(?:icon|apple-touch-icon)"[^>]*>/g)].map(m => m[0]).join('\n');
const symbols = read(site, 'pages/symbols.html').trim();
const shore = cut(/<picture class="shore">[\s\S]*?<\/picture>/, '<picture class="shore">');

// Links of the home page that point into the repo go to the page of the site that shows that file.
const local = (html, page) => html.replace(/(?<=<(?:source|img)\s[^>]*)(src|srcset)="([^"]*)"/g, (_, a, ref) => `${a}="${relative(page, ref)}"`).replace(/(?<=<(?:a|link)\s[^>]*)href="([^"]*)"/g, (all, href) => {
  if (href.startsWith(blob)) return `href="${linker('README.md', page)(href).href}"`;
  if (page === 'index.html' || /^[a-z]+:/i.test(href)) return all;
  if (href === '#top') return `href="${relative(page, 'index.html')}"`;
  if (href === '#download') return `href="${relative(page, 'downloads.html')}"`;
  if (href.startsWith('#')) return `href="${relative(page, 'index.html')}${href}"`;
  return `href="${relative(page, href)}"`;
});
const current = (html, page) => html.replace(new RegExp(`<a (?![^>]*class="btn)([^>]*href="${relative(page, page).replace(/\./g, '\\.')}")`, 'g'), '<a aria-current="page" $1');
const forSharing = (page, title, description) => {
  if (!address) return '';
  const url = address + page.replace(/(^|\/)index\.html$/, '$1'), picture = fs.existsSync(path.join(site, settings.sharePicture));
  if (!picture) notes.push(`no picture for sharing: ${settings.sharePicture} is missing`);
  return `<link rel="canonical" href="${url}">\n<meta property="og:type" content="website">\n<meta property="og:site_name" content="Airclone">\n<meta property="og:title" content="${title}">\n<meta property="og:description" content="${description}">\n<meta property="og:url" content="${url}">\n` +
    (picture ? `<meta property="og:image" content="${address}${settings.sharePicture}">\n<meta name="twitter:card" content="summary_large_image">\n` : '');
};

const frame = read(site, 'pages/frame.html');
const pages = [];
function page(name, { title, description, kind, strip, body }) {
  const inGuide = name.startsWith('guide/');
  let head = current(local(header, name), name);
  if (inGuide && name !== 'guide/index.html') head = head.replace(/<a (href="index\.html")/, '<a aria-current="true" $1');
  // The brand is a link to the home page, never "the current page".
  head = head.replace(/<a aria-current="(?:page|true)" (class="brand")/, '<a $1');
  const values = {
    title: escapeHtml(title), description: escapeHtml(description), kind, root: relative(name, 'x').slice(0, -1), header: head, strip, body,
    footer: current(local(footer, name), name), symbols: [...shared, symbols].join('\n'), icons: local(icons, name), shore: local(shore, name),
  };
  write(name, frame.replace(/\{\{(\w+)\}\}/g, (_, k) => values[k] ?? fail(`{{${k}}} is unknown`)).replace('</head>', () => forSharing(name, values.title, values.description) + '</head>'));
  pages.push(name);
}
const sentence = (text, most = 158) => {
  if (text.length <= most) return text;
  const s = text.slice(0, most - 1);
  return s.slice(0, Math.max(s.lastIndexOf(' '), 60)).replace(/[\s,;:.(–—-]+$/, '') + '…';
};
const icon = name => `<svg class="d-ico" aria-hidden="true"><use href="#k-${name}"/></svg>`;

// ---------- The home page and what it uses ----------
fs.cpSync(path.join(site, 'assets'), path.join(out, 'assets'), { recursive: true });
for (const f of fs.readdirSync(site).filter(f => /\.(css|js)$/.test(f))) fs.copyFileSync(path.join(site, f), path.join(out, f));
write('index.html', local(home, 'index.html').replace('</head>', () => forSharing('index.html', home.match(/<title>([^<]*)/)[1], home.match(/name="description" content="([^"]*)"/)[1]) + '</head>'));
pages.push('index.html');

// ---------- The guide ----------
const guideReadme = source('docs/guide/README.md');
const listed = new Map(readTable(guideReadme, '## The pages', hooks('docs/guide/README.md', 'guide/index.html')).rows.map(([name, about]) => {
  const [, title, file] = name.match(/\[([^\]]+)\]\(([\w-]+)\.md\)/) ?? fail(`docs/guide/README.md: a row of "The pages" has no link: ${name}`);
  return [file, { title, about }];
}));
const groups = settings.chapters.map(g => ({ title: g.title, files: g.files.filter(f => guideFiles.includes(`${f}.md`) || notes.push(`site.json names a chapter that is gone: ${f}`) < 0) }));
for (const f of guideFiles.map(f => f.slice(0, -3)).filter(f => f !== 'README' && !groups.some(g => g.files.includes(f)))) { groups.at(-1).files.push(f); notes.push(`new chapter ${f}: put it in its place in site.json`); }

const order = groups.flatMap(g => g.files), chapters = new Map();
for (const f of ['README', ...order]) {
  const from = `docs/guide/${f}.md`, name = pageOf.get(from);
  const doc = render(f === 'README' ? guideReadme : source(from), hooks(from, name));
  chapters.set(f, { ...doc, source: from, name, short: listed.get(f)?.title ?? doc.title, about: listed.get(f)?.about });
}
const chapterList = here => groups.map(g => `<p>${g.title}</p>\n<ul>\n${g.files.map(f => { const c = chapters.get(f); return `<li><a href="${path.posix.basename(c.name)}"${c.name === here ? ' aria-current="page"' : ''}>${escapeHtml(c.short)}</a></li>`; }).join('\n')}\n</ul>`).join('\n');
const contents = headings => {
  const top = headings.filter(h => h.level <= 3);
  let html = '<ul>', open = false;
  for (const h of top) {
    if (h.level === 2) { if (open) html += '</ul>'; open = false; }
    else if (!open) { html += '<ul>'; open = true; }
    html += `<li><a href="#${h.id}">${escapeHtml(h.text)}</a></li>`;
  }
  return html + (open ? '</ul>' : '') + '</ul>';
};
// <ul><li>a</li><ul> is not valid: put the inner list inside the item before it.
const nest = html => html.replace(/<\/li><ul>/g, '<ul>').replace(/<\/ul><li>/g, '</ul></li><li>').replace(/<\/ul><\/ul>$/, '</ul></li></ul>');
const search = big => `<form class="d-find${big ? ' d-big' : ''}" role="search" data-words="search-index.js">
<label for="q">${big ? 'What do you want to know?' : 'Search the guide'}</label>
<span class="d-box">${icon('find')}<input id="q" type="search" autocomplete="off" spellcheck="false" placeholder="${big ? 'For example: restore a file' : 'For example: restore'}"></span>
<div class="d-found" hidden><p role="status"></p><ol></ol></div>
</form>`;
const bar = (chapterNav, toc) => `<div class="d-bar">
${chapterNav ? `<details name="menu" class="d-chapters"><summary>Chapters${icon('down')}</summary><nav aria-label="Chapters of the guide">${chapterNav}</nav></details>` : ''}
${toc ? `<details name="menu" class="d-toc"><summary>On this page${icon('down')}</summary><nav aria-label="On this page">${toc}</nav></details>` : ''}
</div>`;

order.forEach((f, i) => {
  const c = chapters.get(f), wide = c.html.includes('class="d-table d-wide"');
  const toc = c.headings.length > 1 ? nest(contents(c.headings)) : '';
  const step = (n, word, cls) => n ? `<a class="${cls}" href="${path.posix.basename(n.name)}">${cls === 'd-prev' ? icon('left') : ''}<span><small>${word}</small>${escapeHtml(n.short)}</span>${cls === 'd-next' ? icon('right') : ''}</a>` : '<span></span>';
  page(c.name, {
    title: `${c.title} - Airclone user guide`, kind: `d-guide d-chapter${wide ? ' d-has-wide' : ''}`,
    description: sentence(plain(render(c.about ?? c.parts[0].text, hooks(c.source, c.name)).html)),
    strip: `<div class="d-title"><div><p class="d-up"><a href="index.html">${icon('left')}User guide</a></p><h1 id="d-title">${escapeHtml(c.title)}</h1></div>${search(false)}</div>`,
    body: `${bar(chapterList(c.name), toc)}
<div class="d-cols">
<nav class="d-chapters" aria-label="Chapters of the guide">${chapterList(c.name)}</nav>
<div>
<article id="d-text" tabindex="-1" aria-labelledby="d-title">
${c.html}
</article>
<nav class="d-steps" aria-label="Previous and next chapter">${step(chapters.get(order[i - 1]), 'Before this', 'd-prev')}${step(chapters.get(order[i + 1]), 'Next', 'd-next')}</nav>
<p class="d-source">Something wrong or missing here? <a href="${blob}${c.source}">Look at this page on GitHub</a> or <a href="${settings.repo}/issues">tell us</a>.</p>
</div>
${toc ? `<nav class="d-toc" aria-label="On this page"><p>On this page</p>${toc}</nav>` : ''}
</div>`,
  });
});

// The start page of the guide: search, questions, all chapters, and what else the README of the guide says.
{
  // "Help and contact" is what the App Store shows as our support page, so it has to stay here: the
  // stores send people to this address (docs/store, "Support address"), and Apple wants a real way to reach us on it.
  const c = chapters.get('README'), at = linker(c.source, c.name), help = read(site, 'pages/help.html').trim();
  for (const need of ['id="help"', `${settings.repo}/discussions"`, `${settings.repo}/issues"`]) if (!help.includes(need)) fail(`pages/help.html must have ${need}`);
  const rest = c.html.slice(c.html.indexOf('</table></div>', c.html.indexOf('id="the-pages"')) + '</table></div>'.length);
  if (!c.html.includes('id="the-pages"')) fail('docs/guide/README.md has no "The pages"');
  const row = f => { const p = chapters.get(f), h = hooks(c.source, c.name); return `<li><a href="${path.posix.basename(p.name)}">${escapeHtml(p.short)}</a>${p.about ? `<span>${render(p.about, h).html.replace(/^<p>|<\/p>$/g, '')}</span>` : ''}</li>`; };
  page(c.name, {
    title: 'Airclone user guide', kind: 'd-guide d-start', description: 'How to use Airclone: adding a cloud, copying, backups, schedules, phones, and what to do when something goes wrong.',
    strip: `<div class="d-title"><div><h1 id="d-title">${escapeHtml(c.title)}</h1><p>For Airclone ${version}, on every device. <a href="#help">Help and contact</a></p></div></div>${search(true)}`,
    body: `<div class="d-body" id="d-text" tabindex="-1">
<section class="d-asks" aria-label="Common questions">
${json(site, 'pages/questions.json').map(g => `<div><h2>${escapeHtml(g.title)}</h2><ul>${g.ask.map(([q, to]) => `<li><a href="${at(to).href}">${escapeHtml(q)}</a></li>`).join('')}</ul></div>`).join('\n')}
</section>
${help}
<section class="d-all" id="the-pages" aria-labelledby="all-h"><h2 id="all-h">All chapters</h2>
${groups.map(g => `<div class="d-group"><h3>${g.title}</h3><ul>${g.files.map(row).join('\n')}</ul></div>`).join('\n')}
</section>
<article class="d-rest">
${rest}
</article>
</div>`,
  });
}

// The search has one small file with the words of every part. It is a script, because pages on a disk may not fetch files.
{
  const names = [...order, 'README'].map(f => chapters.get(f)), parts = [];
  names.forEach((c, n) => { for (const p of c.parts) if (p.id !== 'the-pages') parts.push([n, p.id, p.title === c.short || !p.id ? '' : p.title, p.text.replace(/\s+/g, ' ').trim()]); });
  parts.push([names.length - 1, 'help', 'Help and contact', plain(read(site, 'pages/help.html').replace(/<!--[\s\S]*?-->|<h2[\s\S]*?<\/h2>/g, '').replace(/<\/d[td]>/g, '. ')).replace(/\s+/g, ' ').trim()]);
  write('guide/search-index.js', `window.airclone = ${JSON.stringify({ pages: names.map(c => [path.posix.basename(c.name), c.short]), also: json(site, 'pages/search-words.json'), parts })};\n`.replace(/<\//g, '<\\/').replace(/[\u2028\u2029]/g, ''));
}

// ---------- Privacy ----------
{
  const doc = render(read(here, 'PRIVACY.md'), hooks('PRIVACY.md', 'privacy.html')), toc = nest(contents(doc.headings));
  page('privacy.html', {
    title: 'Privacy - Airclone', kind: 'd-privacy', description: 'Airclone does not collect, transmit, sell, or share any personal information about you. What stays on your device, and which connections the app makes.',
    strip: `<div class="d-title"><div><h1 id="d-title">${escapeHtml(doc.title)}</h1></div></div>`,
    body: `${bar('', toc)}
<div class="d-cols">
<div><article id="d-text" tabindex="-1" aria-labelledby="d-title">
${doc.html}
</article>
<p class="d-source"><a href="${blob}PRIVACY.md">This page on GitHub</a>, with every change that was made to it.</p></div>
<nav class="d-toc" aria-label="On this page"><p>On this page</p>${toc}</nav>
</div>`,
  });
}

// ---------- Downloads ----------
{
  const name = 'downloads.html', about = json(site, 'pages/downloads.json'), at = hooks('README.md', name);
  const { rows, before } = readTable(source('README.md'), '## Downloads and price', at);
  const size = file => `${Math.round(release.files[file].bytes / 1e6)} MB`;
  const day = new Date(`${release.date}T12:00:00Z`).toLocaleDateString('en-US', { dateStyle: 'long', timeZone: 'UTC' });
  const used = [], devices = rows.map(([device, free, store]) => {
    const label = device.match(/\*\*([^*]+)\*\*/)[1], d = about[label === 'Android' ? 'Android' : label] ?? fail(`README.md: the device "${label}" is not in pages/downloads.json`);
    const left = new Set(Object.keys(d.links));
    const links = [[free, false], [store, true]].flatMap(([cell, isStore]) => [...cell.matchAll(/\[([^\]]+)\]\(([^)]+)\)/g)].map(([, text, href]) => {
      const key = Object.keys(d.links).find(k => href.endsWith(k) || (href.startsWith('https:') && new URL(href).host === k)) ?? fail(`README.md: the download ${href} is not in pages/downloads.json`);
      left.delete(key);
      const file = release.files[key] ? key : href.endsWith('/releases') ? d.file : null;
      if (href.includes('/releases/latest/download/') && !file) fail(`README.md: ${key} is not among the files of release ${release.version}`);
      if (file) used.push([file, label]);
      return { key, text, href: at.link(href).href, file, isStore, about: d.links[key], few: (d.few?.files ?? []).includes(key) };
    }));
    if (left.size) fail(`pages/downloads.json names downloads that README.md no longer has: ${[...left]}`);
    return { label, ...d, links, first: links.find(l => l.key === (d.main ?? links[0].key)) };
  });
  const what = l => [l.isStore ? 'Small fee' : 'Free', l.file && size(l.file)].filter(Boolean).join(', ');
  // The names in the README are short, because they stand beside the device. Here each name says all.
  const nbsp = s => s.replaceAll(' ', '&nbsp;');
  const row = (d, l) => `<li><a href="${l.href}">${long(l)}</a><span>${l.about}</span><small>${nbsp(what(l))}</small></li>`;
  // Files that differ only in the processor share one row.
  const few = d => { const f = d.links.filter(l => l.few); return f.length ? `<li><b>${d.few.name}</b><span>${d.few.about} <span class="d-few">${f.map(l => `<a href="${l.href}">${l.text}</a> <small>${nbsp(size(l.file))}</small>`).join(' ')}</span></span><small>Free</small></li>` : ''; };
  const long = l => l.isStore ? l.text : ({ Installer: 'Installer (.exe)', 'portable .zip': 'Portable .zip', arm64: '.apk for arm64', arm32: '.apk for arm32', x86_64: '.apk for x86_64', '.dmg': 'Disk image (.dmg)', '.apk': 'Universal .apk', '.ipa to sideload': '.ipa file', 'TestFlight beta': 'TestFlight' })[l.text] ?? l.text;
  const sums = [...new Map(used)].map(([file]) => file);
  page(name, {
    title: 'Download Airclone', kind: 'd-downloads', description: 'Free downloads of Airclone for Windows, macOS, Linux, Android, iPhone, iPad and servers, with sizes and checksums. Store versions cost a small fee.',
    strip: `<div class="d-title"><div><h1 id="d-title">Download Airclone</h1><p>${before[0].replace(/<\/?strong>/g, '')}</p></div>
<div class="d-yours"><a class="btn btn-white" id="yours" href="#devices">Choose your device</a><small id="yours-note">Version ${release.version}, ${day}</small></div></div>`,
    body: `<div class="d-body" id="d-text" tabindex="-1">
<nav class="d-pick" id="devices" aria-label="Devices"><ul>${devices.map(d => `<li><a href="#${d.id}">${d.label}</a></li>`).join('')}</ul></nav>
${devices.map(d => `<section class="d-device" aria-labelledby="${d.id}">
<div class="d-main" data-device="${d.id}">
<div class="d-who"><h2 id="${d.id}">${d.label}</h2><p>${d.needs}</p></div>
<p><strong>${long(d.first)}.</strong> ${d.first.about}</p>
<div class="d-take"><a class="btn btn-blue" href="${d.first.href}">${d.button}</a><small class="d-cost">${d.id === 'server' ? 'Free' : nbsp(what(d.first))}</small></div>
</div>
${d.links.length > 1 ? `<ul class="d-more" aria-label="Other files for ${d.label}">${d.links.filter(l => l !== d.first && !l.few && !l.isStore).map(l => row(d, l)).join('\n')}${few(d)}${d.links.filter(l => l !== d.first && l.isStore).map(l => row(d, l)).join('\n')}</ul>` : ''}
${d.note ? `<p class="d-aside">${d.note}</p>` : ''}
</section>`).join('\n')}

<section class="d-help" aria-labelledby="which"><h2 id="which">Which one do I take?</h2>
<div>
<p><strong>The big button is right for most people.</strong> The other files hold the same app for special cases.</p>
<p><strong>Download or store?</strong> A download is free, and you install new versions yourself. A store version costs a small fee, and the store installs new versions for you, sometimes a few days after they appear here. The fee helps pay for the signing certificates and store fees needed to publish Airclone. It buys no extra features. On a Mac, take the download if you want to use a cloud as a drive or to work with archives.</p>
<p><strong>Linux, and not sure about your processor?</strong> Type <code>uname -m</code> in a terminal. <code>x86_64</code> is the kind in most PCs. <code>aarch64</code> is ARM.</p>
<p>The guide has more: <a href="${relative(name, 'guide/installing.html')}">which download to pick</a>, <a href="${relative(name, 'guide/installing.html')}#where-it-is-known-to-work">where Airclone is known to work</a>, and <a href="${relative(name, 'guide/platforms.html')}">what works on each platform</a>.</p>
</div></section>

<section class="d-help" aria-labelledby="older"><h2 id="older">Older and test versions</h2>
<div>
<p>They are all on the <a href="${settings.repo}/releases">Releases page</a>, with notes about what changed. Test versions have <code>-rc</code> in their name and are marked <i>pre-release</i>.</p>
</div></section>

<section class="d-help" aria-labelledby="checksums"><h2 id="checksums">Checksums</h2>
<div>
<p>A checksum shows that a file arrived complete and unchanged. You don’t have to check it. If you want to, type the line for your system in a terminal, with the name of your file, and compare the result with the list.</p>
<dl>
<dt>Windows (PowerShell)</dt><dd><code>Get-FileHash airclone-setup-x64.exe</code></dd>
<dt>Mac</dt><dd><code>shasum -a 256 airclone-macos.dmg</code></dd>
<dt>Linux</dt><dd><code>sha256sum Airclone-x86_64.AppImage</code></dd>
</dl>
<details class="d-sums"><summary>SHA-256 of the files of version ${release.version}${icon('down')}</summary>
<ul>${sums.map(f => `<li><a href="${settings.repo}/releases/download/v${release.version}/${f}">${f}</a><small>${size(f)}</small><code>${release.files[f].sha256 || fail(`no checksum for ${f}`)}</code></li>`).join('\n')}</ul></details>
<p>Is there a newer version by now? Then its checksums are in the file <code>SHA256SUMS</code> on the <a href="${settings.repo}/releases/latest">page of that release</a>.</p>
</div></section>
</div>`,
  });
}

// ---------- The page for an address that does not exist ----------
// A server shows it at any depth, so with a site address all its links are full. Without one it is right at the top level only.
{
  // Header, foot and logo are the ones of the home page here too.
  const at = '404.html';
  let html = read(site, at).replace('{{header}}', () => local(header, at)).replace('{{footer}}', () => local(footer, at)).replace('{{symbols}}', () => shared.join('\n')).replace('{{icons}}', () => icons);
  if (address) html = html.replace(/(?<=<[^>]*\s)(href|src)="(?![a-z]+:|#)([^"]*)"/gi, (_, a, ref) => `${a}="${address}${ref.replace(/^index\.html/, '')}"`);
  else notes.push('404.html: give the address of the site, or it only looks right for wrong addresses at the top level');
  write(at, html);
}

// ---------- For search engines, only when the address is known ----------
if (address) {
  write('sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${pages.map(p => `<url><loc>${address}${p.replace(/(^|\/)index\.html$/, '$1')}</loc></url>`).join('\n')}\n</urlset>\n`);
  write('robots.txt', `User-agent: *\nAllow: /\nSitemap: ${address}sitemap.xml\n`);
}

const result = check(out, { hosts: settings.resourceHosts, address, protection });
for (const n of new Set([...notes, ...result.notes])) console.log(`note: ${n}`);
if (result.errors.length) { console.error(`\n${result.errors.length} wrong:\n- ${result.errors.join('\n- ')}`); process.exit(1); }
console.log(`${pages.length} pages, ${result.links} links inside the site and ${result.anchors} anchors checked, ${result.files} files, ${Math.round(result.bytes / 1024)} KB. In ${path.relative(process.cwd(), out) || out}`);
