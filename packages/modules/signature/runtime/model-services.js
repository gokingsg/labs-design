// The same ports, GPU chassis and three routes stay mounted for all four services.
const geometryByService = {
  shared: {
    icons: ["app", "app", "output"],
    // Each outer port has a centre, footprint, corner radius and visibility.
    ports: [
      [65, 65, 61, 49, 8, 1],
      [65, 159, 61, 49, 8, 1],
      [533, 120, 59, 56, 9, 1],
    ],
    // Centre, top-face half width and depth, blade height, air gap, die width.
    core: [302, 141, 79, 32, 12, 4, 26],
  },
  dedicated: {
    icons: ["app", "app", "output"],
    ports: [
      [70, 104, 69, 55, 9, 1],
      [70, 104, 69, 55, 9, 0],
      [531, 105, 61, 55, 9, 1],
    ],
    core: [293, 157, 88, 34, 11, 9, 31],
  },
  byom: {
    icons: ["weights", "weights", "endpoint"],
    ports: [
      [75, 148, 62, 63, 16, 1],
      [75, 148, 62, 63, 16, 0],
      [529, 90, 66, 52, 12, 1],
    ],
    core: [306, 131, 71, 35, 13, 5, 29],
  },
  training: {
    icons: ["weights", "data", "weights"],
    ports: [
      [72, 60, 60, 61, 15, 1],
      [88, 162, 66, 51, 13, 1],
      [535, 140, 61, 60, 15, 1],
    ],
    core: [316, 147, 78, 37, 11, 6, 35],
  },
};
export function mountModelServices(section, { listen, watch, onDispose }) {
  const map = section.querySelector(".ms-map");
  const core = map.querySelector(".ms-core");
  const portRoot = map.querySelector(".ms-ports");
  const signalRoot = map.querySelector(".ms-signals");
  const buttons = [...section.querySelectorAll("[data-service]")].filter((button) =>
    Object.hasOwn(geometryByService, button.dataset.service));
  if (!buttons.length) return;
  const services = Object.fromEntries(buttons.map((button) => {
    const { service, headline, description, fit, unit, route, diagram, input, secondaryInput, output, core } = button.dataset;
    return [service, {
      ...geometryByService[service],
      title: headline ?? "", description: description ?? "", fit: fit ?? "", unit: unit ?? "",
      route: route ?? "", diagram: diagram ?? "", labels: [input ?? "", secondaryInput ?? "", output ?? "", core ?? ""],
    }];
  }));
  const nearZero = 0.0001;
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  const svgNS = "http://www.w3.org/2000/svg";
  function element(tag, parent, attrs = {}) {
    const el = document.createElementNS(svgNS, tag);
    for (const [key, value] of Object.entries(attrs)) el.setAttribute(key, value);
    parent.append(el);
    return el;
  }
  const wires = Array.from({ length: 3 }, () =>
    element("path", map.querySelector(".ms-wires")),
  );
  const trays = Array.from({ length: 3 }, () => ({
    side: element("path", core, {
      fill: "url(#ms-side)",
      stroke: "var(--color-signature-d5eaff)",
      "stroke-width": 1,
    }),
    front: element("path", core, {
      fill: "var(--color-signature-5b9bff)",
      stroke: "var(--color-signature-d5eaff)",
      "stroke-width": 1,
    }),
    lid: element("path", core, {
      fill: "url(#ms-lid)",
      stroke: "var(--color-white)",
      "stroke-width": 1.2,
    }),
    vents: element("path", core, {
      stroke: "var(--color-signature-2254cc)",
      "stroke-width": 2.2,
      "stroke-linecap": "round",
      fill: "none",
    }),
    lights: element("path", core, {
      stroke: "var(--color-white)",
      "stroke-width": 2.7,
      "stroke-linecap": "round",
      fill: "none",
    }),
  }));
  const dieFrame = element("path", core, {
    fill: "var(--color-signature-72b1ff)",
    stroke: "var(--color-signature-3979dc)",
    "stroke-width": 1,
  });
  const die = element("path", core, {
    fill: "url(#ms-die)",
    stroke: "var(--color-white)",
    "stroke-width": 1.1,
  });
  const traces = element("path", core, {
    stroke: "var(--color-signature-d3ecff)",
    "stroke-width": 1.4,
    fill: "none",
  });
  const coreLabel = element("text", core, { class: "ms-core-label" });
  const ports = Array.from({ length: 3 }, () => {
    const g = element("g", portRoot);
    const halo = element("rect", g, {
      fill: "none",
      stroke: "var(--color-signature-99c9ff)",
      "stroke-opacity": 0.57,
    });
    const body = element("rect", g, { class: "ms-port-body" });
    const glyph = element("g", g, { class: "ms-port-icon" });
    const icons = ["app", "weights", "data", "endpoint", "output"].map((name) =>
      element("use", glyph, {
        href: "#ms-icon-" + name,
        "data-icon": name,
        opacity: 0,
      }),
    );
    return {
      g,
      halo,
      body,
      icons,
      label: element("text", g, { class: "ms-port-label" }),
    };
  });
  const signals = wires.map(() => {
    const group = element("g", signalRoot);
    element("circle", group, { r: 8, fill: "var(--color-signature-a9daff)", opacity: 0.35 });
    element("circle", group, { r: 3.6, fill: "var(--color-white)" });
    return group;
  });
  const translate = (x, y) => `translate(${x} ${y})`;
  const polygon = (points) =>
    "M" + points.map(([x, y]) => x + " " + y).join(" L") + "Z";
  const blend = (a, b, t) => a.map((n, i) => n + (b[i] - n) * t);
  function chassis([x, y, w, d, h, gap, chip]) {
    core.setAttribute("transform", translate(x, y));
    trays.forEach(({ side, front, lid, vents, lights }, i) => {
      const v = -i * (h + gap);
      const left = [-w, v],
        back = [0, v - d],
        right = [w, v],
        tip = [0, v + d];
      side.setAttribute("d", polygon([left, tip, [0, v + d + h], [-w, v + h]]));
      front.setAttribute("d", polygon([tip, right, [w, v + h], [0, v + d + h]]));
      lid.setAttribute("d", polygon([left, back, right, tip]));
      let grille = "";
      for (let n = 0; n < 7; n++) {
        const fraction = 0.16 + n * 0.073;
        grille += `M${-w + w * fraction} ${v + d * fraction + h * 0.32}v${h * 0.35}`;
      }
      vents.setAttribute("d", grille);
      lights.setAttribute(
        "d",
        `M${w * 0.55} ${v + d * 0.45 + h * 0.52}l${w * 0.13} ${-d * 0.13}m${w * 0.06} ${-d * 0.06}l${w * 0.03} ${-d * 0.03}`,
      );
    });
    const top = -2 * (h + gap);
    function tile(width, depth) {
      return polygon([
        [-width, top],
        [0, top - depth],
        [width, top],
        [0, top + depth],
      ]);
    }
    dieFrame.setAttribute("d", tile(chip + 6, ((chip + 6) * d) / w));
    die.setAttribute("d", tile(chip, (chip * d) / w));
    const lanes = [];
    for (const s of [-1, 1])
      for (let n = 0; n < 4; n++) {
        const i = 0.19 + n * 0.16;
        const sx = s * chip * i,
          sy = top + ((chip * d) / w) * (1 - i);
        lanes.push(`M${sx} ${sy}l${s * 5} ${(5 * d) / w}h${s * (4 + n * 2)}`);
      }
    traces.setAttribute("d", lanes.join(""));
    coreLabel.setAttribute("y", d + h + 25);
    // Contacts lie on the front-left and front-right faces of the chassis.
    return [
      [x - w * 0.9, y + d * 0.1 + h * 0.47],
      [x - w * 0.8, y + d * 0.2 + h * 0.47],
      [x + w * 0.9, y - (h + gap) + d * 0.1 + h * 0.47],
    ];
  }

  let curves = [];
  function draw({ ports: poses, core: dimensions }) {
    const sockets = chassis(dimensions);
    curves = poses.map(([x, y, w, h, r, opacity], i) => {
      const { g, halo, body, label } = ports[i];
      g.setAttribute("transform", translate(x, y));
      g.setAttribute("opacity", opacity);
      [halo, body].forEach((shape, j) => {
        const extra = j === 0 ? 4 : 0;
        shape.setAttribute("x", -w / 2 - extra);
        shape.setAttribute("y", -h / 2 - extra);
        shape.setAttribute("width", w + extra * 2);
        shape.setAttribute("height", h + extra * 2);
        shape.setAttribute("rx", r + extra);
      });
      label.setAttribute("y", h / 2 + 22);
      const output = i === 2;
      const [sx, sy] = output ? sockets[i] : [x + w / 2, y];
      const [ex, ey] = output ? [x - w / 2, y] : sockets[i];
      const reach = (ex - sx) * 0.52;
      const points = [sx, sy, sx + reach, sy, ex - reach, ey, ex, ey];
      wires[i].setAttribute("d", `M${sx} ${sy} C${points.slice(2).join(" ")}`);
      wires[i].setAttribute("opacity", opacity);
      signals[i].setAttribute("opacity", opacity);
      return points;
    });
  }
  function flow(phase) {
    curves.forEach(([x0, y0, x1, y1, x2, y2, x3, y3], i) => {
      const t = (phase + [0, 0.47, 0.24][i]) % 1,
        u = 1 - t;
      const x =
        u ** 3 * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t ** 3 * x3;
      const y =
        u ** 3 * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t ** 3 * y3;
      signals[i].setAttribute("transform", translate(x, y));
    });
  }
  const computed = getComputedStyle(section);
  function timeToken(name, fallback) {
    const v = computed.getPropertyValue(name).trim();
    return v ? parseFloat(v) * (v.endsWith("ms") ? 1 : 1000) : fallback;
  }
  const flowDuration = timeToken("--motion-data-flow", 2500);
  const easing = computed.getPropertyValue("--ease-standard").trim() || "ease";
  const panel = section.querySelector(".ms-workbench"),
    copy = section.querySelector(".ms-brief");
  const flowControl = section.querySelector(".ms-flow-control");
  let selected = "",
    geometry,
    transition,
    textAnimation,
    frame = 0,
    visible = false,
    paused = false,
    previousTime = 0,
    phase = 0.16;
  function finishMorph() {
    if (!transition) return;
    geometry = transition.to;
    transition.clock.cancel();
    transition = null;
    draw(geometry);
  }
  function queue() {
    if (
      visible &&
      !document.hidden &&
      !reduced.matches &&
      !frame &&
      (transition || !paused)
    )
      frame = requestAnimationFrame(tick);
  }
  function tick(time) {
    frame = 0;
    if (!visible || document.hidden) return;
    if (transition) {
      const t = transition.clock.effect.getComputedTiming().progress ?? 0;
      if (t >= 1 - nearZero) finishMorph();
      else {
        geometry = {
          ports: transition.from.ports.map((port, i) =>
            blend(port, transition.to.ports[i], t),
          ),
          core: blend(transition.from.core, transition.to.core, t),
        };
        draw(geometry);
      }
    }
    if (!paused && previousTime)
      phase = (phase + (time - previousTime) / flowDuration) % 1;
    previousTime = time;
    flow(phase);
    queue();
  }
  function select(key, animate = true) {
    const service = services[key];
    if (!service || key === selected) return;
    selected = key;
    const button = buttons.find((b) => b.dataset.service === key);
    buttons.forEach((b) => {
      const active = b === button;
      b.setAttribute("aria-selected", active);
      b.tabIndex = active ? 0 : -1;
    });
    button.parentElement.style.setProperty(
      "--active-service",
      buttons.indexOf(button),
    );
    panel.setAttribute("aria-labelledby", button.id);
    section.querySelector(".ms-title").textContent = service.title;
    section.querySelector(".ms-description").textContent = service.description;
    section.querySelector(".ms-fit").textContent = service.fit;
    section.querySelector(".ms-unit").textContent = service.unit;
    section.querySelector(".ms-route-name").textContent = service.route;
    map.querySelector("title").textContent = button.textContent;
    map.querySelector("desc").textContent = service.diagram;
    ports.forEach(({ icons, label }, i) => {
      icons.forEach((icon) =>
        icon.setAttribute(
          "opacity",
          Number(icon.dataset.icon === service.icons[i]),
        ),
      );
      label.textContent = service.labels[i];
    });
    coreLabel.textContent = service.labels[3];
    const target = { ports: service.ports, core: service.core };
    transition?.clock.cancel();
    transition = null;
    textAnimation?.cancel();
    if (animate && geometry && visible && !document.hidden && !reduced.matches) {
      // Sample the browser's token-defined easing for both vertices and sockets.
      const morphDuration = Math.min(300, timeToken("--motion-change", 260));
      const timing = { duration: morphDuration, easing, fill: "both" };
      transition = { from: geometry, to: target, clock: map.animate([], timing) };
      textAnimation = copy.animate(
        [
          { opacity: 0.4, transform: "translateY(3px)" },
          { opacity: 1, transform: "none" },
        ],
        { duration: morphDuration, easing },
      );
    } else {
      geometry = target;
      draw(geometry);
      flow(phase);
    }
    queue();
  }
  function selectFromHash() {
    const key = location.hash.replace(/^#service-/, "");
    if (Object.hasOwn(services, key)) {
      select(key, false);
      section.scrollIntoView({ block: "start", behavior: "instant" });
      return true;
    }
    return false;
  }
  buttons.forEach((button, i) => {
    listen(button, "click", () => select(button.dataset.service));
    listen(button, "keydown", (event) => {
      const next = {
        ArrowRight: (i + 1) % buttons.length,
        ArrowDown: (i + 1) % buttons.length,
        ArrowLeft: (i + buttons.length - 1) % buttons.length,
        ArrowUp: (i + buttons.length - 1) % buttons.length,
        Home: 0,
        End: buttons.length - 1,
      }[event.key];
      if (next === undefined) return;
      event.preventDefault();
      buttons[next].focus();
      select(buttons[next].dataset.service);
    });
  });
  listen(flowControl, "click", () => {
    paused = !paused;
    previousTime = 0;
    flowControl.setAttribute("aria-pressed", paused);
    flowControl.querySelector(".ms-control-label").textContent = paused
      ? "Resume flow"
      : "Pause flow";
    queue();
  });
  function syncMotion() {
    previousTime = 0;
    if (frame) cancelAnimationFrame(frame);
    frame = 0;
    if (!visible || document.hidden || reduced.matches) {
      finishMorph();
      textAnimation?.cancel();
      flow(phase);
    }
    queue();
  }
  watch(new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    syncMotion();
  }), map);
  listen(reduced, "change", syncMotion);
  listen(document, "visibilitychange", syncMotion);
  listen(window, "hashchange", selectFromHash);
  if (!selectFromHash()) select(buttons[0].dataset.service, false);
  onDispose(() => {
    cancelAnimationFrame(frame);
    transition?.clock.cancel();
    textAnimation?.cancel();
    for (const layer of map.querySelectorAll(".ms-wires, .ms-core, .ms-ports, .ms-signals")) layer.replaceChildren();
  });
}
