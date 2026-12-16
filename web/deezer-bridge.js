// Posé par Oval dans le processus principal de Deezer : une prise locale (un fichier,
// réservé à ta session) qui n'accepte que les appels de la liste, et les passe à la page
// (deezer-page.js). Posé une fois ; il reste là jusqu'à la fermeture de Deezer.
(socket, page, stamp, pid) => {
  if (process.pid !== pid) return "autre programme";
  const load = process.mainModule.require;
  const net = load("net"), fs = load("fs"), { webContents } = load("electron");
  const calls = new Set(["state", "queue", "play", "pause", "resume", "press", "move", "add", "mine", "find", "go", "handoff", "launch", "remove", "clear"]);
  const open = new Set();

  const target = () => webContents.getAllWebContents().find(w => {
    try { return /(^|\.)deezer\.com$/.test(new URL(w.getURL()).hostname); } catch { return false; }
  });

  async function answer({ call, args }) {
    if (call === "stamp") return stamp;
    const view = target();
    if (!view || !calls.has(call)) return null;
    // La page garde l'ancien script tant que Deezer reste ouvert : on le remplace.
    await view.executeJavaScript(`window.__islandStamp === "${stamp}" ||
      (window.__island = undefined, window.__islandStamp = "${stamp}")`);
    await view.executeJavaScript(page);
    return view.executeJavaScript(`window.__island.${call}(...${JSON.stringify(args || [])})`);
  }

  const server = net.createServer(client => {
    let buffer = "";
    open.add(client);
    client.setEncoding("utf8");
    client.on("error", () => {});
    client.on("close", () => open.delete(client));
    client.on("data", chunk => {
      buffer += chunk;
      if (buffer.length > 100000) return client.destroy();
      for (let end = buffer.indexOf("\n"); end >= 0; end = buffer.indexOf("\n")) {
        const line = buffer.slice(0, end);
        buffer = buffer.slice(end + 1);
        let message;
        try { message = JSON.parse(line); } catch { continue; }
        answer(message).catch(() => null)
          .then(value => client.write(JSON.stringify({ id: message.id, value: value ?? null }) + "\n"));
      }
    });
  });
  server.on("error", () => {});

  const before = process.__oval;
  if (before) before.close();
  process.__oval = { close() { open.forEach(c => c.destroy()); server.close(); } };
  // Un temps pour que l'ancienne prise lâche le fichier avant qu'on le reprenne.
  setTimeout(() => {
    try { fs.unlinkSync(socket); } catch {}
    server.listen(socket, () => fs.chmodSync(socket, 0o600));
  }, before ? 300 : 0);
  return "posé";
}
