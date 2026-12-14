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
  quiet: "M4 9v6h4l5 5V4L8 9z", loud: "M3 9v6h4l5 5V4L7 9zm13.500 3A4.500 4.500 0 0 0 14 8v8a4.500 4.500 0 0 0 2.500-4zM14 3.200v2.100a7 7 0 0 1 0 13.400v2.100a9 9 0 0 0 0-17.600z",
  grip: "M4 8h16v1.800H4zm0 6h16v1.800H4z",
};
// Dessinées au trait (pas de remplissage).
const lines = { starline: "m12 3.500 2.600 5.300 5.800.8-4.200 4.100 1 5.800-5.200-2.700-5.200 2.700 1-5.800-4.200-4.100 5.800-.8z" };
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
const buzz = () => navigator.vibrate?.(8);
function picture(box, path) {
  const image = document.createElement("img");
  image.alt = "";
  image.loading = "lazy";
  let tries = 0;
  const load = () => image.src = `${path}?k=${encodeURIComponent(token)}`;
  // Le Mac peut mettre du temps à la trouver : de nouveaux essais.
  image.onerror = () => {
    image.remove();
    if (++tries < 6) setTimeout(() => { box.append(image); load(); }, tries * tries * 3000);
  };
  load();
  box.append(image);
}

// --- Liaison -----------------------------------------------------------------
let ws, delay = 1000, retry, lastSeen = 0, commandId = 0;
const send = message => ws?.readyState === 1 && ws.send(JSON.stringify({ v: 1, ...message }));
const command = (action, value) => send({ type: "command", id: ++commandId, action, value });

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
  $("player").hidden = true;
  openSheet(false);
  $("pair").hidden = false;
  status(message || "Sur le Mac : Préférences → Téléphone");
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
      $("player").hidden = false;
      status("");
      break;
    case "error":
      if (message.code !== "unauthorized" && message.code !== "bad_pin") break;
      token = null; pin = null; localStorage.removeItem("token");
      ws.onclose = null; ws.close();
      askPin(message.code === "bad_pin" ? "Code refusé. Rouvre la fenêtre sur l'ordinateur." : undefined);
      break;
    case "state": show(message); break;
    case "queue": queue = message; drawQueue(); break;
    case "artwork": if (message.artworkId === artworkId) setArt(`data:${message.mime};base64,${message.data}`); break;
  }
}

// --- La suite ----------------------------------------------------------------
let queue = { items: [], current: "" }, dragging = null;
document.addEventListener("contextmenu", event => { if (!event.target.closest("input")) event.preventDefault(); });
// Tant qu'une ligne est soulevée, la page ne défile pas.
document.addEventListener("touchmove", event => { if (dragging) event.preventDefault(); }, { passive: false });

function drawQueue() {
  $("nexttitle").textContent = queue.items[0] ? `${queue.items[0].title} · ${queue.items[0].artist}` : "";
  if (dragging) return;          // on redessinera au lâcher
  $("empty").textContent = queue.items.length ? ""
    : media ? `Rien à suivre, ou ${queue.app || "cette app"} ne donne pas sa liste.` : "Rien en lecture.";
  $("rows").replaceChildren(...queue.items.map(song => {
    const cover = el("div", "cover"), names = el("div", "names"), row = el("div", "row");
    if (song.art) picture(cover, "/art/" + song.art);
    names.append(el("div", "", song.title), el("div", "", song.artist));
    row.append(cover, names);
    if (queue.canMove) {
      const grip = el("div", "grip");
      grip.append(icon("grip"));
      row.append(grip);
    }
    row.dataset.key = song.key;
    row.onclick = () => { if (!dragging && queue.canPlay) { buzz(); send({ type: "queue_play", key: song.key }); } };
    return row;
  }));
}

