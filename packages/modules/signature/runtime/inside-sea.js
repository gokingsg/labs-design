let runtimePromise;

function loadRuntime(src) {
  if (globalThis.SeaCloudInsideRuntime) return Promise.resolve(globalThis.SeaCloudInsideRuntime);
  runtimePromise ??= new Promise((resolve, reject) => {
    const script = document.createElement("script");
    script.src = src;
    script.async = true;
    script.onload = () => {
      if (globalThis.SeaCloudInsideRuntime) resolve(globalThis.SeaCloudInsideRuntime);
      else reject(new Error("The gallery runtime did not initialize."));
    };
    script.onerror = () => {
      script.remove();
      reject(new Error("The gallery runtime could not be loaded."));
    };
    document.head.append(script);
  }).catch((error) => {
    runtimePromise = undefined;
    throw error;
  });
  return runtimePromise;
}

export function mountInside(gallery, { listen, watch, signal, onDispose }, root) {
  const src = root.dataset.insideRuntime;
  const manual = gallery.querySelector(".inside-manual");
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  if (!src || !manual || !window.WebGL2RenderingContext) return;
  let active = false;
  let mount;
  let ready;

  function load() {
    ready ??= loadRuntime(src).then((runtime) => {
      if (!signal.aborted) mount = runtime.mountGallery(gallery);
      return mount;
    }).catch(() => {
      ready = undefined;
      manual.hidden = true;
    });
    return ready;
  }

  function check() {
    if (active && !reduced.matches) void load();
  }

  manual.hidden = false;
  listen(manual, "click", async () => (await load())?.enableInput?.());
  listen(reduced, "change", check);
  watch(new IntersectionObserver(([entry]) => {
    active = entry.isIntersecting;
    check();
  }, { rootMargin: "400px" }), gallery);
  onDispose(() => {
    mount?.dispose();
    manual.hidden = true;
  });
}
