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
// Icônes dessinées pour Island, aux angles arrondis. [tracé, épaisseur du contour, plein]
const icons = {
  play: [["M8 5.600v12.800L18.600 12z", 2.800, true]],
  pause: [["M7.200 5.800h1.900v12.400H7.200zm7.700 0h1.900v12.400h-1.900z", 2.200, true]],
  next: [["M3.200 7.200v9.600l7.600-4.800zm9.600 0v9.600l7.600-4.800z", 2.200, true]],
  previous: [["M20.800 7.200v9.600L13.200 12zm-9.600 0v9.600L3.600 12z", 2.200, true]],
  shuffle: [["M3 17h2.400c1.500 0 2.600-.7 3.500-1.900l4.800-6.200C14.600 7.700 15.700 7 17.200 7H19M3 7h2.400c1.500 0 2.600.7 3.500 1.900l4.800 6.200c.9 1.200 2 1.900 3.500 1.900H19", 2.100],
            ["M18.400 5v4l2.800-2zm0 10v4l2.800-2z", 1.400, true]],
  repeat: [["M4 12v-.8C4 8.900 5.900 7 8.200 7H17M20 12v.8c0 2.3-1.900 4.200-4.200 4.200H7", 2.100],
           ["M16.800 5v4l2.800-2zM7.200 15v4l-2.800-2z", 1.400, true]],
  star: [["m12 4 2.400 4.900 5.400.8-3.900 3.8.9 5.4-4.800-2.5-4.800 2.5.9-5.400-3.9-3.800 5.4-.8z", 1.800, true]],
  starline: [["m12 4 2.400 4.9 5.400.8-3.9 3.8.9 5.4-4.8-2.500-4.800 2.500.9-5.400-3.900-3.800 5.400-.8z", 1.800]],
  quiet: [["M5 9.5v5h3l4.500 4V5.500L8 9.500z", 1.400, true]],
  loud: [["M4 9.500v5h3l4.500 4V5.500L7 9.500z", 1.400, true], ["M15.500 9a4.200 4.200 0 0 1 0 6M18 6.500a7.800 7.800 0 0 1 0 11", 1.800]],
  grip: [["M5 9h14M5 15h14", 1.800]],
  added: [["M4 7h16M4 12h8M4 17h8", 2.000], ["M17.500 12.500v7M14 16h7", 2.000]],
};
function icon(name) {
  const make = tag => document.createElementNS("http://www.w3.org/2000/svg", tag);
  const svg = make("svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  for (const [d, width, solid] of icons[name]) {
    const path = make("path");
    path.setAttribute("d", d);
    path.setAttribute("fill", solid ? "currentColor" : "none");
    path.setAttribute("stroke", "currentColor");
    path.setAttribute("stroke-width", width);
    path.setAttribute("stroke-linecap", "round");
    path.setAttribute("stroke-linejoin", "round");
    svg.append(path);
  }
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
  image.referrerPolicy = "no-referrer";
  let tries = 0;
  const load = () => image.src = path.startsWith("https://") ? path : `${path}?k=${encodeURIComponent(token)}`;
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
    case "search": if (message.q === query()) { found = message.items; drawFound(); } break;
    case "added":
      flash(message.ok ? `${message.title} : ajouté ${message.last ? "en dernier" : "en premier"}` : "Impossible d'ajouter ce titre");
      break;
    case "artwork": if (message.artworkId === artworkId) setArt(`data:${message.mime};base64,${message.data}`); break;
  }
}

// --- La suite ----------------------------------------------------------------
let queue = { items: [], current: "" }, dragging = null;
document.addEventListener("contextmenu", event => { if (!event.target.closest("input")) event.preventDefault(); });
// Tant qu'une ligne est soulevée, la page ne défile pas.
document.addEventListener("touchmove", event => { if (dragging) event.preventDefault(); }, { passive: false });

/** Repère d'un titre placé là à la main (ajouté ou déplacé). */
function mark() {
  const box = el("span", "mark");
  box.title = "Ajouté à la main";
  box.append(icon("added"));
  return box;
}

// Pochettes de la file : servies par le Mac, ou directement par Deezer.
const artPath = art => art.startsWith("https://") ? art : "/art/" + art;

