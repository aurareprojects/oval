"use strict";
// Télécommande Island. Protocole : voir PROTOCOL.md.
// Les textes venus du Mac sont toujours posés par textContent, jamais en HTML.

const $ = id => document.getElementById(id);
// Dans l'appli Android la page arrive en « http » par son relais local, qui chiffre lui-même.
const wsURL = `${location.protocol === "http:" ? "ws" : "wss"}://${location.hostname}:${Number(location.port) + 1}/`;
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
  heart: [["M19.963 8.49c-.125-.942-.582-1.73-1.32-2.282a3.553 3.553 0 0 0-2.85-.694c-.756.133-1.472.475-2.115.928A8.405 8.405 0 0 0 12 8.036a8.405 8.405 0 0 0-1.678-1.594c-.643-.453-1.36-.795-2.115-.928a3.553 3.553 0 0 0-2.85.694c-.738.551-1.195 1.34-1.32 2.282-.258 1.947.88 4.185 2.034 5.628a16.74 16.74 0 0 0 2.375 2.437 12.87 12.87 0 0 0 3.034 1.896c.161.071.348.095.52.095.172 0 .359-.024.52-.095a12.957 12.957 0 0 0 3.154-1.997 16.84 16.84 0 0 0 2.255-2.336c1.154-1.443 2.292-3.681 2.034-5.628Z", 1.800, true]],
  heartline: [["M19.963 8.49c-.125-.942-.582-1.73-1.32-2.282a3.553 3.553 0 0 0-2.85-.694c-.756.133-1.472.475-2.115.928A8.405 8.405 0 0 0 12 8.036a8.405 8.405 0 0 0-1.678-1.594c-.643-.453-1.36-.795-2.115-.928a3.553 3.553 0 0 0-2.85.694c-.738.551-1.195 1.34-1.32 2.282-.258 1.947.88 4.185 2.034 5.628a16.74 16.74 0 0 0 2.375 2.437 12.87 12.87 0 0 0 3.034 1.896c.161.071.348.095.52.095.172 0 .359-.024.52-.095a12.957 12.957 0 0 0 3.154-1.997 16.84 16.84 0 0 0 2.255-2.336c1.154-1.443 2.292-3.681 2.034-5.628Z", 1.900]],
  // Spotify : « + » dans un rond, puis rond plein avec la coche découpée dedans.
  save: [["M12 3.500a8.500 8.500 0 1 0 0 17a8.500 8.500 0 1 0 0-17z", 1.800], ["M12 8.200v7.600M8.200 12h7.600", 1.800]],
  saved: [["M12 2.500a9.500 9.500 0 1 0 0 19a9.500 9.500 0 1 0 0-19zM16.700 8.300l-6.200 6.200-3.200-3.200-1.500 1.500 4.700 4.700 7.700-7.700z", 0, true]],
  playnext: [["M4 13h9M4 18h9M4 8h6", 2.200], ["M17.500 18V7M14.500 10l3-3.5 3 3.500", 2.200]],
  playlast: [["M4 6h9M4 11h9M4 16h6", 2.200], ["M17.500 6v11M14.500 14l3 3.500 3-3.500", 2.200]],
  check: [["m5.500 12.500 4.200 4.200 8.800-9.400", 2.800]],
  cross: [["M7 7l10 10M17 7 7 17", 2.800]],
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
    // Appli Android : sans le Mac, les réglages restent là (ils s'enregistrent sur le téléphone).
    drawSettings();
    if (!window.OvalApp) status("Ordinateur injoignable, nouvel essai…");   // l'appli le dit dans les réglages, sans bandeau
    retry = setTimeout(connect, delay);
    delay = Math.min(delay * 2, 8000);
  };
}
/** Message en haut : titre, détail, et « ok » ou « fail » pour le signe. Vide : on le range. */
function status(title, detail = "", kind = "") {
  const box = $("status");
  box.classList.toggle("show", !!title);
  if (!title) return;                       // il garde son texte pendant qu'il remonte
  box.classList.toggle("ok", kind === "ok");
  box.classList.toggle("fail", kind === "fail");
  box.querySelector("b").textContent = title;
  box.querySelector("small").textContent = detail;
  box.querySelector("i").replaceChildren(...(kind ? [icon(kind === "ok" ? "check" : "cross")] : []));
}

