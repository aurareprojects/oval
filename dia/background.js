// Garde une ligne ouverte avec Island (sur ce Mac seulement, voir PROTOCOL.md)
// et met les vidéos en pause quand elle le demande.
let socket;

function connect() {
  if (socket && socket.readyState <= WebSocket.OPEN) return;
  socket = new WebSocket("ws://127.0.0.1:8768");
  socket.onmessage = event => { if (JSON.parse(event.data).type === "pause") pauseAll(); };
  socket.onclose = () => setTimeout(connect, 5000);
  socket.onerror = () => {};
}

async function pauseAll() {
  for (const tab of await chrome.tabs.query({ audible: true })) {
    chrome.scripting.executeScript({
      target: { tabId: tab.id, allFrames: true },
      func: () => document.querySelectorAll("video, audio").forEach(media => { if (!media.paused) media.pause(); }),
    }).catch(() => {});          // pages du navigateur : interdites, tant pis
  }
}

// Le navigateur endort les extensions : un réveil toutes les 30 s rétablit la ligne.
chrome.alarms.create("island", { periodInMinutes: 0.5 });
chrome.alarms.onAlarm.addListener(connect);
chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
