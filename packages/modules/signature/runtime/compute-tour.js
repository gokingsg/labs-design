import { createServiceMap } from "../../compute-selector/service-map.js";
let tourId = 0;
export function mountComputeTour(tour, { listen, watch, signal, onDispose }, root) {
  const chapters = [...tour.querySelectorAll(".tour-chapter")];
  const illustration = tour.querySelector(".system-map");
  const header = root.querySelector(".mast");
  const compact = matchMedia("(max-width: 760px), (max-width: 900px) and (orientation: portrait), (max-height: 520px)");
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  const tourEnd = 2.4;
  if (!illustration || chapters.length !== 3) return;
  const prefix = "tour-" + (++tourId);
  let desktopMap;
  const mobileMaps = new Map();
  const mobileFigures = chapters.map((chapter) => chapter.querySelector(".inline-map"));
  const mobileIllustrations = mobileFigures.map((figure) => figure.querySelector(":scope > svg"));
  const descriptions = mobileIllustrations.map((svg) => svg.getAttribute("aria-label"));
  const desktopDrawing = () => desktopMap ??= createServiceMap(illustration, prefix);
  function mobileDrawing(index) {
    if (!mobileMaps.has(index)) {
      const svg = mobileIllustrations[index];
      const draw = createServiceMap(svg, "mobile-" + prefix + "-" + index);
      draw(index, false);
      mobileMaps.set(index, draw);
    }
    return mobileMaps.get(index);
  }
  const traceStops = [[0, 0.42, 0.54, 0.92], [0, 0.42, 1], [0, 0.16, 1]];
  const examples = chapters.map((chapter, index) => {
    const labels = JSON.parse(chapter.dataset.traceSteps || "[]");
    return {
      name: chapter.querySelector(".flow-label").textContent,
      action: chapter.querySelector(".trace-flow span").textContent,
      steps: traceStops[index].map((stop, step) => [stop, labels[step] ?? labels.at(-1) ?? ""]),
    };
  });
  let stops = [],
    frame = 0,
    active = -1,
    previous = -1,
    playback = null;
  const desktopFigure = illustration.closest("figure");
  function describe(figure, index, status) {
    figure.querySelector(".flow-label").textContent =
      status || examples[index].name;
    figure.querySelector(".trace-flow span").textContent =
      examples[index].action;
  }
  function cancelExample() {
    if (!playback) return;
    cancelAnimationFrame(playback.frame);
    describe(playback.figure, playback.index);
    playback.figure.querySelector(".trace-feedback").textContent = "";
    playback = null;
    previous = -1;
  }
  function playExample(figure, index) {
    cancelExample();
    const draw = figure === desktopFigure ? desktopDrawing() : mobileDrawing(index);
    if (!draw) return;
    const started = performance.now(),
      example = examples[index];
    playback = { figure, index, frame: 0 };
    function advance(time) {
      const progress = reduced.matches
        ? 1
        : Math.min(1, (time - started) / 2100);
      draw(index, !reduced.matches, progress);
      const [, status] = example.steps.findLast(([start]) => progress >= start);
      describe(figure, index, status);
      if (progress < 1) playback.frame = requestAnimationFrame(advance);
      else figure.querySelector(".trace-feedback").textContent = status;
    }
    advance(started);
  }
  tour.querySelectorAll(".trace-flow").forEach((button) =>
    listen(button, "click", () => {
      const figure = button.closest("figure");
      playExample(
        figure,
        figure === desktopFigure
          ? Math.max(0, active)
          : Number(figure.dataset.mini),
      );
    }),
  );

  function measure() {
    const mastHeight = header?.getBoundingClientRect().height ?? 0;
    // Use the reading line below the site header, in document coordinates.
    const offset = compact.matches
      ? mastHeight + innerHeight * 0.15
      : mastHeight + (innerHeight - mastHeight) * 0.46;
    stops = chapters.map((chapter, index) => {
      // The opening frame starts when the tour meets the header.
      if (index === 0)
        return Math.max(
          0,
          tour.getBoundingClientRect().top + scrollY - mastHeight,
        );
      const rect = chapter.getBoundingClientRect();
      const copy = chapter
        .querySelector(".chapter-copy")
        .getBoundingClientRect();
      return compact.matches
        ? rect.top + scrollY - offset
        : copy.top + scrollY + copy.height * 0.48 - offset;
    });
    if (compact.matches && !mobileMaps.size) mobileDrawing(0);
    cancelExample();
    previous = -1;
    queue();
  }
  function update() {
    frame = 0;
    const y = scrollY;
    const base = y < stops[1] ? 0 : 1;
    const interval = Math.max(1, stops[base + 1] - stops[base]);
    const position = Math.min(
      tourEnd,
      Math.max(0, base + (y - stops[base]) / interval),
    );
    const index = Math.min(
      2,
      Math.floor(position + (compact.matches ? 0.22 : 0.48)),
    );
    if (active !== index) {
      active = index;
      describe(desktopFigure, index);
      illustration.setAttribute("aria-label", descriptions[index]);
    }
    if (Math.abs(position - previous) < 0.0001) return;
    previous = position;
    if (compact.matches) {
      for (const [i, draw] of mobileMaps) {
        const local = Math.min(0.32, Math.max(0, position - i));
        draw(i + local, !reduced.matches);
      }
    } else desktopDrawing()(position, !reduced.matches);
  }
  function queue() {
    if (!frame) frame = requestAnimationFrame(update);
  }
  listen(window,
    "scroll",
    () => {
      cancelExample();
      queue();
    },
    { passive: true },
  );
  listen(window, "resize", measure);
  listen(window, "pageshow", measure);
  listen(compact, "change", measure);
  listen(reduced, "change", measure);
  const nearby = new IntersectionObserver((entries) => {
    if (!compact.matches) return;
    for (const entry of entries) {
      if (!entry.isIntersecting) continue;
      const index = mobileFigures.indexOf(entry.target);
      mobileDrawing(index);
    }
    previous = -1;
    queue();
  }, { rootMargin: "240px" });
  for (const figure of mobileFigures) watch(nearby, figure);
  watch(new ResizeObserver(measure), tour.querySelector(".tour-chapters"));
  void document.fonts.ready.then(() => { if (!signal.aborted) measure(); });
  onDispose(() => {
    cancelExample();
    cancelAnimationFrame(frame);
  });
  measure();
}
