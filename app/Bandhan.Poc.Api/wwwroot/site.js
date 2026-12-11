const subtitles = {
  DEV: "Sandbox for the QA centre of excellence",
  QA: "QA environment for the QA centre of excellence",
  PROD: "Production environment for the QA centre of excellence"
};

const envPill = document.querySelector("#env-pill");
const subtitle = document.querySelector("#subtitle");
const footer = document.querySelector("#footer");
const apiState = document.querySelector("#api-state");
const apiDetail = document.querySelector("#api-detail");
const dbState = document.querySelector("#db-state");
const dbDetail = document.querySelector("#db-detail");
const notes = document.querySelector("#notes");
const form = document.querySelector("#note-form");
const noteText = document.querySelector("#note-text");
const formError = document.querySelector("#form-error");

function setState(el, up, label) {
  el.textContent = label;
  el.classList.remove("up", "down");
  el.classList.add(up ? "up" : "down");
}

function renderNotes(items) {
  notes.replaceChildren();
  if (items.length === 0) {
    const empty = document.createElement("li");
    empty.textContent = "No notes yet";
    notes.append(empty);
    return;
  }

  for (const item of items) {
    const row = document.createElement("li");
    const text = document.createElement("span");
    text.textContent = item.body;
    const time = document.createElement("time");
    time.dateTime = item.createdAt;
    time.textContent = new Date(item.createdAt).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
    row.append(text, time);
    notes.append(row);
  }
}

async function loadInfo() {
  const response = await fetch("/api/info");
  const info = await response.json();
  const environment = String(info.environment || "local").toUpperCase();
  envPill.textContent = environment;
  subtitle.textContent = subtitles[environment] || "Demo console for the QA centre of excellence";
  footer.textContent = info.resourceGroup || "";
  setState(apiState, true, "Up");
  apiDetail.textContent = "Process is responding";
}

async function loadHealth() {
  const response = await fetch("/health");
  const up = response.ok;
  setState(dbState, up, up ? "Up" : "Down");
  dbDetail.textContent = up ? "Postgres accepted a connection" : "Postgres is not accepting connections";
}

async function loadNotes() {
  const response = await fetch("/api/notes");
  if (!response.ok) {
    renderNotes([]);
    return;
  }
  renderNotes(await response.json());
}

form.addEventListener("submit", async (event) => {
  event.preventDefault();
  formError.hidden = true;
  const response = await fetch("/api/notes", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ text: noteText.value })
  });
  if (!response.ok) {
    const problem = await response.json().catch(() => ({}));
    formError.textContent = problem.error || "The note could not be saved.";
    formError.hidden = false;
    return;
  }
  noteText.value = "";
  await loadNotes();
  await loadHealth();
});

loadInfo()
  .then(() => Promise.all([loadHealth(), loadNotes()]))
  .catch(() => {
    setState(apiState, false, "Down");
    apiDetail.textContent = "The page could not reach the API";
  });
