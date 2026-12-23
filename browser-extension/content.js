// Adds a launch button next to every pack code on prejump.com. The site is a
// React app that swaps content in place, so the button reads the code that is
// beside it at the moment of the click, and an observer covers new content.
(() => {
  const CLASS = "hebnix-launch";

  function packName(codeElement, code) {
    const scope = codeElement.closest("tr, li, article") ?? document;
    for (const link of scope.querySelectorAll('a[href*="/training-packs/"]')) {
      const text = link.textContent.trim();
      if (link.href.toUpperCase().includes(code) && text && !normalizePackCode(text)) return text;
    }
    if (location.pathname.toUpperCase().includes(code)) {
      return document.querySelector("h1")?.textContent.trim() || code;
    }
    return code;
  }

  async function onClick(event) {
    event.preventDefault();
    event.stopPropagation();
    const button = event.currentTarget;
    const codeElement = button.previousElementSibling;
    const code = normalizePackCode(codeElement?.textContent);
    const show = (text, state) => {
      button.textContent = text;
      button.dataset.state = state;
      clearTimeout(button.resetTimer);
      button.resetTimer = setTimeout(() => {
        button.textContent = "Launch";
        delete button.dataset.state;
      }, 4000);
    };
    if (!code) return show("No code here", "error");
    try {
      const answer = await chrome.runtime.sendMessage({ type: "launch", code, name: packName(codeElement, code) });
      if (answer?.ok) show("Sent, switch to the game", "sent");
      else show(answer?.error ?? "Could not send", "error");
    } catch {
      show("Reload this page", "error"); // the extension was updated under us
    }
  }

  // The text is checked with a cheap length test first: this sees every text node.
  const CODE = /^\s*[0-9A-F]{4}(-[0-9A-F]{4}){3}\s*$/i;
  const isCode = (text) => text.length >= 19 && text.length < 40 && CODE.test(text);

  function addButton(element) {
    if (!element || element.closest(`script, style, textarea, .${CLASS}`)) return;
    if (element.nextElementSibling?.classList.contains(CLASS)) return;
    const button = document.createElement("button");
    button.type = "button";
    button.className = CLASS;
    button.textContent = "Launch";
    button.title = "Open this pack in Rocket League through Hebnix";
    button.addEventListener("click", onClick);
    element.after(button);
  }

  function scan(root) {
    if (root.nodeType === Node.TEXT_NODE) {
      if (isCode(root.data)) addButton(root.parentElement);
      return;
    }
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    const found = [];
    while (walker.nextNode()) if (isCode(walker.currentNode.data)) found.push(walker.currentNode);
    for (const node of found) addButton(node.parentElement);
  }

  // React may remove a code but leave our button behind.
  function removeOrphans() {
    for (const button of document.getElementsByClassName(CLASS)) {
      if (!isCode(button.previousElementSibling?.textContent ?? "")) orphans.push(button);
    }
    for (const button of orphans.splice(0)) button.remove();
  }
  const orphans = [];

  // Only look at what changed, and skip changes made by our own buttons.
  const changed = new Set();
  let removed = false;
  let timer = 0;

  function flush() {
    timer = 0;
    const roots = [...changed];
    changed.clear();
    for (const root of roots) if (root.isConnected) scan(root);
    if (removed) removeOrphans();
    removed = false;
  }

  const isOurs = (node) => node.nodeType === Node.ELEMENT_NODE && node.classList.contains(CLASS);

  function onMutations(records) {
    for (const { type, target, addedNodes, removedNodes } of records) {
      if (isOurs(target)) continue;
      if (type === "characterData") {
        changed.add(target);
        removed = true; // the text may have stopped being a code
        continue;
      }
      for (const node of addedNodes) if (!isOurs(node)) changed.add(node);
      if (removedNodes.length) removed = true;
    }
    if (!timer && (changed.size || removed)) timer = setTimeout(flush, 100);
  }

  function start() {
    scan(document.body);
    new MutationObserver(onMutations).observe(document.body, { childList: true, subtree: true, characterData: true });
  }

  // see ready.js
  if (document.documentElement.dataset.hebnixReady) start();
  else document.addEventListener("hebnix-ready", start, { once: true });
})();
