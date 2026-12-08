import { createStudy, drawStudy, sizeStudy } from "./render.js";
import { createTurntable } from "./turntable.js";
import { createLifecycle } from "../lifecycle.js";

const reduced = matchMedia("(prefers-reduced-motion: reduce)");
const limit = (value, min, max) => Math.max(min, Math.min(max, value));

function mountStage(stage, { listen, watch, onDispose }) {
  const canvas = stage.querySelector("canvas");
  const divider = stage.querySelector(".inside-divider");
  const product = stage.dataset.model === "product";
  const motor = product ? createTurntable(invalidate) : null;
  let split = Number(divider.getAttribute("aria-valuenow"));
  let angle = 0;
  let study = null;
  let visible = false;
  let unavailable = false;
  let manual = false;
  let focusOnActivation = false;
  let running = false;
  let frame = 0;
  let drag = null;

  function canDraw() {
    return (
      visible &&
      !unavailable &&
      !document.hidden &&
      (!reduced.matches || manual)
    );
  }

  function suspend() {
    cancelAnimationFrame(frame);
    frame = 0;
    motor?.stop();
    drag = null;
    running = false;
    stage.removeAttribute("data-turning");
  }

  function showPoster() {
    suspend();
    stage.removeAttribute("data-live");
    canvas.tabIndex = divider.tabIndex = -1;
  }

  function startIdle(speed = 0) {
    if (motor && canDraw() && !reduced.matches && !drag) motor.release(speed);
  }

  function draw(now) {
    frame = 0;
    if (!canDraw()) return;
    if (!study) {
      try {
        const context = canvas.getContext("webgl2", {
          antialias: true,
          alpha: false,
        });
        if (!context) throw new Error("WebGL unavailable");
        study = createStudy(canvas, stage.dataset.model, context);
      } catch {
        unavailable = true;
        stage.dataset.unavailable = "";
        showPoster();
        return;
      }
    }
    if (!stage.clientWidth || !stage.clientHeight) return;
    sizeStudy(
      study,
      stage.clientWidth,
      stage.clientHeight,
      window.devicePixelRatio || 1,
    );
    const step = motor?.advance(now);
    if (step) updateAngle(angle + step);
    drawStudy(study, split, angle);
    stage.dataset.live = "";
    canvas.tabIndex = divider.tabIndex = 0;
    if (!running) {
      running = true;
      startIdle();
      if (focusOnActivation) {
        focusOnActivation = false;
        canvas.focus({ preventScroll: true });
      }
    }
  }

  function invalidate() {
    if (canDraw() && !frame) frame = requestAnimationFrame(draw);
  }

  function setSplit(value) {
    split = limit(Math.round(value), 0, 100);
    stage.style.setProperty("--split", split + "%");
    divider.setAttribute("aria-valuenow", split);
    divider.setAttribute(
      "aria-valuetext",
      split +
        "% " +
        stage.dataset.left +
        ", " +
        (100 - split) +
        "% " +
        stage.dataset.right,
    );
    invalidate();
  }

  function updateAngle(value) {
    angle = product ? value : limit(value, -25, 25);
    const heading = product
      ? ((Math.round(angle) % 360) + 360) % 360
      : Math.round(angle);
    if (canvas.getAttribute("aria-valuenow") !== String(heading)) {
      canvas.setAttribute("aria-valuenow", heading);
      canvas.setAttribute("aria-valuetext", heading + " degrees");
    }
  }

  function splitAt(e) {
    const rect = stage.getBoundingClientRect();
    setSplit(((e.clientX - rect.left) * 100) / rect.width);
  }

  function turnAt(e) {
    const next =
      drag.angle + ((e.clientX - drag.x) / drag.width) * (product ? 360 : 100);
    const dt = e.timeStamp - drag.time;
    if (dt > 0 && angle !== next) {
      drag.speed = (next - angle) / dt;
      drag.time = e.timeStamp;
    }
    updateAngle(next);
    invalidate();
  }

  listen(stage, "pointerdown", (e) => {
    if (
      !stage.hasAttribute("data-live") ||
      drag ||
      !e.isPrimary ||
      e.button !== 0
    )
      return;
    const comparing = divider.contains(e.target);
    const control = comparing ? divider : canvas;
    motor?.stop();
    drag = {
      id: e.pointerId,
      comparing,
      x: e.clientX,
      angle,
      width: stage.getBoundingClientRect().width,
      speed: 0,
      time: e.timeStamp,
    };
    control.focus({ preventScroll: true });
    control.setPointerCapture(e.pointerId);
    if (comparing) splitAt(e);
    else if (product) stage.dataset.turning = "";
  });

  listen(stage, "pointermove", (e) => {
    if (drag?.id !== e.pointerId) return;
    if (drag.comparing) splitAt(e);
    else turnAt(e);
  });

  for (const event of ["pointerup", "pointercancel", "lostpointercapture"]) {
    listen(stage, event, (e) => {
      if (drag?.id !== e.pointerId) return;
      let speed = 0;
      if (product && !drag.comparing && event === "pointerup") {
        turnAt(e);
        if (e.timeStamp - drag.time < 100) speed = drag.speed;
      }
      drag = null;
      stage.removeAttribute("data-turning");
      startIdle(speed);
    });
  }

  for (const control of [canvas, divider]) {
    listen(control, "focus", () => startIdle());
    listen(control, "keydown", (e) => {
      const rotating = control === canvas;
      const current = rotating ? angle : split;
      const delta = rotating ? (product ? 15 : 5) : e.shiftKey ? 5 : 1;
      const values = {
        ArrowLeft: current - delta,
        ArrowDown: current - delta,
        ArrowRight: current + delta,
        ArrowUp: current + delta,
        Home: rotating && !product ? -25 : 0,
        End: rotating ? (product ? 359 : 25) : 100,
        PageUp: current + 10,
        PageDown: current - 10,
      };
      if (!(e.key in values)) return;
      e.preventDefault();
      if (rotating) {
        updateAngle(values[e.key]);
        invalidate();
      } else setSplit(values[e.key]);
      startIdle();
    });
  }

  listen(canvas, "webglcontextlost", (e) => {
    e.preventDefault();
    unavailable = true;
    stage.dataset.unavailable = "";
    showPoster();
  });
  listen(canvas, "webglcontextrestored", () => {
    unavailable = false;
    delete stage.dataset.unavailable;
    invalidate();
  });
  watch(new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    if (visible) invalidate();
    else suspend();
  }), stage);
  watch(new ResizeObserver(invalidate), stage);
  listen(reduced, "change", () => {
    manual = focusOnActivation = false;
    if (reduced.matches) showPoster();
    else invalidate();
  });
  listen(document, "visibilitychange", () => {
    if (document.hidden) suspend();
    else invalidate();
  });
  listen(window, "resize", invalidate, { passive: true });
  setSplit(split);
  onDispose(() => {
    showPoster();
    study?.renderer.dispose();
  });
  if (product)
    return () => {
      manual = focusOnActivation = reduced.matches;
      invalidate();
    };
}

export function mountGallery(gallery) {
  const lifecycle = createLifecycle();
  let enableInput;
  for (const stage of gallery.querySelectorAll("[data-model]")) {
    const activate = mountStage(stage, lifecycle);
    if (activate) enableInput = activate;
  }
  return { enableInput, dispose: lifecycle.dispose };
}
