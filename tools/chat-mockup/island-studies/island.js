"use strict";

const $ = (id) => document.getElementById(id);
const app = $("app");
const promptInput = $("prompt");
const themes = ["shore", "map", "board", "mail", "desk"];
const repos = [
  { id: "retto", name: "retto", icon: "folder" },
  { id: "planning", name: "planning", icon: "map" },
  { id: "homebrew-retto", name: "homebrew-retto", icon: "sprout" },
];
const files = {
  readme: {
    name: "README.md", repo: "retto", path: "retto / README.md", count: "+2 −1",
    before: "메뉴에서 레토와 대화를 열어요.",
    after: ["레토를 더블클릭하면 대화 창이 열려요.", "바뀐 파일은 대화 옆에서 살펴볼 수 있어요."],
  },
  checklist: {
    name: "release-checklist.md", repo: "homebrew-retto", path: "homebrew-retto / docs / release-checklist.md", count: "+2 −1",
    before: "배포 전에 버전을 확인해요.",
    after: ["버전과 내려받는 주소를 확인해요.", "설치하고 레토가 한 번만 실행되는지 확인해요."],
  },
  notes: {
    name: "notes.md", repo: "planning", path: "planning / meetings / notes.md", count: "+1 −1",
    before: "다음 주에 홈 구성을 논의해요.",
    after: ["홈에는 지난 작업을 짧은 메모로 남겨요."],
  },
};
const day = 86_400_000;
const seedTime = Date.now();
const sessions = [
  {
    id: "pulls", repo: "retto", title: "최근 PR 정리", icon: "pull-request", updated: seedTime-20_000,
    recap: "최근 PR 두 건 정리", file: "readme", model: "Claude",
    messages: [
      { role: "user", text: "최근 PR 두 개 정리해 주고, README에 대화 창 여는 방법도 추가해 줘." },
      {
        role: "assistant", text: "최근 PR 두 건을 정리했어요.",
        items: ["#42 VS Code 작업 영역과 Orca 세션 열기 수정", "#40 레토 0.12.2 릴리스"],
        detail: "README에 대화 창 여는 방법도 추가했어요.",
      },
    ],
  },
  {
    id: "typo", repo: "retto", title: "README 문장 다듬기", icon: "note", updated: seedTime-4*day,
    recap: "README 첫 문장 다듬기", file: "readme", model: "Codex",
    messages: [
      { role: "user", text: "README 첫 문장을 조금만 짧게 다듬어 줘." },
      { role: "assistant", text: "레토는 AI가 일을 마치면 알려 주는 고양이예요." },
    ],
  },
  {
    id: "release", repo: "homebrew-retto", title: "배포 전 점검", icon: "checklist", updated: seedTime-day,
    recap: "배포 전에 확인할 항목 정리", file: "checklist", model: "Claude", unread: true,
    messages: [
      { role: "user", text: "배포하기 전에 확인할 것만 간단히 정리해 줘." },
      { role: "assistant", text: "확인할 항목을 세 가지로 정리했어요.", items: ["버전 숫자", "내려받는 주소", "설치 뒤 실행"] },
    ],
  },
  {
    id: "decisions", repo: "planning", title: "홈 화면에서 정한 것", icon: "note", updated: seedTime-2*day,
    recap: "홈에 남길 작업 메모 정리", file: "notes", model: "Claude",
    messages: [
      { role: "user", text: "홈 화면에서 정한 것만 한 줄로 정리해 줘." },
      { role: "assistant", text: "지난 작업은 홈에서 짧은 메모로만 보여 줘요." },
    ],
  },
];
const permission = {
  id: "permission", title: "파일을 읽기 전에", repo: "planning", icon: "folder", model: "Claude", unread: false, permission: "waiting",
  messages: [{ role: "user", text: "notes.md를 읽고 다음 작업을 한 줄로 정리해 줘." }],
};
let theme = "shore";
let current = "";
let opened = [];
let activeFile = "";
let fileView = "diff";
let repoChoice = "";
let draftModel = "Claude";
let sidebarOpen = false;
let sidebarTrigger = null;
let attentionOnly = false;
let attachments = [];
let menuAnchor = null;
let toastTimer = null;
let previewState = "home";
const drafts = new Map();
const collapsedRepos = new Set();
const runs = new Map();
let mapRepo = "retto";

