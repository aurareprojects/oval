"use strict";
// Télécommande Island. Protocole : voir PROTOCOL.md.
// Les textes venus du Mac sont toujours posés par textContent, jamais en HTML.

const $ = id => document.getElementById(id);
const wsURL = `wss://${location.hostname}:${Number(location.port) + 1}/`;
const given = location.hash.match(/token=([^&]+)/)?.[1];
if (given) localStorage.setItem("token", decodeURIComponent(given));
let token = localStorage.getItem("token"), pin = location.hash.match(/pin=(\d{6})/)?.[1];
history.replaceState(null, "", location.pathname);

// --- Icônes ------------------------------------------------------------------
const paths = {
  play: "M7 5.200v13.600L18.200 12z", pause: "M6.800 5h2.400v14H6.800zm8 0h2.400v14h-2.400z",
  next: "M2.500 7v10l8-5zm10.500 0v10l8-5z", previous: "M11 7v10l-8-5zm10.500 0v10l-8-5z",
  star: "m12 3 2.700 5.600 6.100.8-4.500 4.300 1.100 6.100-5.400-3-5.400 3 1.100-6.100-4.500-4.300 6.100-.8z",
  shuffle: "M17 3l4 4-4 4V8h-2.200l-6 9H3v-2h4.700l6-9H17zM3 7h5.800l1.500 2.200-1.200 1.800L7.700 9H3zm11 6.800.8 1.200H17v-3l4 4-4 4v-3h-3.300l-1-1.500z",
  repeat: "M7 7h10v3l4-4-4-4v3H5v6h2zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2z",
  queue: "M4 5h16v2H4zm0 6h16v2H4zm0 6h10v2H4z",
  quiet: "M4 9v6h4l5 5V4L8 9z", loud: "M3 9v6h4l5 5V4L7 9zm13.500 3A4.500 4.500 0 0 0 14 8v8a4.500 4.500 0 0 0 2.500-4zM14 3.200v2.100a7 7 0 0 1 0 13.400v2.100a9 9 0 0 0 0-17.600z",
  library: "M4 4h3v16H4zm5 0h3v16H9zm5.200.6 2.900-.8 3.900 15.400-2.900.8z",
  search: "M10 3a7 7 0 0 1 5.600 11.200l5 5-1.400 1.400-5-5A7 7 0 1 1 10 3zm0 2a5 5 0 1 0 0 10 5 5 0 0 0 0-10z",
  playlist: "M3 5h13v2H3zm0 5h13v2H3zm0 5h8v2H3zm15-5h4v2h-2v6.500a2.500 2.500 0 1 1-2-2.450z",
  artist: "M14 2.500a5.500 5.500 0 0 1 3.600 9.600L12 6.500A5.500 5.500 0 0 1 14 2.500zM10.700 8l5.300 5.300-2 .7-7.500 7-1.500-1.500 5-8.500z",
  album: "M12 3a9 9 0 1 1 0 18 9 9 0 0 1 0-18zm0 6a3 3 0 1 0 0 6 3 3 0 0 0 0-6z",
  starline: "m12 5.400 1.900 3.900 4.300.6-3.100 3 .7 4.300-3.800-2-3.800 2 .7-4.300-3.100-3 4.300-.6z",
  pin: "M8 3h8v2h-1v6l3 3v2h-5v5l-1 1-1-1v-5H6v-2l3-3V5H8z",
  unpin: "M4 4.300 5.300 3 21 18.700 19.700 20 15.700 16H13v5l-1 1-1-1v-5H6v-2l3-3v-.7zM9 3h7v2h-1v6l1.500 1.500-1.400 1.400L9 7.800z",
  wave: "M3 10h2v4H3zm4-4h2v12H7zm4-3h2v18h-2zm4 5h2v8h-2zm4 2h2v4h-2z",
  chevron: "M9 5l7 7-7 7-1.400-1.400L13.200 12 7.600 6.400z", back: "M15 5l-7 7 7 7 1.400-1.400L10.800 12l5.600-5.600z",
  playnext: "M4 5h16v2H4zm7 6h9v2h-9zm0 6h9v2h-9zM3 11l6 4-6 4z",
  playlast: "M4 5h16v2H4zm7 6h9v2h-9zM4 17h16v2H4zM3 9l6 3.500L3 16z",
  remove: "M7 7l10 10-1.400 1.400L5.600 8.400zm8.600-1.400L17 7 7 17l-1.400-1.400z",
  sort: "M7 4l4 4H8v12H6V8H3zm10 16-4-4h3V4h2v12h3z",
};
// Dessinées au trait (pas de remplissage).
const lines = {
  playnext: "M4 7h9M4 12h16M4 17h16M17 9V3m-3 3 3-3 3 3",
  playlast: "M4 7h16M4 12h16M4 17h9M17 15v6m-3-3 3 3 3-3",
  trash: "M5 7h14M10 7V5h4v2M7 7l1 12h8l1-12",
  unqueue: "M7 7l10 10M17 7 7 17",
};
function icon(name) {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
  path.setAttribute("d", lines[name] || paths[name]);
  if (lines[name]) svg.classList.add("line");
  svg.append(path);
  return svg;
}
const setIcon = (element, name) => {
  if (element.dataset.shown === name) return;
  element.dataset.shown = name;
  element.replaceChildren(icon(name));
};
function el(tag, className, ...children) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  node.append(...children.filter(c => c !== null && c !== ""));
  return node;
}
const isFavorites = name => /^(favou?rite songs|morceaux favoris|titres favoris)$/i.test(name);
function picture(box, path) {
  const image = el("img");
  image.loading = "lazy";
  image.alt = "";
  let tries = 0;
  const load = () => image.src = `${path}?k=${encodeURIComponent(token)}${tries ? "&" : ""}`;
  // Le Mac peut mettre du temps à la trouver : deux nouveaux essais.
  image.onerror = () => {
    image.remove();
    if (++tries < 6) setTimeout(() => { box.append(image); image.src = `${path}?k=${encodeURIComponent(token)}`; }, tries * tries * 4000);
  };
  load();
  box.append(image);
}
function cover(id, round) {
  const box = el("div", round ? "cover round" : "cover");
  if (id) picture(box, "/art/" + id);
  return box;
}
function playlistCover(playlist) {
  const box = el("div", "cover");
  if (isFavorites(playlist.name)) {
    box.classList.add("favorites");
    box.append(icon("star"));
  } else picture(box, "/art/p/" + playlist.id);
  return box;
}
const buzz = () => navigator.vibrate?.(8);

