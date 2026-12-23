// Shared by the content script, the popup and the service worker.
// "abcd1234..." or "ABCD-1234-..." -> "ABCD-1234-ABCD-1234", anything else -> null
globalThis.normalizePackCode = (text) => {
  const hex = String(text ?? "").toUpperCase().replace(/[\s-]/g, "");
  return /^[0-9A-F]{16}$/.test(hex) ? hex.match(/.{4}/g).join("-") : null;
};