const icon = (name) => `<svg aria-hidden="true"><use href="#i-${name}"/></svg>`;
const art = (name, className = "") => `<img src="art/${name}.svg" class="${className}" alt="">`;
const escapeHtml = (value) => String(value).replace(/[&<>"']/g, (char) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
}[char]));
const getSession = (id = current) => id === permission.id ? permission : sessions.find((session) => session.id === id);
const repoName = (id) => repos.find((repo) => repo.id === id)?.name || "레포 없음";
const needsAttention = (session) => session.unread || session.permission === "waiting";

function announce(text) { $("announcement").textContent = text; }
function saveDraft() { drafts.set(current, { text: promptInput.value, files: attachments.slice() }); }
function restoreDraft() {
  const saved = drafts.get(current);
  promptInput.value = saved?.text || "";
  attachments = saved?.files.slice() || [];
  renderComposer();
}
function saveHash() {
  if (location.hash !== "#" + theme) history.replaceState(null, "", "#" + theme);
}
function loadTheme() {
  const value = location.hash.slice(1);
  setTheme(themes.includes(value) ? value : "shore", false);
}
function setTheme(value, persist = true) {
  theme = value;
  app.dataset.theme = value;
  if (value === "map") mapRepo = getSession()?.repo || (mapRepo || "retto");
  setSidebar(false);
  closeMenu();
  document.querySelectorAll("[data-theme-choice]").forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.themeChoice === value));
  });
  renderNavigation();
  renderFile();
  if (persist) saveHash();
}
function setSidebar(open) {
  sidebarOpen = open;
  app.classList.toggle("is-sidebar-open", sidebarOpen);
  setExpanded("[aria-controls=sidebar]", sidebarOpen);
  syncOverlayFocus();
}
function syncOverlayFocus() {
  const sidebarOverlays = sidebarOpen && needsSidebarToggle();
  app.querySelector(".workspace-top").inert = sidebarOverlays;
  app.querySelector(".stage").inert = sidebarOverlays;
  app.querySelector(".workspace-dock").inert = sidebarOverlays;
  $("conversation").inert = Boolean(activeFile) && matchMedia("(max-width:800px)").matches;
}
function closeSidebar() {
  setSidebar(false);
  sidebarTrigger?.focus({ preventScroll: true });
}
function needsSidebarToggle() {
  return theme === "desk" || matchMedia("(max-width:800px)").matches;
}
function setExpanded(selector, expanded) {
  document.querySelectorAll(selector).forEach((button) => {
    button.setAttribute("aria-expanded", String(expanded));
  });
}
function markScenario(value) {
  previewState = value;
  document.querySelectorAll("[data-scenario]").forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.scenario === previewState));
  });
}

