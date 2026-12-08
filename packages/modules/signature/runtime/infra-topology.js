import {
  add,
  footprint,
  front,
  path3,
  polygon,
  project,
  side,
  slab,
  top,
  translate,
} from "../../compute-selector/isometric.js";

const silver = {
  top: "var(--color-signature-f6faff)",
  front: "var(--color-signature-e5f0ff)",
  side: "var(--color-signature-bbd7fa)",
  edge: "var(--color-signature-d1e1fb)",
};
const deck = {
  top: "var(--color-signature-d4e6fc)",
  front: "var(--color-signature-b3d1f5)",
  side: "var(--color-signature-87b5ea)",
  edge: "var(--color-signature-a6c4f2)",
};
const azure = {
  top: "var(--color-signature-378ffd)",
  front: "var(--color-signature-205bd5)",
  side: "var(--color-signature-1648bb)",
  edge: "var(--color-signature-487ad9)",
};
const trim = {
  top: "var(--color-signature-8cb0d9)",
  front: "var(--color-signature-658cbf)",
  side: "var(--color-signature-5277aa)",
  edge: "var(--color-signature-759bcc)",
};
const blue = "var(--blue)",
  rule = "var(--color-signature-8cafd7)";
const compute = [-174, -14, 0],
  storage = [18, -176, 0],
  network = [20, 22, 0];

function grille(count, spacing, height) {
  return Array.from(
    { length: count },
    (_, i) =>
      `<rect x="${i * spacing}" width="2" height="${height}" rx=".7" fill="var(--color-signature-769cc9)"/>`,
  ).join("");
}

function host() {
  const blade = (z) =>
    slab(140, 86, z, 15, silver, 3) +
    front(
      [-62, 43, z + 11],
      `<g fill="var(--color-signature-a7c7ee)" stroke="${rule}" stroke-width=".6"><rect width="24" height="7" rx="1"/><rect x="27" width="24" height="7" rx="1"/></g><g transform="translate(58 0)">${grille(10, 3.4, 7)}</g><path d="M105 3h6" stroke="${blue}" stroke-width="2.5"/>`,
    ) +
    side([70, 35, z + 11], grille(12, 4, 7));
  const chip = (
    x,
  ) => `<g transform="translate(${x} 0)"><path d="M-16-8h32v16h-32z" fill="none" stroke="white" stroke-width="1.5"/>
    <rect x="-10" y="-4" width="20" height="8" rx="1" fill="var(--color-signature-d3e8ff)"/>
    <path d="M-11-11v3m7-3v3m7-3v3m7-3v3m-21 16v3m7-3v3m7-3v3m7-3v3" stroke="var(--color-signature-eaf5ff)" stroke-width="1.4"/></g>`;
  return (
    slab(144, 90, 0, 6, deck) +
    blade(6) +
    slab(136, 82, 21, 3, trim) +
    blade(24) +
    slab(133, 79, 39, 4, trim) +
    slab(138, 84, 43, 8, azure) +
    top(
      [0, 0, 51],
      `<rect x="-59" y="-33" width="118" height="66" rx="4" fill="none" stroke="var(--color-signature-b6ddff)" stroke-width=".72"/>${chip(-25)}${chip(22)}`,
    )
  );
}

function storageArray() {
  // A projected disk uses the same ground axes as the rack. The visible arc
  // ranges from the right tangent to the left tangent via its front face.
  const ring = (z) => {
    const rim = Array.from({ length: 33 }, (_, i) => {
      const angle = (i / 32) * Math.PI - Math.PI / 4;
      return [42 * Math.cos(angle), 42 * Math.sin(angle), z + 12];
    });
    const base = rim.map(([x, y]) => [x, y, z]).reverse();
    return (
      polygon([...rim, ...base], "url(#infra-brushed)", rule, 0.8) +
      top(
        [0, 0, z + 12],
        `<circle r="42" fill="var(--color-signature-e4f2ff)" stroke="${rule}" stroke-width=".8"/>`,
      )
    );
  };
  return (
    slab(103, 84, 0, 14, silver, 4) +
    front(
      [-43, 42, 10],
      `<rect x="0" y="0" width="48" height="5" rx="1" fill="var(--color-signature-89b1df)"/><circle cx="67" cy="2.5" r="2" fill="${blue}"/>`,
    ) +
    ring(14) +
    ring(29) +
    ring(44) +
    top(
      [0, 0, 56],
      `<circle r="33" fill="none" stroke="var(--color-signature-98bfea)" stroke-width=".8"/><circle r="25" fill="none" stroke="var(--color-signature-b2d1f1)"/><circle r="10" fill="var(--color-signature-77b7fb)" stroke="var(--color-signature-3a7fd2)"/><circle r="4.5" fill="var(--color-signature-f5faff)" stroke="var(--color-signature-4f8dd5)"/>`,
    )
  );
}