// --- Liaison -----------------------------------------------------------------
let ws, delay = 1000, retry, lastSeen = 0, commandId = 0, boot = null;
const send = message => ws?.readyState === 1 && ws.send(JSON.stringify({ v: 1, ...message }));
const command = (action, value) => send({ type: "command", id: ++commandId, action, value });
// Qui attend quelle réponse : la dernière demande de chaque sorte gagne.
const waiting = {};
function ask(message, reply, then) {
  waiting[reply] = then;
  send(message);
}
const memory = new Map(JSON.parse(localStorage.getItem("cache") || "[]"));
/** Montre d'abord la dernière réponse connue, puis celle du Mac si elle a changé. */
function cached(message, reply, then) {
  const key = JSON.stringify(message), old = memory.get(key);
  if (old) then(...old);
  ask(message, reply, (...answer) => {
    const same = old && JSON.stringify(old[0]) === JSON.stringify(answer[0]);
    memory.set(key, answer);
    if (!message.type.match(/^(playlist|group)$/))     // l'index de la bibliothèque est aussi écrit sur le téléphone
      try { localStorage.setItem("cache", JSON.stringify([...memory].filter(([k]) => !/"type":"(playlist|group)"/.test(k)))); } catch {}
    // Les listes de titres portent un numéro neuf : toujours les prendre.
    if (!same || answer.length > 1 && typeof answer[1] === "number") then(...answer);
  });
}

function connect() {
  clearTimeout(retry);
  if (ws) { ws.onclose = null; ws.close(); }
  if (!token && !pin) return askPin();
  ws = new WebSocket(wsURL);
  ws.onopen = () => {
    lastSeen = Date.now();
    const name = /Android/.test(navigator.userAgent) ? "Téléphone Android" : "Navigateur";
    send(token ? { type: "auth", token } : { type: "pair", pin, name });
  };
  ws.onmessage = event => receive(JSON.parse(event.data));
  ws.onclose = () => {
    status("Ordinateur injoignable, nouvel essai…");
    retry = setTimeout(connect, delay);
    delay = Math.min(delay * 2, 8000);
  };
}
const status = text => { $("status").textContent = text || ""; $("status").hidden = !text; };

function askPin(message) {
  $("views").hidden = $("dock").hidden = $("mini").hidden = true;
  $("pair").hidden = false;
  status(message || "Sur le Mac : « Connecter mon téléphone »");
}
$("pair").onsubmit = event => { event.preventDefault(); pin = $("pin").value; token = null; delay = 1000; connect(); };