function renderNavigation() {
  const visibleSessions = attentionOnly
    ? [...sessions, ...(opened.includes(permission.id) ? [permission] : [])].filter(needsAttention)
    : [...sessions, ...(opened.includes(permission.id) ? [permission] : [])];
  const repoGroups = [...repos];
  if (visibleSessions.some((session) => !session.repo)) repoGroups.push({ id: "", name: "레포 없음", icon: "folder" });
  $("repo-list").innerHTML = repoGroups.map((repo) => {
    const selected = theme === "map" ? mapRepo === repo.id : !collapsedRepos.has(repo.id);
    const records = visibleSessions.filter((session) => session.repo === repo.id);
    return `<section class="repo-group"><button type="button" data-repo-group="${escapeHtml(repo.id)}" class="repo-label" aria-expanded="${selected}">${art(repo.icon)}<span>${escapeHtml(repo.name)}</span>${icon("down")}</button>
      <div class="repo-sessions"${selected ? "" : " hidden"}>${records.length ? records.map(sessionButton).join("") : '<p class="empty-list">대화 없음</p>'}</div></section>`;
  }).join("");
  const needCount = sessions.filter(needsAttention).length + (opened.includes(permission.id) && needsAttention(permission) ? 1 : 0);
  $("attention").textContent = needCount ? `확인 필요 ${needCount}` : "확인 필요";
  $("attention").setAttribute("aria-pressed", String(attentionOnly));
  const pinnedHome = current === "";
  const tabIds = pinnedHome ? ["", ...opened] : opened;
  $("tabs").innerHTML = tabIds.map((id) => {
    const name = escapeHtml(id ? getSession(id).title : "새 대화");
    return `<div class="tab${id === current ? " is-active" : ""}"><button data-open-session="${id}" title="${name}"${id === current ? ' aria-current="page"' : ""}>${name}</button>${id ? `<button class="tab-close" data-close-session="${id}" aria-label="${name} 탭 닫기">${icon("close")}</button>` : ""}</div>`;
  }).join("");
  $("tabs").querySelector('[aria-current="page"]')?.scrollIntoView({ block: "nearest", inline: "nearest" });
  const repo = getSession()?.repo ?? repoChoice;
  $("repo-button").querySelector("span").textContent = repo ? repoName(repo) : "레포 선택";
}
function sessionButton(session) {
  const status = runs.has(session.id) ? "pending" : needsAttention(session) ? "unread" : "";
  const statusLabel = status === "pending" ? "답하는 중" : status === "unread" ? "확인 필요" : "";
  return `<button type="button" class="session${status === "unread" ? " is-unread" : ""}" data-open-session="${session.id}"${session.id === current ? ' aria-current="true"' : ""}${statusLabel ? ` aria-label="${escapeHtml(session.title)}, ${statusLabel}"` : ""}>
    ${art(session.icon, "session-icon")}<span class="session-name">${escapeHtml(session.title)}</span>${status ? `<i class="session-state" data-kind="${status}" aria-hidden="true"></i>` : ""}
  </button>`;
}
function selectSession(id, options = {}) {
  const { focus } = options;
  saveDraft();
  activeFile = "";
  current = id;
  const session = getSession();
  if (session) {
    if (!opened.includes(id)) opened.push(id);
    collapsedRepos.delete(session.repo);
    mapRepo = session.repo;
    session.unread = false;
  }
  setSidebar(false);
  closeMenu();
  restoreDraft();
  markScenario(id === permission.id ? "permission" : id ? (activeFile ? "file" : "chat") : "home");
  renderNavigation();
  renderConversation(true);
  renderFile();
  if (focus === "composer") promptInput.focus({ preventScroll: true });
  else if (focus === "tab") $("tabs").querySelector('[aria-current="page"]')?.focus({ preventScroll: true });
}
function newChat() { selectSession("", { focus: "composer" }); }
function closeTab(id) {
  const index = opened.indexOf(id);
  opened = opened.filter((item) => item !== id);
  if (current === id) selectSession(opened[index] || opened[index - 1] || "", { focus: "tab" });
  else {
    renderNavigation();
    $("tabs").querySelector('[aria-current="page"]')?.focus();
  }
}

