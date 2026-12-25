/* The small file manager in the first screen. Nothing here is copied for real and nothing is sent. */
(() => {
  const $ = (q, el = document) => el.querySelector(q), $$ = (q, el = document) => [...el.querySelectorAll(q)];
  const win = $('#win'), lift = $('#lift'), ask = $('#ask'), say = $('#say'), copyBtns = $$('[data-copy]');
  if (!win) return;
  const CLOUD = ['Google Drive', 'Dropbox'];
  const panes = $$('.pane', win), lists = panes.map(p => $('.files', p));
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  const mouse = matchMedia('(hover: hover) and (pointer: fine)');
  const start = lists.map(l => l.innerHTML);
  let picked = null, busy = false, answer = null, askedFrom = null, clip = null;

  const side = el => +el.closest('.pane').dataset.pane;
  const items = p => $$('.it', lists[p]);
  const find = (p, name) => items(p).find(i => i.dataset.n === name);
  const style = () => $('input[name=st]:checked').value;

  /* ----- The two lists ----- */

  function dress(p) {
    lists[p].setAttribute('role', 'listbox'); lists[p].tabIndex = -1;
    items(p).forEach(i => { i.setAttribute('role', 'option'); i.setAttribute('aria-selected', 'false'); i.tabIndex = -1; i.classList.remove('sel'); });
    if (items(p)[0]) items(p)[0].tabIndex = 0;
  }

  // Linux Style puts folders among the files; the other two put them first.
  function sort(p) {
    const rank = i => style() !== 'linux' && i.classList.contains('dir') ? 0 : 1;
    items(p).sort((a, b) => rank(a) - rank(b) || a.dataset.n.localeCompare(b.dataset.n, 'en', { numeric: true }))
      .forEach(i => lists[p].append(i));
  }

  function pick(item, focus) {
    $$('.it[aria-selected=true]', win).forEach(i => i.setAttribute('aria-selected', 'false'));
    picked = item;
    win.classList.toggle('has-sel', !!item);
    if (item) {
      const p = side(item);
      item.setAttribute('aria-selected', 'true');
      items(p).forEach(i => { i.tabIndex = i === item ? 0 : -1; });
      panes.forEach((el, n) => el.classList.toggle('on', n === p));
      $$('.remote', win).forEach(r => { r.textContent = CLOUD[p]; });
      $$('.side li[data-drop]', win).forEach(li => li.classList.toggle('on', +li.dataset.drop === p));
      if (focus) item.focus({ preventScroll: false });
      copyBtns.forEach(b => { b.textContent = 'Copy to ' + CLOUD[1 - p]; });
      count(p);
    }
    copyBtns.forEach(b => { b.disabled = !item; });
  }
  const count = p => { $('#count').textContent = items(p).length + ' items'; $('#sel').textContent = picked ? '1 item selected' : ''; };
  const ctrlKey = /Mac/.test(navigator.platform) ? 'Command+' : 'Ctrl+';

  function tell(text, again) {
    say.textContent = text;
    if (again) {
      const b = document.createElement('button');
      b.type = 'button'; b.textContent = 'Start over'; b.onclick = reset;
      say.append(' ', b);
    }
  }

  function reset() {
    lists.forEach((l, p) => { l.innerHTML = start[p]; dress(p); sort(p); });
    win.classList.remove('done');
    pick(find(0, 'Autumn hills.jpg'), true);
    tell('Everything is as it was. Pick a picture and copy it across.');
  }

  /* ----- Copying ----- */

  async function copy(item, to, from) {
    if (busy || !item) return;
    putDown();
    const name = item.dataset.n, taken = find(to, name);
    let as = name;
    if (taken) {
      const what = await question(name, to, item);
      if (what === 'cancel') return tell('Nothing was copied.');
      if (what === 'skip') return tell(name + ' was skipped. Nothing was changed.');
      if (what === 'both') as = another(name, to);
    }
    busy = true;
    if (from) await fly(item, from, lists[to]);
    const all = +item.dataset.mb || 6.2, big = mb => (mb < 1 && mb > 0 ? mb.toFixed(1) : mb.toFixed(1)) + ' MB';
    $('#flyname').textContent = 'Copying ' + name;
    $('#flyway').textContent = CLOUD[1 - to] + ' to ' + CLOUD[to];
    tell('Copying ' + name + ' from ' + CLOUD[1 - to] + ' to ' + CLOUD[to] + '.');
    win.classList.add('busy');
    await run(calm.matches ? 700 : 1900, t => {
      const p = Math.round(t * 100);
      win.style.setProperty('--p', p);
      $$('.pc', win).forEach(e => { e.textContent = p + '%'; });
      $('#flysize').textContent = big(all * t) + ' of ' + all.toFixed(1) + ' MB';
    });
    await wait(260);
    win.classList.remove('busy');
    $$('.pc', win).forEach(e => { e.textContent = ''; });
    if (taken && as === name) taken.remove();
    const neu = item.cloneNode(true);
    neu.dataset.n = as; $('.nm span', neu).textContent = as;
    neu.className = item.className.replace(/\b(sel|held)\b/g, '') + ' new';
    const had = document.activeElement, keep = had === lists[to] || lists[to].contains(had) ? neu : had === item || copyBtns.includes(had) ? had : null;
    lists[to].append(neu); sort(to);
    pick(neu);
    lists[to].scrollTo({ top: neu.offsetTop - lists[to].offsetTop - 40 });
    if (keep) keep.focus({ preventScroll: true });
    busy = false;
    tell(as === name ? name + ' is now in both clouds.' : 'Both are there now. The new one is called ' + as + '.', true);
  }

  function another(name, to) {
    const dot = name.lastIndexOf('.'), a = dot > 0 ? name.slice(0, dot) : name, b = dot > 0 ? name.slice(dot) : '';
    let n = 2; while (find(to, `${a} (${n})${b}`)) n++;
    return `${a} (${n})${b}`;
  }

  const wait = ms => new Promise(r => setTimeout(r, ms));
  const run = (ms, step) => new Promise(done => {
    const t0 = performance.now();
    (function tick(now) {
      const t = Math.min(1, Math.max(0, (now - t0) / ms));
      step(t < .5 ? 1.7 * t * t + .15 * t : 1 - Math.pow(1 - t, 1.6) * 1.51);
      t < 1 ? requestAnimationFrame(tick) : (step(1), done());
    })(t0);
  });

  // The picture goes from where it is to the other folder.
  function fly(item, from, list) {
    if (calm.matches) return;
    const box = list.getBoundingClientRect(), g = hand(item, 'no'), w = 132;
    win.append(g); // in the window, so that it has the colours of the style
    const end = `translate(${box.left + box.width / 2 - w / 2}px, ${box.top + Math.min(box.height, 300) / 2 - 44}px)`;
    return g.animate([{ transform: `translate(${from.x}px, ${from.y}px)`, opacity: 1 }, { transform: end, opacity: 1, offset: .82 }, { transform: end + ' scale(.6)', opacity: 0 }],
      { duration: 520, easing: 'cubic-bezier(.3,.6,.2,1)' }).finished.then(() => g.remove());
  }

  /* ----- The question about a taken name ----- */

  function question(name, to, item) {
    $('#askTo').textContent = 'Copying to ' + CLOUD[to] + ': Summer trip';
    $('#askN').textContent = name;
    askedFrom = item; ask.hidden = false;
    $('[data-ask=both]').focus({ preventScroll: true });
    return new Promise(r => { answer = r; });
  }
  function close(what) {
    if (!answer) return;
    ask.hidden = true; const a = answer; answer = null;
    if (askedFrom) askedFrom.focus({ preventScroll: true });
    a(what);
  }
  ask.addEventListener('click', e => { const b = e.target.closest('[data-ask]'); if (b) close(b.dataset.ask); });
  ask.addEventListener('keydown', e => {
    if (e.key === 'Escape') { e.preventDefault(); close('cancel'); }
    if (e.key === 'Tab') {
      const b = $$('button', ask), n = b.indexOf(document.activeElement);
      e.preventDefault(); b[(n + (e.shiftKey ? b.length - 1 : 1)) % b.length].focus();
    }
  });

  /* ----- The picture in the hand ----- */

  function hand(item, more) {
    const g = document.createElement('div'), img = $('.th img', item);
    g.className = 'lift drag ' + (more || '');
    g.innerHTML = '<img alt=""><svg class="doc" viewBox="0 0 48 48"><use/></svg><span class="to"><svg class="g"><use href="#g-copy"/></svg><span></span></span>';
    if (img) $('img', g).src = img.src;
    else { g.classList.add('isdoc'); $('.doc use', g).setAttribute('href', $$('.th svg', item).find(s => getComputedStyle(s).display !== 'none').firstElementChild.getAttribute('href')); }
    return g;
  }
  const putDown = () => { lift.classList.add('off'); lift.removeAttribute('tabindex'); lift.setAttribute('aria-hidden', 'true'); $$('.held', win).forEach(i => i.classList.remove('held')); };

  function drag(e, item) {
    if (e.button || e.pointerType === 'touch' || busy) return;
    const x0 = e.clientX, y0 = e.clientY; let g = null, over = null;
    const move = m => {
      if (!g) {
        if (Math.hypot(m.clientX - x0, m.clientY - y0) < 5) return;
        putDown(); g = hand(item, 'no'); win.append(g); item.classList.add('held'); getSelection().removeAllRanges();
      }
      g.style.transform = `translate(${m.clientX - 66}px, ${m.clientY - 44}px)`;
      const at = document.elementFromPoint(m.clientX, m.clientY), pane = at && at.closest('.pane'), place = at && at.closest('[data-drop]');
      const to = pane && win.contains(pane) ? +pane.dataset.pane : place ? +place.dataset.drop : null;
      over = to !== null && to !== side(item) ? to : null;
      panes.forEach((p, n) => p.classList.toggle('over', over === n && !place));
      $$('[data-drop]', win).forEach(l => l.classList.toggle('over', l === place && over !== null));
      g.classList.toggle('no', over === null);
      if (over !== null) $('.to span', g).textContent = 'Copy to ' + CLOUD[over];
    };
    const up = m => {
      removeEventListener('pointermove', move); removeEventListener('pointerup', up); removeEventListener('pointercancel', up); removeEventListener('keydown', esc);
      panes.forEach(p => p.classList.remove('over')); $$('.over', win).forEach(l => l.classList.remove('over'));
      if (!g) { if (e.currentTarget === lift || lift.contains(e.target)) dropLift(); return; }
      item.classList.remove('held');
      if (over === null && m && m.type === 'pointerup') tell('Drop it on the other folder, in ' + CLOUD[1 - side(item)] + '.');
      if (over !== null && m && m.type === 'pointerup') { g.remove(); copy(item, over); return; }
      const b = $('.th', item).getBoundingClientRect(), old = g;
      g.classList.add('no');
      if (calm.matches) return old.remove();
      old.animate([{}, { transform: `translate(${b.left - 20}px, ${b.top - 4}px) scale(.7)`, opacity: .2 }], { duration: 260, easing: 'ease-out' }).finished.then(() => old.remove());
    };
    const esc = k => { if (k.key === 'Escape') { over = null; up(); } };
    addEventListener('pointermove', move); addEventListener('pointerup', up); addEventListener('pointercancel', up); addEventListener('keydown', esc);
  }

  const lifted = () => find(0, 'Autumn hills.jpg');
  function dropLift() { const r = lift.getBoundingClientRect(); copy(lifted(), 1, { x: r.left + 20, y: r.top + 20 }); }

  /* ----- Mouse, touch and keys ----- */

  lists.forEach((list, p) => {
    list.addEventListener('pointerdown', e => {
      const i = e.target.closest('.it'); if (!i || busy) return;
      if (e.pointerType !== 'touch') { pick(i); putDown(); drag(e, i); }
    });
    list.addEventListener('click', e => {
      const i = e.target.closest('.it'); if (busy) return;
      if (!i) { // an empty place: this folder has the keys now
        enter(p);
        return;
      }
      putDown(); pick(i); i.focus({ preventScroll: true });
      tell(mouse.matches ? 'Drag it to the other folder, or press the button.' : 'Now press Copy to ' + CLOUD[1 - p] + '.');
    });
    list.addEventListener('keydown', e => {
      const all = items(p), i = all.indexOf(document.activeElement), here = i < 0 && document.activeElement === list; if (i < 0 && !here || busy) return;
      const cols = getComputedStyle(list).gridTemplateColumns.split(' ').length;
      const to = { ArrowRight: i + 1, ArrowLeft: i - 1, ArrowDown: i + cols, ArrowUp: i - cols, Home: 0, End: all.length - 1 }[e.key];
      const ctrl = e.ctrlKey || e.metaKey, key = e.key.toLowerCase();
      if (to !== undefined) { e.preventDefault(); putDown(); if (all[to]) pick(all[to], true); keys(p); }
      else if (here && !(ctrl && key === 'v')) return;
      else if (e.key === ' ') { e.preventDefault(); pick(all[i]); keys(p); }
      else if (ctrl && key === 'c') { clip = all[i]; pick(clip); tell(clip.dataset.n + ' is copied. Go to the other folder with Tab and paste it with ' + ctrlKey + 'V.'); }
      else if (ctrl && key === 'v' && clip) { e.preventDefault(); side(clip) === p ? tell('It is from this folder. Go to the other one with Tab.') : copy(clip, p); }
    });
    list.addEventListener('focusin', e => { const i = e.target.closest('.it'); if (i && i.matches(':focus-visible') && !busy && picked !== i) { pick(i); keys(p); } });
  });
  const keys = () => tell('Arrow keys choose a file. ' + ctrlKey + 'C copies it, Tab goes to the other folder, ' + ctrlKey + 'V pastes it there.');
  // This folder has the keys now.
  function enter(p) {
    lists[p].focus({ preventScroll: true }); panes.forEach((el, n) => el.classList.toggle('on', n === p));
    if (clip && side(clip) !== p) tell('Paste ' + clip.dataset.n + ' here with ' + ctrlKey + 'V.');
  }
  // What is only a picture says so when it is pressed. The two clouds in the side list lead to their folder.
  win.addEventListener('click', e => {
    if (busy || !e.target.closest('.chrome, .side, .ph, .pb, .stat, .pbar') || e.target.closest('.act')) return;
    const place = e.target.closest('[data-drop]');
    if (place) { tell('Here is the folder in ' + CLOUD[+place.dataset.drop] + '.'); enter(+place.dataset.drop); }
    else tell('In this demo you can only copy. The real one does the rest.');
  });
  const spot = i => { const r = $('.th', i).getBoundingClientRect(); return { x: r.left - 20, y: r.top - 4 }; };

  copyBtns.forEach(b => b.addEventListener('click', () => { if (picked) copy(picked, 1 - side(picked), spot(picked)); }));
  $$('.act', win).forEach(b => b.addEventListener('click', () => copyBtns[0].click()));
  lift.addEventListener('pointerdown', e => { if (e.pointerType !== 'touch') { e.preventDefault(); drag(e, lifted()); } });
  lift.addEventListener('click', e => { if (e.pointerType === 'touch' || !e.detail) dropLift(); });
  lift.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); pick(lifted(), true); dropLift(); } });

  $$('input[name=st]').forEach(r => r.addEventListener('change', () => { lists.forEach((l, p) => sort(p)); }));
  $$('a[data-style]').forEach(a => a.addEventListener('click', () => { const r = document.getElementById(a.dataset.style); r.checked = true; r.dispatchEvent(new Event('change')); }));


  /* ----- Ready ----- */

  lists.forEach((l, p) => { dress(p); sort(p); });
  copyBtns.forEach(b => { b.hidden = false; });
  pick(lifted()); lifted().classList.add('held');
  lift.setAttribute('role', 'button'); lift.tabIndex = 0;
  lift.setAttribute('aria-label', 'Autumn hills.jpg, in your hand. Drop it in Dropbox.');
  tell(mouse.matches ? 'Try it: drag a picture to the other cloud.' : 'Try it: tap a picture, then the button.');

  // Once, at the start, the picture comes out of its folder, so that you see where it is from.
  if (!calm.matches && lift.animate) {
    const a = $('.th', lifted()).getBoundingClientRect(), b = lift.getBoundingClientRect();
    if (a.width && b.top < innerHeight) lift.animate([{ translate: `${a.left + a.width / 2 - b.left - b.width / 2}px ${a.top + a.height / 2 - b.top - b.height / 2}px`, scale: .55, rotate: '0deg' }, { translate: '0 0', scale: 1, rotate: '-4deg' }],
      { duration: 900, delay: 350, fill: 'backwards', easing: 'cubic-bezier(.3,.7,.2,1)' });
  }

  // In a small window the list starts at the picture that is chosen.
  const show = item => { const l = item.parentElement; l.scrollTop = Math.max(0, item.offsetTop - l.offsetTop - 6); };
  if (getComputedStyle(lift).display === 'none') show(lifted());
  $$('input[name=st]').forEach(r => r.addEventListener('change', () => { if (picked && getComputedStyle(lift).display === 'none') show(picked); }));
})();