function askPin(message) {
  document.body.classList.remove("app");
  $("settings").hidden = true;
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
      mac = { name: message.host?.name || "Ordinateur", version: message.version || "" };
      $("pair").hidden = true;
      status("");
      // Appli Android : l'îlot flottant fait le lecteur ; l'appli ne montre que les réglages.
      if (window.OvalApp) { document.body.classList.add("app"); $("player").hidden = true; $("sheet").hidden = true; openSettings(); }
      else { $("player").hidden = false; drawSettings(); }
      break;
    case "error":
      if (message.code !== "unauthorized" && message.code !== "bad_pin") break;
      token = null; pin = null; localStorage.removeItem("token");
      ws.onclose = null; ws.close();
      askPin(message.code === "bad_pin" ? "Code refusé. Rouvre la fenêtre sur l'ordinateur." : undefined);
      break;
    case "state": show(message); break;
    case "update": macAnswer = message.message; drawSettings(); break;
    case "prefs": prefs = message.values || null; drawPrefs(); break;
    case "queue": queue = message; preload(); drawQueue(); break;
    case "search": if (message.q === query()) { found = message.items; drawFound(); } break;
    case "added":
      flash(message.ok ? (message.last ? "Ajouté à la fin" : "Ajouté ensuite") : "Impossible d'ajouter", message.title, message.ok ? "ok" : "fail");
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
  // Les premiers titres, déjà visibles sous le lecteur.
  const shown = queue.items.slice(0, 4).map(song => {
    const cover = el("span", "cover");
    if (song.art) picture(cover, artPath(song.art));
    return el("span", "", cover, el("span", "names", el("span", "", song.title), el("span", "", song.artist)));
  });
  $("peeklist").replaceChildren(...(shown.length ? shown : [el("span", "nothing", "Rien de prévu")]));
  $("searchbar").hidden = $("peekfield").hidden = !queue.canAdd;
  if (!queue.canAdd && query()) clearSearch();
  if (dragging || sliding) return;          // on redessinera au lâcher
  $("empty").textContent = queue.items.length ? ""
    : media ? `Rien à suivre, ou ${queue.app || "cette app"} ne donne pas sa liste.` : "Rien en lecture.";
  $("rows").replaceChildren(...queue.items.map(song => {
    const cover = el("div", "cover"), names = el("div", "names"), row = el("div", "row");
    if (song.art) picture(cover, artPath(song.art));
    names.append(el("div", "", song.title), el("div", "", song.artist));
    const content = el("div", "content", cover, names);
    row.append(content);
    if (song.manual) content.append(mark());
    if (queue.canMove) {
      const grip = el("div", "grip");
      grip.append(icon("grip"));
      content.append(grip);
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

// --- Balayer vers la droite : deux boutons, « Ensuite » et « À la fin ». -------
let choosing = null, sliding = null, found = [], typing;
const query = () => $("q").value.trim();

function choices(row) {
  row.querySelector(".choice")?.remove();
  const choice = el("div", "choice");
  for (const [label, name, last] of [["Ensuite", "playnext", false], ["À la fin", "playlast", true]]) {
    const round = el("i", "");
    round.append(icon(name));
    const button = el("button", "", round, label);
    button.onclick = event => { event.stopPropagation(); place(row.dataset.key, last); };
    choice.append(button);
  }
  row.prepend(choice);
}
function offer(row) {
  if (!row.querySelector(".choice")) choices(row);
  row.classList.add("open");
}
function closeChoice() {
  if (!choosing) return false;
  choosing = null;
  for (const row of document.querySelectorAll(".row.open")) {
    row.classList.remove("open");
    setTimeout(() => { if (!row.classList.contains("open")) row.querySelector(".choice")?.remove(); }, 250);
  }
  return true;
}
let sent = { query: "", keys: new Set() };   // les résultats déjà ajoutés depuis cette recherche
function place(key, last) {
  buzz();
  closeChoice();
  if (query()) {
    // Une seule fois par recherche : un second toucher ne l'ajoute pas deux fois.
    if (sent.query !== query()) sent = { query: query(), keys: new Set() };
    if (sent.keys.has(key)) return;
    sent.keys.add(key);
    return send({ type: "queue_add", key, last });
  }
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
  if (!sliding || dragging || !(queue.canAdd || queue.canMove)) return;
  const x = event.clientX - sliding.x, y = event.clientY - sliding.y;
  if (!slid && (x < 10 || Math.abs(y) > x)) return;
  if (!slid) {
    slid = true;
    sliding.row.setPointerCapture(event.pointerId);
    if (choosing !== sliding.row.dataset.key) { closeChoice(); choices(sliding.row); }
    sliding.row.classList.add("sliding");
  }
  sliding.move = Math.max(0, Math.min(150, x));
  sliding.row.querySelector(".content").style.translate = sliding.move + "px";
});
function release() {
  if (!sliding) return;
  const { row, move } = sliding;
  sliding = null;
  row.classList.remove("sliding");
  row.querySelector(".content").style.translate = "";
  if (!slid) return;
  if (move < 60) { row.querySelector(".choice")?.remove(); return closeChoice(); }
  buzz();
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
    const content = el("div", "content", cover, names);
    row.append(content);
    if (song.liked) {
      const liked = el("span", "mark");
      liked.append(icon("star"));
      content.append(liked);
    }
    row.dataset.key = song.key;
    row.onclick = () => {
      if (closeChoice()) return;
      buzz();
      // Un résultat touché : sa radio (ou l'album). Le mettre à la suite : le glisser.
      if (queue.canLaunch) { send({ type: "queue_launch", key: song.key, kind: song.key.startsWith("album:") ? "album" : "mix" }); return clearSearch(); }
      choosing = song.key;
      offer(row);
    };
    return row;
  }));
}
function clearSearch() {
  $("q").value = "";
  $("q").blur();
  $("sheet").classList.remove("full");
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
// Pendant la recherche, la liste prend tout l'écran (le clavier en cache le bas).
$("q").onfocus = () => { openSheet(true); $("sheet").classList.add("full"); };
$("q").onblur = () => { if (!query()) $("sheet").classList.remove("full"); };
$("q").onkeydown = event => { if (event.key === "Enter") $("q").blur(); };
let fading;
function flash(...message) {
  status(...message);
  clearTimeout(fading);
  fading = setTimeout(() => status(""), 2500);
}

// --- La suite : le lecteur et la liste bougent ensemble, au doigt. ------------
// progress va de 0 (lecteur plein écran) à 1 (lecteur ramassé, liste ouverte).
let progress = 0, target = 0, frame = 0, layouts = null;
const isOpen = () => target === 1;
const parts = () => [$("artbox"), document.querySelector(".head"), document.querySelector(".progress"),
                     document.querySelector(".controls")];
const ghosts = () => [$("volumerow"), $("peek")];
const PINNED = ["position", "left", "top", "width", "height", "margin", "opacity", "pointerEvents"];
function unpin() {
  for (const element of [...parts(), ...ghosts()]) for (const key of PINNED) element.style[key] = "";
}
function fixAt(element, box) {
  Object.assign(element.style, { position: "fixed", margin: "0", left: box.x + "px", top: box.y + "px",
                                 width: box.width + "px", height: box.height + "px" });
}
/** Relève la place de chaque morceau dans les deux mises en page. */
function measure() {
  const player = $("player"), rect = e => e.getBoundingClientRect();
  unpin();
  player.style.setProperty("--k", 0);
  const full = [...parts(), ...ghosts()].map(rect);
  player.classList.add("split");
  player.style.setProperty("--k", 1);
  const small = parts().map(rect);
  player.classList.remove("split");
  layouts = { full, small, top: small[3].bottom + 10, peek: full[5] };
  // La feuille prend sa hauteur d'un coup : sans ça, à la première ouverture, elle y glissait
  // depuis sa hauteur par défaut et se décalait de la suite qui dépasse.
  const sheet = $("sheet");
  sheet.style.transition = "none";
  sheet.style.top = layouts.top + "px";
  sheet.offsetHeight;
  sheet.style.transition = "";
}
function place_(value) {
  progress = value;
  const sheet = $("sheet");
  $("player").style.setProperty("--k", value);
  if (!value) {
    unpin();
    sheet.style.visibility = sheet.style.transform = "";
    return;
  }
  const { full, small, top, peek } = layouts, mix = (a, b) => a + (b - a) * value;
  const boxes = full.slice(0, 4).map((a, i) => ({
    x: mix(a.x, small[i].x), y: mix(a.y, small[i].y),
    width: mix(a.width, small[i].width), height: mix(a.height, small[i].height),
  }));
  // La pochette est un carré qui rétrécit, assez vite pour ne jamais passer sous le titre.
  const whole = full[0], end = small[0], head = boxes[1];
  const side = Math.min(whole.width, whole.height);
  const x = mix(whole.x + (whole.width - side) / 2, end.x), y = mix(whole.y + (whole.height - side) / 2, end.y);
  const room = Math.max(head.x - x - 12, head.y - y - 10);
  const size = Math.max(end.width, Math.min(mix(side, end.width), room));
  boxes[0] = { x, y, width: size, height: size };
  parts().forEach((element, i) => fixAt(element, boxes[i]));
  ghosts().forEach((element, i) => {
    fixAt(element, full[4 + i]);
    element.style.opacity = Math.max(0, 1 - 2 * value);
    element.style.pointerEvents = "none";
  });
  sheet.style.top = top + "px";
  sheet.style.visibility = "visible";
  // La feuille part de là où son début dépasse, et suit le doigt jusqu'en haut.
  sheet.style.transform = `translateY(${(1 - value) * (peek.y - top)}px)`;
}
/** Avant de commencer à ouvrir : mesurer, et demander la liste fraîche. */
function prepare() {
  if (progress) return;
  measure();
  $("list").scrollTop = 0;
  send({ type: "queue_get" });
}
function openSheet(open) {
  if ($("player").hidden || (!open && !progress)) { target = 0; return; }
  if (open) prepare();
  else {
    $("sheet").classList.remove("full");
    closeChoice();
    if (query()) clearSearch(); else $("q").blur();
  }
  target = open ? 1 : 0;
  cancelAnimationFrame(frame);
  const from = progress, start = performance.now(), length = 140 + 220 * Math.abs(target - from);
  const step = now => {
    const t = Math.min(1, Math.max(0, (now - start) / length));
    place_(from + (target - from) * (1 - (1 - t) ** 3));
    if (t < 1) frame = requestAnimationFrame(step);
  };
  frame = requestAnimationFrame(step);
}
addEventListener("resize", () => { if (progress) { measure(); place_(progress); } });
$("peek").onclick = event => {
  openSheet(true);
  if (!event.target.closest(".field")) return;
  // Le clavier ne sort que si le champ est visible, et pendant le toucher : sans attendre l'animation.
  place_(progress || .001);
  $("q").focus({ preventScroll: true });
};
$("sheethead").addEventListener("click", e => { if (!e.target.closest(".field, button")) openSheet(false); });

// Balayer : vers le haut ou le bas n'importe où (la liste), de côté sur la pochette (le titre).
let gesture = null;
document.addEventListener("touchstart", e => {
  gesture = null;
  if ($("player").hidden || !$("settings").hidden || e.touches.length > 1 || e.target.closest("input[type=range], .grip")) return;
  const { clientX: x, clientY: y } = e.touches[0];
  gesture = { x, y, axis: null, from: progress, last: { x, y, time: e.timeStamp }, speed: { x: 0, y: 0 }, dx: 0,
              list: !!e.target.closest("#list"), cover: !!e.target.closest("#artbox") };
}, { passive: true });
document.addEventListener("touchmove", e => {
  const g = gesture;
  if (!g || dragging) return;
  const { clientX: x, clientY: y } = e.touches[0];
  const dx = x - g.x, dy = y - g.y, far = Math.hypot(dx, dy) > 10;
  if (!g.axis) {
    if (g.list) {
      // La liste défile toute seule ; on ne la prend que tirée vers le bas depuis son début.
      if (dy <= 0 || Math.abs(dx) > dy || $("list").scrollTop > 0) { if (far) gesture = null; return; }
      e.preventDefault();
    }
    if (!far) return;
    g.axis = Math.abs(dx) > Math.abs(dy) ? "x" : "y";
    if (g.axis === "y") {
      if (!progress && (dy > 0 || $("player").classList.contains("nolist"))) { gesture = null; return; }
      wheel.drag = null;
      $("sources").classList.remove("dragging");
      cancelAnimationFrame(frame);
      prepare();
      g.from = progress;
      $("sheet").classList.remove("full");
      if (g.from === 0 || dy > 0) $("q").blur();
    }
  }
  const time = Math.max(1, e.timeStamp - g.last.time);
  g.speed = { x: (x - g.last.x) / time, y: (y - g.last.y) / time };
  g.last = { x, y, time: e.timeStamp };
  if (g.axis === "y") {
    e.preventDefault();
    place_(Math.max(0, Math.min(1, g.from - dy / (layouts.peek.y - layouts.top))));
  } else if (g.cover && !progress && media) {
    e.preventDefault();
    g.dx = dx;
    drag(dx);
  }
}, { passive: false });
function lift() {
  const g = gesture;
  gesture = null;
  if (!g?.axis) return;
  if (g.axis === "y") return openSheet(Math.abs(g.speed.y) > .35 ? g.speed.y < 0 : progress > .5);
  if (!strip) return;
  if (Math.abs(g.dx) > 90 || Math.abs(g.speed.x) > .5 && Math.abs(g.dx) > 30) return skip(g.dx < 0 ? 1 : -1);
  slideTo(0);
}
for (const end of ["touchend", "touchcancel"]) document.addEventListener(end, lift);

// La pochette et le titre glissent ; ceux d'à côté, déjà chargés, arrivent avec eux.
let strip = null;
const around_ = () => ({ 1: queue.items[0], "-1": queue.previous });   // 1 : suivant, -1 : précédent
const artURL = art => !art ? "" : /^(https:|data:)/.test(art) ? art : `/art/${art}?k=${encodeURIComponent(token)}`;
function preload() {
  for (const song of Object.values(around_())) if (song?.art) new Image().src = artURL(song.art);
}
function makeStrip() {
  if (strip) return;
  const art = $("art").getBoundingClientRect(), names = document.querySelector(".head .names").getBoundingClientRect();
  const moving = [$("art"), document.querySelector(".head .names"), $("favorite")], ghosts_ = [];
  for (const [side, song] of Object.entries(around_())) {
    const shift = Number(side) * innerWidth;
    const image = el("img", "");
    image.alt = "";
    if (song?.art) image.src = artURL(song.art);
    Object.assign(image.style, { width: art.width + "px", height: art.height + "px" });
    const cover = el("div", "ghost", image);
    Object.assign(cover.style, { left: art.x + shift + "px", top: art.y + "px" });
    const text = el("div", "ghost text", el("div", "", song?.title || ""), el("div", "", song?.artist || ""));
    Object.assign(text.style, { left: names.x + shift + "px", top: names.y + "px", width: names.width + "px" });
    ghosts_.push(cover, text);
  }
  document.body.append(...ghosts_);
  strip = { moving: [...moving, ...ghosts_], ghosts: ghosts_, x: 0 };
}
function drag(x) {
  makeStrip();
  strip.x = x;
  for (const e of strip.moving) e.style.translate = x + "px";
}
/** Glisse jusqu'à `to`, puis range tout (et fait `then`). */
function slideTo(to, then) {
  if (!strip) return;
  const running = strip;
  strip = null;
  const moves = running.moving.map(e => e.animate([{ translate: running.x + "px" }, { translate: to + "px" }],
    { duration: 260, easing: "cubic-bezier(.3,.9,.3,1)", fill: "forwards" }));
  moves[0].onfinish = () => {
    then?.();
    moves.forEach(m => m.cancel());
    running.moving.forEach(e => e.style.translate = "");
    running.ghosts.forEach(e => e.remove());
  };
}
function skip(side) {
  const song = around_()[side];
  if (!strip) drag(0);
  const left = media && { title: media.title, artist: media.artist, art: $("art").src };
  press(side > 0 ? "next" : "back");
  slideTo(-side * innerWidth, () => {
    if (!song) return;
    // Le voisin prend la place tout de suite ; le Mac confirme ensuite.
    coming = { title: song.title, artist: song.artist, at: Date.now() };
    $("title").textContent = song.title;
    $("artist").textContent = song.artist;
    if (song.art) setArt(artURL(song.art));
    artworkId = null;
    // Les voisins changent aussi, sans attendre la liste du Mac.
    if (side > 0) { queue.previous = left; queue.items = queue.items.slice(1); }
    else { queue.items = [left, ...queue.items].filter(Boolean); queue.previous = null; }
  });
}

// --- La couleur de la pochette : dégradé du fond et lueurs. ------------------
function tint() {
  try {
    const canvas = document.createElement("canvas"), context = canvas.getContext("2d");
    canvas.width = canvas.height = 20;
    context.drawImage($("art"), 0, 0, 20, 20);
    const data = context.getImageData(0, 0, 20, 20).data;
    let r = 0, g = 0, b = 0, total = 0;
    for (let i = 0; i < data.length; i += 4) {
      // Les couleurs vives comptent plus que le gris, le noir et le blanc.
      const max = Math.max(data[i], data[i + 1], data[i + 2]), min = Math.min(data[i], data[i + 1], data[i + 2]);
      const weight = (max - min) ** 2 / 255 + 1;
      r += data[i] * weight; g += data[i + 1] * weight; b += data[i + 2] * weight; total += weight;
    }
    r /= total * 255; g /= total * 255; b /= total * 255;
    const max = Math.max(r, g, b), min = Math.min(r, g, b), span = max - min;
    const hue = !span ? 0 : 60 * (max === r ? (g - b) / span % 6 : max === g ? (b - r) / span + 2 : (r - g) / span + 4);
    const saturation = Math.min(75, 100 * (span ? span / (1 - Math.abs(max + min - 1)) : 0));
    const color = (s, l) => `hsl(${Math.round((hue + 360) % 360)} ${Math.round(s)}% ${l}%)`;
    const root = document.documentElement.style;
    root.setProperty("--top", color(saturation, 11));
    root.setProperty("--mid", color(saturation * .85, 4));
    root.setProperty("--glow", color(saturation, 60));
    root.setProperty("--sheet", color(saturation * .25, 4.5));
    document.querySelector("meta[name=theme-color]").content = color(saturation, 11);
  } catch { /* image d'un autre site : on garde les couleurs d'avant */ }
}
$("art").onload = tint;

// --- Les sources, en sélecteur qu'on fait glisser. ---------------------------
const STEP = 60;                       // écart entre deux icônes
const wheel = { list: [], key: "", pos: 0, current: "", wanted: null, drag: null, timer: 0 };
const loops = () => wheel.list.length > 2;            // à deux, pas de boucle : rien ne saute
const around = (value, n) => ((value % n) + n) % n;
function offset(i) {
  const n = wheel.list.length, d = i - wheel.pos;
  return loops() ? around(d + n / 2, n) - n / 2 : d;
}
function layout() {
  const n = wheel.list.length;
  [...$("sources").children].forEach((button, i) => {
    const d = offset(i), far = Math.min(Math.abs(d), 1);
    let opacity = Math.max(0, Math.abs(d) <= 1 ? 1 - .5 * far : .5 - .35 * (Math.abs(d) - 1));
    if (loops()) opacity *= Math.min(1, Math.max(0, (n / 2 - Math.abs(d)) * 2));   // s'efface avant de passer de l'autre côté
    button.classList.toggle("jumped", Math.abs(d - (button.d ?? d)) > 1.5);
    button.d = d;
    button.style.translate = `${d * STEP}px`;
    button.style.opacity = opacity;
    button.firstChild.style.scale = 1 - .36 * far;
    button.firstChild.style.filter = `grayscale(${far})`;
    button.lastChild.style.opacity = Math.max(0, 1 - 2.5 * Math.abs(d));
  });
}
function drawSources(state) {
  const names = new Map((state.sources || []).map(s => [s.bundle, s.name]));
  const app = state.media?.app;
  if (app?.bundle) names.set(app.bundle, app.name);
  const list = [...names].map(([bundle, name]) => ({ bundle, name })).sort((a, b) => a.bundle < b.bundle ? -1 : 1);
  wheel.current = app?.bundle || "";
  if (wheel.wanted && (wheel.wanted.bundle === wheel.current || Date.now() - wheel.wanted.at > 4000)) wheel.wanted = null;
  const key = list.map(s => s.bundle).join();
  if (key !== wheel.key) {
    wheel.key = key;
    wheel.list = list;
    wheel.drag = null;
    $("sources").replaceChildren(...list.map(source => {
      const image = el("img", "");
      image.alt = "";
      image.src = `/appicon/${source.bundle}?k=${encodeURIComponent(token)}`;
      return el("button", "", image, el("span", "", source.name));
    }));
  }
  if (wheel.drag || wheel.timer) return;
  const at = wheel.list.findIndex(s => s.bundle === (wheel.wanted?.bundle || wheel.current));
  if (at >= 0 && offset(at) !== 0) wheel.pos = at;
  layout();
}
/** La roue est arrêtée sur une source : on la lance. */
function settleWheel(pos) {
  const n = wheel.list.length;
  wheel.pos = loops() ? pos : Math.max(0, Math.min(n - 1, pos));
  layout();
  clearTimeout(wheel.timer);
  wheel.timer = setTimeout(() => {
    wheel.timer = 0;
    const source = wheel.list[around(Math.round(wheel.pos), n)];
    if (!source || source.bundle === wheel.current) return;
    buzz();
    wheel.wanted = { bundle: source.bundle, at: Date.now() };
    send({ type: "source_play", bundle: source.bundle });
  }, 450);
}
$("sources").addEventListener("pointerdown", e => {
  if (wheel.list.length < 2) return;
  clearTimeout(wheel.timer); wheel.timer = 0;
  const button = e.target.closest("button");
  wheel.drag = { x: e.clientX, pos: wheel.pos, moved: false, hit: [...$("sources").children].indexOf(button), last: Math.round(wheel.pos) };
  $("sources").setPointerCapture(e.pointerId);
});
$("sources").addEventListener("pointermove", e => {
  const drag = wheel.drag;
  if (!drag) return;
  const move = e.clientX - drag.x;
  if (!drag.moved && Math.abs(move) < 8) return;
  drag.moved = true;
  $("sources").classList.add("dragging");
  const pos = drag.pos - move / STEP;
  wheel.pos = loops() ? pos : Math.max(0, Math.min(wheel.list.length - 1, pos));
  if (Math.round(wheel.pos) !== drag.last) { drag.last = Math.round(wheel.pos); buzz(); }
  layout();
});
function dropWheel() {
  const drag = wheel.drag;
  if (!drag) return;
  wheel.drag = null;
  $("sources").classList.remove("dragging");
  if (!drag.moved && drag.hit >= 0) return settleWheel(Math.round(wheel.pos + offset(drag.hit)));
  settleWheel(Math.round(wheel.pos));
}
for (const end of ["pointerup", "pointercancel"]) $("sources").addEventListener(end, dropWheel);

// Bouton retour d'Android. Rend false s'il n'y a plus rien à fermer.
window.islandBack = () => {
  if (!$("settings").hidden && !document.body.classList.contains("app")) { $("settings").hidden = true; return true; }
  if (!isOpen()) return false;
  if (query()) clearSearch(); else openSheet(false);
  return true;
};

// --- Réglages ----------------------------------------------------------------
let mac = { name: "Ordinateur", version: "" }, macAnswer = "", latestApp = 0, forgetting = 0;
/** Ce que l'appli Android sait dire d'elle-même (rien : navigateur, ou ancienne appli). */
const appInfo = () => window.OvalApp ? JSON.parse(OvalApp.info()) : null;

function drawSettings() {
  if ($("settings").hidden) return;
  const online = ws?.readyState === 1, app = appInfo();
  $("macName").textContent = mac.name;
  $("macVersion").textContent = mac.version ? "Version " + mac.version : "";
  $("online").textContent = online ? "● En ligne" : "Hors ligne";
  $("online").className = online ? "ok" : "";
  $("macState").textContent = macAnswer || mac.version;
  for (const element of document.querySelectorAll("#settings [data-app]")) element.hidden = !app;
  if (!app) return;
  {
    const maker = app.maker || "";
    const samsung = maker.includes("samsung");
    $("sysLock").hidden = !samsung;
    $("replaceBox").hidden = $("replaceHint").hidden = !samsung;
    $("replaceState").textContent = app.replace ? "Activé" : "Désactivé";
    $("replaceRow").onclick = () => OvalApp.toggleReplace();
    $("sysHint").textContent = samsung
      ? "Pour couper aussi Now brief ou le Now Bar entier, ouvre « Écran de verrouillage »."
      : /xiaomi|redmi|poco|oppo|oneplus|realme|vivo|honor|huawei/.test(maker)
        ? "Ton téléphone peut afficher son propre îlot ou ses notifications en direct. Dans les réglages des notifications, désactive celui du lecteur multimédia pour ne garder que celui de Mirror."
        : "Si ton téléphone affiche son propre lecteur ou îlot, désactive-le dans les réglages des notifications pour ne garder que celui de Mirror.";
  }
  $("appNote").textContent = app.updateNote || "";      // les notes de diagnostic ne s'affichent que sous « Voir ce que permet l'app qui joue »
  $("appState").textContent = latestApp > app.build ? "Installer la nouvelle version" : latestApp ? "À jour · " + app.build : "";
  for (const axis of ["X", "Y", "W", "H"]) $("nudge" + axis).textContent = String(app["nudge" + axis] ?? 0);
  $("accessState").textContent = app.access ? "Activé ›" : "À activer ›";
  for (const element of document.querySelectorAll("#settings [data-full]")) element.hidden = !app.full;
  $("notifIslandState").textContent = app.notifIsland ? "Activé" : "Désactivé";
  $("liveState").textContent = app.live ? "Activé" : "Désactivé";
  $("mediaState").textContent = app.media ? "Activé" : "Désactivé";
  $("filesState").textContent = app.files ? "Activé" : "Désactivé";
  $("spotifyLosslessState").textContent = app.spotifyLossless ? "Activé" : "Désactivé";
  $("spotifyState").textContent = app.spotify ? "Relié ›" : app.spotifyFailure || "Non relié ›";
  $("notifTest").onclick = () => OvalApp.testNotif();
  // Une fonction expérimentale : on l'allume, et seulement alors Android demande l'accès aux notifications.
  const experiment = (id, key, setter, stateId) => {
    $(id).onclick = () => {
      const on = !appInfo()[key];
      OvalApp[setter](on);
      if (on && !appInfo().listener) OvalApp.openListenerSettings();
      $(stateId).textContent = on ? "Activé" : "Désactivé";
    };
  };
  experiment("notifIslandRow", "notifIsland", "setNotifIsland", "notifIslandState");
  experiment("liveRow", "live", "setLive", "liveState");
  experiment("mediaRow", "media", "setMedia", "mediaState");
  $("spotifyLosslessRow").onclick = () => {
    const on = !appInfo().spotifyLossless;
    OvalApp.setSpotifyLossless(on);
    $("spotifyLosslessState").textContent = on ? "Activé" : "Désactivé";
  };
  $("spotifyRow").onclick = () => {
    if (appInfo().spotify) { OvalApp.disconnectSpotify(); $("spotifyState").textContent = "Non relié ›"; }
    else { OvalApp.connectSpotify(); $("spotifyState").textContent = "Connexion dans le navigateur…"; }
  };
  $("filesRow").onclick = () => {      // pas d'accès aux notifications à demander : seulement l'entrée du menu Partager
    const on = !appInfo().files;
    OvalApp.setFiles(on);
    $("filesState").textContent = on ? "Activé" : "Désactivé";
  };
  $("overlayState").textContent = app.overlay ? "Autorisé ›" : "Refusé ›";
  $("listenerState").textContent = app.listener ? "Autorisé ›" : "Refusé ›";
  $("notifState").textContent = app.notifications ? "Autorisées ›" : "Refusées ›";
  $("networkRow").hidden = app.localNetwork === null;
  $("networkState").textContent = app.localNetwork ? "Autorisé ›" : "Refusé ›";
}
async function latest() {
  try { latestApp = Number(await (await fetch("/android.version", { cache: "no-store" })).text()) || 0; } catch { latestApp = 0; }
  drawSettings();
}
$("gear").onclick = openSettings;
// Les onglets, les réglages de l'ordinateur et la pilule en direct.
function showTab(name) {
  for (const page of document.querySelectorAll("#settings [data-page]")) page.hidden = page.dataset.page !== name;
  for (const tab of document.querySelectorAll("#tabs button")) tab.classList.toggle("on", tab.dataset.tab === name);
}
for (const tab of document.querySelectorAll("#tabs button")) tab.onclick = () => {
  buzz();
  showTab(tab.dataset.tab);
  tab.scrollIntoView({ inline: "center", block: "nearest", behavior: "smooth" });
};
showTab("general");

let prefs = null;
/** Les réglages qui n'ont de sens que si un autre est allumé (comme sur le Mac : ils n'y apparaissent qu'alors). */
const NEEDS = { calendarSound: "calendar", hourlyChime: "calendar", calendarColor: "calendar" };
function drawPrefs() {
  for (const row of document.querySelectorAll("#settings .pref")) {
    row.disabled = !prefs || ws?.readyState !== 1;
    row.classList.toggle("on", !!prefs?.[row.dataset.pref]);
    const needs = NEEDS[row.dataset.pref];
    if (needs) row.hidden = !prefs?.[needs];
  }
}
for (const row of document.querySelectorAll("#settings .pref")) row.onclick = () => {
  if (!prefs) return;
  buzz();
  const key = row.dataset.pref;
  prefs[key] = !prefs[key];
  send({ type: "prefs_set", key, value: prefs[key] });
  drawPrefs();
};

let liveShown = null;
function drawLive() {
  if ($("settings").hidden || document.hidden) return;
  let now = null;
  if (window.OvalApp?.now) { try { now = JSON.parse(OvalApp.now()); } catch {} }
  else if (media?.title) now = { playing: media.rate > 0, art: $("art").getAttribute("src") || "", wide: $("art").naturalWidth > $("art").naturalHeight * 1.3 };
  if (!prefs && ws?.readyState === 1) send({ type: "prefs_get" });
  drawPrefs();
  const key = JSON.stringify(now);
  if (key === liveShown) return;
  liveShown = key;
  if (now?.playing && !$("live").classList.contains("playing"))      // calées sur l'heure, comme la vraie pilule
    [.32, .53, .39, .6, .46].forEach((d, i) => $("liveBars").children[i].style.animationDelay = -((Date.now() / 1000) % (2 * d)) + "s");
  // Play ou pause : les barres partent de la hauteur qu'on voit (même fondu que sur le Mac et dans l'îlot, `barsFade`).
  const bars = [...$("liveBars").children], changed = !!now?.playing !== $("live").classList.contains("playing");
  const seen = changed && bars.map(bar => getComputedStyle(bar).transform);
  $("live").classList.toggle("playing", !!now?.playing);
  $("live").classList.toggle("idle", !now);
  if (changed) bars.forEach((bar, i) => bar.animate([{ transform: seen[i], offset: 0 }], { duration: 280, easing: "ease-in-out" }));
  $("live").classList.toggle("wide", !!now?.wide);
  $("live").classList.toggle("still", now?.wave === false);
  const colors = now?.colors?.length ? now.colors : ["#8b5cf6"];
  const mix = (a, b, f) => "#" + [1, 3, 5].map(i => Math.round(parseInt(a.substr(i, 2), 16) * (1 - f) + parseInt(b.substr(i, 2), 16) * f).toString(16).padStart(2, "0")).join("");
  [...$("liveBars").children].forEach((bar, i) => bar.style.background = mix(colors[0], colors[colors.length - 1], i / 4));
  if (now?.art) $("liveArt").src = now.art; else $("liveArt").removeAttribute("src");
}
setInterval(() => { if (!document.hidden) drawLive(); }, 1000);      // page cachée : rien à dessiner (batterie)

// Dans l'appli Android : la pilule descend de la caméra se poser sous le logo. Il n'y en a jamais qu'une à l'écran : la vraie
// s'efface à l'instant où celle-ci part de sa place, et revient quand celle-ci y est remontée.
// L'en-tête des réglages est figé : sa place (#liveSlot) est toujours à l'écran tant que les réglages sont ouverts.
let docked = false, slotSeen = true, away = false, calibratingUntil = 0;
function pillPath() {
  let spot = null;
  try { spot = JSON.parse(OvalApp.pillSpot()); } catch {}
  if (!spot) return null;
  const r = $("liveSlot").getBoundingClientRect(), w = $("live").offsetWidth, h = $("live").offsetHeight;
  return { dx: spot.x - (r.left + r.width / 2), dy: spot.y - (r.top + h / 2), sx: spot.w / w, sy: spot.h / h };
}
function dockPill() {
  if (!window.OvalApp?.dock) return;
  const on = slotSeen && !away && !$("settings").hidden && !document.hidden && Date.now() > calibratingUntil;
  if (on === docked) return;
  docked = on;
  if (on) drawLive();                                   // la bonne pochette avant de descendre, pas celle d'avant
  const pill = $("live"), path = pillPath();
  pill.getAnimations().forEach(a => a.cancel());
  const up = path && `translate(${path.dx}px, ${path.dy}px) scale(${path.sx}, ${path.sy})`;
  if (on) {
    pill.style.opacity = "";
    if (path) pill.animate([
      { transform: up, easing: "cubic-bezier(.5,0,.75,.4)" },
      { transform: `translate(${path.dx * .3}px, ${path.dy * .42}px) scale(${path.sx * .88}, ${path.sy * 1.28})`, offset: .38, easing: "cubic-bezier(.2,.7,.3,1)" },
      { transform: "translate(0, 7px) scale(1.08, .9)", offset: .68, easing: "ease-in-out" },
      { transform: "translate(0, -2.5px) scale(.975, 1.04)", offset: .86, easing: "ease-in-out" },
      { transform: "none" },
    ], { duration: 900 });
    OvalApp.dock(true);
    return;
  }
  // La vraie revient d'abord, celle-ci s'efface juste après, au même endroit : sans ça il y avait un trou entre les deux.
  const done = () => {
    if (docked) return;
    OvalApp.dock(false);
    setTimeout(() => { if (docked) return; pill.style.opacity = "0"; pill.getAnimations().forEach(a => a.cancel()); }, 90);
  };
  if (!path || document.hidden) return done();
  const back = pill.animate([{ transform: "none" }, { transform: up }], { duration: 320, easing: "cubic-bezier(.4,0,.2,1)", fill: "forwards" });
  back.onfinish = done;
}
// Appelées par l'appli quand on la quitte et quand on y revient.
function mirrorLeft() { away = true; dockPill(); }
function mirrorBack() { away = false; dockPill(); }
if (window.OvalApp?.dock) {
  $("live").style.opacity = "0";
  document.addEventListener("visibilitychange", () => setTimeout(dockPill, 60));
  setInterval(() => { if (!document.hidden) dockPill(); }, 500);
}

// Le haut des réglages est figé : un dégradé apparaît à son bord dès que les pages ont défilé.
$("settings").addEventListener("scroll", () => $("settingsTop").classList.toggle("edge", $("settings").scrollTop > 2), { passive: true });

function openSettings() {
  openSheet(false);
  macAnswer = "";
  $("forget").firstElementChild.textContent = "Oublier cet ordinateur";
  forgetting = 0;
  $("settings").hidden = false;
  $("settings").scrollTop = 0;
  drawSettings();
  setTimeout(drawLive);
  if (window.OvalApp) latest();
}
$("closeSettings").onclick = () => $("settings").hidden = true;
$("checkUpdate").onclick = () => {
  buzz();
  macAnswer = ws?.readyState === 1 ? "Recherche…" : "Hors ligne";
  send({ type: "update_check" });
  drawSettings();
  if (window.OvalApp) latest();
};
$("appRow").onclick = () => { const app = appInfo(); if (app && latestApp > app.build) OvalApp.update(); };
// Autorisations d'Android (ouvrent chacune le bon écran de réglages).
// Un appui = un cran (1 dp) ; en maintenant, ça répète de plus en plus vite.
for (const button of document.querySelectorAll("[data-nudge]")) {
  let timer = 0;
  const step = () => { calibratingUntil = Date.now() + 6000; dockPill(); window.OvalApp?.nudge(button.dataset.nudge, Number(button.dataset.delta)); drawSettings(); };
  const stop = () => { clearTimeout(timer); timer = 0; };
  button.onpointerdown = e => {
    e.preventDefault();
    step();
    let wait = 380;
    const again = () => { step(); wait = Math.max(wait * 0.82, 60); timer = setTimeout(again, wait); };
    timer = setTimeout(again, wait);
  };
  for (const end of ["onpointerup", "onpointerleave", "onpointercancel"]) button[end] = stop;
}
// En deux touchers : un réglage fait au millimètre ne doit pas sauter sur un doigt qui glisse.
let resetArmed = 0;
$("nudgeReset").onclick = () => {
  const label = $("nudgeReset").querySelector("span");
  const say = text => { label.textContent = document.documentElement.lang === "en" || window.OvalApp?.language() === "en" ? { "Remettre par défaut": "Reset to default", "Toucher encore pour confirmer": "Tap again to confirm" }[text] : text; };
  const disarm = () => { clearTimeout(resetArmed); resetArmed = 0; label.style.color = ""; say("Remettre par défaut"); };
  if (!resetArmed) {
    say("Toucher encore pour confirmer");
    label.style.color = "#ff6961";
    resetArmed = setTimeout(disarm, 3500);
    return;
  }
  disarm();
  window.OvalApp?.nudge("reset", 0);
  drawSettings();
};
$("diagBtn").onclick = () => { $("diag").textContent = [window.OvalApp?.phoneDiag() || "", appInfo()?.crashNote ? "\n— Dernier incident —\n" + appInfo().crashNote : ""].join(""); };
$("sysNotif").onclick = () => window.OvalApp?.openSystemIsland("notifications");
$("sysLock").onclick = () => window.OvalApp?.openSystemIsland("lock");
// L'avertissement « Android a coupé l'îlot » : vu à l'ouverture, au retour dans l'app, puis toutes les 10 s.
function drawAccessWarn() { $("accessWarn").hidden = !appInfo()?.accessLost; }
$("accessFix").onclick = () => window.OvalApp?.openAccessSettings();
$("accessMute").onclick = () => { window.OvalApp?.muteAccessWarn(); drawAccessWarn(); };
setInterval(() => { if (!document.hidden) drawAccessWarn(); }, 10000);
drawAccessWarn();
document.addEventListener("visibilitychange", drawAccessWarn);
$("accessRow").onclick = () => window.OvalApp?.openAccessSettings();
$("overlayRow").onclick = () => window.OvalApp?.openOverlaySettings();
$("listenerRow").onclick = () => window.OvalApp?.openListenerSettings();
$("notifRow").onclick = $("networkRow").onclick = () => window.OvalApp?.openSettings();
// Au retour des réglages d'Android, les autorisations ont pu changer.
addEventListener("focus", drawSettings);
document.addEventListener("visibilitychange", drawSettings);
/** Deux touchers : le premier demande confirmation. */
$("forget").onclick = () => {
  buzz();
  if (Date.now() - forgetting > 4000) {
    forgetting = Date.now();
    $("forget").firstElementChild.textContent = "Toucher encore pour confirmer";
    return;
  }
  send({ type: "forget" });
  token = null; pin = null;
  localStorage.removeItem("token");
  clearTimeout(retry);
  // Le temps que la demande parte.
  setTimeout(() => {
    if (ws) { ws.onclose = null; ws.close(); }
    if (window.OvalApp) OvalApp.forget();
    else askPin();
  }, 600);
};

// --- Lecteur -----------------------------------------------------------------
let media = null, receivedAt = 0, holdSeek = false, holdVolume = false, artworkId = null;

function setArt(source) { $("art").src = source; }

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
  $("title").textContent = song.title;
  $("artist").textContent = song.artist;
  if (art) setArt(art);
  artworkId = null;
  queue.current = song.key;
  queue.items = queue.items.slice(queue.items.findIndex(s => s.key === song.key) + 1);
  drawQueue();
}

// Dans l'appli Android (une « WebView »), les boutons du téléphone règlent le son.
const inApp = /; wv\)/.test(navigator.userAgent);
document.documentElement.classList.toggle("app", inApp);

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
  drawSources(state);
  // Spotify ne donne pas la suite : pas de « À suivre », le lecteur se centre.
  const noList = media?.app.bundle === "com.spotify.client";
  $("player").classList.toggle("nolist", noList);
  if (noList && progress) openSheet(false);
  $("title").textContent = media ? media.title : "Rien en lecture";
  $("artist").textContent = media ? media.artist : "";
  $("quality").textContent = { lossless: "Lossless", hires: "Hi-Res Lossless", atmos: "Dolby Atmos" }[media?.badge] || "";
  $("art").classList.toggle("wide", !!media?.wide);
  $("art").classList.toggle("paused", !playing);
  setIcon($("toggle"), playing ? "pause" : "play");
  if (!waiting && media?.artworkId !== artworkId) {
    artworkId = media?.artworkId;
    // L'ancienne pochette reste jusqu'à l'arrivée de la nouvelle.
    if (!artworkId) {
      $("art").removeAttribute("src");
    }
    if (artworkId) send({ type: "artwork_get", artworkId });
  }
  for (const id of ["shuffle", "repeat", "favorite"]) $(id).style.visibility = state.can.includes(id) ? "" : "hidden";
  // Spotify : pendant que le like se lit, le bouton reste à sa place, grisé.
  const liking = !!media?.favoritePending;
  if (liking) $("favorite").style.visibility = "";
  $("favorite").style.opacity = liking ? .35 : "";
  $("shuffle").classList.toggle("on", !!media?.shuffle);
  $("repeat").classList.toggle("on", !!media?.repeat && media.repeat !== "off");
  $("repeat").classList.toggle("one", media?.repeat === "one");
  // Comme dans chaque app : étoile (Apple Music), cœur violet (Deezer), rond « + » ou coché (Spotify).
  const spotify = media?.app.bundle === "com.spotify.client";
  const heart = media?.app.bundle === "com.deezer.deezer-desktop";
  setIcon($("favorite"), spotify ? (media.favorite ? "saved" : "save") : (heart ? "heart" : "star") + (media?.favorite ? "" : "line"));
  $("favorite").classList.toggle("purple", heart && !!media?.favorite);
  $("favorite").classList.toggle("green", spotify && !!media?.favorite);
  $("volumerow").style.visibility = state.can.includes("volume") ? "" : "hidden";
  if (!holdVolume && state.volume != null) {
    paint($("volume"), Math.round(state.volume * 100));
  }
  tick();
}