function renderHome() {
  const recent = [...sessions].filter((session) => session.updated >= Date.now() - 3*day
    && session.messages.at(-1)?.role === "assistant" && !session.messages.at(-1).stopped && !runs.has(session.id))
    .sort((a, b) => b.updated - a.updated).slice(0, 3);
  $("recent-note").hidden = !recent.length;
  $("recent-list").innerHTML = recent.map((session) => `<li><span>${escapeHtml(repoName(session.repo))}</span><strong>${escapeHtml(session.recap || session.title)}</strong></li>`).join("");
}
function showMessage(entry, index) {
  const isUser = entry.role === "user";
  const list = entry.items?.length ? `<ul>${entry.items.map((item) => `<li>${escapeHtml(item)}</li>`).join("")}</ul>` : "";
  const detail = entry.detail ? `<p>${escapeHtml(entry.detail)}</p>` : "";
  const attachmentList = entry.attachments?.length
    ? `<ul>${entry.attachments.map((name) => `<li>${escapeHtml(name)}</li>`).join("")}</ul>` : "";
  return `<article class="message ${isUser ? "is-user" : "is-assistant"}" aria-label="${isUser ? "내 메시지" : "레토의 답"}">
    ${isUser ? "" : `<span class="speaker">${escapeHtml(getSession().model)}</span>`}
    <div class="message-content"><p>${escapeHtml(entry.text).replace(/\n/g, "<br>")}</p>${list}${detail}${attachmentList}
    ${isUser ? "" : `<div class="message-actions"><button data-copy-message="${index}" aria-label="레토 답 복사">${icon("copy")}복사</button></div>`}</div></article>`;
}
function permissionMarkup(session) {
  if (session.permission === "waiting") return `<section class="permission-card" aria-labelledby="permission-title">
    <h2 id="permission-title">이 파일을 읽어도 될까요?</h2>
    <p class="permission-path">${escapeHtml(files.notes.path)}</p>
    <p>요청한 내용을 정리하려면 이 파일을 읽어야 해요.</p>
    <div class="permission-actions">
      <button data-permission="allow">이번만 허용</button>
      <button data-permission="deny">허용 안 함</button>
    </div></section>`;
  return `<p class="permission-result" role="status">${session.permission === "allow" ? "이번 요청에서 파일 읽기를 허용했어요." : "파일을 읽지 않았어요."}</p>`;
}
function renderConversation(toEnd = false) {
  const session = getSession();
  const home = $("home");
  const messages = $("messages");
  home.hidden = Boolean(session);
  messages.hidden = !session;
  const scroll = $("chat-scroll");
  if (!session) {
    renderHome();
    scroll.scrollTop = 0;
    return;
  }
  let html = session.messages.map(showMessage).join("");
  if (session.id === permission.id) html += permissionMarkup(session);
  const file = files[session.file];
  if (file) html += `<button class="file-card" data-open-file="${session.file}">${art("note")}<span class="file-name">${escapeHtml(file.name)}</span><span class="diff-count">${file.count}</span>${icon("split")}</button>`;
  if (runs.has(session.id)) html += `<article class="message is-assistant" aria-label="레토가 답하는 중">
    <span class="speaker">${escapeHtml(session.model)}</span><div class="message-content typing-indicator"><i></i><i></i><i></i></div></article>`;
  messages.innerHTML = html;
  if (toEnd) requestAnimationFrame(() => { scroll.scrollTop = scroll.scrollHeight; });
}
function renderComposer() {
  const running = runs.has(current);
  const send = $("send");
  send.hidden = running;
  send.disabled = !promptInput.value.trim() && !attachments.length;
  $("stop").hidden = !running;
  $("model-button").innerHTML = escapeHtml(getSession()?.model || draftModel) + icon("down");
  $("attachments").hidden = !attachments.length;
  $("attachments").innerHTML = attachments.map((name, index) => `<span class="attachment">${escapeHtml(name)}<button type="button" data-remove-file="${index}" aria-label="${escapeHtml(name)} 빼기">${icon("close")}</button></span>`).join("");
}
function renderFile() {
  const pane = $("file-pane");
  const file = files[activeFile];
  pane.hidden = !file;
  app.classList.toggle("is-file-open", Boolean(file));
  syncOverlayFocus();
  document.querySelectorAll("[data-action=toggle-file]").forEach((button) => {
    button.setAttribute("aria-pressed", String(Boolean(file)));
  });
  if (!file) return;
  $("file-title").textContent = file.name;
  $("file-path").textContent = file.path;
  $("file-switch").querySelectorAll("button").forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.fileView === fileView));
  });
  $("file-content").innerHTML = fileView === "diff"
    ? `<pre><span>  # ${escapeHtml(file.repo)}</span><span class="removed">− ${escapeHtml(file.before)}</span>${file.after.map((line) => `<span class="added">+ ${escapeHtml(line)}</span>`).join("")}</pre>`
    : `<h3>${escapeHtml(file.repo)}</h3>${file.after.map((line) => `<p>${escapeHtml(line)}</p>`).join("")}`;
}
function openFile(id, focus = true) {
  activeFile = id;
  fileView = "diff";
  markScenario("file");
  closeMenu();
  setSidebar(false);
  renderFile();
  if (focus) $("file-switch").querySelector('[aria-pressed="true"]').focus();
}
function closeFile() {
  activeFile = "";
  markScenario(current === permission.id ? "permission" : current ? "chat" : "home");
  renderFile();
  app.querySelector(".file-toggle").focus({ preventScroll: true });
}
function toggleFile() {
  if (activeFile) closeFile();
  else if (getSession()?.file) openFile(getSession().file);
  else showToast("이 대화에서 바뀐 파일은 없어요.");
}

