'use strict';
// The web app of iPhone Access. It only asks for lists and contents; the one
// thing it can have done is to open a document or show an item on the Mac.
// Names of files are only ever set as text, never as HTML.

const page = document.getElementById('page');
const viewer = document.getElementById('viewer');
const sheet = document.getElementById('sheet');
const toast = document.getElementById('toast');
const shareLimit = 200 * 1000 * 1000;

let look = { language: 'en', accent: '#0A84FF', mac: 'Mac', texts: {} };
const T = name => look.texts[name] || name;

// MARK: Building blocks

const shapes = {
  folder: 'M3 7.5a2 2 0 0 1 2-2h4l2 2.2h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z',
  document: 'M6 3.5h8l4.5 4.5v11a1.5 1.5 0 0 1-1.5 1.5H6A1.5 1.5 0 0 1 4.5 19V5A1.5 1.5 0 0 1 6 3.5zM14 3.5V8h4.5',
  text: 'M6 3.5h12A1.5 1.5 0 0 1 19.5 5v14a1.5 1.5 0 0 1-1.5 1.5H6A1.5 1.5 0 0 1 4.5 19V5A1.5 1.5 0 0 1 6 3.5zM8 8h8M8 12h8M8 16h5',
  photo: 'M4.5 5h15A1.5 1.5 0 0 1 21 6.5v11a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5v-11A1.5 1.5 0 0 1 4.5 5zM3.5 16.5l5-5 4 4 2.500-2.500 5.500 4.500M15.500 9.500h.01',
  film: 'M4.500 5h15A1.500 1.500 0 0 1 21 6.500v11a1.500 1.500 0 0 1-1.500 1.500h-15A1.500 1.500 0 0 1 3 17.500v-11A1.500 1.500 0 0 1 4.500 5zM10 9l5 3-5 3z',
  music: 'M9 17.500V6l10-2v11.500M9 17.500a2.500 2.500 0 1 1-5 0 2.500 2.500 0 0 1 5 0zM19 15.500a2.500 2.500 0 1 1-5 0 2.500 2.500 0 0 1 5 0z',
  padlock: 'M7 10.500h10a1.500 1.500 0 0 1 1.500 1.500v7a1.500 1.500 0 0 1-1.500 1.500H7A1.500 1.500 0 0 1 5.500 19v-7A1.500 1.500 0 0 1 7 10.500zM8 10.500V8a4 4 0 0 1 8 0v2.500',
  house: 'M4 11l8-7 8 7M6 9.500V19a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1V9.500M10 20v-5h4v5',
  desktop: 'M4.500 4.500h15A1.500 1.500 0 0 1 21 6v9a1.500 1.500 0 0 1-1.500 1.500h-15A1.500 1.500 0 0 1 3 15V6a1.500 1.500 0 0 1 1.500-1.500zM9 20h6M12 16.500V20',
  download: 'M12 3a9 9 0 1 1 0 18 9 9 0 0 1 0-18zM12 7.500v8M8.500 12.500l3.500 3.500 3.500-3.500',
  cloud: 'M7 18.500a4 4 0 0 1-.500-7.970 5.500 5.500 0 0 1 10.700-.700A4.400 4.400 0 0 1 17 18.500z',
  drive: 'M6 5h12l3 9v3.500a1.500 1.500 0 0 1-1.500 1.500h-15A1.500 1.500 0 0 1 3 17.500V14zM3 14h18M17 16.500h.01',
  back: 'M15 4.500L7.500 12l7.500 7.500',
  forward: 'M9 4.500l7.500 7.500L9 19.500',
  close: 'M5.500 5.500l13 13M18.500 5.500l-13 13',
  more: 'M12 3a9 9 0 1 1 0 18 9 9 0 0 1 0-18zM8 12h.01M12 12h.01M16 12h.01',
  share: 'M12 15V3.500M8 7l4-3.500L16 7M8 10.500H6.500A1.500 1.500 0 0 0 5 12v7a1.500 1.500 0 0 0 1.500 1.500h11A1.500 1.500 0 0 0 19 19v-7a1.500 1.500 0 0 0-1.500-1.500H16',
  check: 'M5 12.500l4.500 4.500L19 7',
};

