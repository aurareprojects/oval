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
  play: "M7 4.500v15l13-7.500z", pause: "M6 4h4v16H6zm8 0h4v16h-4z",
  next: "M3 6l8.500 6L3 18zm10 0l8.500 6-8.500 6z", previous: "M11 6v12L2.500 12zm10 0v12L12.500 12z",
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
  chevron: "M9 5l7 7-7 7-1.400-1.400L13.200 12 7.600 6.400z", back: "M15 5l-7 7 7 7 1.400-1.400L10.800 12l5.600-5.600z",
  playnext: "M4 5h16v2H4zm7 6h9v2h-9zm0 6h9v2h-9zM3 11l6 4-6 4z",
  playlast: "M4 5h16v2H4zm7 6h9v2h-9zM4 17h16v2H4zM3 9l6 3.500L3 16z",
  remove: "M7 7l10 10-1.400 1.400L5.600 8.400zm8.600-1.400L17 7 7 17l-1.400-1.400z",
};
function icon(name) {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
  path.setAttribute("d", paths[name]);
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
function cover(id, round) {
  const box = el("div", round ? "cover round" : "cover");
  if (id) {
    const image = el("img");
    image.loading = "lazy";
    image.alt = "";
    image.onerror = () => image.remove();
    image.src = `/art/${id}?k=${encodeURIComponent(token)}`;
    box.append(image);
  }
  return box;
}
const buzz = () => navigator.vibrate?.(8);

// --- Liaison -----------------------------------------------------------------
let ws, delay = 1000, retry, lastSeen = 0, commandId = 0;
const send = message => ws?.readyState === 1 && ws.send(JSON.stringify({ v: 1, ...message }));
const command = (action, value) => send({ type: "command", id: ++commandId, action, value });
// Qui attend quelle réponse : la dernière demande de chaque sorte gagne.
const waiting = {};
function ask(message, reply, then) {
  waiting[reply] = then;
  send(message);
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
  $("views").hidden = $("tabs").hidden = $("mini").hidden = true;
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
      $("views").hidden = $("tabs").hidden = false;
      status("");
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
let openedRow = null;

/** Ligne qu'on balaie : `left` apparaît en glissant vers la droite, `right` vers la gauche.
    Un grand balayage déclenche la première action sans autre geste. */
function swipeRow(children, onTap, left = [], right = []) {
  const content = el("div", "content", ...children);
  const row = el("div", "row");
  const widths = { left: left.length * 78, right: right.length * 78 };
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
      const button = el("button", "", icon(action.icon), el("span", "", action.label));
      button.style.background = `var(--${action.color})`;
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
    if (!start || (!left.length && !right.length)) return;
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
  });
  const end = () => {
    if (!start) return;
    start = null;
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
    if (moved) return;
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
const songRow = (song, list, index) => swipeRow(
  [cover(song.id), el("div", "names", el("div", "", song.title), el("div", "", song.artist))],
  () => send({ type: "play_list", list, index }), queueActions(song));

// --- Écrans ------------------------------------------------------------------
const views = [];
let tab = "library", queue = { source: "mac", items: [] }, drawQueue = null;

function push(build, animated = true) {
  const view = el("div", animated ? "view pushed" : "view");
  if (views.length) {
    const back = el("button", "back", icon("back"), "Retour");
    back.onclick = () => window.islandBack();
    view.append(back);
  }
  views.push(view);
  $("views").append(view);
  build(view);
}

function fill(box, nodes, empty) {
  box.replaceChildren(...(nodes.length ? nodes : [el("div", "empty", empty)]));
}

const sections = [["playlists", "Playlists", "playlist"], ["artists", "Artistes", "artist"], ["albums", "Albums", "album"]];

function libraryView(view) {
  view.append(el("h1", "", "Bibliothèque"));
  for (const [key, label, image] of sections) {
    const row = swipeRow([icon(image), el("div", "names", el("div", "", label)), icon("chevron")],
      () => push(v => sectionView(v, key, label)));
    row.classList.add("menu");
    row.querySelector("svg:last-child").classList.add("chevron");
    view.append(row);
  }
}

function sectionView(view, key, label) {
  const box = el("div", key === "albums" ? "grid" : "");
  view.append(el("h1", "", label), box);
  fill(box, [], "Chargement…");
  const nothing = "Rien ici.";
  if (key === "playlists") {
    ask({ type: "playlists" }, "playlists", items => fill(box, items.map(p => swipeRow(
      [cover(p.art), el("div", "names", el("div", "", p.name))],
      () => push(v => listView(v, p.name, "Playlist", { type: "playlist", playlist: p.id }, p.art)))), nothing));
    return;
  }
  const kind = key.slice(0, -1);
  ask({ type: key }, "groups", items => {
    const open = g => push(v => listView(v, g.name, g.detail, { type: "group", kind, key: g.key }, g.art, kind === "artist"));
    fill(box, items.map(g => {
      if (key === "artists") return swipeRow([cover(g.art, true), el("div", "names", el("div", "", g.name))], () => open(g));
      const tile = el("button", "tile", cover(g.art), el("div", "", g.name), el("div", "", g.detail));
      tile.onclick = () => { buzz(); open(g); };
      return tile;
    }), nothing);
  });
}

// Une playlist, un album ou un artiste.
function listView(view, name, detail, request, art, round) {
  const play = el("button", "", icon("play"), "Lecture"), mix = el("button", "", icon("shuffle"), "Aléatoire");
  const box = el("div");
  view.append(el("div", "hero", cover(art, round), el("h2", "", name), el("p", "", detail)),
    el("div", "pair-buttons", play, mix), box);
  fill(box, [], "Chargement…");
  ask(request, "tracks-playlist", (songs, list) => {
    play.onclick = () => { buzz(); send({ type: "play_list", list, index: 0 }); };
    mix.onclick = () => { buzz(); send({ type: "play_list", list, index: 0, shuffle: true }); };
    fill(box, songs.map((song, i) => songRow(song, list, i)), "Aucun titre.");
  });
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
  const head = el("h1", "", "À suivre"), note = el("div", "empty"), clear = el("button", "back", "Vider la file"), box = el("div");
  clear.onclick = () => send({ type: "queue_clear" });
  view.append(head, clear, note, box);
  drawQueue = () => {
    const mine = queue.source === "island";
    clear.hidden = !mine || !queue.items.length;
    note.hidden = mine || !queue.items.length;
    note.textContent = "Suite de la playlist jouée sur le Mac.";
    fill(box, queue.items.map((song, index) => swipeRow(
      [cover(song.id), el("div", "names", el("div", "", song.title), el("div", "", song.artist))],
      () => send({ type: "queue_jump", index }),
      mine ? [{ icon: "playnext", label: "Ensuite", color: "next", run: () => send({ type: "queue_top", index }) }] : [],
      mine ? [{ icon: "remove", label: "Retirer", color: "remove", run: () => send({ type: "queue_remove", index }) }] : [])),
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
  $("tabs").append(button);
}
function openTab(key) {
  tab = key;
  for (const button of $("tabs").children) button.classList.toggle("on", button.dataset.tab === key);
  views.splice(0).forEach(v => v.remove());
  drawQueue = null;
  push(tabs.find(t => t[0] === key)[3], false);
}

// Bouton retour d'Android (et « ‹ Retour »). Rend false s'il n'y a plus rien à fermer.
window.islandBack = () => {
  if ($("player").classList.contains("open")) { $("player").classList.remove("open"); return true; }
  if (views.length < 2) return false;
  const view = views.pop();
  if (tab === "queue") drawQueue = null;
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

function show(state) {
  media = state.media; receivedAt = Date.now();
  $("mini").hidden = !media;
  if (!media) { $("player").classList.remove("open"); return; }
  const playing = media.rate > 0;
  $("minititle").textContent = $("title").textContent = media.title;
  $("artist").textContent = media.artist;
  $("quality").textContent = [media.app.name, media.quality].filter(Boolean).join(" · ");
  $("art").classList.toggle("wide", !!media.wide);
  $("art").classList.toggle("paused", !playing);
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
  $("favorite").style.color = media.favorite ? "var(--accent)" : "";
  $("volumerow").hidden = !state.can.includes("volume");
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

for (const [id, name] of [["previous", "previous"], ["next", "next"], ["mininext", "next"], ["favorite", "star"],
                          ["shuffle", "shuffle"], ["repeat", "repeat"], ["queuebutton", "queue"]]) setIcon($(id), name);
setIcon($("toggle"), "play");
setIcon($("minitoggle"), "play");
for (const holder of document.querySelectorAll("[data-icon]")) holder.append(icon(holder.dataset.icon));

for (const id of ["toggle", "next", "previous", "shuffle", "repeat", "favorite"])
  $(id).onclick = () => { command(id); buzz(); };
$("minitoggle").onclick = event => { event.stopPropagation(); command("toggle"); buzz(); };
$("mininext").onclick = event => { event.stopPropagation(); command("next"); buzz(); };
$("mini").onclick = () => { $("player").classList.add("open"); tick(); };
$("close").onclick = () => $("player").classList.remove("open");
$("queuebutton").onclick = () => { $("player").classList.remove("open"); openTab("queue"); };

// Glisser le lecteur vers le bas le referme.
let pull = null;
$("artbox").addEventListener("pointerdown", e => pull = e.clientY);
$("artbox").addEventListener("pointermove", e => { if (pull !== null && e.clientY - pull > 80) { pull = null; $("player").classList.remove("open"); } });
$("artbox").style.touchAction = "none";

$("seek").oninput = () => {
  holdSeek = true; paint($("seek"), $("seek").value);
  $("now").textContent = clock((media?.duration || 0) * $("seek").value / 1000);
};
$("seek").onchange = () => {
  const position = (media?.duration || 0) * $("seek").value / 1000;
  command("seek", position);
  if (media) { media.position = position; receivedAt = Date.now(); }
  holdSeek = false;
};
let volumeTimer;
$("volume").oninput = () => {
  holdVolume = true; paint($("volume"), $("volume").value);
  if (!volumeTimer) volumeTimer = setTimeout(() => { volumeTimer = 0; command("volume", $("volume").value / 100); }, 150);
};
$("volume").onchange = () => { command("volume", $("volume").value / 100); setTimeout(() => holdVolume = false, 800); };

// --- Reconnexion : au retour sur la page, et si plus rien n'arrive. ---------
setInterval(() => {
  send({ type: "ping" });
  if (ws?.readyState === 1 && Date.now() - lastSeen > 30000) connect();
}, 15000);
document.addEventListener("visibilitychange", () => {
  if (!document.hidden && (ws?.readyState !== 1 || Date.now() - lastSeen > 8000)) { delay = 1000; connect(); }
});
connect();