function closeMenu(restoreFocus = false) {
  $("popover").hidden = true;
  if (menuAnchor) {
    menuAnchor.setAttribute("aria-expanded", "false");
    if (restoreFocus) menuAnchor.focus();
  }
  menuAnchor = null;
}
function openMenu(anchor, items) {
  if (menuAnchor === anchor) { closeMenu(true); return; }
  closeMenu();
  menuAnchor = anchor;
  menuAnchor.setAttribute("aria-expanded", "true");
  const menu = $("popover");
  menu.innerHTML = items.map((item, index) => {
    const role = item.selected == null ? 'role="menuitem"' : `role="menuitemradio" aria-checked="${item.selected}"`;
    return `<button class="menu-option" ${role} data-option="${index}"${item.disabled ? ' disabled' : ''}>${escapeHtml(item.label)}${item.selected ? icon("check") : ""}</button>`;
  }).join("");
  menu.hidden = false;
  menu.onclick = (event) => {
    const button = event.target.closest("[data-option]");
    if (!button) return;
    const item = items[Number(button.dataset.option)];
    closeMenu(true);
    item.run();
  };
  const anchorRect = anchor.getBoundingClientRect();
  const appRect = app.getBoundingClientRect();
  menu.style.left = Math.max(8, Math.min(anchorRect.left-appRect.left, app.clientWidth-menu.offsetWidth-8)) + "px";
  const below = anchorRect.bottom-appRect.top+6;
  const top = below+menu.offsetHeight <= app.clientHeight-8 ? below : anchorRect.top-appRect.top-menu.offsetHeight-6;
  menu.style.top = Math.max(8, top) + "px";
  menu.querySelector("button:not(:disabled)")?.focus();
}
function repoMenu(anchor) {
  const session = getSession();
  const options = [{ id: "", name: "레포 선택 안 함" }, ...repos];
  openMenu(anchor, options.map((repo) => ({
    label: repo.name, selected: (session?.repo ?? repoChoice) === repo.id,
    disabled: session?.id === permission.id,
    run: () => {
      if (session) session.repo = repo.id;
      else repoChoice = repo.id;
      mapRepo = repo.id || "retto";
      collapsedRepos.delete(repo.id);
      renderNavigation();
      if (!session) renderHome();
    },
  })));
}
function moreMenu(anchor) {
  const session = getSession();
  const items = [
    { label: "대화 찾기", run: openSearch },
    { label: "보기 설정", run: () => $("settings-dialog").showModal() },
  ];
  if (session?.file) items.unshift({ label: "바뀐 파일 보기", run: () => openFile(session.file) });
  if (session) items.push({ label: "이 대화 탭 닫기", run: () => closeTab(session.id) });
  openMenu(anchor, items);
}
function modelMenu(anchor) {
  const session = getSession();
  openMenu(anchor, ["Claude", "Codex"].map((model) => ({
    label: model, selected: (session?.model || draftModel) === model,
    disabled: session ? runs.has(session.id) : false,
    run: () => {
      if (session) session.model = model;
      else draftModel = model;
      renderComposer();
    },
  })));
}
function showToast(text) {
  clearTimeout(toastTimer);
  const toast = $("toast");
  toast.textContent = text;
  toast.hidden = false;
  toastTimer = setTimeout(() => { toast.hidden = true; }, 2000);
}
function openSearch() {
  $("search-input").value = "";
  renderSearch();
  const dialog = $("search-dialog");
  dialog.showModal();
  $("search-input").focus();
}
function renderSearch() {
  const query = $("search-input").value.trim().toLowerCase();
  const results = sessions.filter((session) => `${session.title} ${session.repo}`.toLowerCase().includes(query));
  $("search-results").innerHTML = results.length
    ? results.map((session) => `<button type="button" data-open-session="${session.id}"><strong>${escapeHtml(session.title)}</strong><small>${escapeHtml(repoName(session.repo))}</small></button>`).join("")
    : "<p>찾는 대화가 없어요.</p>";
}

