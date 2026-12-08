// One orthographic camera for all solids, surface details, wiring and callouts.
// The ground axes sit at ±30°. Dimensions and port positions are in model units.
const cosine = Math.sqrt(3) / 2;
const project = ([x, y, z = 0]) => [cosine * (x - y), (x + y) / 2 - z];
const add = (a, b) => a.map((v, i) => v + b[i]);
const multiply = (v, k) => v.map((n) => n * k);
const number = (n) => Number(n.toFixed(3));
const coords = (p) => p.map(number).join(" ");
const ground = ([u, v]) => [v + u / (2 * cosine), v - u / (2 * cosine), 0];
function pose(x, y, scale = 1) {
  return { origin: ground([x, y]), scale };
}
function world(object, point) {
  return add(object.origin, multiply(point, object.scale));
}
function place(object) {
  return `translate(${coords(project(object.origin))}) scale(${number(object.scale)})`;
}
function translate(point) {
  return `translate(${coords(project(point))})`;
}
function polygon(points, fill, stroke = "var(--diagram-rule)", weight = 0.75) {
  return `<polygon points="${points.map((p) => coords(project(p))).join(" ")}" fill="${fill}" stroke="${stroke}" stroke-width="${weight}" stroke-linejoin="round"/>`;
}
function path3(points) {
  return "M" + points.map((p) => coords(project(p))).join(" L");
}
function facePlane(origin, u, v, content) {
  const matrix = [...project(u), ...project(v), ...project(origin)];
  return `<g transform="matrix(${coords(matrix)})">${content}</g>`;
}
const X = [1, 0, 0],
  Y = [0, 1, 0],
  back = [0, -1, 0],
  down = [0, 0, -1];
const top = (p, content) => facePlane(p, X, Y, content);
const front = (p, content) => facePlane(p, X, down, content);
const side = (p, content) => facePlane(p, back, down, content);

// Bevels are part of the footprint, so the lid and fascia share identical corners.
function footprint(w, d, cut, z) {
  const x = w / 2,
    y = d / 2;
  return [
    [-x + cut, -y],
    [x - cut, -y],
    [x, -y + cut],
    [x, y - cut],
    [x - cut, y],
    [-x + cut, y],
    [-x, y - cut],
    [-x, -y + cut],
  ].map(([a, b]) => [a, b, z]);
}
function slab(w, d, z, h, material, cut = 2.5) {
  const lid = footprint(w, d, cut, z + h),
    base = footprint(w, d, cut, z);
  const walls = [material.side, material.edge, material.front]
    .map((color, i) => {
      const j = i + 2;
      return polygon([lid[j], lid[j + 1], base[j + 1], base[j]], color);
    })
    .join("");
  return walls + polygon(lid, material.top);
}

export {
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
};
