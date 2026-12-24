// The inner pages work without this file. It adds: search in the guide, copy buttons, one column at a time in the wide
// tables, and the right download first. Nothing is stored and nothing is sent.
(() => {
  'use strict';
  const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const make = (tag, props = {}, ...kids) => { const e = Object.assign(document.createElement(tag), props); e.append(...kids); return e; };
  const ua = navigator.userAgent;
  const touchMac = /Macintosh/.test(ua) && navigator.maxTouchPoints > 1;
  const device = /iPhone|iPad|iPod/.test(ua) || touchMac ? 'iphone' : /Android/.test(ua) ? 'android' : /Windows/.test(ua) ? 'windows' : /Macintosh/.test(ua) ? 'mac' : /Linux|X11/.test(ua) && !/CrOS/.test(ua) ? 'linux' : '';

  /* ---------- Search ---------- */
  const form = $('.d-find');
  if (form) {
    const input = $('input', form), panel = $('.d-found', form), status = $('[role=status]', panel), list = $('ol', panel);
    let asked;
    const load = () => asked ??= new Promise((yes, no) => {
      const s = make('script', { src: form.dataset.words, onload: () => yes(window.airclone), onerror: no });
      document.head.append(s);
    });
    const fold = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[’']/g, "'");
    const small = new Set('a an and are as at be by can do does for from how i in is it its my of on or so that the this to what when where which why will with you your cannot can\'t don\'t dont see get want need'.split(' '));
    // "restore" also finds "restoring", "photo" finds "photos": the end of a longer word does not count.
    const stem = w => w.length > 4 ? w.replace(/(?:ing|ed|es|e|s)$/, '') : w;
    const start = w => new RegExp(`(?<![\\p{L}\\p{N}])${stem(w).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}[\\p{L}\\p{N}]*`, 'gu');

    const find = (data, text) => {
      let words = [...new Set(fold(text).split(/[^\p{L}\p{N}_.+#-]+/u).filter(Boolean))];
      const real = words.filter(w => !small.has(w)); if (real.length) words = real;
      words = words.slice(0, 10);
      data.plain ??= data.parts.map(([page, , title, body]) => ({ chapter: fold(data.pages[page][1]), name: fold(title || data.pages[page][1]), all: fold(body) }));
      // Each word also looks for words that mean the same in the guide: "cloud" finds "remote". Rare words count more.
      const wanted = words.map(w => [w, ...(Object.hasOwn(data.also, w) ? data.also[w] : [])].map((v, i) => {
        const re = start(v), n = data.plain.filter(p => p.all.search(re) >= 0 || p.name.search(re) >= 0).length;
        return { re, word: v, own: (i ? .6 : 1) * Math.log(1 + data.parts.length / (n + 1)) };
      }));
      const seen = data.parts.map((part, at) => {
        const [, id] = part, { name, chapter, all } = data.plain[at];
        let score = 0, hits = 0;
        for (const word of wanted) {
          let best = 0;
          for (const { re, own, word: w } of word) {
            const found = all.match(re) ?? [], inName = name.match(re) ?? [], exact = found.includes(w) || inName.includes(w);
            const worth = (inName.length ? 8 : 0) + (chapter.search(re) >= 0 ? 4 : 0) + (found.length ? 1 + Math.min(found.length, 6) * .5 : 0);
            best = Math.max(best, own * worth * (exact ? 1.25 : 1));
          }
          if (best) hits++; score += best;
        }
        return { part, hits, score: score * (id ? 1 : 1.15) };
      }).filter(r => r.hits);
      const most = Math.max(0, ...seen.map(r => r.hits));
      return { words: wanted, found: seen.filter(r => r.hits === most).sort((a, b) => b.score - a.score) };
    };

    const snippet = (body, words) => {
      const low = fold(body), same = low.length === body.length;
      const spots = same ? words.flatMap(w => w.flatMap(({ re }) => [...low.matchAll(re)].slice(0, 3).map(m => [m.index, m[0].length]))).sort((a, b) => a[0] - b[0]) : [];
      let from = spots.length ? Math.max(0, spots[0][0] - 50) : 0; // begin a little before the first word that was found
      if (from) from = body.indexOf(' ', from) + 1;
      let to = Math.min(body.length, from + 150);
      if (to < body.length) to = Math.max(from + 80, body.lastIndexOf(' ', to));
      const out = make('span');
      if (from) out.append('… ');
      let at = from;
      for (const [i, n] of spots) if (i >= at && i + n <= to) { out.append(body.slice(at, i), make('mark', {}, body.slice(i, i + n))); at = i + n; }
      out.append(body.slice(at, to) + (to < body.length ? ' …' : ''));
      return out;
    };

    const close = () => { panel.hidden = true; };
    const show = async more => {
      const text = input.value.trim();
      if (text.length < 2) return close();
      let data;
      try { data = await load(); } catch { status.textContent = 'The search could not be loaded. The chapters are all in the list.'; list.replaceChildren(); panel.hidden = false; return; }
      if (text !== input.value.trim()) return;
      const { words, found } = find(data, text), few = found.slice(0, more ? 40 : 7);
      status.textContent = found.length === 0 ? `Nothing found for “${text}”. Try one other word.` : found.length === 1 ? 'One place' : `${found.length} places${few.length < found.length ? `, the best ${few.length} first` : ''}`;
      list.replaceChildren(...few.map(({ part: [page, id, title, body] }) => {
        const [file, chapter] = data.pages[page];
        return make('li', {}, make('a', { href: file + (id ? `#${id}` : '') }, make('strong', {}, title || chapter), ...(title ? [make('small', {}, chapter)] : []), snippet(body, words)));
      }));
      panel.hidden = false; panel.scrollTop = 0;
    };
    let wait;
    input.addEventListener('focus', () => { load().catch(() => {}); });
    input.addEventListener('click', () => { if (panel.hidden) show(); });
    input.addEventListener('input', () => { clearTimeout(wait); wait = setTimeout(show, 90); });
    form.addEventListener('submit', async e => { e.preventDefault(); clearTimeout(wait); await show(true); $('a', list)?.focus(); });
    form.addEventListener('keydown', e => {
      if (e.key === 'Escape' && !panel.hidden) { e.preventDefault(); input.focus(); close(); }
      if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp' || panel.hidden) return;
      const stops = [input, ...$$('a', list)], next = stops[stops.indexOf(document.activeElement) + (e.key === 'ArrowDown' ? 1 : -1)];
      if (next) { e.preventDefault(); next.focus(); }
    });
    form.addEventListener('focusout', e => { if (e.relatedTarget && !form.contains(e.relatedTarget)) close(); });
    document.addEventListener('pointerdown', e => { if (!form.contains(e.target)) close(); });
    list.addEventListener('click', e => { if (e.target.closest('a')) close(); });
  }

  /* ---------- Menus at the top of a phone ---------- */
  const menus = $$('.d-bar details');
  document.addEventListener('click', e => menus.forEach(m => { if (m.open && (!m.contains(e.target) || e.target.closest('a'))) m.open = false; }));
  document.addEventListener('keydown', e => { if (e.key === 'Escape') menus.filter(m => m.open).forEach(m => { m.open = false; $('summary', m).focus(); }); });

  /* ---------- Where you are in a chapter ---------- */
  const places = new Map($$('.d-cols > .d-toc a').map(a => [document.getElementById(decodeURIComponent(a.hash.slice(1))), a]));
  if (places.size) {
    let due = 0;
    const mark = () => {
      due = 0;
      let now; for (const [h] of places) if (h.getBoundingClientRect().top < 140) now = h;
      if (innerHeight + scrollY >= document.documentElement.scrollHeight - 4) now = [...places.keys()].filter(h => h.getBoundingClientRect().top < innerHeight).pop() ?? now;
      for (const [h, a] of places) h === now ? a.setAttribute('aria-current', 'location') : a.removeAttribute('aria-current');
    };
    addEventListener('scroll', () => { due ||= requestAnimationFrame(mark); }, { passive: true });
    mark();
  }

  /* ---------- Copy ---------- */
  const say = document.body.appendChild(make('p', { className: 'vh' })); say.setAttribute('role', 'status');
  const copy = async text => {
    try { await navigator.clipboard.writeText(text); return true; } catch { /* the older way */ }
    const t = make('textarea', { value: text, className: 'vh' }); document.body.append(t); t.select();
    const done = document.execCommand('copy'); t.remove(); return done;
  };
  for (const box of $$('.d-code')) {
    const b = make('button', { type: 'button', className: 'd-copy' }, 'Copy');
    b.addEventListener('click', async () => {
      const done = await copy($('code', box).textContent);
      b.textContent = done ? 'Copied' : 'Not copied'; say.textContent = done ? 'Copied' : 'It could not be copied. Select the text and copy it yourself.';
      b.focus(); setTimeout(() => { b.textContent = 'Copy'; say.textContent = ''; }, 2000);
    });
    box.append(b); box.classList.add('d-copies');
  }
  // What scrolls sideways must be reachable with the keyboard.
  const reach = () => $$('.d-code pre, .d-table').forEach(e => { const wide = e.scrollWidth > e.clientWidth; wide ? e.tabIndex = 0 : e.removeAttribute('tabindex'); if (e.className) wide ? (e.setAttribute('role', 'region'), e.setAttribute('aria-label', 'Table, scrolls sideways')) : (e.removeAttribute('role'), e.removeAttribute('aria-label')); });

  /* ---------- One column at a time in the wide tables ---------- */
  const wides = $$('.d-wide'), choices = [];
  const only = name => {
    for (const w of wides) {
      const heads = $$('thead th', w).map(h => h.textContent), at = heads.indexOf(name);
      $$('tr', w).forEach(r => [...r.children].forEach((c, i) => { c.hidden = at > 0 && i > 0 && i !== at; }));
      w.classList.toggle('d-one', at > 0);
    }
    choices.forEach(c => { c.value = name; }); reach();
  };
  wides.forEach((w, n) => {
    const select = make('select', { id: `v${n}` }, make('option', { value: '' }, 'All versions'), ...$$('thead th', w).slice(1).map(h => make('option', { value: h.textContent }, h.textContent)));
    select.addEventListener('change', () => { const y = select.getBoundingClientRect().top; only(select.value); scrollBy({ top: select.getBoundingClientRect().top - y, behavior: 'instant' }); });
    choices.push(select);
    w.before(make('p', { className: 'd-choose' }, make('label', { htmlFor: `v${n}` }, 'Show'), select));
  });
  if (wides.length && matchMedia('(max-width: 620px)').matches) only({ iphone: 'iPhone / iPad', android: 'Android', windows: 'Windows', mac: 'macOS', linux: 'Linux' }[device] ?? 'Windows');
  reach(); addEventListener('resize', reach);
  // The letters of code can arrive late, without an event.
  const watch = new ResizeObserver(reach); $$('.d-code code, .d-table table').forEach(e => watch.observe(e, { box: 'border-box' }));

  /* ---------- Downloads ---------- */
  const yours = $('#yours'), mine = device && $(`.d-main[data-device="${device}"]`);
  if (yours && mine) {
    const name = $(`#${device}`).textContent, to = $('.btn', mine);
    yours.href = to.href; yours.textContent = device === 'iphone' ? 'Open the App Store' : `Download for ${name}`;
    const size = $('.d-cost', mine).textContent.replace(/\.$/, '');
    $('#yours-note').textContent = `${$('strong', mine).textContent.replace(/\.$/, '')}. ${size}`;
  }
})();