function receive(message) {
  lastSeen = Date.now();
  switch (message.type) {
    case "welcome":
      delay = 1000;
      if (message.token) { token = message.token; localStorage.setItem("token", token); }
      pin = null;
      $("pair").hidden = true;
      $("views").hidden = $("dock").hidden = false;
      status("");
      // Mac relancé : les numéros de liste gardés ne valent plus, on repart de zéro.
      if (message.boot !== boot) {
        boot = message.boot;
        for (const key of [...memory.keys()]) if (/"type":"(playlist|group)"/.test(key)) memory.delete(key);
        resetTabs();
      }
      openTab(tab);
      break;
    case "error":
      if (message.code !== "unauthorized" && message.code !== "bad_pin") break;
      token = null; pin = null; localStorage.removeItem("token");
      ws.onclose = null; ws.close();
      askPin(message.code === "bad_pin" ? "Code refusé. Rouvre la fenêtre sur l'ordinateur." : undefined);
      break;
    case "state": show(message); break;
    case "queue": queue = message; drawQueue?.(); break;
    case "notice": toast(message.text); break;
    case "artwork": if (message.artworkId === artworkId) setArt(`data:${message.mime};base64,${message.data}`); break;
    case "playlists": waiting.playlists?.(message.items); break;
    case "recent": waiting.recent?.(message.items); break;
    case "groups": waiting.groups?.(message.items, message.kind); break;
    case "tracks": waiting["tracks-" + message.context]?.(message.items, message.list); break;
  }
}

let toastTimer;
function toast(text) {
  $("toast").textContent = text;
  $("toast").hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => $("toast").hidden = true, 2200);
}

// --- Lignes et balayage ------------------------------------------------------
let openedRow = null, dragging = null;
document.addEventListener("contextmenu", event => { if (!event.target.closest("input")) event.preventDefault(); });
// Tant qu'une ligne est soulevée, la page ne défile pas.
document.addEventListener("touchmove", event => { if (dragging) event.preventDefault(); }, { passive: false });

/** Rend les lignes de `box` déplaçables après un appui long. */
function sortable(box, done) {
  let timer, start;
  const cancel = () => { clearTimeout(timer); timer = 0; };
  box.addEventListener("pointerdown", event => {
    const row = event.target.closest(".row");
    if (!row) return;
    start = { x: event.clientX, y: event.clientY };
    cancel();
    timer = setTimeout(() => {
      const rows = [...box.children], view = box.closest(".view");
      dragging = { row, rows, view, from: rows.indexOf(row), to: rows.indexOf(row), y: start.y,
                   scroll: view.scrollTop, height: row.offsetHeight };
      row.classList.add("lifted");
      rows.forEach(r => r !== row && r.classList.add("making-room"));
      row.setPointerCapture(event.pointerId);
      navigator.vibrate?.(20);
    }, 320);
  });
  box.addEventListener("pointermove", event => {
    if (!dragging) {
      if (timer && Math.hypot(event.clientX - start.x, event.clientY - start.y) > 8) cancel();
      return;
    }
    const d = dragging;
    // Près d'un bord, la liste avance toute seule.
    if (event.clientY < 110) d.view.scrollTop -= 14;
    if (event.clientY > innerHeight - 190) d.view.scrollTop += 14;
    const move = event.clientY - d.y + d.view.scrollTop - d.scroll;
    d.row.style.transform = `translateY(${move}px) scale(1.02)`;
    const to = Math.max(0, Math.min(d.rows.length - 1, d.from + Math.round(move / d.height)));
    if (to === d.to) return;
    d.to = to;
    buzz();
    d.rows.forEach((r, i) => {
      if (r === d.row) return;
      const shift = i > d.from && i <= to ? -d.height : i < d.from && i >= to ? d.height : 0;
      r.style.transform = shift ? `translateY(${shift}px)` : "";
    });
  });
  const drop = () => {
    cancel();
    const d = dragging;
    if (!d) return;
    d.rows.forEach(r => { r.classList.remove("lifted", "making-room"); r.style.transform = ""; });
    // Le clic qui suit le lâcher ne doit rien lancer.
    setTimeout(() => dragging = null, 60);
    done(d.from, d.to);
  };
  box.addEventListener("pointerup", drop);
  box.addEventListener("pointercancel", drop);
}

/** Ligne qu'on balaie : `left` apparaît en glissant vers la droite, `right` vers la gauche.
    Un grand balayage déclenche la première action sans autre geste. */
