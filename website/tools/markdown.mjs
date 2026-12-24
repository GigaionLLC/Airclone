// Turns the Markdown of the guide into HTML. Everything is escaped unless a rule below makes it HTML.
//
// What it knows: headings, paragraphs, lists (nested, with several paragraphs), tables, quotes, code blocks, rules,
// bold, italic, code, links, pictures, <address> links, comments (left out).
// Raw HTML that is let through: <br>, <sub>, <sup>, <kbd>, <a id="...">, <img> and <p align="center"> around a picture.
// Any other tag is shown as text, so "<your folder>" in the guide is never lost and nothing can be smuggled in.
//
// The caller decides about links, pictures and signs:
//   render(text, { link(href, text) -> {href, text?}, image({src, alt, width}) -> html, sign(char) -> html or null })
// "alt" arrives escaped and ready for an attribute. "src" is as it was written: the caller checks it.

export const escapeHtml = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const escapeKeepEntities = s => s.replace(/&(?!(?:[a-z][a-z0-9]*|#\d+|#x[0-9a-f]+);)/gi, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', nbsp: '\u00a0' };
export const plain = html => html
  .replace(/<svg[\s\S]*?<\/svg>/g, '').replace(/<[^>]*>/g, '')
  .replace(/&(amp|lt|gt|quot|nbsp);/g, (_, n) => ENTITIES[n]).replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n));

// The same names for anchors as GitHub gives, so that every link works in both places.
export function makeSlugger() {
  const used = new Map();
  return text => {
    const base = text.toLowerCase().replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, '').replace(/ /g, '-');
    let slug = base, n = used.get(base) ?? 0;
    while (used.has(slug)) slug = `${base}-${++n}`;
    used.set(base, n); used.set(slug, used.get(slug) ?? 0);
    return slug;
  };
}

const attr = (tag, name) => (tag.match(new RegExp(`\\b${name}="([^"]*)"`, 'i')) ?? [])[1];

function inline(source, hooks) {
  const kept = [];
  const keep = html => `\uE000${kept.push(html) - 1}\uE001`;
  const back = s => { while (/\uE000\d+\uE001/.test(s)) s = s.replace(/\uE000(\d+)\uE001/g, (_, n) => kept[n]); return s; };
  const words = s => {
    s = escapeKeepEntities(s)
      .replace(/\*\*(?=\S)([\s\S]*?\S)\*\*/g, '<strong>$1</strong>')
      .replace(/\*(?=[^\s*])([^*]*?[^\s*])\*/g, '<em>$1</em>')
      .replace(/(?<![\p{L}\p{N}_])_(?=\S)([^_]*?\S)_(?![\p{L}\p{N}_])/gu, '<em>$1</em>');
    return hooks.sign ? s.replace(/[\u2705\u274C\u23F3\u2754\u26A0\u{1F9EA}]\uFE0F?/gu, c => hooks.sign(c.replace('\uFE0F', '')) ?? c) : s;
  };
  let s = source.replace(/[\uE000\uE001]/g, '');
  s = s.replace(/(?<!`)(`+)(?!`)([\s\S]*?[^`])\1(?!`)/g, (_, t, code) => {
    code = code.replace(/\n/g, ' ');
    if (/^ .* $/.test(code) && code.trim()) code = code.slice(1, -1);
    return keep(`<code>${escapeHtml(code)}</code>`);
  });
  s = s.replace(/\\([!-/:-@[-`{-~])/g, (_, c) => keep(escapeHtml(c)));
  s = s.replace(/<(https?:\/\/[^\s<>]+)>/g, (_, url) => keep(`<a href="${escapeHtml(hooks.link(url, url).href)}">${escapeHtml(url)}</a>`));
  s = s.replace(/<br\s*\/?>/gi, () => keep('<br>'));
  s = s.replace(/<(\/?(?:sub|sup|kbd))>/gi, (_, t) => keep(`<${t.toLowerCase()}>`));
  s = s.replace(/<a id="([\w-]+)"><\/a>/g, (_, id) => keep(`<a id="${id}"></a>`));
  // The description of a picture is plain text: what was made into HTML above goes back, then everything is escaped.
  const image = (src, alt, width) => keep(hooks.image({ src: plain(back(src)), alt: escapeHtml(plain(back(escapeKeepEntities(alt)))), width }));
  s = s.replace(/<img\b[^>]*>/gi, tag => image(attr(tag, 'src') ?? '', attr(tag, 'alt') ?? '', +(attr(tag, 'width') ?? 0)));
  s = s.replace(/!\[([^\]]*)\]\(([^()\s]+)\)/g, (_, alt, src) => image(src, alt, 0));
  s = s.replace(/\[((?:[^[\]]|\[[^[\]]*\])*)\]\(([^()\s]*(?:\([^()]*\)[^()\s]*)*)\)/g, (_, text, href) => {
    const to = hooks.link(href, back(text));
    return keep(`<a href="${escapeHtml(to.href)}">${words(to.text ?? text)}</a>`);
  });
  s = words(s).replace(/ {2,}\n/g, '<br>\n');
  return back(s);
}

