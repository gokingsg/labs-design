import {
  X,
  project,
  add,
  multiply,
  number,
  coords,
  pose,
  world,
  place,
  translate,
  polygon,
  path3,
  facePlane,
  top,
  front,
  side,
  footprint,
  slab,
} from "./isometric.js";

const clamp = (x) => Math.max(0, Math.min(1, x));
const smooth = (x) => {
  const v = clamp(x);
  return v * v * (3 - 2 * v);
};
const blend = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t);

export function createServiceMap(svg, prefix) {
  const compact = prefix.startsWith("mobile-");
  const deep = "var(--blue)",
    sky = "var(--sky)",
    white = "var(--white)",
    tint = "var(--tint)",
    rule = "var(--diagram-rule)";
  const paint = (name) => `url(#${prefix}-${name})`;
  const tintOf = (color, pct) =>
    `color-mix(in srgb, ${color} ${pct}%, var(--white))`;
  const gradient = (id, first, last) =>
    `<linearGradient id="${prefix}-${id}" x1="0%" y1="0%" x2="100%" y2="100%"><stop stop-color="${first}"/><stop offset="1" stop-color="${last}"/></linearGradient>`;
  const porcelain = {
    top: paint("porcelain"),
    front: white,
    edge: tintOf(sky, 26),
    side: paint("side"),
  };
  const alloy = {
    top: tint,
    front: tintOf(sky, 17),
    edge: tintOf(sky, 42),
    side: tintOf(sky, 31),
  };
  const blue = {
    top: paint("blue-lid"),
    front: deep,
    edge: tintOf(deep, 85),
    side: paint("blue-side"),
  };
  const seal = {
    top: tintOf(deep, 52),
    front: tintOf(deep, 68),
    edge: deep,
    side: tintOf(deep, 78),
  };

  const hostWidth = 184,
    hostDepth = 104,
    hostTop = 45,
    stackWidth = 151,
    stackDepth = 84;
  // Normals point from the socket toward the floor cable. Both ends of the
  // short strain relief and the ground route use the same port definition.
  const port = (point, normal) => ({ point, normal });
  const hostPort = port([-53, hostDepth / 2, 14], [0, 1, 0]);
  const appPort = port([89, 22, 3.7], [1, 0, 0]);
  const switchPorts = [-28, 0, 28].map((y) => port([31, y, 12], [1, 0, 0]));
  function socket(jack, width = 12, height = 8.4) {
    const inset = height * 0.18;
    const art = `<rect x="-${width / 2 + 1.3}" y="-${height / 2}" width="${width + 2.6}" height="${height}" rx="1.15" fill="${tint}" stroke="${rule}" stroke-width=".75"/><rect x="-${width / 2}" y="-${height / 2 - inset}" width="${width}" height="${height - 2 * inset}" rx=".65" fill="${deep}"/>`;
    return jack.normal[0] ? side(jack.point, art) : front(jack.point, art);
  }
  const shoulder = (jack) => add(jack.point, multiply(jack.normal, 8));
  const foot = (jack) => {
    const [x, y] = add(jack.point, multiply(jack.normal, 14));
    return [x, y, 0];
  };
  function plug(jack) {
    const tip = shoulder(jack);
    const width = jack.normal[0] ? 8 : 9;
    const height = jack === appPort ? 3.2 : 4.2;
    const center = add(jack.point, multiply(jack.normal, 4));
    return `<path d="${path3([tip, foot(jack)])}" fill="none" stroke="${sky}" stroke-width="2.7" stroke-linecap="round"/>
      <g transform="${translate([center[0], center[1], 0])}">${slab(width, 8, center[2] - height / 2, height, alloy, 0.8)}</g>`;
  }
  function contactShadow(w, d) {
    const silhouette = footprint(w + 7, d + 7, 4, 0).map((p) =>
      add(p, [5, 3, 0]),
    );
    return `<g opacity=".105" filter="${paint("shadow")}">${polygon(silhouette, deep, "none")}</g>`;
  }
  function screws(points) {
    return points
      .map(
        ([x, y]) =>
          `<circle cx="${x}" cy="${y}" r="1.55" fill="${tint}" stroke="${rule}" stroke-width=".7"/><path d="M${x - 0.8} ${y}h1.6" stroke="${rule}" stroke-width=".7"/>`,
      )
      .join("");
  }
  function rackTray(z, withPort) {
    const vents = Array.from(
      { length: 14 },
      (_, i) =>
        `<rect x="${80 + i * 3.1}" y="5.5" width="1.45" height="7.9" rx=".65"/>`,
    ).join("");
    const bays = [8, 39]
      .map(
        (x) =>
          `<rect x="${x}" y="5" width="26" height="9" rx="1.5" fill="${tint}" stroke="${rule}" stroke-width=".75"/><path d="M${x + 4} 9.5h15" stroke="${rule}" stroke-width="1.6"/>`,
      )
      .join("");
    const grilles = Array.from(
      { length: 9 },
      (_, i) =>
        `<rect x="${13 + i * 6}" y="6" width="3" height="6.4" rx=".8"/>`,
    ).join("");
    return (
      slab(hostWidth, hostDepth, z, 19, porcelain, 3.5) +
      side(
        [hostWidth / 2, hostDepth / 2, z + 19],
        `<g fill="${tintOf(sky, 46)}">${grilles}</g>`,
      ) +
      front(
        [-hostWidth / 2, hostDepth / 2, z + 19],
        `${withPort ? "" : bays}<g fill="${tintOf(deep, 60)}">${vents}</g>
      <rect x="146" y="7" width="13" height="5" rx="1" fill="${tint}" stroke="${rule}" stroke-width=".7"/>
      <circle cx="169" cy="9.5" r="1.9" fill="${sky}"/><circle cx="175" cy="9.5" r="1.45" fill="${deep}"/>`,
      ) +
      (withPort ? socket(hostPort) : "")
    );
  }
  const host =
    slab(188, 108, 0, 4, alloy) +
    rackTray(4, true) +
    slab(180, 101, 23, 3, seal) +
    rackTray(26, false) +
    top(
      [-84, -44, hostTop],
      `<rect x="1" y="1" width="166" height="86" rx="3.8" fill="none" stroke="${rule}" stroke-width=".7"/>${screws(
        [
          [6, 6],
          [161, 6],
          [6, 81],
          [161, 81],
        ],
      )}<path d="M15 72h33m-33 4h22" stroke="${rule}" stroke-width=".9"/>`,
    );
  const use = (name) => `<use href="#${prefix}-${name}"/>`;

  // The screen rotates about a hinge on the back of the keyboard deck. Its
  // bezel, glass, browser chrome and typography all share the inclined plane.
  const tilt = (9 * Math.PI) / 180,
    screenDown = [0, Math.sin(tilt), -Math.cos(tilt)];
  const screenTop = add([-83, -40, 10], multiply(screenDown, -108));
  const screenPoint = (u, v) =>
    add(screenTop, add(multiply(X, u), multiply(screenDown, v)));
  const glass = [
    screenPoint(0, 0),
    screenPoint(166, 0),
    screenPoint(166, 108),
    screenPoint(0, 108),
  ];
  const rear = glass.map((p) => add(p, [0, -3.3, 0]));
  const display =
    polygon([rear[0], rear[1], glass[1], glass[0]], white) +
    polygon([glass[1], rear[1], rear[2], glass[2]], alloy.side) +
    polygon(glass, white) +
    facePlane(
      screenTop,
      X,
      screenDown,
      `
      <rect x="3" y="3" width="160" height="100" rx="2.5" fill="${white}" stroke="${rule}" stroke-width=".72"/>
      <path d="M4 20h158" stroke="${rule}" stroke-width=".8"/>
      <g fill="${sky}"><circle cx="11" cy="12" r="1.6"/><circle cx="17" cy="12" r="1.6" opacity=".7"/><circle cx="23" cy="12" r="1.6" opacity=".45"/></g>
      <text x="12" y="42" class="device-title">${compact ? "Your app" : "Your application"}</text>
      <rect x="11" y="51" width="144" height="22" rx="3" fill="${tint}"/>
      <text x="17" y="66.5" class="device-copy">${compact ? "Meeting note" : "Summarize meeting note"}</text>
      <g class="input-preview" stroke="${rule}" stroke-width="2.4" stroke-linecap="round"><path d="M14 83h68m-68 7h44"/></g>
      <text x="13" y="90" class="output-preview device-copy" opacity="0">Review on Friday.</text>
      <path class="send-indicator" d="m138 88 10-4-10-4 2 4Z" fill="none" stroke="${deep}" stroke-width="1.5"/><path class="done-indicator" opacity="0" d="m139 86 3 3 7-8" fill="none" stroke="${deep}" stroke-width="1.8" stroke-linejoin="round"/>
    `,
    );
  const keyRows = [
    [...Array(11).fill(8), 17],
    [12, ...Array(10).fill(8), 11],
    [15, ...Array(9).fill(8), 18],
    [11, 10, 11, 49, 11, 10, 11],
  ];
  const keys = keyRows
    .map((row, index) => {
      let x = 0;
      return row
        .map((width) => {
          const key = `<rect x="${x}" y="${index * 7.1}" width="${width}" height="4.9" rx=".8"/>`;
          x += width + 2.2;
          return key;
        })
        .join("");
    })
    .join("");
  const laptop =
    slab(178, 102, 0, 7, alloy, 4) +
    top(
      [-69, -27, 7],
      `<g fill="${tintOf(sky, 29)}" stroke="${rule}" stroke-width=".4">${keys}</g><rect x="49" y="35" width="41" height="15" rx="2" fill="${tint}" stroke="${rule}" stroke-width=".7"/>`,
    ) +
    `<g transform="${translate([0, -40, 0])}">${slab(144, 7, 7, 3, seal, 1)}</g>` +
    socket(appPort, 9, 4.8) +
    display;
  const endpointBase = hostTop + 4,
    endpointHeight = 44;
  const vertices = [
    [22, 34],
    [51, 13],
    [51, 53],
    [92, 32],
  ];
  const graph = top(
    [-61, -32, endpointBase + endpointHeight],
    `<g fill="none" stroke="white" stroke-width="1.8" opacity=".9"><path d="M22 34 51 13 92 32 51 53ZM22 34l70-2"/></g>${vertices.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="4.5" fill="${sky}" stroke="white" stroke-width="1.8"/>`).join("")}`,
  );
  const endpoint =
    slab(139, 80, hostTop, 4, alloy) +
    slab(131, 72, endpointBase, endpointHeight, blue, 3.5) +
    graph +
    front(
      [-53, 36, endpointBase + 17],
      `<text class="map-engrave" font-size="15" fill="white">Model API</text>`,
    );
  const vmLayers = ["Guest OS", "Runtime", "Your model"];
  const runtime =
    vmLayers
      .map((name, i) => {
        const z = i * 21.5;
        return (
          slab(stackWidth, stackDepth, z, 19, i === 2 ? blue : porcelain, 2.5) +
          front(
            [-63, stackDepth / 2, z + 5.7],
            `<text class="map-engrave" font-size="12" fill="${i === 2 ? white : deep}">${name}</text>`,
          )
        );
      })
      .join("") +
    top(
      [-31, -18, 62],
      '<path d="m9 6 10 8-10 8m18 0h24" fill="none" stroke="white" stroke-width="3.2" stroke-linecap="round"/>',
    );

  const switchArt =
    slab(62, 102, 0, 3, alloy) +
    slab(62, 102, 3, 18, blue) +
    top(
      [-22, -44, 21],
      `<g fill="none" stroke="white" opacity=".65"><path d="M8 8h22M8 12h15M8 16h22"/></g>`,
    ) +
    switchPorts.map((jack) => socket(jack) + plug(jack)).join("");
  const apiScale = 0.97,
    apiApp = pose(157, 243, apiScale),
    apiHost = pose(516, 235, apiScale);
  const vmHost = pose(354, 250, 1.08);
  // At cluster zoom identical hosts are instances on one world-space row.
  const clusterScale = 0.76,
    clusterOrigin = pose(265, 119, clusterScale);
  const clusterObjects = [0, 202, 404].map((x) => ({
    origin: world(clusterOrigin, [x, 0, 0]),
    scale: clusterScale,
  }));
  const networkSwitch = {
    origin: world(clusterOrigin, [-118, 134, 0]),
    scale: clusterScale,
  };
  const [rearHost, middleHost, nearHost] = clusterObjects;

  // The first leg is parallel to X and the second parallel to Y. The curve
  // is a small cable bend on the ground plane, not a screen-space diagonal.
  function cable(a, jackA, b, jackB) {
    const from = world(a, foot(jackA)),
      to = world(b, foot(jackB));
    const elbow = [to[0], from[1], 0];
    const radius = Math.min(
      6,
      Math.abs(elbow[0] - from[0]) / 2,
      Math.abs(elbow[1] - to[1]) / 2,
    );
    const enter = add(elbow, [-Math.sign(elbow[0] - from[0]) * radius, 0, 0]);
    const exit = add(elbow, [0, Math.sign(to[1] - elbow[1]) * radius, 0]);
    const start = [jackA.point, shoulder(jackA), foot(jackA)].map((p) =>
      world(a, p),
    );
    const end = [foot(jackB), shoulder(jackB), jackB.point].map((p) =>
      world(b, p),
    );
    const segmentLength = (points) =>
      points.slice(1).reduce((sum, p, i) => {
        const [u, v] = project(points[i]),
          [x, y] = project(p);
        return sum + Math.hypot(x - u, y - v);
      }, 0);
    return {
      d: `${path3([...start, enter])} Q${coords(project(elbow))} ${coords(project(exit))} L${end.map((p) => coords(project(p))).join(" L")}`,
      startLength: segmentLength(start),
      endLength: segmentLength(end),
    };
  }
  const apiPath = cable(apiApp, appPort, apiHost, hostPort);
  const clusterPaths = clusterObjects.map((node, i) =>
    cable(networkSwitch, switchPorts[i], node, hostPort),
  );
  const fixedHost = (object) =>
    `<g transform="${place(object)}">${use("host")}${plug(hostPort)}</g>`;
  const shadowAt = (object, w, d) =>
    `<g transform="${place(object)}">${contactShadow(w, d)}</g>`;
  const label = (
    id,
    desktop,
    mobile,
    x,
    y,
  ) => `<g class="map-annotation" data-label="${id}">
    <path/><circle r="2.3"/><text x="${x}" y="${y}" text-anchor="end">${compact ? mobile : desktop}</text></g>`;
  const grid = [];
  for (let i = -12; i <= 12; i++) {
    grid.push(
      path3([
        [i * 31, -420, 0],
        [i * 31, 420, 0],
      ]),
      path3([
        [-420, i * 31, 0],
        [420, i * 31, 0],
      ]),
    );
  }
  svg.innerHTML = `<defs>
    ${gradient("porcelain", white, tintOf(sky, 12))}${gradient("side", tintOf(sky, 16), tintOf(sky, 29))}
    ${gradient("blue-lid", tintOf(sky, 87), sky)}${gradient("blue-side", tintOf(sky, 83), deep)}
    <filter id="${prefix}-shadow" x="-30%" y="-45%" width="160%" height="200%"><feGaussianBlur stdDeviation="4.5"/></filter>
    <radialGradient id="${prefix}-fade"><stop offset=".4" stop-color="white"/><stop offset="1" stop-color="white" stop-opacity="0"/></radialGradient>
    <mask id="${prefix}-ground"><ellipse cx="360" cy="247" rx="372" ry="148" fill="${paint("fade")}"/></mask>
    <g id="${prefix}-host">${host}</g>
  </defs>
  <g mask="${paint("ground")}"><path data-piece="grid" d="${grid.join(" ")}" stroke="${sky}" opacity=".17" stroke-width=".85" fill="none"/></g>
  <g data-piece="app-shadow">${shadowAt(apiApp, 178, 102)}</g>
  <g data-piece="host-shadow">${contactShadow(188, 108)}</g>
  <g data-piece="cluster-shadow">${shadowAt(rearHost, 188, 108)}${shadowAt(nearHost, 188, 108)}${shadowAt(networkSwitch, 62, 102)}</g>
  <g data-piece="api-route"><path class="wire" d="${apiPath.d}"/><circle class="request-packet packet" r="4.1" fill="${deep}"/><circle class="response-packet packet" r="3.8" fill="white" style="stroke:${sky}"/></g>
  <g data-piece="cluster-routes">${clusterPaths.map((route) => `<path class="cluster-wire" d="${route.d}"/><circle class="cluster-packet packet" r="3.7" fill="${deep}"/>`).join("")}</g>
  <g data-piece="cluster">${fixedHost(rearHost)}<g transform="${place(networkSwitch)}">${switchArt}</g></g>
  <g data-piece="app" transform="${place(apiApp)}">${laptop}${plug(appPort)}</g>
  <g data-piece="host">${use("host")}
    <g data-piece="host-plug">${plug(hostPort)}</g>
    <g data-piece="endpoint">${endpoint}</g>
    <g data-piece="virtual">
      ${polygon(footprint(stackWidth, stackDepth, 2.5, hostTop), tintOf(sky, 20), rule, 0.8)}
      <g class="vm-guides" fill="none" stroke="${sky}" stroke-dasharray="3 3" stroke-width=".8"><path/></g>
      <g data-piece="runtime">${runtime}</g>
    </g>
  </g>
  <g data-piece="near-host">${fixedHost(nearHost)}</g>
  <g data-piece="api-contacts"></g><g data-piece="cluster-contacts"></g>
  <g data-piece="api-text">${label("endpoint", "Hosted endpoint", "Hosted model", 697, 59)}
     <text class="map-tag api-flow-label" x="302" y="356" text-anchor="middle">API request</text></g>
  <g data-piece="vm-text">${label("runtime", "Your OS and runtime", "Your runtime", 680, 71)}${label("host", "Physical GPU host", "GPU host", 681, 314)}</g>
  <g data-piece="cluster-text">${label("switch", "Cluster network", "Cluster network", 185, 51)}${label("servers", "Dedicated GPU servers", "Dedicated GPUs", 699, 360)}
  </g>`;
  const pieces = Object.fromEntries(
    [...svg.querySelectorAll("[data-piece]")].map((el) => [
      el.dataset.piece,
      el,
    ]),
  );
  const leaders = Object.fromEntries(
    [...svg.querySelectorAll("[data-label]")].map((group) => {
      const text = group.querySelector("text");
      return [
        group.dataset.label,
        {
          text,
          dot: group.querySelector("circle"),
          line: group.querySelector("path"),
          right: +text.getAttribute("x"),
          baseline: +text.getAttribute("y"),
        },
      ];
    }),
  );
  // The leader terminates under the actual text width and starts at a point
  // on the named moving face. Labels themselves remain horizontal for reading.
  let lastWidth = 0,
    lastFontStatus;
  function measureLabels() {
    const width = svg.clientWidth;
    if (
      !width ||
      (width === lastWidth && document.fonts.status === lastFontStatus)
    )
      return;
    lastWidth = width;
    lastFontStatus = document.fonts.status;
    Object.values(leaders).forEach((item) => {
      item.left = item.right - item.text.getComputedTextLength();
    });
  }
  function lead(name, anchor, escapeX = 0) {
    const l = leaders[name],
      [x, y] = project(anchor);
    const above = l.baseline < y;
    const endX = l.right - 1;
    // Approach the label from the illustration side of the text block.
    const ruleY = l.baseline + (above ? 5 : -(compact ? 23 : 16));
    const elbowX = Math.min(
      endX - 10,
      Math.max(l.left ?? endX - 70, x + escapeX + 4),
    );
    const stub = escapeX
      ? ` L${coords([x + escapeX, y + escapeX / Math.sqrt(3)])}`
      : "";
    l.line.setAttribute(
      "d",
      `M${coords([x, y])}${stub} L${coords([elbowX, ruleY])} H${number(endX)}`,
    );
    l.dot.setAttribute("cx", number(x));
    l.dot.setAttribute("cy", number(y));
  }
  const input = svg.querySelector(".input-preview"),
    output = svg.querySelector(".output-preview");
  const sent = svg.querySelector(".send-indicator"),
    done = svg.querySelector(".done-indicator");
  const flowLabel = svg.querySelector(".api-flow-label");
  const guide = svg.querySelector(".vm-guides path");
  const messagePath = svg.querySelector(".wire"),
    request = svg.querySelector(".request-packet"),
    response = svg.querySelector(".response-packet");
  const tracks = [...svg.querySelectorAll(".cluster-wire")].map((path, i) => ({
    path,
    length: path.getTotalLength(),
    dot: svg.querySelectorAll(".cluster-packet")[i],
  }));
  const messageLength = messagePath.getTotalLength();
  const opacity = (node, value) =>
    node.setAttribute("opacity", clamp(value).toFixed(3));
  function packet(
    path,
    length,
    marker,
    progress,
    route,
    floorLayer,
    plugLayer,
  ) {
    const travelled = clamp(progress) * length;
    const layer =
      travelled < route.startLength || travelled > length - route.endLength
        ? plugLayer
        : floorLayer;
    if (marker.parentNode !== layer) layer.append(marker);
    const p = path.getPointAtLength(travelled);
    marker.setAttribute("cx", number(p.x));
    marker.setAttribute("cy", number(p.y));
  }
  return function draw(position, motion, trace = null) {
    measureLabels();
    const t = compact
      ? Math.floor(position)
      : motion
        ? position
        : Math.round(Math.min(2, position));
    const example =
      trace ?? (compact ? (motion ? clamp((position - t) / 0.32) : 0) : null);
    const depart = smooth((t - 0.27) / 0.2),
      enterVM = smooth((t - 0.49) / 0.28);
    const leaveVM = smooth((t - 1.29) / 0.21),
      enterCluster = smooth((t - 1.65) / 0.23);
    const zoom = smooth((t - 0.47) / 0.3),
      wide = smooth((t - 1.35) / 0.3);
    const current = {
      origin: blend(
        blend(apiHost.origin, vmHost.origin, zoom),
        middleHost.origin,
        wide,
      ),
      scale:
        (apiScale + (vmHost.scale - apiScale) * zoom) * (1 - wide) +
        clusterScale * wide,
    };
    const hostTransform = place(current);
    pieces.host.setAttribute("transform", hostTransform);
    pieces["host-shadow"].setAttribute("transform", hostTransform);
    pieces.grid.setAttribute("transform", hostTransform);
    for (const k of [
      "app",
      "app-shadow",
      "api-route",
      "api-text",
      "api-contacts",
    ])
      opacity(pieces[k], 1 - depart);
    opacity(pieces.endpoint, 1 - depart);
    opacity(pieces["host-plug"], Math.max(1 - depart, enterCluster));
    for (const k of [
      "cluster",
      "cluster-shadow",
      "cluster-routes",
      "cluster-contacts",
      "near-host",
      "cluster-text",
    ])
      opacity(pieces[k], enterCluster);
    const vmVisibility = enterVM * (1 - leaveVM);
    opacity(pieces.virtual, vmVisibility);
    opacity(pieces["vm-text"], vmVisibility);
    const seat = example ?? clamp((t - 0.84) / 0.48);
    const stackZ =
      hostTop + 34 * (1 - smooth(seat)) + 18 * (1 - enterVM) + 12 * leaveVM;
    pieces.runtime.setAttribute("transform", translate([0, 0, stackZ]));
    const guideCorners = [
      [-70, 37],
      [70, 37],
      [70, -37],
    ];
    guide.setAttribute(
      "d",
      guideCorners
        .map(([x, y]) =>
          path3([
            [x, y, hostTop],
            [x, y, stackZ],
          ]),
        )
        .join(" "),
    );
    lead(
      "endpoint",
      world(current, [65.5, -17, endpointBase + 27]),
      21 * current.scale,
    );
    lead(
      "runtime",
      world(current, [stackWidth / 2, -14, stackZ + 21.5 + 9.5]),
      29 * current.scale,
    );
    lead("host", world(current, [hostWidth / 2, -4, 35]), 27 * current.scale);
    lead("switch", world(networkSwitch, [-9, -23, 21]));
    lead("servers", world(nearHost, [hostWidth / 2, 4, 34]), 23 * clusterScale);
    const inference = example ?? clamp(t / 0.44);
    const returning = inference >= 0.54;
    const received = smooth((inference - 0.92) / 0.08);
    opacity(input, 1 - received);
    opacity(output, received);
    opacity(sent, 1 - received);
    opacity(done, received);
    packet(
      messagePath,
      messageLength,
      request,
      inference / 0.42,
      apiPath,
      pieces["api-route"],
      pieces["api-contacts"],
    );
    packet(
      messagePath,
      messageLength,
      response,
      1 - (inference - 0.54) / 0.38,
      apiPath,
      pieces["api-route"],
      pieces["api-contacts"],
    );
    opacity(request, returning ? 0 : 1);
    opacity(response, returning ? 1 : 0);
    flowLabel.textContent = returning ? "Model response" : "API request";
    const training = example ?? clamp((t - 1.83) / 0.53);
    tracks.forEach(({ path, length, dot }, i) =>
      packet(
        path,
        length,
        dot,
        training * (1.15 - i * 0.06),
        clusterPaths[i],
        pieces["cluster-routes"],
        pieces["cluster-contacts"],
      ),
    );
  };
}
