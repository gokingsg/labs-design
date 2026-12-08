export function createLifecycle() {
  const controller = new AbortController();
  const observers = new Set();
  const disposers = [];
  return {
    signal: controller.signal,
    listen(target, name, listener, options) {
      target?.addEventListener(name, listener, { ...options, signal: controller.signal });
    },
    watch(observer, element) {
      if (!element) return;
      observer.observe(element);
      observers.add(observer);
    },
    onDispose(callback) {
      if (callback) disposers.push(callback);
    },
    dispose() {
      controller.abort();
      for (const observer of observers) observer.disconnect();
      for (const callback of disposers) callback();
    },
  };
}