function swipeRow(children, onTap, left = [], right = []) {
  const content = el("div", "content", ...children);
  const row = el("div", "row");
  const widths = { left: left.length * 62 + 10, right: right.length * 62 + 10 };
  const place = (x, settle) => {
    content.classList.toggle("settle", !!settle);
    content.style.transform = x ? `translateX(${x}px)` : "";
    offset = x;
  };
  let offset = 0, start = null, from = 0, moved = false;
  const reset = () => { place(0, true); setTimeout(() => row.querySelectorAll(".actions").forEach(a => a.remove()), 240); };

  const actions = (side, list) => {
    if (!list.length || row.querySelector(".actions." + side)) return;
    const box = el("div", "actions " + side);
    for (const action of list) {
      const dot = el("span", "dot", icon(action.icon));
      dot.style.background = `var(--${action.color})`;
      const button = el("button", "", dot, el("span", "", action.label));
      button.onclick = () => { buzz(); reset(); action.run(); };
      box.append(button);
    }
    row.prepend(box);
  };

  content.addEventListener("pointerdown", event => {
    if (openedRow && openedRow !== reset) openedRow();
    start = { x: event.clientX, y: event.clientY }; from = offset; moved = false;
  });
  content.addEventListener("pointermove", event => {
    if (!start || dragging || (!left.length && !right.length)) return;
    const dx = event.clientX - start.x, dy = event.clientY - start.y;
    if (!moved) {
      if (Math.abs(dx) < 12 || Math.abs(dx) < Math.abs(dy) * 1.3) return;
      moved = true;
      content.setPointerCapture(event.pointerId);
    }
    let x = from + dx;
    if ((x > 0 && !left.length) || (x < 0 && !right.length)) x = 0;
    actions("left", left);
    actions("right", right);
    const far = Math.abs(x) > row.clientWidth * .6;
    if (far !== (Math.abs(offset) > row.clientWidth * .6)) buzz();
    place(x);
    row.classList.toggle("far", far);
  });
  const end = () => {
    if (!start) return;
    start = null;
    row.classList.remove("far");
    if (!moved) return;
    const side = offset > 0 ? "left" : "right", list = side === "left" ? left : right;
    if (Math.abs(offset) > row.clientWidth * .6 && list.length) { buzz(); reset(); list[0].run(); return; }
    if (Math.abs(offset) < 60) return reset();
    place(Math.sign(offset) * widths[side], true);
    openedRow = reset;
  };
  content.addEventListener("pointerup", end);
  content.addEventListener("pointercancel", end);
  content.addEventListener("click", () => {
    if (moved || dragging) return;
    if (offset) return reset();
    buzz();
    onTap();
  });
  row.append(content);
  return row;
}

const queueActions = song => [
  { icon: "playnext", label: "Ensuite", color: "next", run: () => send({ type: "queue_add", song: song.id, first: true }) },
  { icon: "playlast", label: "À la fin", color: "last", run: () => send({ type: "queue_add", song: song.id }) },
];
const songRow = (song, list, index) => {
  const row = swipeRow(
    [cover(song.id), el("div", "names", el("div", "", song.title), el("div", "", song.artist))],
    () => send({ type: "play_list", list, index }), queueActions(song));
  row.dataset.song = song.title + "\n" + song.artist;
  row.classList.toggle("playing", row.dataset.song === nowPlaying());
  return row;
};
const nowPlaying = () => media ? media.title + "\n" + media.artist : "";

const plain = text => text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
/** Champ qui filtre les lignes déjà affichées dans `box`. */
function filterField(box, placeholder) {
  const input = el("input", "search");
  input.type = "search";
  input.placeholder = placeholder;
  input.oninput = () => {
    const words = plain(input.value.trim());
    for (const node of box.children) node.hidden = !plain(node.textContent).includes(words);
  };
  input.apply = () => input.value && input.oninput();
  return input;
}

// --- Écrans ------------------------------------------------------------------
const stacks = {};
let tab = "library", queue = { source: "mac", items: [] }, drawQueue = null;

function push(build, animated = true) {
  const stack = stacks[tab] ||= [];
  const view = el("div", animated ? "view pushed" : "view");
  if (stack.length) {
    const back = el("button", "back", icon("back"), "Retour");
    back.onclick = () => window.islandBack();
    view.append(back);
  }
  stack.push(view);
  $("views").append(view);
  build(view);
}

function fill(box, nodes, empty) {
  box.replaceChildren(...(nodes.length ? nodes : [el("div", "empty", empty)]));
}

const sections = [["playlists", "Playlists", "playlist"], ["artists", "Artistes", "artist"], ["albums", "Albums", "album"]];

let pins = JSON.parse(localStorage.getItem("pins") || "null");
const savePins = () => localStorage.setItem("pins", JSON.stringify(pins));
function togglePin(playlist) {
  pins = pins.includes(playlist.id) ? pins.filter(id => id !== playlist.id) : [...pins, playlist.id];
  savePins();
}

function libraryView(view) {
  view.append(el("h1", "", "Bibliothèque"));
  for (const [key, label, image] of sections) {
    const row = swipeRow([icon(image), el("div", "names", el("div", "", label)), icon("chevron")],
      () => push(v => sectionView(v, key, label)));
    row.classList.add("menu");
    row.querySelector("svg:last-child").classList.add("chevron");
    view.append(row);
  }
  const recent = el("div", "grid");
  view.append(el("h2", "", "Ajouts récents"), recent);
  cached({ type: "recent" }, "recent", items => fill(recent, items.map(g => albumTile(g)), "Rien ici."));
}