function icon(name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('aria-hidden', 'true');
  const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
  path.setAttribute('d', shapes[name] || shapes.document);
  svg.append(path);
  return svg;
}

function el(tag, values = {}, ...children) {
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(values)) {
    if (name.startsWith('on')) node.addEventListener(name.slice(2), value);
    else if (name === 'class') node.className = value;
    else if (name === 'label') node.setAttribute('aria-label', value);
    else node[name] = value;
  }
  node.append(...children.filter(child => child !== null && child !== undefined));
  return node;
}

const roundButton = (name, label, action) => el('button', { class: 'round', type: 'button', label, onclick: action }, icon(name));

let toastTimer;
function say(text) {
  toast.textContent = text;
  toast.classList.add('shown');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove('shown'), 3200);
}

function sizeText(bytes) {
  const units = ['byte', 'kilobyte', 'megabyte', 'gigabyte', 'terabyte'];
  let step = 0;
  while (bytes >= 1000 && step < units.length - 1) { bytes /= 1000; step += 1; }
  return new Intl.NumberFormat(look.language, { style: 'unit', unit: units[step], unitDisplay: step ? 'short' : 'long', maximumFractionDigits: step > 1 ? 1 : 0 }).format(bytes);
}

const dateText = seconds => new Intl.DateTimeFormat(look.language, { dateStyle: 'medium', timeStyle: 'short' }).format(new Date(seconds * 1000));
const sizeOf = entry => entry.size === undefined || entry.size === null ? '' : sizeText(entry.size);
const about = entry => [
  sizeOf(entry),
  entry.modified ? dateText(entry.modified) : null,
].filter(Boolean).join(' · ');

// MARK: Talking to the Mac

class Locked extends Error {}
class Unreachable extends Error {}

const address = (what, values) => '/api/' + what + '?' + Object.entries(values).map(([name, value]) => name + '=' + encodeURIComponent(value)).join('&');

async function ask(url, options) {
  let response;
  try { response = await fetch(url, { credentials: 'same-origin', ...options }); } catch (error) {
    if (error.name === 'AbortError') throw error;
    throw new Unreachable(T('offline'));
  }
  if (response.status === 401) { showLock(); throw new Locked(); }
  if (!response.ok) {
    const answer = await response.json().catch(() => ({}));
    throw new Error(answer.error || T('cannotShow'));
  }
  return response;
}

const post = (url, values) => ask(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(values) });

async function onMac(path, reveal) {
  try {
    await post('/api/open', { path, reveal });
    say(T(reveal ? 'shown' : 'opened'));
  } catch (error) { if (!(error instanceof Locked)) say(error.message); }
}

// MARK: Lock

let isLocked = false;
/** Lists already seen, for going back at once. Forgotten when the phone is locked. */
let known = new Map();
let offsets = new Map();

function showLock() {
  if (isLocked) return;
  isLocked = true;
  known = new Map();
  offsets = new Map();
  leaveViewer();
  closeSheet();
  const field = el('input', { type: 'password', name: 'password', autocomplete: 'current-password', placeholder: T('password'), label: T('password'), required: true });
  // Password managers file the password under this name.
  const user = el('input', { type: 'text', name: 'username', autocomplete: 'username', value: 'Finder Plus', hidden: true, readOnly: true });
  // Problems take the place of the hint: below the button, the keyboard would hide them.
  const hint = el('p', {}, T('unlockHint'));
  hint.setAttribute('role', 'alert');
  const button = el('button', { class: 'main', type: 'submit' }, T('unlock'));
  const form = el('form', {
    async onsubmit(event) {
      event.preventDefault();
      if (!field.value || button.disabled) return;
      button.disabled = true;
      try {
        await post('/api/unlock', { password: field.value });
        field.value = '';
        isLocked = false;
        show(history.state);
      } catch (error) {
        field.value = '';
        hint.textContent = error.message;
        hint.className = 'problem';
        button.disabled = false;
        field.focus();
      }
    },
  }, user, field, button);
  const isApp = navigator.standalone || matchMedia('(display-mode: standalone)').matches;
  page.replaceChildren(el('div', { class: 'lock' },
    el('img', { src: '/icon-180.png', alt: '' }), el('h1', {}, look.mac), hint, form,
    isApp ? null : el('p', { class: 'note' }, T('install'))));
}