function paint(slider, value) {
  slider.value = value;
  slider.parentElement.style.setProperty("--p", (100 * value / slider.max) + "%");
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
setInterval(() => { if (!document.hidden) tick(); }, 500);
// Le Mac ne surveille rien de lui-même : on demande tant que l'écran est allumé.
setInterval(() => { if (!document.hidden) send({ type: "volume_get" }); }, 4000);

for (const id of ["previous", "next", "shuffle", "repeat"]) setIcon($(id), id);
setIcon($("favorite"), "starline");
setIcon($("toggle"), "play");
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
for (const id of ["toggle", "previous", "shuffle", "repeat", "favorite"]) $(id).onclick = () => press(id);
$("next").onclick = () => { if (progress || !media) return press("next"); buzz(); skip(1); };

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
  if (document.hidden) return;      // page cachée : le service du téléphone garde son propre lien, la page se reconnecte au retour
  send({ type: "ping" });
  if (ws?.readyState === 1 && Date.now() - lastSeen > 30000) connect();
}, 15000);
document.addEventListener("visibilitychange", () => {
  if (!document.hidden) send({ type: "queue_get" });
  if (!document.hidden && (ws?.readyState !== 1 || Date.now() - lastSeen > 8000)) { delay = 1000; connect(); }
});
document.addEventListener("visibilitychange", () => { if (!document.hidden) { tick(); drawLive(); } });      // les minuteries dorment page cachée : on rattrape
// Appli Android : l'interface s'affiche tout de suite, avec ou sans le Mac ; la connexion se fait derrière.
if (window.OvalApp && token) { document.body.classList.add("app"); $("player").hidden = true; $("pair").hidden = true; openSettings(); }
connect();


