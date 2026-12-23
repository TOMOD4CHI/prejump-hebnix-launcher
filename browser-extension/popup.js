const statusLine = document.getElementById("status");
const input = document.getElementById("code");

async function launch(code, name) {
  const answer = await chrome.runtime.sendMessage({ type: "launch", code, name });
  statusLine.classList.toggle("error", !answer.ok);
  statusLine.textContent = answer.ok ? "Sent. Switch to Rocket League's main menu." : answer.error;
  if (answer.ok) showRecent();
}

async function showRecent() {
  const { recent = [] } = await chrome.storage.local.get("recent");
  document.getElementById("recent").hidden = recent.length === 0;
  document.getElementById("list").replaceChildren(...recent.map((pack) => {
    const item = document.createElement("li");
    const button = document.createElement("button");
    button.textContent = pack.name;
    button.title = pack.code;
    button.addEventListener("click", () => launch(pack.code, pack.name));
    item.append(button);
    return item;
  }));
}

document.getElementById("form").addEventListener("submit", (event) => {
  event.preventDefault();
  if (normalizePackCode(input.value)) launch(input.value);
  else {
    statusLine.classList.add("error");
    statusLine.textContent = "A code has 16 characters: digits and A to F.";
  }
});
showRecent();