async function lockNow() {
  try { await post('/api/lock', {}); } catch (error) { if (error instanceof Unreachable) return say(error.message); }
  history.replaceState({ view: 'home' }, '');
  showLock();
}

// MARK: Pages

/** Counts up with every page, so that a late answer doesn't replace a newer page. */
let turn = 0;

function go(state) {
  offsets.set(placeKey(history.state), scrollY);
  history.pushState(state, '');
  show(state);
}

const placeKey = state => state && state.view === 'folder' ? state.path : '';

function show(state) {
  closeSheet();
  if (isLocked) return;
  state = state || { view: 'home' };
  if (state.view === 'file') {
    // After a restart the folder behind the file isn't there yet.
    if (!page.hasChildNodes() || page.firstChild.className === 'lock') {
      page.dataset.place = state.folder;
      showFolder({ path: state.folder, name: '' });
    }
    showFile(state.entry);
    return;
  }
  const wasFile = !viewer.hidden;
  leaveViewer();
  const key = placeKey(state);
  if (wasFile && page.dataset.place === key) return;
  page.dataset.place = key;
  if (state.view === 'folder') showFolder(state); else showHome();
}

function failed(error, retry) {
  if (error instanceof Locked) return null;
  return el('div', { class: 'message' }, el('p', {}, error.message), el('button', { class: 'main', type: 'button', onclick: retry }, T('retry')));
}

async function showHome() {
  const mine = ++turn;
  const main = el('main', {});
  page.replaceChildren(el('header', {}, el('span', { class: 'round' }), el('h1', {}, look.mac), roundButton('padlock', T('lock'), lockNow)), main);
  const fill = home => main.replaceChildren(...home.sections.flatMap(section => [
    el('h2', {}, section.title),
    el('ul', { class: 'rows' }, ...section.places.map(place => el('li', {}, el('button', { type: 'button', onclick: () => openPlace(place) },
      el('span', { class: 'sign' }, icon(place.symbol)), el('span', { class: 'words' }, el('span', { class: 'name' }, place.name)),
      el('span', { class: 'end' }, icon('forward')))))),
  ]));
  const kept = known.get('');
  if (kept) { fill(kept); scrollTo(0, offsets.get('') || 0); } else main.append(el('div', { class: 'wait' }));
  try {
    const home = await (await ask('/api/home')).json();
    if (mine !== turn || isLocked) return;
    if (JSON.stringify(home) !== JSON.stringify(kept)) fill(home);
    known.set('', home);
  } catch (error) {
    const message = failed(error, showHome);
    if (message && mine === turn && !kept) main.replaceChildren(message);
  }
}

const openPlace = place => go({ view: 'folder', path: place.path, name: place.name });

const choices = {
  get layout() { return localStorage.getItem('layout') || 'list'; },
  get sort() { return localStorage.getItem('sort') || 'name'; },
  set(name, value) { localStorage.setItem(name, value); },
};

function sorted(entries) {
  // They arrive sorted by name, with folders first.
  const by = {
    date: (a, b) => (b.modified || 0) - (a.modified || 0),
    size: (a, b) => (b.size || 0) - (a.size || 0),
    kind: (a, b) => a.kind.localeCompare(b.kind, look.language),
  }[choices.sort];
  if (!by) return entries;
  const isFolder = entry => entry.viewer === 'folder' ? 0 : 1;
  return [...entries].sort((a, b) => isFolder(a) - isFolder(b) || by(a, b));
}

const signs = { folder: 'folder', image: 'photo', animation: 'photo', video: 'film', audio: 'music', text: 'text', locked: 'padlock' };
const isDrawn = entry => ['image', 'animation', 'video', 'pdf', 'picture'].includes(entry.viewer);