function switchgear() {
  const sockets = Array.from(
    { length: 8 },
    (_, i) =>
      `<rect x="${i * 11}" width="8" height="6" rx=".8" fill="var(--color-signature-d2e6ff)"/><path d="M${i * 11 + 1} 1h6" stroke="var(--color-signature-7aa8dd)"/>`,
  ).join("");
  return (
    slab(121, 62, 0, 5, deck, 3) +
    slab(117, 60, 5, 18, azure, 3) +
    front([-48, 30, 17], sockets) +
    side([58.5, 22, 17], grille(7, 5, 6)) +
    top(
      [-37, -12, 23],
      `<g fill="none" stroke="var(--color-signature-e8f5ff)" stroke-linecap="round" stroke-linejoin="round" stroke-width="2"><path d="M0 4h27l-5-4m5 4-5 4m45 9H40l5-4m-5 4 5 4"/></g>`,
    )
  );
}

function cable(id, points) {
  const ends = [points[0], points[points.length - 1]];
  return `<g class="topo-cable" data-cable="${id}"><path class="topo-cable-shadow" d="${path3(points)}"/><path class="topo-cable-line" d="${path3(points)}"/>${ends
    .map((point) => {
      const [cx, cy] = project(point);
      return `<circle cx="${cx}" cy="${cy}" r="2.6"/>`;
    })
    .join("")}</g>`;
}

function device(id, origin, w, d, artwork, name, labelPoint) {
  const [cx, cy] = labelPoint;
  return `<g data-device="${id}" transform="${translate(origin)}" role="button" tabindex="0" aria-label="${name}, highlight ${id}" aria-pressed="false">
    <g class="topo-hit-area">${polygon(footprint(w + 14, d + 14, 6, 0), "transparent", "none")}</g>
    <g class="topo-halo">${polygon(footprint(w + 20, d + 20, 7, 0), "var(--color-signature-dce8ff)", blue, 2.4)}</g>
    <g class="topo-device-body">${artwork}</g>
    <text class="topo-label" x="${cx}" y="${cy}" text-anchor="middle">${name}</text>
  </g>`;
}