/* The first button gives the download for the visitor's system. The addresses stand once, in the download band. */
(() => {
  const get = document.getElementById('get'); if (!get) return;
  const ua = navigator.userAgent, ipad = /Macintosh/.test(ua) && navigator.maxTouchPoints > 1;
  const os = /Android/.test(ua) ? 'android' : /iPhone|iPad|iPod/.test(ua) || ipad ? 'ios' : /Windows NT/.test(ua) ? 'windows' : /Macintosh/.test(ua) ? 'mac'
    : /Linux/.test(ua) && !/CrOS/.test(ua) ? (/aarch64|arm64/i.test(ua) ? 'linux-arm' : /x86_64|x64/i.test(ua) ? 'linux' : '') : '';
  const bar = os && document.querySelector('[data-os="' + os + '"]'), link = bar && (bar.querySelector('.btn') || bar.querySelector('a'));
  if (!link) return;
  get.href = link.href;
  get.textContent = os === 'ios' ? 'Get it in the App Store' : 'Download for ' + { android: 'Android', windows: 'Windows', mac: 'Mac', linux: 'Linux', 'linux-arm': 'Linux' }[os];
  if (os === 'ios') document.getElementById('getnote').textContent = 'For a small fee. Open source, no account.';
  document.getElementById('others').hidden = false;
})();

/* The ways between the places are drawn once, when you get there. */
(() => {
  const spots = document.getElementById('spots');
  if (!spots || !('IntersectionObserver' in window) || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  spots.classList.add('wait');
  const eye = new IntersectionObserver(e => { if (e.some(x => x.isIntersecting)) { spots.classList.replace('wait', 'moving'); eye.disconnect(); } }, { threshold: .35 });
  eye.observe(spots);
})();