function sign(entry, size) {
  const box = el('span', { class: entry.viewer === 'folder' ? 'sign' : 'sign file' }, icon(signs[entry.viewer] || 'document'));
  if (isDrawn(entry)) {
    const picture = el('img', { alt: '', loading: 'lazy', decoding: 'async' });
    picture.addEventListener('load', () => box.classList.add('drawn'));
    picture.addEventListener('error', () => picture.remove());
    picture.src = address('thumb', { path: entry.path, size });
    box.append(picture);
  }
  return box;
}

/** What is listed on the page behind, for going to the next file. */
let listed = [];

async function showFolder(state) {
  const mine = ++turn;
  const title = el('h1', {}, state.name);
  const main = el('main', {});
  const more = roundButton('more', T('more'), () => folderMenu(state.path, () => draw()));
  page.replaceChildren(el('header', {}, roundButton('back', T('back'), () => history.length > 1 ? history.back() : go({ view: 'home' })), title, more), main);
  let listing = known.get(state.path);
  let drawn = '';
  const filter = el('input', { class: 'filter', type: 'search', placeholder: T('filter'), label: T('filter'), autocomplete: 'off', oninput: () => drawRows() });
  filter.setAttribute('autocapitalize', 'off');
  const rows = el('div', {});

  const plain = text => text.normalize('NFD').replace(/\p{M}/gu, '').toLocaleLowerCase(look.language);
  function drawRows() {
    const term = plain(filter.value.trim());
    const entries = sorted(listing.entries).filter(entry => !term || plain(entry.name).includes(term));
    listed = entries;
    if (!entries.length) return rows.replaceChildren(el('div', { class: 'message' }, el('p', {}, T(term ? 'noMatch' : 'empty'))));
    const isGrid = choices.layout === 'grid';
    rows.replaceChildren(
      el('ul', { class: isGrid ? 'grid' : 'rows' }, ...entries.map(entry => el('li', {}, el('button', { type: 'button', onclick: () => openEntry(entry, state.path) },
        sign(entry, isGrid ? 360 : 120),
        el('span', { class: 'words' }, el('span', { class: 'name' }, entry.name), el('span', { class: 'about' }, isGrid ? sizeOf(entry) : about(entry))),
        el('span', { class: 'end' }, entry.viewer === 'folder' ? icon('forward') : ''))))),
      el('p', { class: 'note' }, listing.summary));
  }
  function draw() {
    title.textContent = state.name || listing.name;
    drawn = JSON.stringify(listing);
    if (!main.contains(rows)) main.replaceChildren(...(listing.entries.length ? [filter, rows] : [rows]));
    drawRows();
  }

  if (listing) { draw(); scrollTo(0, offsets.get(state.path) || 0); } else { main.append(el('div', { class: 'wait' })); scrollTo(0, 0); }
  try {
    const fresh = await (await ask(address('list', { path: state.path }))).json();
    if (mine !== turn || isLocked) return;
    listing = fresh;
    known.set(state.path, fresh);
    if (JSON.stringify(fresh) !== drawn) { const offset = scrollY; draw(); scrollTo(0, offset); }
  } catch (error) {
    const message = failed(error, () => showFolder(state));
    if (message && mine === turn) main.replaceChildren(message);
  }
}

function openEntry(entry, folder) {
  if (entry.viewer === 'folder') go({ view: 'folder', path: entry.path, name: entry.name });
  else go({ view: 'file', entry, folder });
}

// MARK: Menu

function closeSheet() { sheet.hidden = true; sheet.replaceChildren(); }
sheet.addEventListener('click', event => { if (event.target === sheet) closeSheet(); });

function folderMenu(path, redraw) {
  const choice = (setting, value, text) => {
    const isOn = choices[setting] === value;
    const button = el('button', { type: 'button', onclick() { choices.set(setting, value); closeSheet(); if (known.has(path)) redraw(); } }, text, isOn ? icon('check') : '');
    button.setAttribute('aria-pressed', isOn);
    return button;
  };
  sheet.replaceChildren(el('div', {},
    el('h2', {}, T('view')), choice('layout', 'list', T('list')), choice('layout', 'grid', T('icons')),
    el('h2', {}, T('sortBy')), ...['name', 'date', 'size', 'kind'].map(name => choice('sort', name, T(name))),
    el('h2', {}, look.mac),
    el('button', { type: 'button', onclick() { closeSheet(); onMac(path, true); } }, T('showOnMac')),
    el('button', { type: 'button', onclick: closeSheet }, T('close'))));
  sheet.hidden = false;
}

