import {
  BufferGeometry,
  Color,
  DirectionalLight,
  Float32BufferAttribute,
  Group,
  HemisphereLight,
  IcosahedronGeometry,
  Mesh,
  MeshBasicMaterial,
  MeshStandardMaterial,
  OrthographicCamera,
  PlaneGeometry,
  PointLight,
  Scene,
  ShaderMaterial,
  ShapeUtils,
  Vector2,
} from "three";

// A masonry study built in metres. Every visible stone goes into the same mesh
// used by both the material study and the wireframe view.
export function createArch(renderer, color) {
  let seed = 0x78da42;
  function random() {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  }
  const between = (a, b) => a + (b - a) * random();
  const positions = [],
    colors = [];
  const stone = new Color();
  const palette = [color("stone-1"), color("stone-2"), color("stone-3"), color("stone-4"), color("stone-5"), color("stone-6")];

  function pickStone(tint, shade = 1) {
    stone.set(tint ?? palette[Math.floor(random() * palette.length)]);
    stone.multiplyScalar(shade * between(0.87, 1.1));
  }

  function triangle(a, b, c, brightness = 1) {
    for (const point of [a, b, c]) {
      positions.push(point[0], point[1] - 2.48, point[2]);
      colors.push(
        stone.r * brightness,
        stone.g * brightness,
        stone.b * brightness,
      );
    }
  }

  // Cut each corner of a convex profile independently, then extrude it with
  // four chamfered rings. Small offsets keep the masonry hand-hewn.
  function masonry(profile, z, depth, bevel, tint) {
    pickStone(tint);
    const corners = [];
    const to = (p, q, d) => {
      const length = Math.hypot(q[0] - p[0], q[1] - p[1]);
      const t = Math.min(0.18, d / length);
      return [p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t];
    };
    for (let i = 0; i < profile.length; i++) {
      const prev = profile[(i + profile.length - 1) % profile.length];
      const next = profile[(i + 1) % profile.length];
      corners.push(
        to(profile[i], prev, bevel * between(0.5, 2.5)),
        to(profile[i], next, bevel * between(0.5, 2.5)),
      );
    }
    const cx = profile.reduce((sum, v) => sum + v[0], 0) / profile.length;
    const cy = profile.reduce((sum, v) => sum + v[1], 0) / profile.length;
    const rings = [
      [-depth / 2, bevel],
      [-depth / 2 + bevel, 0],
      [depth / 2 - bevel, 0],
      [depth / 2, bevel],
    ].map(([dz, inset]) =>
      corners.map(([x, y]) => {
        const dx = cx - x,
          dy = cy - y,
          distance = Math.hypot(dx, dy);
        return [
          x + (dx * inset) / distance,
          y + (dy * inset) / distance,
          z + dz,
        ];
      }),
    );
    const last = rings[3];
    const indices = ShapeUtils.triangulateShape(
      corners.map((v) => new Vector2(...v)),
      [],
    );
    for (const [a, b, c] of indices) {
      triangle(last[a], last[b], last[c]);
      triangle(rings[0][c], rings[0][b], rings[0][a], 0.88);
    }
    for (let j = 0; j < 3; j++) {
      for (let i = 0; i < corners.length; i++) {
        const k = (i + 1) % corners.length;
        const a = rings[j][i],
          b = rings[j][k],
          c = rings[j + 1][k],
          d = rings[j + 1][i];
        triangle(a, b, c, 0.97);
        triangle(a, c, d, 0.97);
      }
    }
  }

  function ashlar(x, y, z, width, height, depth, bevel = 0.035, tint) {
    const angle = between(-0.017, 0.017);
    const cos = Math.cos(angle),
      sin = Math.sin(angle);
    const profile = [
      [-1, -1],
      [1, -1],
      [1, 1],
      [-1, 1],
    ].map(([u, v]) => {
      const dx = (u * width) / 2,
        dy = (v * height) / 2;
      return [x + dx * cos - dy * sin, y + dx * sin + dy * cos];
    });
    masonry(profile, z, depth, Math.min(bevel, height / 4), tint);
  }

  function archBand(
    x,
    y,
    z,
    inner,
    outer,
    count,
    depth,
    lip = false,
    remaining = () => true,
  ) {
    for (let i = 0; i < count; i++) {
      if (!remaining(i)) continue;
      const a = (Math.PI * i) / count + 0.0033,
        b = (Math.PI * (i + 1)) / count - 0.0033;
      const key = !lip && i === (count - 1) / 2;
      const r0 = inner - (key ? 0.055 : 0);
      const r1 = outer + between(-0.014, 0.018) + (key ? 0.1 : 0);
      const pt = (r, t) => [x + r * Math.cos(t), y + r * Math.sin(t)];
      // This order faces the viewer on the XY plane.
      masonry(
        [pt(r0, a), pt(r1, a), pt(r1, b), pt(r0, b)],
        z + (key ? 0.035 : 0) + between(-0.012, 0.012),
        depth,
        lip ? 0.014 : 0.036,
        key ? color("keystone") : undefined,
      );
    }
  }

  function colonette(x, y, z, radius, height, tint) {
    pickStone(tint);
    const rings = [
      [0, 1.15],
      [0.025, 1.15],
      [0.045, 1],
      [height - 0.035, 0.95],
      [height - 0.02, 1.08],
      [height, 1.08],
    ].map(([dy, scale]) =>
      Array.from({ length: 16 }, (_, i) => {
        const angle = (i * Math.PI) / 8;
        const r = radius * scale * (i % 2 === 0 ? 1 : 0.91);
        return [x + Math.cos(angle) * r, y + dy, z + Math.sin(angle) * r];
      }),
    );
    for (let j = 0; j < rings.length - 1; j++) {
      for (let i = 0; i < 16; i++) {
        const k = (i + 1) % 16;
        const a = rings[j][i],
          b = rings[j][k],
          c = rings[j + 1][k],
          d = rings[j + 1][i];
        triangle(a, d, c);
        triangle(a, c, b);
      }
    }
  }

  function escarpment(x, y, z, sx, sy, sz, tint = color("escarpment")) {
    const geo = new IcosahedronGeometry(1, 2);
    const verts = geo.attributes.position;
    const phase = between(-3.1, 3.1),
      rotation = between(-0.9, 0.9);
    pickStone(tint);
    function vertex(i) {
      let a = verts.getX(i),
        b = verts.getY(i),
        c = verts.getZ(i);
      const warp = 1 + 0.15 * Math.sin(6.7 * a + 5.1 * b + 4.1 * c + phase);
      const rx = a * Math.cos(rotation) - c * Math.sin(rotation);
      const rz = a * Math.sin(rotation) + c * Math.cos(rotation);
      return [
        x + sx * rx * warp,
        y + sy * Math.max(-0.61, b) * warp + 0.07 * rx,
        z + sz * rz * warp,
      ];
    }
    for (let i = 0; i < verts.count; i += 3)
      triangle(vertex(i), vertex(i + 1), vertex(i + 2), between(0.89, 1.04));
    geo.dispose();
  }

  // Broken bedrock with a clear axial stair. The stair slabs themselves are
  // separate pieces, so the wire view also reads as construction.
  escarpment(-0.05, 0, -0.2, 3.82, 0.47, 1.54);
  for (let i = 0; i < 21; i++) {
    const side = i % 2 === 0 ? -1 : 1;
    const x = side * between(1.88, 3.58);
    const z = between(-1.02, 1.2);
    const h = between(0.22, 0.55);
    escarpment(
      x,
      0.17,
      z,
      between(0.42, 0.9),
      h,
      between(0.4, 0.76),
      i % 4 === 0 ? color("platform-edge") : color("platform-face"),
    );
  }
  for (let s = 0; s < 5; s++) {
    const w = 3.15 - s * 0.16,
      z = 1.65 - 0.28 * s;
    const top = 0.09 + s * 0.125;
    const cut = (s % 2 === 0 ? -0.2 : 0.19) * w;
    for (const [left, right] of [
      [-w / 2, cut],
      [cut, w / 2],
    ]) {
      ashlar(
        (left + right) / 2 - 0.27,
        top - 0.085,
        z,
        right - left - 0.012,
        0.17,
        0.54,
        0.023,
        color("stone-pier"),
      );
    }
  }
  ashlar(-0.27, 0.575, -0.1, 3.4, 0.19, 0.96, 0.037);

  const cx = -0.29,
    spring = 2.89,
    inner = 1.24,
    outer = 1.81;
  for (const hand of [-1, 1]) {
    const x = cx + (hand * (inner + outer)) / 2;
    // Projecting base, torus course, shaft, necking, and impost.
    ashlar(x, 0.58, 0.1, 0.93, 0.3, 1.19, 0.06);
    ashlar(x, 0.8, 0.1, 0.82, 0.16, 1.11, 0.026, color("course-pier"));
    ashlar(x, 0.93, 0.1, 0.74, 0.12, 1.04, 0.025);
    for (let c = 0; c < 4; c++) {
      const bottom = 0.996 + c * 0.402;
      ashlar(
        x,
        bottom + 0.197,
        0.06,
        0.7 + between(-0.014, 0.014),
        0.394,
        0.99,
        0.036,
      );
    }
    for (const offset of [-0.18, 0.18]) {
      colonette(
        x + offset,
        0.99,
        0.54,
        0.113,
        1.59 + between(-0.01, 0.01),
        color("column-base"),
      );
      colonette(x + offset, 0.915, 0.54, 0.136, 0.12, color("column-body"));
      colonette(x + offset, 2.52, 0.54, 0.15, 0.145, color("column-top"));
    }
    ashlar(x, 2.67, 0.1, 0.79, 0.13, 1.12, 0.025);
    ashlar(x, 2.8, 0.1, 0.9, 0.15, 1.19, 0.028, color("arch-course"));
    // Rear pilasters anchor the ring to the remnant of the nave wall.
    for (let c = 0; c < 7; c++)
      ashlar(x + hand * 0.2, 0.8 + c * 0.34, -0.56, 0.76, 0.329, 0.61, 0.034);
  }
  archBand(cx, spring, 0.025, inner, outer, 17, 0.95);
  archBand(cx, spring, 0.535, inner + 0.02, inner + 0.13, 17, 0.165, true);
  archBand(cx, spring, 0.54, outer - 0.12, outer + 0.045, 17, 0.16, true);
  archBand(
    cx,
    spring,
    -0.37,
    outer + 0.01,
    outer + 0.235,
    19,
    0.56,
    true,
    (i) => i < 6 || (i > 9 && i < 18),
  );

  // Lower adjoining opening, with intact haunches and a tumbled wall end.
  const wx = 2.24,
    wy = 1.62;
  for (const side of [-1, 1]) {
    for (let i = 0; i < 4; i++)
      ashlar(
        wx + side * 0.49,
        0.66 + i * 0.275,
        -0.42,
        0.43,
        0.261,
        0.7,
        0.027,
      );
  }
  archBand(wx, wy, -0.42, 0.31, 0.67, 9, 0.7);
  for (let i = 0; i < 4; i++) {
    const level = 0.66 + 0.285 * i;
    ashlar(
      3.12 - i * 0.072,
      level,
      -0.51,
      0.62 - i * 0.085,
      0.274,
      0.64,
      0.033,
    );
  }
  for (let i = 0; i < 8; i++) {
    const h = 0.394,
      y = 0.7 + i * 0.406;
    ashlar(1.46 + (i % 2) * 0.04, y, -0.72, i > 5 ? 0.42 : 0.71, h, 0.65, 0.04);
  }
  for (let col = 0; col < 3; col++) {
    for (let row = 0; row < 3 + col; row++) {
      ashlar(
        -3.05 + 0.43 * col + (row % 2) * 0.042,
        0.64 + row * 0.338,
        -0.49,
        0.421,
        0.325,
        0.83,
        0.038,
      );
    }
  }
  for (const [x, z, w] of [
    [-2.32, 1.07, 0.65],
    [1.72, 0.98, 0.48],
    [3.22, 0.02, 0.44],
    [-2.94, 0.18, 0.4],
  ]) {
    ashlar(x, 0.52, z, w, between(0.22, 0.35), 0.56, 0.05);
  }

  const geometry = new BufferGeometry();
  geometry.setAttribute("position", new Float32BufferAttribute(positions, 3));
  geometry.setAttribute("color", new Float32BufferAttribute(colors, 3));
  geometry.scale(1.15, 1, 1);
  geometry.computeVertexNormals();
  geometry.computeBoundingSphere();

  const material = new MeshStandardMaterial({
    vertexColors: true,
    roughness: 0.91,
    metalness: 0.035,
  });
  material.onBeforeCompile = (shader) => {
    shader.vertexShader =
      "varying vec3 vQuarry;\n" +
      shader.vertexShader.replace(
        "#include <begin_vertex>",
        "#include <begin_vertex>\nvQuarry = position;",
      );
    shader.fragmentShader =
      `
      varying vec3 vQuarry;
      float mineralHash(vec3 p) {
        p = fract(p * vec3(.1099,.1137,.1277));
        p += dot(p, p.yxz + 19.19);
        return fract((p.x + p.y) * p.z);
      }
      float mineralNoise(vec3 p) {
        vec3 i = floor(p), f = fract(p);
        f = f*f*(3.-2.*f);
        return mix(mix(mix(mineralHash(i),mineralHash(i+vec3(1,0,0)),f.x),
                       mix(mineralHash(i+vec3(0,1,0)),mineralHash(i+vec3(1,1,0)),f.x),f.y),
                   mix(mix(mineralHash(i+vec3(0,0,1)),mineralHash(i+vec3(1,0,1)),f.x),
                       mix(mineralHash(i+vec3(0,1,1)),mineralHash(i+vec3(1)),f.x),f.y),f.z);
      }
    ` +
      shader.fragmentShader
        .replace(
          "#include <color_fragment>",
          `
        #include <color_fragment>
        float cloud = mineralNoise(vQuarry * 4.3);
        float chips = mineralNoise(vQuarry * 21. + cloud * 1.6);
        float pores = mineralNoise(vQuarry * 59.);
        float seam = 1. - smoothstep(.035,.15,abs(mineralNoise(vQuarry * vec3(3.2,8.,3.2) + cloud * .9) - .46));
        diffuseColor.rgb *= (.44 + .70*cloud + .40*chips + .30*pores) * (1. - .30*seam);
        diffuseColor.rgb = mix(diffuseColor.rgb,diffuseColor.rgb*vec3(.80,.89,.67),smoothstep(.55,.78,cloud)*.56);
      `,
        )
        .replace(
          "#include <normal_fragment_maps>",
          `
        #include <normal_fragment_maps>
        float heightDetail = .006*chips + .003*pores - .0025*seam;
        vec3 r1 = cross(dFdy(-vViewPosition), normal);
        vec3 r2 = cross(normal, dFdx(-vViewPosition));
        float determinant = dot(dFdx(-vViewPosition), r1);
        vec3 slope = dFdx(heightDetail) * r1 + dFdy(heightDetail) * r2;
        normal = normalize(max(abs(determinant),.000001) * normal - sign(determinant) * slope);
      `,
        );
  };

  const fill = new MeshBasicMaterial({
    color: color("wire-surface"),
    polygonOffset: true,
    polygonOffsetFactor: 1.3,
    polygonOffsetUnits: 1.2,
  });
  const wire = new MeshBasicMaterial({
    color: color("wire-line"),
    wireframe: true,
    depthWrite: false,
  });
  const scene = new Scene();
  scene.background = new Color(color("background"));
  // A screen-space studio backdrop is continuous across the scissor split
  // and has no effect on the geometry being compared.
  const backdrop = new Mesh(
    new PlaneGeometry(2, 2),
    new ShaderMaterial({
      depthWrite: false,
      depthTest: false,
      vertexShader:
        "varying vec2 screenUv; void main(){ screenUv=uv; gl_Position=vec4(position.xy, 0., 1.); }",
      fragmentShader: `
      varying vec2 screenUv;
      void main() {
        vec2 p = screenUv - vec2(.50,.48);
        float halo = exp(-dot(p*vec2(5.1,2.75), p*vec2(5.1,2.75)));
        float horizon = .11 * exp(-abs(screenUv.y-.105)*13.) * exp(-p.x*p.x*12.);
        vec3 color = mix(vec3(.016,.036,.066), vec3(.02,.115,.212), halo) + vec3(.05,.26,.50)*horizon;
        gl_FragColor=vec4(color,1.);
      }`,
    }),
  );
  backdrop.frustumCulled = false;
  backdrop.renderOrder = -10;
  scene.add(backdrop);
  const floorMaterial = new MeshStandardMaterial({
    color: color("ground"),
    metalness: 0.32,
    roughness: 0.62,
    transparent: true,
    depthWrite: false,
  });
  floorMaterial.onBeforeCompile = (shader) => {
    shader.vertexShader =
      "varying vec2 vFloor;\n" +
      shader.vertexShader.replace(
        "#include <begin_vertex>",
        "#include <begin_vertex>\nvFloor = position.xy;",
      );
    shader.fragmentShader =
      "varying vec2 vFloor;\n" +
      shader.fragmentShader.replace(
        "#include <alphamap_fragment>",
        `
      #include <alphamap_fragment>
      float distanceToCentre = length(vFloor / vec2(6.1,3.5));
      diffuseColor.a *= .69 * (1. - smoothstep(.43,1.,distanceToCentre));
    `,
      );
  };
  const floor = new Mesh(new PlaneGeometry(13, 9), floorMaterial);
  floor.rotation.x = -Math.PI / 2;
  floor.position.y = -2.79;
  floor.receiveShadow = true;
  scene.add(floor);
  const root = new Group();
  scene.add(root);
  const arch = new Mesh(geometry, material);
  arch.name = "Carved stone, bedrock and steps";
  arch.receiveShadow = true;
  const hiddenLineMask = new Mesh(geometry, fill);
  hiddenLineMask.name = "Hidden-line depth mask";
  root.add(arch, hiddenLineMask);

  scene.add(new HemisphereLight(color("ambient-sky"), color("ambient-floor"), 0.88));
  function light(color, power, x, y, z) {
    const sun = new DirectionalLight(color, power);
    sun.position.set(x, y, z);
    scene.add(sun);
    return sun;
  }
  const key = light(color("key-light"), 2.6, -5, 7, 3.5);
  key.castShadow = true;
  key.shadow.mapSize.set(768, 768);
  Object.assign(key.shadow.camera, {
    left: -6,
    right: 6,
    top: 4.6,
    bottom: -4.6,
    far: 22,
  });
  key.shadow.camera.updateProjectionMatrix();
  key.shadow.normalBias = 0.012;
  key.shadow.bias = -0.00045;
  renderer.shadowMap.enabled = true;
  light(color("edge-light"), 3.4, 3, 4, -5);
  light(color("fill-light"), 0.4, 3, 1, 5);
  const bounce = new PointLight(color("bounce-light"), 9, 5);
  bounce.position.set(0, 0.25, -1.35);
  scene.add(bounce);

  const halfHeight = 3.03,
    aspect = 2.24;
  const camera = new OrthographicCamera(
    -halfHeight * aspect,
    halfHeight * aspect,
    halfHeight,
    -halfHeight,
    0.1,
    60,
  );
  camera.position.set(3.75, 1.48, 13.8);
  camera.lookAt(0, -0.25, 0);
  camera.updateProjectionMatrix();

  function setLook(side, wireProof = false) {
    const wireView = wireProof || side === "left";
    arch.material = wireView ? wire : material;
    arch.renderOrder = wireView ? 1 : 0;
    arch.castShadow = !wireView;
    hiddenLineMask.visible = wireView && !wireProof;
    floor.visible = !wireProof;
  }
  setLook("right");
  return { scene, camera, root, setLook };
}