const modelReply = (body) => {
  if (/요약|정리/.test(body)) return { role: "assistant", text: "예시 작업 내용을 정리했어요.", items: ["현재 레포와 바뀐 파일 확인", "다음에 할 일 한 줄로 남기기"] };
  if (/파일|README|읽/.test(body)) return { role: "assistant", text: "목업에 들어 있는 예시 파일을 확인했어요.", detail: "파일 보기에서 변경 내용을 살펴볼 수 있어요." };
  return { role: "assistant", text: "대화를 이어서 받았어요.", detail: "이 화면에서는 예시 답변으로 보내기와 탭 전환을 확인할 수 있어요." };
};
function createSession(text) {
  const title = Array.from(text.split("\n")[0]).slice(0, 32).join("") || "파일 첨부";
  const id = globalThis.crypto?.randomUUID?.() || "session-" + Date.now();
  const session = { id, title, repo: repoChoice, model: draftModel, icon: "note", updated: Date.now(), messages: [] };
  sessions.unshift(session);
  opened.push(id);
  current = id;
  collapsedRepos.delete(repoChoice);
  mapRepo = repoChoice;
  return session;
}
function sendMessage() {
  if (runs.has(current)) return;
  const text = promptInput.value.trim();
  if (!text && !attachments.length) return;
  const isNew = !current;
  const session = getSession() || createSession(text);
  session.messages.push({ role: "user", text: text || "첨부한 파일을 봐 줘.", attachments: attachments.slice() });
  if (isNew) drafts.delete("");
  promptInput.value = "";
  attachments = [];
  saveDraft();
  const reply = modelReply(text);
  const timer = setTimeout(() => {
    session.messages.push(reply);
    if (/파일|README/.test(text) && session.repo === "retto") session.file = "readme";
    session.updated = Date.now();
    if (current !== session.id) session.unread = true;
    finishReply(session.id);
  }, 1050);
  runs.set(session.id, timer);
  markScenario("chat");
  renderNavigation();
  renderConversation(true);
  renderComposer();
  announce("레토가 답을 작성하고 있어요.");
}
function finishReply(id) {
  runs.delete(id);
  renderNavigation();
  if (current === id || !current) {
    renderConversation(Boolean(current));
    renderComposer();
  }
  announce("레토 답변이 끝났어요.");
}
function stopReply() {
  const timer = runs.get(current);
  if (!timer) return;
  clearTimeout(timer);
  getSession().messages.push({ role: "assistant", text: "답변을 멈췄어요.", stopped: true });
  finishReply(current);
  promptInput.focus();
}
async function copyMessage(index) {
  const message = getSession()?.messages[index];
  if (!message) return;
  const text = [message.text, ...(message.items || []), message.detail].filter(Boolean).join("\n");
  try {
    await navigator.clipboard.writeText(text);
    showToast("답을 복사했어요.");
  } catch { showToast("브라우저에서 복사를 허용해 주세요."); }
}
function permissionDecision(decision) {
  const session = getSession();
  if (session?.id !== permission.id || session.permission !== "waiting") return;
  session.permission = decision;
  if (decision === "allow") {
    session.messages.push({ role: "assistant", text: "홈에 최근 작업 메모 세 줄을 배치하는 게 다음 할 일이에요." });
    session.file = "notes";
  }
  renderConversation(true);
  renderNavigation();
  const nextControl = decision === "allow" ? $("messages").querySelector(".file-card") : promptInput;
  nextControl.focus({ preventScroll: true });
  announce(decision === "allow" ? "이번만 허용으로 처리했어요." : "파일 읽기를 허용하지 않았어요.");
}
function showScenario(value) {
  if (value === "home") selectSession("");
  if (value === "chat") selectSession("pulls");
  if (value === "file") { selectSession("pulls"); openFile("readme", false); }
  if (value === "permission") {
    permission.permission = "waiting";
    permission.messages = [{ role: "user", text: "notes.md를 읽고 다음 작업을 한 줄로 정리해 줘." }];
    delete permission.file;
    selectSession(permission.id);
  }
}