// --- Langue : Automatique (celle du téléphone), Français ou English ----------------------------
// Les textes de la page sont écrits en français ; en anglais, chaque texte connu est remplacé (et remis si on revient au français).
const EN = {
  "Alertes": "Alerts",
  "Vidéos et sites (YouTube, navigateurs…)": "Videos and sites (YouTube, browsers…)",
  "Remplacer volume et luminosité du Mac": "Replace the Mac's volume and brightness",
  "Ce sont les réglages de ton ordinateur : ils changent là-bas aussi. macOS demande son autorisation sur l'ordinateur, à ce moment-là.": "These are your computer's settings: they change there too. macOS asks for its permission on the computer, at that moment.",
  "À activer ›": "Turn on ›", "Activé ›": "On ›", "Autorisé ›": "Allowed ›", "Autorisée ›": "Allowed ›", "Autorisées ›": "Allowed ›",
  "Refusé ›": "Denied ›", "Refusées ›": "Denied ›",
  "Expérimental": "Experimental",
  "Ces fonctions sont en test. Elles sont éteintes tant que tu ne les allumes pas, et Android ne te demande leur autorisation qu'ici, au moment de les allumer.": "These features are in testing. They stay off until you turn them on, and Android only asks for their permission here, when you do.",
  "Ce que lit Mirror sur le téléphone": "What Mirror reads on the phone",
  "Appel, minuteur, torche, trajet…": "Call, timer, flashlight, route…",
  "Vidéos, vocaux et autres apps": "Videos, voice messages and other apps",
  "Fichiers (Partager vers le Mac)": "Files (Share to the Mac)",
  "Allume aussi « Fichiers » sur le Mac (Réglages › Expérimental) : envoyer un fichier d'un appareil à l'autre, rien ne passe par internet.": "Also turn on “Files” on the Mac (Settings › Experimental): send a file from one device to the other; nothing goes through the internet.",
  "Demandent l'accès aux notifications d'Android : Mirror lit alors les notifications pour les montrer dans l'îlot. Rien n'est enregistré ni envoyé, hors ce qui part vers ton Mac.": "These need Android's notification access: Mirror then reads notifications to show them in the island. Nothing is recorded or sent, except what goes to your Mac.",
  "Îlot sur le téléphone": "Island on the phone",
  "Le service d'accessibilité sert uniquement à poser l'îlot au-dessus de la barre d'état et à prendre les touches de volume. Il ne lit pas ton écran.": "The accessibility service is only used to place the island above the status bar and to catch the volume keys. It does not read your screen.",
  "Pont avec le téléphone": "Phone bridge",
  "Passer la musique du téléphone au Mac": "Hand music from the phone to the Mac",
  "Android a coupé l'îlot de Mirror.": "Android turned off Mirror's island.",
  "Réactiver": "Turn back on",
  "Pour couper aussi Now brief ou le Now Bar entier, ouvre « Écran de verrouillage ».":
    "To also turn off Now brief or the whole Now Bar, open “Lock screen”.",
  "Ton téléphone peut afficher son propre îlot ou ses notifications en direct. Dans les réglages des notifications, désactive celui du lecteur multimédia pour ne garder que celui de Mirror.":
    "Your phone may show its own island or live notifications. In the notification settings, turn off the media player's to keep only Mirror's.",
  "Si ton téléphone affiche son propre lecteur ou îlot, désactive-le dans les réglages des notifications pour ne garder que celui de Mirror.":
    "If your phone shows its own player or island, turn it off in the notification settings to keep only Mirror's.",
  "Général": "General", "Lecture": "Playback", "Son": "Sound", "Calendrier": "Calendar", "Appareils": "Devices", "À propos": "About",
  "Musique sur l'ordinateur": "Music on the computer", "Ce sont les réglages de ton ordinateur : ils changent là-bas aussi.": "These are your computer's settings: they change there too.",
  "Une seule musique à la fois": "One music source at a time", "Reprendre la musique après une vidéo": "Resume music after a video", "Pause quand le micro s'ouvre": "Pause when the mic opens",
  "Sur ce téléphone": "On this phone", "Sur l'ordinateur": "On the computer", "Fermer la bannière de macOS": "Dismiss the macOS banner",
  "Calendrier de l'ordinateur": "Computer calendar", "Son avant un évènement": "Sound before an event", "Sonner à chaque heure": "Chime every hour", "Couleur de l'agenda dans l'alerte": "Calendar color in the alert",
  "Réglages": "Settings", "Connecté à": "Connected to", "Ordinateur": "Computer", "Oublier cet ordinateur": "Forget this computer",
  "Toucher encore pour confirmer": "Tap again to confirm", "Mises à jour": "Updates", "Rechercher une mise à jour": "Check for updates",
  "Appli Android": "Android app", "Mirror sur l'ordinateur": "Mirror on the computer", "Lecteur du téléphone": "Phone player",
  "Voir ce que permet l'app qui joue": "See what the playing app allows", "Diagnostic ›": "Diagnostics ›",
  "Remplacer l'affichage d'Android": "Replace Android's display",
  "Plus de doublon avec One UI pour la torche, le minuteur, le chrono, Maps et le lecteur. Mirror ouvre les Réglages quelques secondes pour le faire : ne touche pas l'écran. Désactive pour tout remettre comme avant (à faire avant de désinstaller Mirror).": "No more duplicates with One UI for the flashlight, timer, stopwatch, Maps and the player. Mirror opens Settings for a few seconds to do it: don't touch the screen. Turn it off to put everything back (do that before uninstalling Mirror).",
  "Îlot du système": "System island", "Notifications en direct": "Live notifications", "Écran de verrouillage": "Lock screen",
  "Ouvrir ›": "Open ›", "Position de l'îlot": "Island position", "Monter / descendre": "Up / down", "Gauche / droite": "Left / right",
  "Largeur de la pilule": "Pill width", "Hauteur de la pilule": "Pill height", "Toucher encore pour confirmer": "Tap again to confirm", "Remettre par défaut": "Reset to default", "Autorisations": "Permissions", "Notifications dans l'îlot": "Notifications in the island", "M'envoyer une notif test": "Send me a test notification", "Activé": "On", "Désactivé": "Off",
  "Îlot au-dessus de la barre d'état": "Island above the status bar", "Îlot par-dessus les applis": "Island over apps",
  "Lire ce que joue le téléphone": "Read what the phone plays", "Notifications": "Notifications", "Réseau local": "Local network",
  "Une pilule d'essai s'affiche en haut pendant que cet écran est ouvert : cale-la sur la caméra.": "A test pill shows at the top while this screen is open: line it up with the camera.",
  "Connexion…": "Connecting…", "Connecter": "Connect", "Code affiché sur l'ordinateur": "Code shown on the computer",
  "● En ligne": "● Online", "Hors ligne": "Offline", "Rien en lecture": "Nothing playing", "À suivre": "Up Next",
  "Chercher un titre ou un artiste": "Search for a song or an artist", "Ordinateur injoignable, nouvel essai…": "Computer unreachable, retrying…",
  "Sur le Mac : Préférences → Téléphone": "On the Mac: Preferences → Phone", "Langue": "Language",
};
// GEN:en (design/settings.json)
Object.assign(EN, {
  "Lecteur": "Player",
  "Lecture en cours": "Now playing",
  "Pas d'onde quand l'îlot est replié": "No waveform when the island is folded",
  "Cacher quand l'app source est devant": "Hide when the source app is in front",
  "Cacher les mentions des titres": "Hide title mentions",
  "Extension": "Extension",
  "Aperçu rapide au changement de titre": "Quick peek when the track changes",
  "Deezer": "Deezer",
  "Deezer : file d'attente et ajout": "Deezer: queue and add",
  "Musique": "Music",
  "Une seule musique à la fois": "One music source at a time",
  "Reprendre la musique après une vidéo": "Resume music after a video",
  "Pause quand le micro s'ouvre": "Pause when the mic opens",
  "Volume": "Volume",
  "Jauge de volume dans l'îlot": "Volume gauge in the island",
  "Luminosité": "Brightness",
  "Jauge de luminosité dans l'îlot": "Brightness gauge in the island",
  "Ce sont les réglages de ton ordinateur : ils changent là-bas aussi. Les notifications dans l'îlot s'allument dans Expérimental.": "These are your computer's settings: they change there too. Notifications in the island are turned on in Experimental.",
  "Batterie": "Battery",
  "Signaler le mode économie": "Flag Low Power Mode",
  "Prévenir quand la batterie est faible": "Warn when the battery is low",
  "Connectivité": "Connectivity",
  "Son à la connexion": "Sound on connection",
  "Autres sources": "Other sources",
  "Vidéos et sites (YouTube, navigateurs…)": "Videos and sites (YouTube, browsers…)",
  "Fichiers": "Files",
  "Envoyer et recevoir des fichiers": "Send and receive files",
  "Notifications": "Notifications",
  "Notifications dans l'îlot": "Notifications in the island",
  "Fermer la bannière de macOS": "Dismiss the macOS banner",
  "Calendrier": "Calendar",
  "Son avant un évènement": "Sound before an event",
  "Sonner à chaque heure": "Chime every hour",
  "Couleur de l'agenda dans l'alerte": "Calendar color in the alert",
  "Volume et luminosité": "Volume and brightness",
  "Remplacer volume et luminosité du Mac": "Replace the Mac's volume and brightness",
});
// /GEN
const LANGS = ["auto", "fr", "en"], LANG_NAMES = { auto: ["Automatique", "Automatic"], fr: ["Français", "Français"], en: ["English", "English"] };
const langChoice = () => window.OvalApp ? OvalApp.languageChoice() : (localStorage.getItem("lang") || "auto");
const langCode = () => window.OvalApp ? OvalApp.language() : (langChoice() === "auto" ? ((navigator.language || "fr").startsWith("fr") ? "fr" : "en") : langChoice());
const original = new WeakMap();      // le texte français d'origine de chaque nœud traduit
let translating = false;
// La ligne « Langue » montre la langue en vigueur (« Automatique · English » si c'est le réglage du système).
function drawLang() {
  const code = langCode() === "en" ? "en" : "fr", choice = langChoice();
  const names = { fr: "Français", en: "English" };
  const text = choice === "fr" || choice === "en" ? names[choice] : (code === "en" ? "Automatic · " : "Automatique · ") + names[code];
  if ($("langState").textContent !== text) $("langState").textContent = text;      // sinon chaque écriture relance la traduction, en boucle
}
function translatePage() {
  if (translating) return;
  translating = true;
  try { translateNodes(); } finally { translating = false; }
  drawLang();
}
function translateNodes() {
  const en = langCode() === "en";
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let node; (node = walker.nextNode());) {
    const fr = original.get(node) ?? node.nodeValue.trim();
    if (!fr) continue;
    const shown = en ? (EN[fr] ?? (fr.startsWith("Version ") ? fr : fr)) : fr;
    if (EN[fr]) { original.set(node, fr); node.nodeValue = node.nodeValue.replace(node.nodeValue.trim(), shown); }
  }
  for (const element of document.querySelectorAll("[placeholder],[aria-label]")) {
    for (const attribute of ["placeholder", "aria-label"]) {
      if (!element.hasAttribute(attribute)) continue;
      const key = attribute === "placeholder" ? "frPlaceholder" : "frLabel";      // pas de tiret : « dataset » le refuse
      element.dataset[key] ??= element.getAttribute(attribute);
      const fr = element.dataset[key];
      element.setAttribute(attribute, en ? (EN[fr] ?? fr) : fr);
    }
  }
  document.documentElement.lang = langCode();
}
let translateTimer;
new MutationObserver(() => { clearTimeout(translateTimer); translateTimer = setTimeout(translatePage, 30); })
  .observe(document.body, { childList: true, subtree: true, characterData: true });
// Un appui ouvre la liste (Système, Français, English) ; la langue actuelle est cochée ; le choix s'applique à l'instant.
// Après un changement de langue : l'îlot du téléphone, la page et tous ses textes se redessinent tout de suite.
function relabel() {
  window.OvalApp?.relabel?.();
  if (typeof drawSettings === "function") drawSettings();
  translatePage();
}
$("langRow").onclick = () => {
  const open = $("langList");
  if (open) return open.remove();
  const list = document.createElement("div");
  list.id = "langList";
  for (const choice of LANGS) {
    const button = document.createElement("button");
    button.className = "line";
    const label = document.createElement("span");
    label.textContent = choice === "auto" ? (langCode() === "en" ? "System" : "Système") : LANG_NAMES[choice][0];
    const mark = document.createElement("em");
    mark.textContent = langChoice() === choice ? "✓" : "";
    button.append(label, mark);
    button.onclick = () => {
      if (window.OvalApp) OvalApp.setLanguage(choice); else localStorage.setItem("lang", choice);
      list.remove();
      relabel();
    };
    list.append(button);
  }
  $("langRow").after(list);
};
translatePage();
