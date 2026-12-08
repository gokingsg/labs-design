import { createLifecycle } from "./lifecycle.js";
import { mountChrome } from "./chrome.js";
import { mountSectionMotion } from "./section-motion.js";
import { mountComputeTour } from "./compute-tour.js";
import { mountModelServices } from "./model-services.js";
import { mountTopology } from "./infra-topology.js";
import { mountInside } from "./inside-sea.js";
import { mountWorkflow } from "./workflow.js";

const deferredControllers = [
  [".ms-section", mountModelServices],
  [".infra-section", mountTopology],
  [".note-lab", mountWorkflow],
];

function mountNearViewport(section, mount, lifecycle, root) {
  let started = false;
  function start() {
    if (started || lifecycle.signal.aborted) return;
    started = true;
    observer.disconnect();
    mount(section, lifecycle, root);
  }
  const observer = new IntersectionObserver(([entry]) => {
    if (entry.isIntersecting) start();
  }, { rootMargin: "400px" });

  lifecycle.watch(observer, section);
  lifecycle.listen(section, "focusin", start, { once: true, capture: true });
  lifecycle.listen(section, "pointerenter", start, { once: true, capture: true });
  lifecycle.listen(section, "pointerdown", start, { once: true, capture: true });
  lifecycle.listen(section, "click", start, { once: true, capture: true });
}

export function mountSignature(root) {
  const lifecycle = createLifecycle();
  mountChrome(root, lifecycle);
  mountSectionMotion(root, lifecycle);
  for (const tour of root.querySelectorAll(".tour")) mountComputeTour(tour, lifecycle, root);
  for (const gallery of root.querySelectorAll("#inside-sea")) mountInside(gallery, lifecycle, root);
  for (const [selector, mount] of deferredControllers) {
    for (const section of root.querySelectorAll(selector)) mountNearViewport(section, mount, lifecycle, root);
  }

  return lifecycle.dispose;
}
