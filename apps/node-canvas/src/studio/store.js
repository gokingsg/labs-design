const KEY = "sea-studio-session-v1";
let dbPromise;
function database() {
  return (dbPromise ??= new Promise((resolve, reject) => {
    const request = indexedDB.open("sea-design-studio", 1);
    request.onupgradeneeded = () => request.result.createObjectStore("state");
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  }));
}
export async function loadStudio() {
  if (globalThis.seaStudioStorage) {
    const saved = await globalThis.seaStudioStorage.read();
    if (saved) return normalizeStudio(saved);
  }
  const db = await database();
  const saved = await new Promise((resolve, reject) => {
    const request = db.transaction("state").objectStore("state").get("session");
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  if (saved) return normalizeStudio(saved);
  let old = {};
  try {
    old = JSON.parse(localStorage.getItem(KEY)) || {};
  } catch {}
  const projects = (old.revisions || [])
    .filter((r) => r.candidates?.length)
    .map((r, i) => ({
      id: r.id,
      title: `作品 ${i + 1}`,
      versions: [{ ...r, createdAt: "" }],
      selected: r.candidates[0].id,
      versionId: r.id,
    }));
  const drafts = Object.keys(old.inputs || {}).length
    ? [
        {
          id: "imported-draft",
          title: "未完成的创作",
          workflowId: old.workflowId || "visual-generate",
          version: old.version || 1,
          inputs: old.inputs,
          format: old.format || "keyvisual",
          style: old.style || "auto",
          reference: old.reference || "inspiration",
        },
      ]
    : [];
  return normalizeStudio({
    projects,
    drafts,
    applied: old.applied || "",
    task:
      old.jobId && old.applied !== old.jobId
        ? {
            id: old.jobId,
            projectId: old.jobId,
            title: "恢复的创作",
            operation: "生成方案",
          }
        : null,
  });
}
export async function saveStudio(value) {
  if (globalThis.seaStudioStorage)
    return globalThis.seaStudioStorage.write(value);
  const db = await database();
  return new Promise((resolve, reject) => {
    const tx = db.transaction("state", "readwrite");
    tx.objectStore("state").put(value, "session");
    tx.oncomplete = resolve;
    tx.onerror = () => reject(tx.error);
  });
}
export function newDraft(options = {}) {
  return {
    id: crypto.randomUUID(),
    createdAt: new Date().toISOString(),
    title: "",
    workflowId: "visual-generate",
    version: 1,
    inputs: {},
    format: "keyvisual",
    style: "auto",
    reference: "inspiration",
    revision: 0,
    ...options,
  };
}
export function routeFromHash(hash) {
  const [, page, id] = hash.replace(/^#/, "").split("/");
  return {
    page: ["home", "create", "templates", "projects", "edit"].includes(page)
      ? page
      : "home",
    id: id || "",
  };
}
export function completeTask(state, job) {
  if (state.applied === job.id) return state;
  const task = state.task;
  if (task && task.id !== job.id) return state;
  const candidates = job.result?.candidates || [];
  if (!task || !candidates.length)
    return { ...state, task: null, applied: job.id };
  const version = {
    id: job.id,
    label: task.operation,
    candidates,
    createdAt: new Date().toISOString(),
  };
  const existing = state.projects.find((p) => p.id === task.projectId);
  const project = {
    ...(existing || { id: task.projectId, title: task.title, versions: [] }),
    versions: [],
  };
  project.versions = [...(existing?.versions || []), version];
  project.selected = candidates[0].id;
  project.versionId = version.id;
  return {
    ...state,
    applied: job.id,
    task: null,
    projects: existing
      ? state.projects.map((p) => (p.id === project.id ? project : p))
      : [project, ...state.projects],
    lastCompleted: { projectId: project.id, title: project.title },
    drafts: state.drafts.filter(
      (d) =>
        d.id !== task.draftId ||
        (d.revision || 0) !== (task.draftRevision || 0),
    ),
  };
}

export function normalizeStudio(state) {
  return {
    ...state,
    drafts: (state.drafts?.length ? [resumeCreation(state)] : []).map((d) => ({
      ...d,
      inputs: d.inputs || {},
      createdAt: d.createdAt || d.updatedAt || null,
    })),
  };
}
export function draftName(draft, lang = "zh") {
  const copy = (en, zh) => lang === "en" ? en : zh;
  if (draft.title?.trim()) return draft.title.trim();
  const d = new Date(draft.createdAt || 0);
  if (!Number.isFinite(d.getTime()) || !draft.createdAt)
    return `${copy("Design · Earlier draft", "作品 · 较早创建")} ${draft.id?.slice(-4) || ""}`;
  const pad = (v) => String(v).padStart(2, "0");
  return `${copy("Design", "作品")} · ${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
}
export function mergeDraft(draft, patch) {
  const value = typeof patch === "function" ? patch(draft) : patch;
  return {
    ...draft,
    ...value,
    updatedAt: new Date().toISOString(),
    revision: (draft.revision || 0) + 1,
  };
}

// The storage key stays compatible; only one unfinished creation is resumed.
export function resumeCreation(state, options = {}) {
  const current = [...(state.drafts || [])].sort((a, b) =>
    Date.parse(b.updatedAt || b.createdAt || 0) - Date.parse(a.updatedAt || a.createdAt || 0)
  ).find((d) => Object.values(d.inputs || {}).some(Boolean)) || state.drafts?.[0];
  if (!current) return newDraft(options);
  return Object.keys(options).length ? mergeDraft(current, options) : current;
}