function playlistRow(playlist, redraw) {
  const pinned = pins.includes(playlist.id);
  const names = el("div", "names", el("div", "", playlist.name));
  const mark = pinned ? icon("pin") : null;
  mark?.classList.add("pinned");
  return swipeRow([playlistCover(playlist), names, mark].filter(Boolean),
    () => push(v => listView(v, playlist.name, "Playlist", { type: "playlist", playlist: playlist.id },
                             () => playlistCover(playlist), playlist)),
    [{ icon: pinned ? "unpin" : "pin", label: pinned ? "Détacher" : "Épingler", color: "last",
       run: () => { togglePin(playlist); redraw(); } }]);
}

function openGroup(kind, g) {
  push(v => listView(v, g.name, g.detail, { type: "group", kind, key: g.key }, () => cover(g.art, kind === "artist")));
}
function albumTile(g) {
  const tile = el("button", "tile", cover(g.art), el("div", "", g.name), el("div", "", g.detail));
  tile.onclick = () => { buzz(); openGroup("album", g); };
  return tile;
}

function sectionView(view, key, label) {
  const box = el("div", key === "albums" ? "grid" : "");
  const search = filterField(box, "Chercher dans " + label.toLowerCase());
  view.append(el("h1", "", label), search, box);
  fill(box, [], "Chargement…");
  const nothing = "Rien ici.";
  if (key === "playlists") {
    let items = [];
    const draw = () => {
      // Épinglées d'abord, dans l'ordre où on les a épinglées.
      const rank = p => pins.includes(p.id) ? pins.indexOf(p.id) : Infinity;
      fill(box, [...items].sort((a, b) => (rank(a) - rank(b)) || 0).map(p => playlistRow(p, draw)), nothing);
      search.apply();
    };
    view.redraw = () => items.length && draw();
    cached({ type: "playlists" }, "playlists", received => {
      items = received;
      if (!pins) { pins = items.filter(p => isFavorites(p.name)).map(p => p.id); savePins(); }
      draw();
    });
    return;
  }
  cached({ type: key }, "groups", items => {
    fill(box, items.map(g => key === "albums" ? albumTile(g)
      : swipeRow([cover(g.art, true), el("div", "names", el("div", "", g.name))], () => openGroup("artist", g))), nothing);
    search.apply();
  });
}

// Une playlist, un album ou un artiste.
function listView(view, name, detail, request, art, playlist) {
  const play = el("button", "", icon("play"), "Lecture"), mix = el("button", "", icon("shuffle"), "Aléatoire");
  const box = el("div"), search = filterField(box, "Chercher un titre ou un artiste");
  const hero = el("div", "hero", art(), el("h2", "", name), el("p", "", detail));
  const next = el("button", "", icon("playnext"), "Ensuite"), last = el("button", "", icon("playlast"), "À la fin");
  const order = el("button", "order", icon("sort"), el("span"));
  view.append(hero, el("div", "pair-buttons", play, mix), el("div", "pair-buttons small", next, last), search);
  if (playlist) view.append(order);
  view.append(box);
  if (playlist) {
    const pin = el("button", "heropin");
    const draw = () => { delete pin.dataset.shown; setIcon(pin, pins?.includes(playlist.id) ? "unpin" : "pin"); };
    pin.setAttribute("aria-label", "Épingler");
    pin.onclick = () => {
      pins ||= [];
      togglePin(playlist); draw(); buzz();
      toast(pins.includes(playlist.id) ? "Épinglée en haut des playlists" : "Détachée");
      stacks[tab].forEach(v => v.redraw?.());
    };
    draw();
    view.append(pin);
  }
  fill(box, [], "Chargement…");
  const flipped = () => localStorage.getItem("order:" + playlist?.id) === "1";
  const load = () => cached(flipped() ? { ...request, reverse: true } : request, "tracks-playlist", (songs, list) => {
    order.lastChild.textContent = `${songs.length} titres · ${flipped() ? "ordre inversé" : "ordre de Music"}`;
    next.onclick = () => { buzz(); send({ type: "queue_list", list, first: true }); };
    last.onclick = () => { buzz(); send({ type: "queue_list", list }); };
    play.onclick = () => { buzz(); send({ type: "play_list", list, index: 0 }); };
    mix.onclick = () => { buzz(); send({ type: "play_list", list, index: 0, shuffle: true }); };
    fill(box, songs.map((song, i) => songRow(song, list, i)), "Aucun titre.");
    search.apply();
  });
  order.onclick = () => {
    buzz();
    localStorage.setItem("order:" + playlist.id, flipped() ? "" : "1");
    load();
  };
  load();
}

function searchView(view) {
  const input = el("input", "search"), box = el("div");
  input.type = "search";
  input.placeholder = "Titres, artistes, albums";
  view.append(el("h1", "", "Recherche"), input, box);
  fill(box, [], "Cherche dans ta bibliothèque.");
  let timer;
  input.oninput = () => {
    clearTimeout(timer);
    timer = setTimeout(() => {
      const query = input.value.trim();
      if (!query) return fill(box, [], "Cherche dans ta bibliothèque.");
      ask({ type: "search", query }, "tracks-search",
        (songs, list) => fill(box, songs.map((song, i) => songRow(song, list, i)), "Rien trouvé."));
    }, 350);
  };
}