// MARK: Viewer

let stopViewing = new AbortController();

function leaveViewer() {
  if (viewer.hidden) return;
  stopViewing.abort();
  // A video goes on loading, and playing, until it has no address.
  viewer.querySelectorAll('video, audio').forEach(media => { media.pause(); media.removeAttribute('src'); media.load(); });
  viewer.hidden = true;
  viewer.replaceChildren();
  document.body.style.overflow = '';
}

const around = entry => {
  const files = listed.filter(other => other.viewer !== 'folder');
  const index = files.findIndex(other => other.path === entry.path);
  return { previous: index > 0 ? files[index - 1] : null, next: index >= 0 ? files[index + 1] || null : null };
};

function showFile(entry) {
  leaveViewer();
  stopViewing = new AbortController();
  const signal = stopViewing.signal;
  const stage = el('div', { class: 'stage' });
  const step = direction => {
    const other = around(entry)[direction];
    if (!other) return;
    const state = { ...history.state, entry: other };
    history.replaceState(state, '');
    showFile(other);
  };
  const near = around(entry);
  const backward = roundButton('back', T('previous'), () => step('previous'));
  const forward = roundButton('forward', T('next'), () => step('next'));
  backward.disabled = !near.previous;
  forward.disabled = !near.next;
  const share = el('button', { class: 'wide', type: 'button' }, icon('share'), el('span', {}, T('share')));
  share.addEventListener('click', () => shareFile(entry, share, signal));
  const canShare = typeof navigator.canShare === 'function' && entry.size !== undefined && entry.size !== null;
  const mac = entry.opens
    ? el('button', { class: 'wide', type: 'button', onclick: () => onMac(entry.path, false) }, icon('desktop'), el('span', {}, T('openOnMac')))
    : el('button', { class: 'wide', type: 'button', onclick: () => onMac(entry.path, true) }, icon('desktop'), el('span', {}, T('showOnMac')));
  viewer.replaceChildren(
    el('header', {}, roundButton('close', T('close'), () => history.back()), el('h1', {}, entry.name), roundButton('more', T('more'), () => fileMenu(entry))),
    stage, el('footer', {}, backward, canShare ? share : null, mac, forward));
  viewer.hidden = false;
  document.body.style.overflow = 'hidden';
  (views[entry.viewer] || views.none)(entry, stage, signal, step);
}

function fileMenu(entry) {
  sheet.replaceChildren(el('div', {},
    el('h2', {}, [entry.kind, about(entry)].filter(Boolean).join(' · ')),
    entry.opens ? el('button', { type: 'button', onclick() { closeSheet(); onMac(entry.path, false); } }, T('openOnMac')) : null,
    el('button', { type: 'button', onclick() { closeSheet(); onMac(entry.path, true); } }, T('showOnMac')),
    el('button', { type: 'button', onclick: closeSheet }, T('close'))));
  sheet.hidden = false;
}

function card(entry, stage, text) {
  stage.className = 'stage';
  stage.replaceChildren(el('div', { class: 'card' },
    el('span', { class: 'sign file' }, icon(signs[entry.viewer] || 'document')), el('p', {}, entry.kind), el('p', {}, about(entry)), text ? el('p', {}, text) : null));
}

/** Tells a locked phone or a missing Mac from a file that can't be drawn, which a picture doesn't. */
async function pictureFailed(entry, stage, signal) {
  if (signal.aborted) return;
  try {
    await ask('/api/session', { signal });
    card(entry, stage, T('cannotShow'));
  } catch (error) { if (!signal.aborted && !(error instanceof Locked)) card(entry, stage, error.message); }
}