const actions = {
  "new-chat": newChat,
  "close-sidebar": closeSidebar,
  "toggle-sidebar": (button) => {
    if (sidebarOpen) closeSidebar();
    else {
      sidebarTrigger = button;
      setSidebar(true);
      app.querySelector(".sidebar-close").focus();
    }
  },
  "open-search": openSearch,
  "settings": () => $("settings-dialog").showModal(),
  "toggle-attention": () => {
    attentionOnly = !attentionOnly;
    if (attentionOnly && theme === "map") {
      mapRepo = [...sessions, permission].find(needsAttention)?.repo || mapRepo;
    }
    renderNavigation();
  },
  "toggle-file": toggleFile,
  "close-file": closeFile,
  "repo-menu": repoMenu,
  "more-menu": moreMenu,
  "model-menu": modelMenu,
  "stop-reply": stopReply,
};
document.addEventListener("click", (event) => {
  const button = event.target.closest("button");
  if (!button) {
    if (!event.target.closest("#popover")) closeMenu();
    return;
  }
  if (!button.closest("#popover") && button !== menuAnchor && !button.hasAttribute("aria-haspopup")) closeMenu();
  const data = button.dataset;
  if (data.themeChoice) setTheme(data.themeChoice);
  else if (data.scenario) showScenario(data.scenario);
  else if (data.action) actions[data.action](button);
  else if ("repoGroup" in data) {
    const repo = data.repoGroup;
    if (theme === "map") mapRepo = repo;
    else if (collapsedRepos.has(repo)) collapsedRepos.delete(repo);
    else collapsedRepos.add(repo);
    renderNavigation();
    [...$("repo-list").querySelectorAll("[data-repo-group]")].find((control) => control.dataset.repoGroup === repo)?.focus();
  } else if ("openSession" in data) {
    if ($("search-dialog").open) $("search-dialog").close();
    selectSession(data.openSession, { focus: "tab" });
  } else if (data.closeSession) closeTab(data.closeSession);
  else if (data.openFile) openFile(data.openFile);
  else if (data.fileView) { fileView = data.fileView; renderFile(); }
  else if (data.permission) permissionDecision(data.permission);
  else if ("copyMessage" in data) copyMessage(Number(data.copyMessage));
  else if ("removeFile" in data) {
    attachments.splice(Number(data.removeFile), 1);
    renderComposer();
    promptInput.focus();
  }
});
$("composer").addEventListener("submit", (event) => { event.preventDefault(); sendMessage(); });
promptInput.addEventListener("input", renderComposer);
promptInput.addEventListener("keydown", (event) => {
  if (event.key === "Enter" && !event.shiftKey && !event.isComposing && !runs.has(current)) {
    event.preventDefault();
    sendMessage();
  }
});
app.querySelector(".attach-button").addEventListener("keydown", (event) => {
  if (event.key === "Enter" || event.key === " ") { event.preventDefault(); $("file-input").click(); }
});
$("file-input").addEventListener("change", (event) => {
  attachments = [...attachments, ...Array.from(event.target.files, (file) => file.name)].slice(0, 8);
  event.target.value = "";
  renderComposer();
});
$("search-input").addEventListener("input", renderSearch);
$("search-input").addEventListener("keydown", (event) => {
  if (event.isComposing) return;
  const first = $("search-results").querySelector("button");
  if (event.key === "ArrowDown") { event.preventDefault(); first?.focus(); }
  if (event.key === "Enter" && first) { event.preventDefault(); first.click(); }
});
$("motion").addEventListener("change", (event) => { app.classList.toggle("reduce-motion", !event.target.checked); });
$("popover").addEventListener("keydown", (event) => {
  if (event.key === "Tab") {
    closeMenu(true);
    return;
  }
  if (!["ArrowDown", "ArrowUp", "Home", "End"].includes(event.key)) return;
  const items = [...$("popover").querySelectorAll("button:not(:disabled)")];
  if (!items.length) return;
  event.preventDefault();
  const pos = items.indexOf(document.activeElement);
  if (event.key === "Home") items[0].focus();
  else if (event.key === "End") items.at(-1).focus();
  else items[(pos+items.length+(event.key === "ArrowDown" ? 1 : -1)) % items.length].focus();
});
document.addEventListener("keydown", (event) => {
  if ($("search-dialog").open || $("settings-dialog").open) return;
  if (event.key === "Escape") {
    if (menuAnchor) closeMenu(true);
    else if (sidebarOpen) closeSidebar();
  }
  if (!(event.metaKey || event.ctrlKey)) return;
  if (event.key.toLowerCase() === "k") { event.preventDefault(); closeMenu(); openSearch(); }
});
window.addEventListener("resize", () => { closeMenu(); syncOverlayFocus(); });
window.addEventListener("hashchange", loadTheme);
loadTheme();
renderConversation();
renderComposer();