function queueView(view) {
  const head = el("h1", "", "À suivre"), note = el("div", "empty"), clear = el("button", "back clear", "Vider la file"), box = el("div", "queue");
  clear.onclick = () => send({ type: "queue_clear" });
  view.append(head, clear, note, box);
  sortable(box, (from, to) => {
    if (from !== to) {
      send({ type: "queue_move", from, to });
      queue.items.splice(to, 0, ...queue.items.splice(from, 1));
    }
    drawQueue?.();
  });
  drawQueue = () => {
    if (dragging?.row.isConnected && dragging.row.classList.contains("lifted")) return;
    const mine = queue.source === "island";
    clear.hidden = !mine || !queue.items.length;
    note.hidden = !queue.items.length;
    note.textContent = "Appui long pour changer l'ordre.";
    fill(box, queue.items.map((song, index) => swipeRow(
      [cover(song.id), el("div", "names", el("div", "", song.title), el("div", "", song.artist))],
      () => send({ type: "queue_jump", index }),
      mine ? [{ icon: "playnext", label: "Ensuite", color: "next", run: () => send({ type: "queue_top", index }) }] : [],
      mine ? [{ icon: "unqueue", label: "Retirer", color: "remove", run: () => send({ type: "queue_remove", index }) }] : [])),
      "La file est vide. Lance un titre, ou balaie-en un vers la droite.");
  };
  drawQueue();
}

const tabs = [["library", "Bibliothèque", "library", libraryView],
              ["queue", "À suivre", "queue", queueView],
              ["search", "Recherche", "search", searchView]];
for (const [key, label, image] of tabs) {
  const button = el("button", "", icon(image), el("span", "", label));
  button.onclick = () => openTab(key);
  button.dataset.tab = key;
  $(key === "search" ? "searchtab" : "tabs").append(button);
}
function openTab(key) {
  const again = key === tab && stacks[key]?.length > 1;
  tab = key;
  for (const button of document.querySelectorAll("[data-tab]")) button.classList.toggle("on", button.dataset.tab === key);
  if (again) stacks[key].splice(1).forEach(v => v.remove());     // retoucher l'onglet : retour au début
  if (!stacks[key]?.length) push(tabs.find(t => t[0] === key)[3], false);
  for (const [name, stack] of Object.entries(stacks)) stack.forEach(v => { v.hidden = name !== key; v.classList.remove("pushed"); });
}
function resetTabs() {
  for (const key of Object.keys(stacks)) { stacks[key].forEach(v => v.remove()); delete stacks[key]; }
  drawQueue = null;
}

// Bouton retour d'Android (et « ‹ Retour »). Rend false s'il n'y a plus rien à fermer.
window.islandBack = () => {
  if ($("player").classList.contains("open")) { openPlayer(false); return true; }
  const stack = stacks[tab] || [];
  if (stack.length < 2) return false;
  const view = stack.pop();
  view.classList.remove("pushed");
  view.classList.add("leaving");
  setTimeout(() => view.remove(), 220);
  return true;
};

// --- Lecteur -----------------------------------------------------------------
let media = null, receivedAt = 0, holdSeek = false, holdVolume = false, artworkId = null;

function setArt(source) {
  $("art").src = source;
  $("backdrop").style.backgroundImage = `url("${source}")`;
  $("miniart").replaceChildren(Object.assign(el("img"), { src: source, alt: "" }));
}

// Ce qu'on vient de demander : les anciennes valeurs du Mac sont ignorées quelques secondes.
const pending = {};
const expect = (key, value) => pending[key] = { value, at: Date.now() };
function settle(state) {
  const media = state.media;
  if (!media) return;
  for (const [key, { value, at }] of Object.entries(pending)) {
    const age = (Date.now() - at) / 1000;
    const now = key === "position" ? value + (media.rate > 0 ? age : 0) : value;
    const done = key === "position" ? Math.abs(media.position - now) < 1.5 : media[key] === value;
    if (done || age > 4) delete pending[key];
    else media[key] = now;
  }
}