const views = {
  image(entry, stage, signal, step) { still(entry, stage, signal, step, address('image', { path: entry.path, size: 2400 })); },
  animation(entry, stage, signal, step) { still(entry, stage, signal, step, address('file', { path: entry.path })); },

  video(entry, stage, signal) {
    stage.classList.add('still', 'video');
    const video = el('video', { controls: true, playsInline: true, preload: 'metadata', poster: address('thumb', { path: entry.path, size: 1200 }) });
    video.addEventListener('error', () => pictureFailed(entry, stage, signal));
    video.src = address('file', { path: entry.path });
    stage.append(video);
  },

  audio(entry, stage, signal) {
    card(entry, stage);
    const audio = el('audio', { controls: true, preload: 'metadata' });
    audio.addEventListener('error', () => pictureFailed(entry, stage, signal));
    audio.src = address('file', { path: entry.path });
    stage.append(audio);
  },

  async text(entry, stage, signal) {
    stage.append(el('div', { class: 'wait' }));
    try {
      const text = await (await ask(address('text', { path: entry.path }), { signal })).text();
      if (!signal.aborted) stage.replaceChildren(el('pre', {}, text));
    } catch (error) { if (!signal.aborted && !(error instanceof Locked)) card(entry, stage, error.message); }
  },

  async pdf(entry, stage, signal) {
    stage.append(el('div', { class: 'wait' }));
    try {
      const outline = await (await ask(address('pdf', { path: entry.path }), { signal })).json();
      if (signal.aborted) return;
      if (outline.locked) return card(entry, stage, T('pdfLocked'));
      const width = Math.min(2400, Math.round(Math.max(stage.clientWidth, 390) * Math.min(devicePixelRatio || 2, 3) * 1.3));
      stage.replaceChildren(...outline.shapes.map((shape, page) => {
        const picture = el('img', { class: 'sheetpage', alt: String(page + 1), loading: 'lazy', decoding: 'async' });
        picture.style.aspectRatio = '1 / ' + shape;
        picture.src = address('page', { path: entry.path, page, width });
        return picture;
      }));
    } catch (error) { if (!signal.aborted && !(error instanceof Locked)) card(entry, stage, error.message); }
  },

  /** Word, Pages, Excel and the like: the first page, as macOS draws it. */
  picture(entry, stage, signal) {
    card(entry, stage);
    const picture = el('img', { alt: '' });
    picture.addEventListener('load', () => { if (!signal.aborted) stage.querySelector('.sign').replaceWith(picture); });
    picture.src = address('thumb', { path: entry.path, size: 1600 });
  },

  locked(entry, stage) { card(entry, stage, T('protected')); },
  none(entry, stage) { card(entry, stage, T('cannotShow')); },
};