const FENCE = /^( {0,3})(`{3,}|~{3,})\s*([\w+-]*)\s*$/;
const HEADING = /^ {0,3}(#{1,6})\s+(.*?)(?:\s+#+)?\s*$/;
const RULE = /^ {0,3}([-*_])(?:\s*\1){2,}\s*$/;
const ITEM = /^( {0,3})([-*+]|\d{1,9}[.)])( +)(?=\S)/;
const TABLE_LINE = /^ {0,3}\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$/;
const blank = l => !l.trim();

const cells = row => row.trim().replace(/^\|/, '').replace(/(?<!\\)\|$/, '').split(/(?<!\\)\|/).map(c => c.trim().replace(/\\\|/g, '|'));

function parse(lines) {
  const out = [];
  for (let i = 0; i < lines.length;) {
    const line = lines[i];
    let m;
    if (blank(line)) { i++; continue; }
    if (/^\s*<!--/.test(line)) { while (i < lines.length && !lines[i].includes('-->')) i++; i++; continue; }
    if ((m = line.match(FENCE))) {
      const [, pad, mark, lang] = m, code = [];
      for (i++; i < lines.length && !new RegExp(`^ {0,3}${mark[0]}{${mark.length},}\\s*$`).test(lines[i]); i++) code.push(lines[i].replace(new RegExp(`^ {0,${pad.length}}`), ''));
      i++; out.push({ type: 'code', lang, text: code.join('\n') }); continue;
    }
    if ((m = line.match(HEADING))) { out.push({ type: 'heading', level: m[1].length, text: m[2] }); i++; continue; }
    if (RULE.test(line)) { out.push({ type: 'rule' }); i++; continue; }
    if (line.includes('|') && i + 1 < lines.length && TABLE_LINE.test(lines[i + 1]) && cells(line).length === cells(lines[i + 1]).length) {
      const head = cells(line), align = cells(lines[i + 1]).map(c => /^:.*:$/.test(c) ? 'center' : /:$/.test(c) ? 'end' : '');
      const rows = [];
      for (i += 2; i < lines.length && !blank(lines[i]) && lines[i].includes('|'); i++) { const r = cells(lines[i]); rows.push(head.map((_, n) => r[n] ?? '')); }
      out.push({ type: 'table', head, align, rows }); continue;
    }
    if (/^ {0,3}>/.test(line)) {
      const q = [];
      for (; i < lines.length && !blank(lines[i]) && (/^ {0,3}>/.test(lines[i]) || !startsBlock(lines[i])); i++) q.push(lines[i].replace(/^ {0,3}> ?/, ''));
      out.push({ type: 'quote', children: parse(q) }); continue;
    }
    if ((m = line.match(ITEM))) {
      const ordered = /\d/.test(m[2]), list = { type: 'list', ordered, start: ordered ? parseInt(m[2]) : 1, loose: false, items: [] };
      const kind = m[2].at(-1);
      while (i < lines.length) {
        const n = lines[i].match(ITEM);
        if (!n || /\d/.test(n[2]) !== ordered || n[2].at(-1) !== kind || RULE.test(lines[i])) break;
        const width = n[0].length, item = [lines[i].slice(width)];
        let gap = false;
        for (i++; i < lines.length; i++) {
          const l = lines[i], indent = l.match(/^ */)[0].length;
          if (blank(l)) { gap = true; item.push(''); continue; }
          if (indent >= width) { item.push(l.slice(width)); gap = false; continue; }
          if (gap || ITEM.test(l) || startsBlock(l)) break;
          item.push(l.trim());
        }
        while (item.length && blank(item.at(-1))) item.pop();
        const children = parse(item);
        if (gap && i < lines.length && ITEM.test(lines[i])) list.loose = true;
        if (children.filter(c => c.type === 'text').length > 1) list.loose = true;
        list.items.push(children);
      }
      out.push(list); continue;
    }
    if (/^\s*<p align="center">\s*$/.test(line)) {
      const inside = [];
      for (i++; i < lines.length && !/^\s*<\/p>\s*$/.test(lines[i]); i++) inside.push(lines[i].trim());
      i++; out.push({ type: 'figure', text: inside.join('\n') }); continue;
    }
    const text = [line.trimStart()];
    for (i++; i < lines.length && !blank(lines[i]) && !startsBlock(lines[i]); i++) text.push(lines[i].trimStart());
    out.push({ type: 'text', text: text.join('\n').trimEnd() });
  }
  return out;
}
function startsBlock(l) {
  const m = l.match(ITEM);
  return FENCE.test(l) || HEADING.test(l) || RULE.test(l) || /^ {0,3}>/.test(l) || /^\s*<p align=/.test(l) || Boolean(m && (/^[-*+]$/.test(m[2]) || /^1[.)]$/.test(m[2])));
}

// Gives { html, title, headings: [{level, text, id}], parts: [{id, title, text}] }. The first level 1 heading is the title and is left out of html.
export function render(source, hooks) {
  const slug = makeSlugger(), headings = [], parts = [{ id: '', title: '', text: '' }];
  let title = '';
  const say = html => { parts.at(-1).text += ' ' + plain(html.replace(/<\/(?:td|th|li|p)>/g, ' ')).replace(/\s+/g, ' ').trim(); };
  const near = () => plain(headings.at(-1)?.html ?? title);

  const table = t => {
    const size = t.head.length >= 7 ? 'wide' : t.head.length >= 3 ? 'stack' : 'pair';
    const al = n => t.align[n] ? ` class="d-${t.align[n]}"` : '';
    const head = t.head.map(c => inline(c, hooks));
    const bare = head.every(c => !plain(c).trim());
    const cell = (c, n) => {
      const html = inline(c, hooks);
      if (n === 0) return `<th scope="row"${al(0)}>${html}</th>`;
      return `<td${al(n)}${size === 'stack' && c ? ` data-th="${escapeHtml(plain(head[n]))}"` : ''}>${html}</td>`;
    };
    // Tables that turn into blocks on a phone name their roles, because "display: block" takes them away.
    const html = `<div class="d-table d-${size}"><table${size === 'stack' ? ' role="table"' : ''} aria-label="${escapeHtml(near())}">` +
      (bare ? '' : `<thead><tr>${head.map((c, n) => `<th scope="col"${al(n)}>${c}</th>`).join('')}</tr></thead>`) +
      `<tbody>${t.rows.map(r => `<tr>${r.map(cell).join('')}</tr>`).join('\n')}</tbody></table></div>`;
    return size === 'stack' ? html.replace(/<tr>/g, '<tr role="row">').replace(/<th scope="row"/g, '<th role="rowheader" scope="row"').replace(/<th scope="col"/g, '<th role="columnheader" scope="col"').replace(/<td/g, '<td role="cell"') : html;
  };

  const draw = (nodes, tight) => nodes.map(n => {
    switch (n.type) {
      case 'text': { const h = inline(n.text, hooks); return tight ? h : `<p>${h}</p>`; }
      case 'code': return `<div class="d-code"><pre><code>${escapeHtml(n.text)}</code></pre></div>`;
      case 'rule': return '<hr>';
      case 'quote': return `<blockquote>${draw(n.children)}</blockquote>`;
      case 'figure': return `<div class="d-figure">${inline(n.text, hooks)}</div>`;
      case 'table': return table(n);
      case 'heading': return `<h${n.level}>${inline(n.text, hooks)}</h${n.level}>`;
      case 'list': {
        const tag = n.ordered ? 'ol' : 'ul';
        return `<${tag}${n.ordered && n.start !== 1 ? ` start="${n.start}"` : ''}>\n${n.items.map(c => `<li>${draw(c, !n.loose)}</li>`).join('\n')}\n</${tag}>`;
      }
    }
  }).join('\n');

  const body = [];
  for (const node of parse(source.replace(/\r\n?/g, '\n').replace(/\t/g, '    ').split('\n'))) {
    if (node.type === 'heading') {
      const html = inline(node.text, hooks), id = slug(plain(html));
      if (node.level === 1 && !title) { title = plain(html); parts[0].id = ''; continue; }
      headings.push({ level: node.level, html, text: plain(html), id });
      parts.push({ id, title: plain(html), text: '' });
      body.push(`<div class="d-hd"><h${node.level} id="${id}">${html}</h${node.level}><a class="d-anchor" href="#${id}" aria-label="Link to “${escapeHtml(plain(html))}”">#</a></div>`);
      continue;
    }
    const html = draw([node]);
    body.push(html); say(html);
  }
  return { html: body.join('\n'), title, headings, parts: parts.filter(p => p.text || p.title) };
}

// The first table under a heading, as raw cells and as HTML. For the downloads in the README.
export function readTable(source, heading, hooks) {
  const at = source.indexOf(`\n${heading}\n`);
  if (at < 0) throw new Error(`"${heading}" is not in the file`);
  const nodes = parse(source.slice(at + heading.length + 1).split('\n'));
  const end = nodes.findIndex(n => n.type === 'heading');
  const mine = end < 0 ? nodes : nodes.slice(0, end), t = mine.find(n => n.type === 'table');
  if (!t) throw new Error(`no table under "${heading}"`);
  return { rows: t.rows, before: mine.slice(0, mine.indexOf(t)).filter(n => n.type === 'text').map(n => inline(n.text, hooks)) };
}