let lastState = null;
function show(state) {
  settle(state);
  if (media && state.media && media.title !== state.media.title) delete pending.position;
  lastState = state;
  media = state.media; receivedAt = Date.now();
  $("mini").hidden = !media;
  if (!media) { openPlayer(false); return; }
  const playing = media.rate > 0;
  $("minititle").textContent = $("title").textContent = media.title;
  $("artist").textContent = media.artist;
  const badge = { lossless: "Lossless", hires: "Hi-Res Lossless" }[media.badge];
  $("quality").replaceChildren(...badge ? [el("span", "badge", icon("wave"), badge)]
    : [[media.app.name, media.quality].filter(Boolean).join(" · ")]);
  $("art").classList.toggle("wide", !!media.wide);
  $("art").classList.toggle("paused", !playing);
  for (const row of document.querySelectorAll(".row[data-song]")) row.classList.toggle("playing", row.dataset.song === nowPlaying());
  setIcon($("toggle"), playing ? "pause" : "play");
  setIcon($("minitoggle"), playing ? "pause" : "play");
  if (media.artworkId !== artworkId) {
    artworkId = media.artworkId;
    $("art").removeAttribute("src");
    $("backdrop").style.backgroundImage = "";
    $("miniart").replaceChildren();
    if (artworkId) send({ type: "artwork_get", artworkId });
  }
  for (const id of ["shuffle", "repeat", "favorite"]) $(id).style.visibility = state.can.includes(id) ? "" : "hidden";
  $("shuffle").classList.toggle("on", !!media.shuffle);
  $("repeat").classList.toggle("on", !!media.repeat && media.repeat !== "off");
  $("favorite").classList.toggle("on", !!media.favorite);
  setIcon($("favorite"), media.favorite ? "star" : "starline");
  $("volumerow").hidden = $("volumeof").hidden = !state.can.includes("volume");
  $("volumeof").textContent = "Volume de " + (state.volumeOf || "Mac");
  if (!holdVolume && state.volume != null) paint($("volume"), Math.round(state.volume * 100));
  tick();
}

function paint(slider, value) {
  slider.value = value;
  slider.style.setProperty("--p", (100 * value / slider.max) + "%");
}
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;
function tick() {
  if (!media || holdSeek || !$("player").classList.contains("open")) return;
  const total = media.duration || 0;
  const now = Math.min(total || Infinity, media.position + media.rate * (Date.now() - receivedAt) / 1000);
  $("now").textContent = clock(now);
  $("left").textContent = total ? "-" + clock(total - now) : "direct";
  paint($("seek"), total ? Math.round(1000 * now / total) : 0);
}
setInterval(tick, 500);
// Le Mac ne surveille rien de lui-même : on demande tant que le lecteur est affiché.
setInterval(() => {
  if (!document.hidden && $("player").classList.contains("open")) send({ type: "volume_get" });
}, 4000);

for (const [id, name] of [["previous", "previous"], ["next", "next"], ["mininext", "next"], ["favorite", "starline"],
                          ["shuffle", "shuffle"], ["repeat", "repeat"], ["queuebutton", "queue"]]) setIcon($(id), name);
setIcon($("toggle"), "play");
setIcon($("minitoggle"), "play");
for (const holder of document.querySelectorAll("[data-icon]")) holder.append(icon(holder.dataset.icon));

/** Commande, avec l'effet affiché sans attendre le Mac. */
function press(id) {
  buzz();
  if (media) {
    const now = media.position + media.rate * (Date.now() - receivedAt) / 1000;
    if (id === "toggle") { expect("position", now); expect("rate", media.rate > 0 ? 0 : 1); }
    if (id === "favorite") expect("favorite", !media.favorite);
    if (id === "shuffle") expect("shuffle", !media.shuffle);
    if (id === "toggle" || id === "favorite" || id === "shuffle") show(lastState);
    if (id === "favorite" && media.favorite) { $("favorite").classList.remove("pop"); void $("favorite").offsetWidth; $("favorite").classList.add("pop"); }
  }
  command(id);
}
for (const id of ["toggle", "next", "previous", "shuffle", "repeat", "favorite"]) $(id).onclick = () => press(id);
$("minitoggle").onclick = event => { event.stopPropagation(); press("toggle"); };
$("mininext").onclick = event => { event.stopPropagation(); press("next"); };
$("queuebutton").onclick = () => { openPlayer(false); openTab("queue"); };