/** A picture that can be enlarged with two fingers or a double tap, and swiped to the next one. */
function still(entry, stage, signal, step, source) {
  stage.classList.add('still');
  const wait = el('div', { class: 'wait' });
  const picture = el('img', { alt: entry.name, draggable: false });
  stage.append(wait, picture);
  picture.addEventListener('load', () => wait.remove());
  picture.addEventListener('error', () => pictureFailed(entry, stage, signal));
  picture.src = source;

  let scale = 1, x = 0, y = 0, start = null, lastTap = 0;
  const place = () => {
    const width = stage.clientWidth, height = stage.clientHeight;
    x = Math.min(0, Math.max(width - width * scale, x));
    y = Math.min(0, Math.max(height - height * scale, y));
    picture.style.transform = `translate(${x}px, ${y}px) scale(${scale})`;
  };
  const zoom = (to, atX, atY) => {
    to = Math.min(8, Math.max(1, to));
    x = atX - (atX - x) * to / scale;
    y = atY - (atY - y) * to / scale;
    scale = to;
    place();
  };
  const points = event => {
    const box = stage.getBoundingClientRect();
    return [...event.touches].map(touch => ({ x: touch.clientX - box.left, y: touch.clientY - box.top }));
  };
  const begin = event => {
    const all = points(event);
    if (all.length === 2) start = { kind: 'pinch', span: Math.hypot(all[0].x - all[1].x, all[0].y - all[1].y), scale };
    else if (all.length === 1) start = { kind: 'drag', x: all[0].x, y: all[0].y, fromX: x, fromY: y, moved: 0, movedY: 0, edge: all[0].x < 24 };
    else start = null;
  };
  stage.addEventListener('touchstart', begin, { passive: true, signal });
  stage.addEventListener('touchmove', event => {
    const all = points(event);
    if (!start) return;
    if (start.kind === 'pinch' && all.length === 2) {
      event.preventDefault();
      zoom(start.scale * Math.hypot(all[0].x - all[1].x, all[0].y - all[1].y) / start.span, (all[0].x + all[1].x) / 2, (all[0].y + all[1].y) / 2);
    } else if (start.kind === 'drag' && all.length === 1) {
      start.moved = all[0].x - start.x;
      start.movedY = all[0].y - start.y;
      if (scale > 1) { event.preventDefault(); x = start.fromX + start.moved; y = start.fromY + start.movedY; place(); }
    }
  }, { passive: false, signal });
  stage.addEventListener('touchend', event => {
    const ended = start;
    begin(event);
    if (!ended || ended.kind !== 'drag' || event.touches.length) return;
    if (Math.abs(ended.moved) < 10 && Math.abs(ended.movedY) < 10) {
      const now = Date.now();
      if (now - lastTap < 320) { zoom(scale > 1 ? 1 : 2.5, ended.x, ended.y); lastTap = 0; } else lastTap = now;
    } else if (scale === 1 && !ended.edge && Math.abs(ended.moved) > 60 && Math.abs(ended.moved) > 1.5 * Math.abs(ended.movedY)) {
      step(ended.moved < 0 ? 'next' : 'previous');
    }
  }, { signal });
  addEventListener('resize', () => { scale = 1; x = 0; y = 0; place(); }, { signal });
}

// MARK: Share

/** Gives the file to the share menu of iOS, to save it or open it in another app. */
async function shareFile(entry, button, signal) {
  const label = button.querySelector('span');
  const offer = async file => {
    try { await navigator.share({ files: [file] }); label.textContent = T('share'); button.ready = file; } catch (error) {
      // iOS opens the menu only right after a tap, and a long file takes longer to arrive.
      if (error.name === 'NotAllowedError') { button.ready = file; label.textContent = T('shareReady'); }
      else if (error.name !== 'AbortError') say(T('cannotShow'));
    }
  };
  if (button.ready) return offer(button.ready);
  if (entry.size > shareLimit) return say(T('tooLarge'));
  button.disabled = true;
  try {
    const response = await ask(address('file', { path: entry.path }), { signal });
    const total = Number(response.headers.get('Content-Length')) || 0;
    const reader = response.body.getReader();
    const parts = [];
    let arrived = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      parts.push(value);
      arrived += value.length;
      if (total > 2000000) label.textContent = Math.floor(100 * arrived / total) + ' %';
    }
    if (signal.aborted) return;
    label.textContent = T('share');
    const name = entry.path.split('/').pop();
    const file = new File(parts, name, { type: response.headers.get('Content-Type').split(';')[0] });
    if (!navigator.canShare({ files: [file] })) return say(T('cannotShow'));
    await offer(file);
  } catch (error) {
    label.textContent = T('share');
    if (!signal.aborted && !(error instanceof Locked)) say(error.message);
  } finally { button.disabled = false; }
}

// MARK: Start

addEventListener('popstate', event => show(event.state));
// The phone may have been idle for too long, or was locked on the Mac.
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'visible' && !isLocked) ask('/api/session').catch(() => {});
});
addEventListener('scrollend', () => { if (!isLocked && viewer.hidden) offsets.set(placeKey(history.state), scrollY); });

(async () => {
  history.scrollRestoration = 'manual';
  try { look = await (await fetch('/strings.json')).json(); } catch { /* English names of the texts are better than nothing. */ }
  document.documentElement.lang = look.language;
  document.documentElement.style.setProperty('--accent', look.accent);
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('/sw.js').catch(() => {});
  if (!history.state) history.replaceState({ view: 'home' }, '');
  show(history.state);
})();