function drawTopology(svg) {
  const grid = [];
  for (let n = -11; n <= 9; n++) {
    grid.push(
      path3([
        [n * 28, -315, 0],
        [n * 28, 245, 0],
      ]),
      path3([
        [-315, n * 28, 0],
        [245, n * 28, 0],
      ]),
    );
  }
  const fromHost = add(compute, [-35, 43, 10]);
  const fromStore = add(storage, [23, 42, 8]);
  const switchFront = add(network, [-37, 30, 13]);
  const switchSide = add(network, [58.5, 5, 13]);
  const computeCable = [
    fromHost,
    add(fromHost, [0, 5, 0]),
    add(fromHost, [0, 12, -10]),
    [fromHost[0], 92, 0],
    [switchFront[0], 92, 0],
    add(switchFront, [0, 11, -13]),
    add(switchFront, [0, 4, 0]),
    switchFront,
  ];
  const storageCable = [
    fromStore,
    add(fromStore, [0, 5, 0]),
    add(fromStore, [0, 12, -8]),
    [fromStore[0], -65, 0],
    [106, -65, 0],
    [106, switchSide[1], 0],
    add(switchSide, [11, 0, -13]),
    add(switchSide, [4, 0, 0]),
    switchSide,
  ];
  svg.innerHTML = `<title>GPU training topology</title><desc>GPU compute and storage attach to a private network. Select a component to highlight its connections.</desc>
   <defs><linearGradient id="infra-brushed"><stop stop-color="var(--color-signature-a6c4e8)"/><stop offset=".36" stop-color="var(--color-signature-e3efff)"/><stop offset=".69" stop-color="var(--color-signature-bfd9f6)"/><stop offset="1" stop-color="var(--color-signature-86afde)"/></linearGradient>
   <radialGradient id="infra-grid-fade"><stop offset=".35" stop-color="white"/><stop offset="1" stop-color="black"/></radialGradient><mask id="infra-grid-mask"><ellipse cx="0" cy="-42" rx="314" ry="156" fill="url(#infra-grid-fade)"/></mask></defs>
   <g transform="translate(314 246)">
     <g mask="url(#infra-grid-mask)"><path d="${grid.join(" ")}" stroke="var(--color-signature-8dbaf4)" stroke-opacity=".52" stroke-width=".66" fill="none"/></g>
     <g class="topo-shadows" aria-hidden="true">${[
       [compute, 144, 90],
       [storage, 103, 84],
       [network, 121, 62],
     ]
       .map(
         ([p, w, d]) =>
           `<g transform="${translate(add(p, [3, 3, 0]))}">${polygon(footprint(w + 5, d + 5, 6, 0), "var(--color-signature-b5cce9)", "none")}</g>`,
       )
       .join("")}</g>
     ${cable("compute", computeCable)}${cable("storage", storageCable)}
     ${device("compute", compute, 144, 90, host(), "GPU hosts", [0, -119])}
     ${device("storage", storage, 103, 84, storageArray(), "Model storage", [0, -103])}
     ${device("networking", network, 121, 62, switchgear(), "Private network", [0, 75])}
     <g pointer-events="none">${[
       ["compute", computeCable],
       ["storage", storageCable],
     ]
       .map(([id, points]) => {
         return `<g class="topo-cable" data-cable="${id}"><path class="topo-cable-line" d="${path3(points.slice(0, 3))} ${path3(points.slice(-3))}"/>${[points[0], points.at(-1)].map((p) => `<circle r="2.6" transform="${translate(p)}"/>`).join("")}</g>`;
       })
       .join("")}</g>
   </g>`;
}

export function mountTopology(section, { listen }) {
  const svg = section?.querySelector(".topology-map");
  if (svg) {
    drawTopology(svg);
    const list = [...section.querySelectorAll("[data-layer]")];
    const nodes = [...svg.querySelectorAll("[data-device]")];
    for (const button of list) {
      const { layer, mapLabel } = button.dataset;
      const node = nodes.find((item) => item.dataset.device === layer);
      if (node && mapLabel) {
        node.querySelector(".topo-label").textContent = mapLabel;
        node.setAttribute("aria-label", mapLabel + ", highlight " + layer);
      }
    }
    const controls = [...list, ...nodes];
    const edges = [...svg.querySelectorAll("[data-cable]")];
    let selected = "compute",
      hover = null,
      focus = null;
    const key = (control) => control.dataset.layer ?? control.dataset.device;
    function paint() {
      const active = hover ?? focus ?? selected;
      for (const control of controls) {
        control.classList.toggle("is-active", key(control) === active);
        control.setAttribute("aria-pressed", String(key(control) === selected));
      }
      for (const edge of edges)
        edge.classList.toggle(
          "is-active",
          active === "networking" || edge.dataset.cable === active,
        );
    }
    for (const control of controls) {
      const id = key(control);
      listen(control, "pointerenter", (e) => {
        if (e.pointerType !== "touch") {
          hover = id;
          paint();
        }
      });
      listen(control, "pointerleave", () => {
        hover = null;
        paint();
      });
      listen(control, "focus", () => {
        focus = id;
        hover = null;
        paint();
      });
      listen(control, "blur", () => {
        focus = null;
        paint();
      });
      listen(control, "click", () => {
        selected = id;
        hover = null;
        paint();
      });
      if (control.hasAttribute("data-device"))
        listen(control, "keydown", (e) => {
          if (e.key === " " || e.key === "Enter") {
            e.preventDefault();
            selected = id;
            hover = null;
            paint();
          }
        });
    }
    paint();
  }

}