// --- Ouvrir et fermer le lecteur : il suit le doigt. ---
function openPlayer(open) {
  const player = $("player");
  player.style.transform = player.style.transition = player.style.visibility = "";
  player.classList.toggle("open", open);
  if (open) { tick(); send({ type: "volume_get" }); }
}
let dragged = false;
function draggable(handle, opening) {
  let start = null, last = 0, speed = 0, time = 0;
  handle.addEventListener("pointerdown", e => {
    if (e.target.closest("input, button:not(#close)")) return;
    start = last = e.clientY; time = e.timeStamp; speed = 0; dragged = false;
    // Sans capture, un geste vif sortirait de la zone avant d'être reconnu.
    if (!e.target.closest("button")) handle.setPointerCapture(e.pointerId);
  });
  handle.addEventListener("pointermove", e => {
    if (start === null) return;
    const move = e.clientY - start;
    if (!dragged) {
      if (Math.abs(move) < 8) return;
      dragged = true;
      handle.setPointerCapture(e.pointerId);
      $("player").style.transition = "none";
      $("player").style.visibility = "visible";
    }
    speed = (e.clientY - last) / Math.max(1, e.timeStamp - time);
    last = e.clientY; time = e.timeStamp;
    const top = opening ? innerHeight + move : move;
    $("player").style.transform = `translateY(${Math.max(0, top)}px)`;
  });
  const end = () => {
    if (start === null) return;
    const move = last - start;
    start = null;
    if (!dragged) return;
    // Un geste vif ou long d'un quart d'écran suffit.
    const far = Math.abs(move) > innerHeight * .25 || Math.abs(speed) > .5;
    openPlayer(opening ? far && move < 0 : !(far && move > 0));
  };
  handle.addEventListener("pointerup", end);
  handle.addEventListener("pointercancel", end);
}
draggable($("mini"), true);
draggable(document.querySelector(".sheet"), false);
$("mini").onclick = () => { if (!dragged) openPlayer(true); dragged = false; };
$("close").onclick = () => { if (!dragged) openPlayer(false); dragged = false; };

$("seek").oninput = () => {
  holdSeek = true; paint($("seek"), $("seek").value);
  $("now").textContent = clock((media?.duration || 0) * $("seek").value / 1000);
};
$("seek").onchange = () => {
  const position = (media?.duration || 0) * $("seek").value / 1000;
  command("seek", position);
  if (media) { expect("position", position); media.position = position; receivedAt = Date.now(); }
  holdSeek = false;
  tick();
};
let volumeTimer;
$("volume").oninput = () => {
  holdVolume = true; paint($("volume"), $("volume").value);
  if (!volumeTimer) volumeTimer = setTimeout(() => { volumeTimer = 0; command("volume", $("volume").value / 100); }, 150);
};
$("volume").onchange = () => { command("volume", $("volume").value / 100); setTimeout(() => holdVolume = false, 800); };
// Certains gestes ne déclenchent pas « change » : on relâche aussi au lever du doigt.
for (const end of ["pointerup", "pointercancel"]) $("volume").addEventListener(end, () => setTimeout(() => holdVolume = false, 800));

// --- Reconnexion : au retour sur la page, et si plus rien n'arrive. ---------
setInterval(() => {
  send({ type: "ping" });
  if (ws?.readyState === 1 && Date.now() - lastSeen > 30000) connect();
}, 15000);
document.addEventListener("visibilitychange", () => {
  if (!document.hidden && (ws?.readyState !== 1 || Date.now() - lastSeen > 8000)) { delay = 1000; connect(); }
});
connect();

// --- « Liquid glass » : les bords du verre courbent ce qui passe derrière. ---
// On dessine une carte de déplacement à la taille de l'élément (rouge : gauche-droite,
// vert : haut-bas ; 128 = rien ne bouge), lue par un filtre SVG.
function lens(element, id) {
  const width = element.offsetWidth, height = element.offsetHeight;
  if (!width || element.dataset.lens === width + "x" + height) return;
  element.dataset.lens = width + "x" + height;
  const canvas = Object.assign(document.createElement("canvas"), { width, height });
  const context = canvas.getContext("2d"), image = context.createImageData(width, height);
  const radius = Math.min(height / 2, parseFloat(getComputedStyle(element).borderTopLeftRadius) || 0), edge = 16;
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
    const cx = Math.max(radius - x - .5, 0, x + .5 - (width - radius)), sx = x + .5 < width / 2 ? -1 : 1;
    const cy = Math.max(radius - y - .5, 0, y + .5 - (height - radius)), sy = y + .5 < height / 2 ? -1 : 1;
    let depth, nx, ny;                       // distance au bord, et direction vers l'extérieur
    if (cx && cy) { const d = Math.hypot(cx, cy); depth = radius - d; nx = sx * cx / d; ny = sy * cy / d; }
    else {
      const h = Math.min(x + .5, width - x - .5), v = Math.min(y + .5, height - y - .5);
      depth = Math.min(h, v); nx = h < v ? sx : 0; ny = h < v ? 0 : sy;
    }
    const bend = Math.pow(1 - Math.min(Math.max(depth, 0), edge) / edge, 2), i = 4 * (y * width + x);
    image.data.set([128 - nx * bend * 127, 128 - ny * bend * 127, 128, 255], i);
  }
  context.putImageData(image, 0, 0);
  const map = document.querySelector(`#${id} feImage`);
  map.setAttribute("width", width);
  map.setAttribute("height", height);
  map.setAttribute("href", canvas.toDataURL());
  element.style.backdropFilter = `url(#${id}) blur(9px) saturate(1.8)`;
}
const glass = new ResizeObserver(entries => entries.forEach(e => lens(e.target, "lens-" + e.target.id)));
for (const id of ["tabs", "searchtab", "mini"]) glass.observe($(id));
