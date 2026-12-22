// Posé par Island dans la page de Deezer : lit et range sa file, ajoute un titre,
// et garde les titres ajoutés à la main quand une autre liste est lancée.
(() => {
  if (window.__island) return "déjà là";
  const player = window.dzPlayer;
  if (!player) return "pas encore";
  // Gardés sur la fenêtre : reposer le script ne les enveloppe pas deux fois.
  const mine = window.__islandMine ||= new Set();   // titres ajoutés ou déplacés à la main
  const id = track => String(track.SNG_ID);
  const list = () => player.getTrackList() || [];
  const at = () => player.getTrackListIndex() || 0;
  // Arrivé en lecture, un titre ajouté à la main ne l'est plus : sinon il revenait dans la file des jours après.
  const played = () => { const track = list()[at()]; if (track) mine.delete(id(track)); };
  if (!window.__islandWatch) window.__islandWatch = setInterval(() => window.__islandPlayed?.(), 2000);
  window.__islandPlayed = played;

  const original = window.__islandOriginal ||= { set: player.setTrackList, next: player.addNextTracks, end: player.enqueueTracks };
  // « Lire ensuite » et « Ajouter à la file », d'où qu'ils viennent, comptent comme à la main.
  player.addNextTracks = function (data, context) {
    (data || []).forEach(t => mine.add(id(t)));
    return original.next.call(this, data, context);
  };
  player.enqueueTracks = function (data, context) {
    if ((data || []).length === 1) mine.add(id(data[0]));   // les radios ajoutent par paquets
    return original.end.call(this, data, context);
  };
  // Une nouvelle liste remplace la file : ce qui attendait encore est remis juste après.
  player.setTrackList = function (request, append, next) {
    played();
    // Seulement le bloc ajouté à la main, juste après le titre en cours.
    const kept = [];
    if (!append && !next)
      for (const t of list().slice(at() + 1)) { if (!mine.has(id(t))) break; kept.push(t); }
    const result = original.set.apply(this, arguments);
    if (kept.length) setTimeout(() => {
      const coming = new Set(list().slice(at()).map(id));   // déjà dans la nouvelle liste : pas de doublon
      const missing = kept.filter(t => !coming.has(id(t)));
      if (missing.length) original.next.call(player, missing, request && request.context);
    }, 600);
    return result;
  };

  async function gateway(method, body, token) {
    const answer = await fetch(`/ajax/gw-light.php?method=${method}&input=3&api_version=1.0&api_token=${token}`,
      { method: "POST", body: JSON.stringify(body), credentials: "include" });
    return (await answer.json()).results;
  }
  // Le mode audio choisi, relu au plus une fois par minute.
  let wantedQuality = { at: 0, value: "" };
  async function qualitySetting() {
    if (Date.now() - wantedQuality.at < 60000) return wantedQuality.value;
    wantedQuality.at = Date.now();
    try {
      const data = await gateway("deezer.getUserData", {}, "null");
      wantedQuality.value = (data && data.USER && data.USER.SETTING && data.USER.SETTING.site && data.USER.SETTING.site.player_audio_quality) || "";
    } catch { /* on garde la dernière valeur */ }
    return wantedQuality.value;
  }
  // Gardé dix minutes : une requête de moins avant chaque appel.
  let known = null;
  const token = async () => {
    if (!known || Date.now() - known.at > 600000) known = { at: Date.now(), value: (await gateway("deezer.getUserData", {}, "null")).checkForm };
    return known.value;
  };
  let liked = null;
  const songs = new Map();       // détails des titres likés, lus une fois

  /** Place le titre `from` juste après le titre `after` (positions dans la file). */
  function move(from, after) {
    const ids = list().map(id);
    const [item] = ids.splice(from, 1);
    ids.splice(from < after ? after : after + 1, 0, item);
    player.orderTracks(ids);
  }

  /** D'où vient la lecture : le nom, et la page à ouvrir. Une seule recherche par source. */
  const origins = new Map();
  async function lookUp(type, number, track) {
    if (/loved/i.test(type)) return { kind: "tes", name: "coups de cœur", path: "" };
    if (!/^[0-9]+$/.test(number)) return null;
    if (/playlist/i.test(type)) {
      const found = await gateway("deezer.pagePlaylist", { playlist_id: number, lang: "fr", nb: 0, start: 0 }, await token());
      const title = found && found.DATA && found.DATA.TITLE;
      return title ? { kind: "la playlist", name: title, path: "playlist/" + number } : null;
    }
    if (number === String(track.ALB_ID)) return { kind: "l’album", name: track.ALB_TITLE, path: "album/" + number };
    if (number === String(track.ART_ID)) return { kind: "l’artiste", name: track.ART_NAME, path: "artist/" + number };
    return null;                                  // source inconnue : on n'affiche rien
  }
  function origin() {
    const context = (player.getContext && player.getContext()) || {};
    const type = String(context.TYPE || ""), number = String(context.ID || "");
    const key = type + ":" + number;
    if (!origins.has(key))
      origins.set(key, lookUp(type, number, list()[at()] || {}).catch(() => { origins.delete(key); return null; }));
    return origins.get(key);
  }

  window.__island = {
    resume() { player.control.play(); },
    /** Va sur une page (« album/123 ») sans recharger : la lecture continue. */
    go(path) {
      if (!/^(playlist|album|artist)\/[0-9]+$/.test(path)) return false;
      const lang = (location.hash.match(/^#\/([a-z]{2})\//) || location.pathname.match(/^\/([a-z]{2})\//) || [])[1] || "fr";
      location.hash = `/${lang}/${path}`;
      return true;
    },
    press(button) {
      const known = ["shuffle_play_button", "repeat_button", "add_to_favorite_button"];
      if (known.includes(button)) document.querySelector(`[data-testid^="${button}"]`)?.click();
    },
    async state() {
      const track = list()[at()] || {};
      const page = (kind, number) => /^[1-9][0-9]*$/.test(String(number)) ? `${kind}/${number}` : "";
      return { from: await origin(), shuffle: !!player.shuffle,
        album: page("album", track.ALB_ID), artist: page("artist", track.ART_ID), repeat: player.repeat || 0,
        favorite: !!document.querySelector('[data-testid="add_to_favorite_button_on"]'),
        title: track.SNG_TITLE || "", picture: track.ALB_PICTURE || "",
        // « HiFi » : la page l'indique dans la barre du lecteur quand le titre est en qualité sans perte (selon l'abonnement).
        // Les trois modes de Deezer : le format réellement diffusé est celui dont la taille est celle du fichier du titre.
        // Le mode choisi dans Deezer (Réglages > Audio) : « lossless » (HiFi), « high » (320) ou « standard » (128) ;
        // si le titre n'existe pas dans ce format, Deezer descend d'un cran.
        quality: await (async () => {
          const wanted = await qualitySetting();
          const has = name => Number(track[name]) > 0;
          if (wanted === "lossless" && (has("FILESIZE_FLAC") || has("FILESIZE_FLAC_24"))) return "hifi";
          if ((wanted === "lossless" || wanted === "high") && has("FILESIZE_MP3_320")) return "320";
          return has("FILESIZE_MP3_128") || wanted ? "128" : "";
        })(),
        hifi: [...document.querySelectorAll('[data-testid*="hifi" i],[data-testid*="quality" i],[aria-label*="hifi" i],[title*="hifi" i],[aria-label*="flac" i]')]
          .some(e => /hi-?fi|flac/i.test((e.textContent || "") + " " + (e.getAttribute("aria-label") || "") + " " + (e.getAttribute("title") || "") + " " + (e.getAttribute("data-testid") || ""))) };
    },
    queue() {
      played();
      return list().slice(at(), at() + 40).map((t, n) => ({ key: `${at() + n}:${id(t)}`,
        title: t.SNG_TITLE + (t.VERSION ? " " + t.VERSION : ""), artist: t.ART_NAME, picture: t.ALB_PICTURE,
        manual: mine.has(id(t)) }));
    },
    play(index, song) {
      if (list()[index] && id(list()[index]) === song) void player.playTrackAtIndex(index);
    },
    pause() { player.control.pause(); },
    move(from, song, after, target) {
      const queue = list();
      if (!queue[from] || !queue[after] || id(queue[from]) !== song || id(queue[after]) !== target || from === after) return;
      mine.add(song);
      move(from, after);
    },
    /** Retire un titre de la suite (jamais celui qui joue). */
    remove(index, song) {
      if (index <= at() || !list()[index] || id(list()[index]) !== song) return false;
      mine.delete(song);
      player.removeTracks(index, 1);
      return true;
    },
    /** Retire de la suite les titres ajoutés ou remontés à la main ; le reste de la file continue. */
    clear(all) {
      played();
      for (let i = list().length - 1; i > at(); i--)
        if (all || mine.has(id(list()[i]))) player.removeTracks(i, 1);
      mine.clear();
      return true;
    },
    /** Juste après le titre en cours, ou (`last`) après les titres déjà ajoutés à la main. */
    async add(song, last) {
      const found = await gateway("song.getListData", { sng_ids: [song] }, await token());
      if (!found || !found.data || !found.data.length) return false;
      let block = 0;
      while (list()[at() + 1 + block] && mine.has(id(list()[at() + 1 + block]))) block++;
      player.addNextTracks(found.data, player.getContextTrack() || {});
      await new Promise(done => setTimeout(done, 300));
      const added = list().findIndex((t, i) => i > at() && id(t) === song);
      if (added < 0) return false;
      if (last && block) move(added, added + block);
      return true;
    },
    /**
     * « Mode ordinateur » : le téléphone a lancé ce titre, on le joue ici. Cherche le bon titre
     * (nom, artiste, durée à quelques secondes), l'ajoute après le titre en cours et le lance.
     */
    async handoff(title, artist, duration) {
      const plain = text => String(text || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "")
        .toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
      const wantTitle = plain(title), wantArtist = plain(artist);
      // La recherche de Deezer est capricieuse : on essaie plusieurs formulations (avec et sans
      // parenthèses, avec les invités du « feat. »), et on garde le meilleur titre de l'ensemble.
      const bare = String(title).replace(/[(\[].*?[)\]]/g, " ").replace(/\s+/g, " ").trim() || title;
      const guests = ((String(title).match(/[(\[](?:feat\.?|ft\.?|with|avec)\s+([^)\]]*)/i) || [])[1] || "").trim();
      const queries = [...new Set([`${title}`, `${artist} ${bare}`, `${bare}`, guests && `${bare} ${guests}`].filter(Boolean))];
      // Toutes les formulations en même temps.
      const key = await token();
      const tracks = (await Promise.all(queries.map(query => gateway("deezer.pageSearch",
        { query, start: 0, nb: 25, suggest: false, artist_suggest: false, top_tracks: false }, key)
        .then(found => (found && found.TRACK && found.TRACK.data) || []).catch(() => [])))).flat();
      let best = null, bestScore = 0;
      for (const t of tracks) {
        const name = plain(t.SNG_TITLE), full = plain(t.SNG_TITLE + " " + (t.VERSION || ""));
        let score = 0;
        if (wantTitle === name || wantTitle === full) score += 5;
        else if (wantTitle.includes(name) || name.includes(wantTitle)) score += 2;
        const who = plain(t.ART_NAME);
        const sameArtist = who === wantArtist || wantArtist.includes(who) || who.includes(wantArtist);
        // Le nom seul ne suffit pas (« Focus » existe chez des dizaines d'artistes) : l'artiste doit correspondre.
        if (wantArtist && !sameArtist) continue;
        if (wantArtist && sameArtist) score += 3;
        const gap = Math.abs(Number(t.DURATION) - duration);
        if (duration > 0) score += gap <= 2 ? 3 : gap <= 6 ? 1 : 0;   // la durée départage, elle n'élimine pas
        if (score > bestScore) { best = t; bestScore = score; }
      }
      if (!best || bestScore < 5) return `aucun titre assez proche (meilleur : ${best ? best.SNG_TITLE + " / " + best.ART_NAME + " = " + bestScore : "rien"}, cherché « ${title} » de « ${artist} », ${duration} s)`;
      const song = id(best);
      if (list()[at()] && id(list()[at()]) === song) { player.control.play(); return true; }
      const data = await gateway("song.getListData", { sng_ids: [song] }, key);
      if (!data || !data.data || !data.data.length) return "titre illisible";
      player.addNextTracks(data.data, player.getContextTrack() || {});
      await new Promise(done => setTimeout(done, 120));
      const index = list().findIndex((t, i) => i > at() && id(t) === song);
      if (index < 0) return `ajout dans la file impossible (${list().length} titres, en cours : ${at()})`;
      await player.playTrackAtIndex(index);
      return true;
    },
    /** Remplace ce qui joue, tout de suite : le mix d'un titre, ou son album (en partant de ce titre). */
    async launch(song, kind) {
      const key = await token();
      let tracks = [], context = { ID: song, TYPE: "track_mix" };
      if (kind === "playlist") {
        const all = await gateway("playlist.getSongs", { playlist_id: song, nb: 500, start: 0 }, key);
        tracks = (all && all.data) || [];
        context = { ID: song, TYPE: "playlist_page" };
      } else if (kind === "album") {
        const found = await gateway("song.getListData", { sng_ids: [song] }, key);
        const album = found && found.data && found.data[0] && found.data[0].ALB_ID;
        const all = album && await gateway("song.getListByAlbum", { alb_id: album, nb: 500 }, key);
        tracks = (all && all.data) || [];
        context = { ID: String(album), TYPE: "album_page" };
      } else {
        const mix = await gateway("song.getSearchTrackMix", { sng_id: song, start_with_input_track: "true" }, key);
        tracks = (mix && mix.data) || [];
      }
      if (!tracks.length) return false;
      const index = Math.max(tracks.findIndex(t => id(t) === song), 0);
      if (!player.setTrackList({ data: tracks, index, context, autoplay: true, offset: 0 }, false, false)) return false;
      setTimeout(() => { if (!player.isPlaying()) player.control.play(); }, 700);
      return true;
    },
    /** La recherche de l'app elle-même : ordre des mots libre, fautes pardonnées. */
    async find(query) {
      const found = await gateway("deezer.pageSearch",
        { query, start: 0, nb: 50, suggest: true, artist_suggest: true, top_tracks: true }, await token());
      const likes = new Set(await this.liked());
      return ((found && found.TRACK && found.TRACK.data) || []).map(t => ({ id: id(t), liked: likes.has(id(t)),
        title: t.SNG_TITLE + (t.VERSION ? " " + t.VERSION : ""), artist: t.ART_NAME, picture: t.ALB_PICTURE }));
    },
    /** Les numéros des titres likés (relus au plus toutes les 5 minutes). */
    async liked() {
      if (!liked || Date.now() - liked.at > 300000) {
        const found = await gateway("song.getFavoriteIds", { nb: 10000 }, await token());
        liked = { at: Date.now(), ids: ((found && found.data) || []).map(id) };
      }
      return liked.ids;
    },
    /** Tous les likés dont le titre ou l'artiste contient les mots tapés. */
    async mine(query) {
      const ids = await this.liked();
      const missing = ids.filter(i => !songs.has(i));
      for (let n = 0; n < missing.length; n += 500) {
        const found = await gateway("song.getListData", { sng_ids: missing.slice(n, n + 500) }, await token());
        for (const t of (found && found.data) || []) songs.set(id(t), t);
      }
      const plain = text => String(text).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
      const words = plain(query).split(/\s+/).filter(Boolean);
      return ids.map(i => songs.get(i)).filter(Boolean)
        .filter(t => words.every(w => plain(`${t.SNG_TITLE} ${t.VERSION || ""} ${t.ART_NAME}`).includes(w)))
        .slice(0, 200).map(t => ({ id: id(t), title: t.SNG_TITLE + (t.VERSION ? " " + t.VERSION : ""),
          artist: t.ART_NAME, picture: t.ALB_PICTURE }));
    },
  };
  return "posé";
})()