function drawQueue() {
  const first = queue.items[0];
  $("nexttitle").textContent = first ? first.title : "Rien à suivre";
  $("nextartist").textContent = first ? first.artist : "";
  $("nextmark").replaceChildren(...(first?.manual ? [mark()] : []));
  const art = first?.art || "";
  if ($("nextart").dataset.art !== art) {
    $("nextart").dataset.art = art;
    $("nextart").replaceChildren();
    if (art) picture($("nextart"), artPath(art));
  }
  $("q").hidden = !queue.canAdd;
  if (!queue.canAdd && query()) clearSearch();
  if (dragging || sliding) return;          // on redessinera au lâcher
  $("empty").textContent = queue.items.length ? ""
    : media ? `Rien à suivre, ou ${queue.app || "cette app"} ne donne pas sa liste.` : "Rien en lecture.";
  $("rows").replaceChildren(...queue.items.map(song => {
    const cover = el("div", "cover"), names = el("div", "names"), row = el("div", "row");
    if (song.art) picture(cover, artPath(song.art));
    names.append(el("div", "", song.title), el("div", "", song.artist));
    row.append(cover, names);
    if (song.manual) row.append(mark());
    if (queue.canMove) {
      const grip = el("div", "grip");
      grip.append(icon("grip"));
      row.append(grip);
    }
    row.dataset.key = song.key;
    row.onclick = () => {
      if (dragging || closeChoice() || !queue.canPlay) return;
      buzz();
      preview(song, row.querySelector("img")?.src);
      send({ type: "queue_play", key: song.key });
    };
    if (choosing === song.key) offer(row);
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
    // Les repères des lignes telles qu'elles étaient : la file a pu changer pendant le geste.
    setTimeout(() => { dragging = null; done(d.rows.map(r => r.dataset.key), d.from, d.to); }, 60);
  };
  box.addEventListener("pointerup", drop);
  box.addEventListener("pointercancel", drop);
}
sortable($("rows"), (keys, from, to) => {
  if (from === to) return drawQueue();
  const [key] = keys.splice(from, 1);
  keys.splice(to, 0, key);
  // Affiché tout de suite, le Mac confirme ensuite.
  queue.items = keys.map(k => queue.items.find(song => song.key === k)).filter(Boolean)
    .map(song => song.key === key ? { ...song, manual: true } : song);
  drawQueue();
  send({ type: "queue_move", key, after: to === 0 ? queue.current : keys[to - 1] });
});

// --- Balayer vers la droite : « En premier » ou « En dernier ». ---------------
let choosing = null, sliding = null, found = [], typing;
const query = () => $("q").value.trim();

function offer(row) {
  row.querySelector(".choice")?.remove();
  const choice = el("div", "choice");
  for (const [label, last] of [["En premier", false], ["En dernier", true]]) {
    const button = el("button", "", label);
    button.onclick = event => { event.stopPropagation(); place(row.dataset.key, last); };
    choice.append(button);
  }
  row.append(choice);
}
function closeChoice() {
  if (!choosing) return false;
  choosing = null;
  document.querySelectorAll(".choice").forEach(c => c.remove());
  return true;
}
function place(key, last) {
  buzz();
  closeChoice();
  if (query()) return send({ type: "queue_add", key, last });
  // Déjà dans la file : on le déplace. « En dernier » : après les titres ajoutés à la main.
  let others = queue.items.filter(song => song.key !== key), block = 0;
  while (others[block]?.manual) block++;
  const to = last ? block : 0;
  const after = to === 0 ? queue.current : others[to - 1].key;
  const song = queue.items.find(s => s.key === key);
  if (!song) return;
  others.splice(to, 0, { ...song, manual: true });
  queue.items = others;
  drawQueue();
  send({ type: "queue_move", key, after });
}
let slid = false;
$("list").addEventListener("pointerdown", event => {
  slid = false;
  const row = event.target.closest(".row");
  if (row && !event.target.closest(".grip, button")) sliding = { row, x: event.clientX, y: event.clientY, move: 0 };
});
$("list").addEventListener("pointermove", event => {
  if (!sliding || dragging) return;
  const x = event.clientX - sliding.x, y = event.clientY - sliding.y;
  if (!slid && (x < 10 || Math.abs(y) > x)) return;
  if (!slid) { slid = true; sliding.row.setPointerCapture(event.pointerId); }
  sliding.move = Math.max(0, Math.min(120, x));
  sliding.row.style.transform = `translateX(${sliding.move}px)`;
});
function release() {
  if (!sliding) return;
  const { row, move } = sliding;
  sliding = null;
  row.style.transform = "";
  if (move < 60 || !(queue.canAdd || queue.canMove)) return;
  buzz();
  closeChoice();
  choosing = row.dataset.key;
  offer(row);
}
for (const end of ["pointerup", "pointercancel"]) $("list").addEventListener(end, release);
// Le clic qui suit un balayage ne doit rien lancer.
$("list").addEventListener("click", event => { if (slid) { slid = false; event.stopPropagation(); } }, true);

// --- Recherche ---------------------------------------------------------------
function drawFound() {
  const searching = !!query();
  $("listtitle").textContent = searching ? "Résultats" : "À suivre";
  $("rows").hidden = $("empty").hidden = searching;
  $("found").hidden = !searching;
  if (!searching) return;
  if (!found) return $("found").replaceChildren(el("p", "note", "Recherche…"));
  if (!found.length) return $("found").replaceChildren(el("p", "note", "Rien trouvé."));
  $("found").replaceChildren(...found.map(song => {
    const cover = el("div", "cover"), names = el("div", "names"), row = el("div", "row");
    if (song.art) picture(cover, song.art);
    names.append(el("div", "", song.title), el("div", "", song.artist));
    row.append(cover, names);
    if (song.liked) {
      const liked = el("span", "mark");
      liked.append(icon("star"));
      row.append(liked);
    }
    row.dataset.key = song.key;
    row.onclick = () => { if (!closeChoice()) { buzz(); choosing = song.key; offer(row); } };
    return row;
  }));
}
function clearSearch() {
  $("q").value = "";
  $("q").blur();
  closeChoice();
  drawFound();
}
$("q").oninput = () => {
  clearTimeout(typing);
  closeChoice();
  found = null;
  drawFound();
  $("list").scrollTop = 0;
  typing = setTimeout(() => query() && send({ type: "search", q: query() }), 350);
};
$("q").onkeydown = event => { if (event.key === "Enter") $("q").blur(); };
let fading;
function flash(text) {
  status(text);
  clearTimeout(fading);
  fading = setTimeout(() => status(""), 2500);
}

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
    if (e.target.closest("input")) return;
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
$("sheethead").addEventListener("click", e => { if (!e.target.closest("button, input") && !dragged) openSheet(false); });

// Bouton retour d'Android. Rend false s'il n'y a plus rien à fermer.
window.islandBack = () => {
  if (!$("sheet").classList.contains("open")) return false;
  if (query()) clearSearch(); else openSheet(false);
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

// Le titre demandé s'affiche tout de suite ; le Mac confirme ensuite.
let coming = null;
function preview(song, art) {
  coming = { title: song.title, artist: song.artist, at: Date.now() };
  $("title").textContent = $("minititle").textContent = song.title;
  $("artist").textContent = $("miniartist").textContent = song.artist;
  if (art) setArt(art);
  artworkId = null;
  queue.current = song.key;
  queue.items = queue.items.slice(queue.items.findIndex(s => s.key === song.key) + 1);
  drawQueue();
}

let lastState = null;
function show(state) {
  settle(state);
  if (media && state.media && media.title !== state.media.title) delete pending.position;
  lastState = state;
  media = state.media; receivedAt = Date.now();
  // Tant que le Mac annonce encore l'ancien titre, on garde celui demandé.
  const waiting = !!coming && !!media && !media.title.startsWith(coming.title) && Date.now() - coming.at < 4000;
  if (!waiting) coming = null;
  else media = { ...media, title: coming.title, artist: coming.artist, position: 0 };
  const playing = !!media && media.rate > 0;
  $("source").textContent = media ? media.app.name : "";
  $("others").replaceChildren(...(state.sources || []).map(source => {
    const button = el("button", "", source.name);
    button.onclick = () => { buzz(); send({ type: "source_play", bundle: source.bundle }); };
    return button;
  }));
  $("title").textContent = $("minititle").textContent = media ? media.title : "Rien en lecture";
  $("artist").textContent = $("miniartist").textContent = media ? media.artist : "";
  $("quality").textContent = { lossless: "Lossless", hires: "Hi-Res Lossless", atmos: "Dolby Atmos" }[media?.badge] || "";
  $("art").classList.toggle("wide", !!media?.wide);
  $("art").classList.toggle("paused", !playing);
  setIcon($("toggle"), playing ? "pause" : "play");
  setIcon($("minitoggle"), playing ? "pause" : "play");
  if (!waiting && media?.artworkId !== artworkId) {
    artworkId = media?.artworkId;
    // L'ancienne pochette reste jusqu'à l'arrivée de la nouvelle.
    if (!artworkId) {
      $("art").removeAttribute("src");
      $("miniart").replaceChildren();
    }
    if (artworkId) send({ type: "artwork_get", artworkId });
  }
  for (const id of ["shuffle", "repeat", "favorite"]) $(id).style.visibility = state.can.includes(id) ? "" : "hidden";
  $("shuffle").classList.toggle("on", !!media?.shuffle);
  $("repeat").classList.toggle("on", !!media?.repeat && media.repeat !== "off");
  $("repeat").classList.toggle("one", media?.repeat === "one");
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