/** Déplacer une ligne : tout de suite par la poignée, ou après un appui long. */
function sortable(box, done) {
  let timer, start;
  const cancel = () => { clearTimeout(timer); timer = 0; };
  const lift = (row, event) => {
    const rows = [...box.children], view = $("list");
    dragging = { row, rows, view, from: rows.indexOf(row), to: rows.indexOf(row), y: start.y,
                 scroll: view.scrollTop, height: row.offsetHeight };
    row.classList.add("lifted");
    rows.forEach(r => r !== row && r.classList.add("making-room"));
    row.setPointerCapture(event.pointerId);
    navigator.vibrate?.(20);
  };
  box.addEventListener("pointerdown", event => {
    const row = event.target.closest(".row");
    if (!row || !queue.canMove) return;
    start = { x: event.clientX, y: event.clientY };
    cancel();
    if (event.target.closest(".grip")) return lift(row, event);
    timer = setTimeout(() => lift(row, event), 320);
  });
  box.addEventListener("pointermove", event => {
    if (!dragging) {
      if (timer && Math.hypot(event.clientX - start.x, event.clientY - start.y) > 8) cancel();
      return;
    }
    const d = dragging;
    // Près d'un bord, la liste avance toute seule.
    if (event.clientY < d.view.getBoundingClientRect().top + 40) d.view.scrollTop -= 14;
    if (event.clientY > innerHeight - 70) d.view.scrollTop += 14;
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
    setTimeout(() => { dragging = null; done(d.from, d.to); }, 60);
  };
  box.addEventListener("pointerup", drop);
  box.addEventListener("pointercancel", drop);
}
sortable($("rows"), (from, to) => {
  if (from === to) return drawQueue();
  const items = [...queue.items];
  const [song] = items.splice(from, 1);
  items.splice(to, 0, song);
  queue.items = items;                 // affiché tout de suite, le Mac confirme ensuite
  drawQueue();
  send({ type: "queue_move", key: song.key, after: to === 0 ? queue.current : items[to - 1].key });
});

// --- La feuille : elle suit le doigt. ----------------------------------------
let dragged = false;
function openSheet(open) {
  const sheet = $("sheet");
  sheet.style.transform = sheet.style.transition = sheet.style.visibility = "";
  sheet.classList.toggle("open", open);
  if (open) { $("list").scrollTop = 0; send({ type: "queue_get" }); }
}
function draggable(handle, opening) {
  let start = null, last = 0, time = 0, speed = 0;
  handle.addEventListener("pointerdown", e => {
    start = last = e.clientY; time = e.timeStamp; speed = 0; dragged = false;
    if (!e.target.closest("button") || handle.id === "peek") handle.setPointerCapture(e.pointerId);
  });
  handle.addEventListener("pointermove", e => {
    if (start === null) return;
    const move = e.clientY - start;
    if (!dragged) {
      if (opening ? move > -10 : move < 10) return;
      dragged = true;
      handle.setPointerCapture(e.pointerId);
      $("sheet").style.transition = "none";
      $("sheet").style.visibility = "visible";
    }
    speed = (e.clientY - last) / Math.max(1, e.timeStamp - time);
    last = e.clientY; time = e.timeStamp;
    $("sheet").style.transform = `translateY(${Math.max(0, opening ? innerHeight + move : move)}px)`;
  });
  const end = () => {
    if (start === null) return;
    const move = last - start;
    start = null;
    if (!dragged) return;
    // Un geste vif ou long d'un quart d'écran suffit.
    const far = Math.abs(move) > innerHeight * .25 || Math.abs(speed) > .5;
    openSheet(opening ? far && move < 0 : !(far && move > 0));
  };
  handle.addEventListener("pointerup", end);
  handle.addEventListener("pointercancel", end);
}
draggable($("peek"), true);
draggable($("sheethead"), false);
$("peek").onclick = () => { if (!dragged) openSheet(true); dragged = false; };
// Balayer vers le haut n'importe où sur le lecteur (hors curseurs) ouvre aussi la suite.
let swipe = null;
$("player").addEventListener("pointerdown", e => swipe = e.target.closest("input, button") ? null : { y: e.clientY });
$("player").addEventListener("pointerup", e => { if (swipe && swipe.y - e.clientY > 60) openSheet(true); swipe = null; });
$("sheethead").addEventListener("click", e => { if (!e.target.closest("button") && !dragged) openSheet(false); });

// Bouton retour d'Android. Rend false s'il n'y a plus rien à fermer.
window.islandBack = () => {
  if (!$("sheet").classList.contains("open")) return false;
  openSheet(false);
  return true;
};

// --- Lecteur -----------------------------------------------------------------
let media = null, receivedAt = 0, holdSeek = false, holdVolume = false, artworkId = null;

function setArt(source) {
  $("art").src = source;
  $("miniart").replaceChildren(Object.assign(document.createElement("img"), { src: source, alt: "" }));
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
  const playing = !!media && media.rate > 0;
  $("source").textContent = media ? media.app.name : "";
  $("title").textContent = $("minititle").textContent = media ? media.title : "Rien en lecture";
  $("artist").textContent = $("miniartist").textContent = media ? media.artist : "";
  $("quality").textContent = { lossless: "Lossless", hires: "Hi-Res Lossless", atmos: "Dolby Atmos" }[media?.badge] || "";
  $("art").classList.toggle("wide", !!media?.wide);
  $("art").classList.toggle("paused", !playing);
  setIcon($("toggle"), playing ? "pause" : "play");
  setIcon($("minitoggle"), playing ? "pause" : "play");
  if (media?.artworkId !== artworkId) {
    artworkId = media?.artworkId;
    $("art").removeAttribute("src");
    $("miniart").replaceChildren();
    if (artworkId) send({ type: "artwork_get", artworkId });
  }
  for (const id of ["shuffle", "repeat", "favorite"]) $(id).style.visibility = state.can.includes(id) ? "" : "hidden";
  $("shuffle").classList.toggle("on", !!media?.shuffle);
  $("repeat").classList.toggle("on", !!media?.repeat && media.repeat !== "off");
  setIcon($("favorite"), media?.favorite ? "star" : "starline");
  $("volumerow").style.visibility = state.can.includes("volume") ? "" : "hidden";
  if (!holdVolume && state.volume != null) paint($("volume"), Math.round(state.volume * 100));
  tick();
}

function paint(slider, value) {
  slider.value = value;
  slider.style.setProperty("--p", (100 * value / slider.max) + "%");
}
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;
function tick() {
  if (holdSeek) return;
  const total = media?.duration || 0;
  const now = media ? Math.min(total || Infinity, media.position + media.rate * (Date.now() - receivedAt) / 1000) : 0;
  $("now").textContent = clock(now);
  $("left").textContent = total ? "-" + clock(total - now) : media ? "direct" : "0:00";
  paint($("seek"), total ? Math.round(1000 * now / total) : 0);
}
setInterval(tick, 500);
// Le Mac ne surveille rien de lui-même : on demande tant que l'écran est allumé.
setInterval(() => { if (!document.hidden) send({ type: "volume_get" }); }, 4000);

for (const id of ["previous", "next", "shuffle", "repeat"]) setIcon($(id), id);
setIcon($("mininext"), "next");
setIcon($("favorite"), "starline");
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
  }
  command(id);
}
for (const id of ["toggle", "next", "previous", "shuffle", "repeat", "favorite"]) $(id).onclick = () => press(id);
$("minitoggle").onclick = () => press("toggle");
$("mininext").onclick = () => press("next");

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
  if (!document.hidden) send({ type: "queue_get" });
  if (!document.hidden && (ws?.readyState !== 1 || Date.now() - lastSeen > 8000)) { delay = 1000; connect(); }
});
connect();

