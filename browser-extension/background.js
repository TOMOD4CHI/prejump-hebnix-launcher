importScripts("code.js");

// Hebnix plugins cannot accept connections, so a launch request is a small file
// in Downloads/HebnixPrejump that the plugin watches.
const FILE = "HebnixPrejump/launch.json";
const RECENT_MAX = 6;
const DOWNLOAD_TIMEOUT = 20000;

// If the browser stopped us between hiding and restoring the bubble, restore it.
chrome.downloads.setUiOptions({ enabled: true }).catch(() => {});

function waitForDownload(id) {
  return new Promise((resolve, reject) => {
    const settle = (item) => {
      if (item?.state === "complete") resolve();
      else if (item?.state === "interrupted") {
        // The "ask where to save" setting wins over saveAs: false.
        reject(new Error(item.error === "USER_CANCELED"
          ? "Turn off \"Ask where to save each file\" in your browser's download settings"
          : `Could not save the request (${item.error})`));
      } else return;
      clearTimeout(timer);
      chrome.downloads.onChanged.removeListener(onChanged);
    };
    // an open Save dialog must not block every later launch
    const timer = setTimeout(() => chrome.downloads.cancel(id), DOWNLOAD_TIMEOUT);
    const check = async () => settle((await chrome.downloads.search({ id }))[0]);
    const onChanged = (delta) => { if (delta.id === id && delta.state) check(); };
    chrome.downloads.onChanged.addListener(onChanged);
    check(); // it may have finished before we started listening
  });
}

async function writeRequest(request) {
  // Hide the download bubble for our own file only, then restore it.
  await chrome.downloads.setUiOptions({ enabled: false }).catch(() => {});
  try {
    const id = await chrome.downloads.download({
      url: "data:application/json," + encodeURIComponent(JSON.stringify(request)),
      filename: FILE,
      conflictAction: "overwrite",
      saveAs: false,
    });
    try {
      await waitForDownload(id);
    } finally {
      await chrome.downloads.erase({ id }); // removes the history entry, not the file
    }
  } finally {
    await chrome.downloads.setUiOptions({ enabled: true }).catch(() => {});
  }
}

let queue = Promise.resolve();

async function remember(pack) {
  const { recent = [] } = await chrome.storage.local.get("recent");
  await chrome.storage.local.set({
    recent: [pack, ...recent.filter((p) => p.code !== pack.code)].slice(0, RECENT_MAX),
  });
}

async function launch(rawCode, rawName) {
  const code = normalizePackCode(rawCode);
  if (!code) throw new Error("That is not a training pack code");
  const name = String(rawName || code).replace(/\s+/g, " ").trim().slice(0, 80);
  const request = { v: 1, id: crypto.randomUUID(), code, name, sentAt: Date.now() };
  // one at a time: every request writes the same file and the same list
  const job = queue.then(async () => {
    await writeRequest(request);
    await remember({ code, name });
  });
  queue = job.catch(() => {});
  await job;
  return { ok: true, code, name };
}

chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (message?.type !== "launch") return false;
  launch(message.code, message.name).then(reply, (error) => reply({ ok: false, error: error.message }));
  return true; // reply later
});

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({
    id: "launch-selection",
    title: "Launch training pack \"%s\" in Rocket League",
    contexts: ["selection"],
  });
});

async function badge(text, color) {
  await chrome.action.setBadgeBackgroundColor({ color });
  await chrome.action.setBadgeText({ text });
  setTimeout(() => chrome.action.setBadgeText({ text: "" }), 3000);
}

chrome.contextMenus.onClicked.addListener((info) => {
  if (info.menuItemId !== "launch-selection") return;
  launch(info.selectionText).then(() => badge("OK", "#1f8f5f"), () => badge("?", "#c0392b"));
});
