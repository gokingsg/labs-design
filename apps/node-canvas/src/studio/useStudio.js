import { tr } from '../i18n.js';
import { useEffect, useRef, useState } from "react";
import { service } from "../flow/serviceClient.js";
import {
  loadStudio,
  saveStudio,
  completeTask,
  routeFromHash,
  mergeDraft,
  resumeCreation,
} from "./store.js";
export function useStudio(active) {
  const [state, setState] = useState(null),
    [route, setRoute] = useState(() => routeFromHash(location.hash)),
    [workflows, setWorkflows] = useState([]),
    [job, setJob] = useState(null),
    [error, setError] = useState(""),
    [pollError, setPollError] = useState(""),
    [storageError, setStorageError] = useState(""),
    [pending, setPending] = useState(false),
    [loading, setLoading] = useState(true);
  const lock = useRef(false);
  const storageReady = useRef(false);
  useEffect(() => {
    let cancelled = false;
    loadStudio()
      .then((value) => {
        if (!cancelled) {
          storageReady.current = true;
          setState(value);
        }
      })
      .catch(() => {
        if (cancelled) return;
        setStorageError(tr("Local storage is unavailable. Reloading will discard the current inputs.", "本地存储不可用，刷新会丢失本次输入。"));
        setState({ projects: [], drafts: [], task: null, applied: "" });
      });
    return () => {
      cancelled = true;
    };
  }, []);
  useEffect(() => {
    if (state && storageReady.current)
      saveStudio(state).catch(() =>
        setStorageError(tr("Local saving failed. Download the original image before reloading.", "本地保存失败，请先保存已生成的原图，避免刷新。")),
      );
  }, [state]);
  useEffect(() => {
    const change = () => setRoute(routeFromHash(location.hash));
    window.addEventListener("hashchange", change);
    return () => window.removeEventListener("hashchange", change);
  }, []);
  function navigate(page, id = "") {
    location.hash = `studio/${page}${id ? "/" + id : ""}`;
  }
  async function refreshWorkflows() {
    setLoading(true);
    try {
      const r = await service("/api/workflows");
      setWorkflows(r.items.filter((w) => w.versions.length));
      setError("");
    } catch (e) {
      setError(e.message);
    } finally {
      setLoading(false);
    }
  }
  useEffect(() => {
    if (active) refreshWorkflows();
  }, [active]);
  const taskId = state?.task?.id;
  useEffect(() => {
    if (!taskId) {
      setJob(null);
      return;
    }
    let stop = false,
      timer;
    async function poll() {
      try {
        const j = await service("/api/jobs/" + taskId);
        if (stop) return;
        setJob(j);
        setPollError("");
        if (j.status === "succeeded") {
          setState((s) => completeTask(s, j));
          return;
        }
        if (j.status === "failed") {
          setError(j.error || tr("The design did not finish. Return to the creation page and try again.", "创作未完成，请返回创建页面重试。"));
          setState((s) => ({ ...s, task: null }));
          return;
        }
        timer = setTimeout(poll, 1300);
      } catch (e) {
        if (stop) return;
        setPollError(e.message);
        if (e.status === 404) setState((s) => ({ ...s, task: null }));
        else timer = setTimeout(poll, 3500);
      }
    }
    poll();
    return () => {
      stop = true;
      clearTimeout(timer);
    };
  }, [taskId]);
  function start(options = {}) {
    const draft = resumeCreation(state, options);
    setState((s) => ({ ...s, drafts: [draft], lastCompleted: null }));
    setError("");
    navigate("create", draft.id);
  }
  useEffect(() => {
    if (state && route.page === "create" && !state.drafts.some((d) => d.id === route.id)) {
      const draft = resumeCreation(state);
      setState((s) => ({ ...s, drafts: [draft] }));
      navigate("create", draft.id);
    }
  }, [state, route.page, route.id]);
  function updateDraft(id, patch) {
    setState((s) => ({
      ...s,
      drafts: s.drafts.map((d) => (d.id === id ? mergeDraft(d, patch) : d)),
    }));
  }
  function updateProject(id, patch) {
    setState((s) => ({
      ...s,
      projects: s.projects.map((p) => (p.id === id ? { ...p, ...patch } : p)),
    }));
  }
  async function submit({
    workflowId,
    version,
    inputs,
    projectId,
    title,
    operation,
    draftId,
  }) {
    if (lock.current || state.task) return;
    lock.current = true;
    setPending(true);
    setError("");
    try {
      const j = await service(`/api/workflows/${workflowId}/runs`, {
        version,
        inputs,
        requestId: crypto.randomUUID(),
      });
      const task = {
        id: j.id,
        projectId: projectId || crypto.randomUUID(),
        title,
        operation,
        draftId,
        draftRevision:
          state.drafts.find((d) => d.id === draftId)?.revision || 0,
      };
      setJob(j);
      setState((s) => ({ ...s, task }));
      navigate("edit", task.projectId);
    } catch (e) {
      setError(e.message);
    } finally {
      lock.current = false;
      setPending(false);
    }
  }
  return {
    state,
    route,
    workflows,
    job,
    error: error || pollError,
    storageError,
    pending,
    loading,
    start,
    navigate,
    updateDraft,
    updateProject,
    submit,
    setError: (value) => {
      setError(value);
      if (!value) setPollError("");
    },
    refreshWorkflows,
  };
}
