import {
  BufferGeometry,
  CanvasTexture,
  CylinderGeometry,
  DirectionalLight,
  EdgesGeometry,
  EquirectangularReflectionMapping,
  ExtrudeGeometry,
  Float32BufferAttribute,
  Group,
  HemisphereLight,
  LatheGeometry,
  LineBasicMaterial,
  LineSegments,
  Mesh,
  MeshBasicMaterial,
  MeshStandardMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  SRGBColorSpace,
  Scene,
  ShaderMaterial,
  Shape,
  Vector2,
} from "three";

// Geometry, studio lights, lettering and reflection are generated for this product study.
function softboxEnvironment(color) {
  const canvas = document.createElement("canvas");
  canvas.width = 512;
  canvas.height = 256;
  const ctx = canvas.getContext("2d");
  const sky = ctx.createLinearGradient(0, 0, 0, 256);
  sky.addColorStop(0, color("softbox-sky"));
  sky.addColorStop(0.4, color("softbox-top-mid"));
  sky.addColorStop(0.63, color("softbox-bottom-mid"));
  sky.addColorStop(1, color("softbox-floor"));
  ctx.fillStyle = sky;
  ctx.fillRect(0, 0, 512, 256);
  for (const [x, w, h, swatch] of [
    [32, 47, 118, color("softbox-neutral")],
    [115, 8, 138, color("softbox-blue")],
    [235, 83, 85, color("softbox-warm")],
    [373, 12, 146, color("softbox-cool")],
    [416, 33, 123, color("softbox-edge")],
  ]) {
    ctx.fillStyle = swatch;
    ctx.fillRect(x, 28, w, h);
  }
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.mapping = EquirectangularReflectionMapping;
  return texture;
}

function makeLabel(renderer, color) {
  const canvas = document.createElement("canvas");
  canvas.width = 640;
  canvas.height = 400;
  const ctx = canvas.getContext("2d");
  ctx.beginPath();
  ctx.roundRect(8, 8, 624, 384, 20);
  ctx.fillStyle = color("label-paper");
  ctx.fill();
  ctx.fillStyle = color("label-stripe");
  ctx.fillRect(56, 62, 14, 274);
  ctx.fillStyle = color("label-ink");
  ctx.textBaseline = "alphabetic";
  ctx.font = "bold 39px Arial, sans-serif";
  ctx.fillText("VACUUM FLASK", 103, 101);
  ctx.font = "bold 173px Arial, sans-serif";
  ctx.fillText("750", 87, 271);
  ctx.font = "bold 50px Arial, sans-serif";
  ctx.fillText("ml", 413, 270);
  ctx.fillStyle = color("label-rule");
  ctx.fillRect(102, 295, 425, 3);
  ctx.font = "bold 27px Arial, sans-serif";
  ctx.fillText("DOUBLE WALL STEEL", 102, 343);
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.anisotropy = Math.min(4, renderer.capabilities.getMaxAnisotropy());
  return new MeshStandardMaterial({
    map: texture,
    metalness: 0.06,
    roughness: 0.58,
    transparent: true,
    depthWrite: false,
    polygonOffset: true,
    polygonOffsetFactor: -1,
  });
}

function capKnurl() {
  const segments = 64 * 4;
  const levels = [
    [2.879, 0.415],
    [2.89, 0.429],
    [2.908, 0.436],
    [3.109, 0.436],
    [3.125, 0.429],
    [3.136, 0.414],
  ];
  const pos = [],
    ix = [];
  for (let row = 0; row < levels.length; row++) {
    for (let i = 0; i <= segments; i++) {
      const theta = (2 * Math.PI * i) / segments;
      const flute =
        row === 0 || row === levels.length - 1
          ? 0
          : 0.01 * (1 - Math.cos(theta * 64));
      const radius = levels[row][1] - flute;
      pos.push(
        radius * Math.sin(theta),
        levels[row][0],
        radius * Math.cos(theta),
      );
      if (row > 0 && i > 0) {
        const d = row * (segments + 1) + i;
        const a = d - segments - 2;
        ix.push(a, a + 1, d, a, d, d - 1);
      }
    }
  }
  const geometry = new BufferGeometry();
  geometry.setAttribute("position", new Float32BufferAttribute(pos, 3));
  geometry.setIndex(ix);
  geometry.computeVertexNormals();
  return geometry;
}

function carryHandle() {
  const shape = new Shape();
  shape.moveTo(-0.347, 3.105);
  shape.bezierCurveTo(-0.284, 3.346, -0.052, 3.623, 0.135, 3.702);
  shape.bezierCurveTo(0.284, 3.779, 0.439, 3.675, 0.434, 3.486);
  shape.bezierCurveTo(0.44, 3.342, 0.401, 3.188, 0.367, 3.105);
  shape.lineTo(0.257, 3.105);
  shape.bezierCurveTo(0.293, 3.249, 0.323, 3.415, 0.309, 3.511);
  shape.bezierCurveTo(0.302, 3.585, 0.268, 3.604, 0.205, 3.575);
  shape.bezierCurveTo(0.045, 3.509, -0.164, 3.273, -0.238, 3.105);
  shape.closePath();
  const geometry = new ExtrudeGeometry(shape, {
    depth: 0.104,
    bevelEnabled: true,
    bevelSegments: 3,
    steps: 1,
    bevelSize: 0.022,
    bevelThickness: 0.022,
    curveSegments: 14,
  });
  geometry.translate(0, 0, -0.052);
  const positions = geometry.attributes.position;
  for (let i = 0; i < positions.count; i++) {
    positions.setZ(i, positions.getZ(i) - 0.23 * (positions.getY(i) - 3.105));
  }
  geometry.computeVertexNormals();
  return geometry;
}

function background() {
  const material = new ShaderMaterial({
    uniforms: { campaign: { value: 0 } },
    vertexShader: `
      varying vec2 vUv;
      void main() { vUv = uv; gl_Position = vec4(position.xy, 0.99999, 1.0); }`,
    fragmentShader: `
      uniform float campaign;
      varying vec2 vUv;
      void main(){
        vec2 p = vUv;
        float studioLight = exp(-dot((p-vec2(.48,.62))*vec2(1.6,1.), (p-vec2(.48,.62))*vec2(1.6,1.))*2.8);
        vec3 studio = mix(vec3(.81,.85,.91),vec3(.994,.997,1.),studioLight);
        float spill = exp(-dot((p-vec2(.69,.46))*vec2(1.65,1.3), (p-vec2(.69,.46))*vec2(1.65,1.3))*5.);
        float sweep = exp(-pow((p.x*.47+p.y-.69)*10.,2.));
        vec3 night = vec3(.012,.025,.10) + spill*vec3(.024,.104,.37) + sweep*.17*vec3(.055,.14,.43);
        float grain = fract(sin(dot(gl_FragCoord.xy,vec2(12.9898,78.233))) * 43758.5453) / 285.;
        gl_FragColor = vec4(mix(studio,night,campaign)+grain,1.);
      }`,
    depthTest: false,
    depthWrite: false,
  });
  const mesh = new Mesh(new PlaneGeometry(2, 2), material);
  mesh.frustumCulled = false;
  mesh.renderOrder = -10;
  return mesh;
}

function contactShadow() {
  const mesh = new Mesh(
    new PlaneGeometry(3.6, 2.5),
    new ShaderMaterial({
      uniforms: { strength: { value: 0.28 } },
      vertexShader: `varying vec2 vUv; void main(){vUv=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}`,
      fragmentShader: `varying vec2 vUv; uniform float strength;
      void main(){vec2 p=(vUv-.5)*2.; float d=dot(p,p); float a=exp(-d*9.)*.35+exp(-d*35.)*.63; gl_FragColor=vec4(.012,.027,.073,a*strength);}`,
      transparent: true,
      depthWrite: false,
    }),
  );
  mesh.rotation.x = -Math.PI / 2;
  mesh.position.set(-0.11, 0.006, -0.04);
  mesh.renderOrder = 2;
  return mesh;
}

function reflectiveFloor() {
  const surface = new ShaderMaterial({
    uniforms: { campaign: { value: 0 } },
    vertexShader: `varying vec3 world; void main(){world=(modelMatrix*vec4(position,1.)).xyz;gl_Position=projectionMatrix*viewMatrix*vec4(world,1.);}`,
    fragmentShader: `varying vec3 world; uniform float campaign;
      void main(){
        float fade=smoothstep(-4.8,-.1,world.z+.14*world.x);
        float strip=exp(-pow((world.x*.38-world.z+.55)*1.75,2.));
        float pool=exp(-dot(world.xz-vec2(1.,0.),world.xz-vec2(1.,0.))*.10);
        vec3 studio=vec3(.89,.915,.95)+pool*.052;
        vec3 night=vec3(.035,.072,.17)+pool*vec3(.035,.07,.16)+strip*vec3(.020,.035,.085);
        gl_FragColor=vec4(mix(studio,night,campaign),fade);
      }`,
    transparent: true,
    depthWrite: false,
  });
  const plane = new Mesh(new PlaneGeometry(55, 55), surface);
  plane.rotation.x = -Math.PI / 2;
  plane.renderOrder = -3;
  return plane;
}

// Read the actual tessellation and expose selected meridians and rings as a
// legible surface grid. Back-facing lines are occluded by their parent mesh.
function surfaceLines(geometry, lineMaterial, knurl) {
  const pos = geometry.attributes.position;
  const param = geometry.parameters;
  if (geometry.type !== "LatheGeometry" && !knurl)
    return new LineSegments(new EdgesGeometry(geometry, 19), lineMaterial);
  const columns = knurl ? 256 : param.segments;
  const rows = knurl ? 6 : param.points.length;
  const index = (col, row) =>
    knurl ? row * (columns + 1) + col : col * rows + row;
  const coords = [];
  function edge(a, b) {
    for (const i of [a, b]) coords.push(pos.getX(i), pos.getY(i), pos.getZ(i));
  }
  const step = knurl ? 8 : Math.max(1, Math.round(columns / 20));
  for (let col = 0; col < columns; col++) {
    for (let row = 0; row < rows; row++) {
      if (col % step === 0 && row + 1 < rows)
        edge(index(col, row), index(col, row + 1));
      if (row === 0 || row === rows - 1 || row % (rows > 12 ? 3 : 2) === 0)
        edge(index(col, row), index(col + 1, row));
    }
  }
  const sampled = new BufferGeometry();
  sampled.setAttribute("position", new Float32BufferAttribute(coords, 3));
  return new LineSegments(sampled, lineMaterial);
}

// Each mark crosses the rim: its radial length reads from above and its depth
// down the edge reads at a shallow camera angle. Major and paired marks
// register the turn against the continuous light on the stationary base.
function platterMarks(radius, top) {
  const positions = [], indices = [];
  function strip(angle, width, length, drop) {
    const half = width / (2 * radius);
    const corners = [[radius - length, top + .002], [radius - .042, top + .002],
      [radius + .001, top - .028], [radius + .001, top - drop]];
    for (let row = 0; row < corners.length; row++) {
      const [r, y] = corners[row];
      for (const phi of [angle - half, angle + half]) {
        positions.push(r * Math.sin(phi), y, r * Math.cos(phi));
      }
      if (row) {
        const a = positions.length / 3 - 4;
        indices.push(a, a + 2, a + 1, a + 2, a + 3, a + 1);
      }
    }
  }
  for (let i = 0; i < 24; i++) {
    const angle = i * Math.PI / 12;
    const major = i % 6 === 0;
    strip(angle, major ? .062 : .033, major ? .24 : .105, major ? .145 : .083);
    if (i === 0 || i === 12) strip(angle + .067, .027, .15, .118);
    if (i === 0) strip(angle - .067, .027, .15, .118);
  }
  const mesh = new BufferGeometry();
  mesh.setAttribute("position", new Float32BufferAttribute(positions, 3));
  mesh.setIndex(indices);
  mesh.computeVertexNormals();
  return mesh;
}

function displayTurntable(color) {
  const base = new Group();
  base.name = "Stationary base";
  const platter = new Group();
  platter.name = "Rotating calibrated platter";
  const topHeight = .54;
  const studioFinishes = new Map();
  function finish(studioColor, campaignColor, campaignGloss, campaignMetalness) {
    const dark = new MeshStandardMaterial({
      color: campaignColor, roughness: campaignGloss, metalness: campaignMetalness,
    });
    studioFinishes.set(dark, new MeshStandardMaterial({
      color: studioColor, roughness: .78, metalness: .025,
    }));
    return dark;
  }
  const baseFinish = finish(color("base-studio"), color("base-campaign"), .22, .53);
  const plateFinish = finish(color("platter-studio"), color("platter-campaign"), .22, .54);
  const seam = finish(color("seam-studio"), color("seam-campaign"), .48, .23);
  const indexes = finish(color("indexes-studio"), color("indexes-campaign"), .26, .44);
  const light = finish(color("guide-studio"), color("guide-campaign"), .28, .12);
  light.emissive.set(color("guide-emissive"));
  light.emissiveIntensity = 2.6;
  const diffuser = finish(color("diffuser-studio"), color("diffuser-campaign"), .27, .23);
  diffuser.emissive.set(color("diffuser-emissive"));
  diffuser.emissiveIntensity = .88;
  function disc(parent, name, profile, surface) {
    const geometry = new LatheGeometry(profile.map(([r, y]) => new Vector2(r, y)), 112);
    const mesh = new Mesh(geometry, surface);
    mesh.name = name;
    parent.add(mesh);
  }
  disc(base, "Beveled base", [[.001,.014],[1.415,.014],[1.493,.029],[1.535,.057],
    [1.555,.085],[1.555,.204],[1.544,.224],[1.515,.242],[.001,.242]], baseFinish);
  disc(base, "Annular diffuser", [[1.553,.101],[1.558,.108],[1.558,.181],[1.552,.188]], diffuser);
  disc(base, "Continuous stationary light guide", [[1.557,.121],[1.559,.125],[1.559,.165],[1.557,.169]], light);
  disc(base, "Recessed bearing", [[.001,.231],[1.312,.231],[1.341,.243],
    [1.341,.295],[1.32,.314],[.001,.314]], seam);
  disc(platter, "Beveled cylindrical platter", [[.001,.288],[1.363,.288],[1.413,.299],[1.463,.325],
    [1.478,.352],[1.478,.51],[1.469,.52],[1.437,.538],[1.416,topHeight],[.001,topHeight]], plateFinish);
  const ticks = new Mesh(platterMarks(1.478, topHeight), indexes);
  ticks.name = "Engraved radial graduations";
  platter.add(ticks);
  return { base, platter, topHeight, studioFinishes };
}

export function createProduct(renderer, color) {
  const scene = new Scene();
  // Positive Z is the front of the wrap and the triple mark on the platter.
  const camera = new PerspectiveCamera(40.4, 2.24, 0.1, 45);
  camera.position.set(0, 3.93, 8.55);
  camera.lookAt(0, 1.83, 0);
  const root = new Group();
  root.name = "Rotating flask and platter";
  const { base, platter, topHeight, studioFinishes } = displayTurntable(color);
  root.position.y = topHeight;
  platter.position.y = -topHeight;
  root.add(platter);
  scene.add(base, root);
  scene.environment = softboxEnvironment(color);
  const backdrop = background();
  const shadow = contactShadow();
  shadow.name = "Flask contact shadow";
  const floor = reflectiveFloor();
  shadow.position.y += topHeight;
  const floorShadow = contactShadow();
  floorShadow.name = "Stationary base contact shadow";
  floorShadow.scale.set(2.65, 2.62, 1);
  scene.add(backdrop, floor, floorShadow, shadow);

  const material = (color, roughness, metalness) =>
    new MeshStandardMaterial({ color, roughness, metalness });
  const powder = material(color("flask-body"), 0.32, 0.42);
  const handle = material(color("handle"), 0.28, 0.38);
  const lid = material(color("lid"), 0.28, 0.42);
  const steel = material(color("steel"), 0.22, 0.9);
  const rubber = material(color("rubber"), 0.64, 0.05);
  const parts = [];
  function part(name, geometry, finish) {
    const mesh = new Mesh(geometry, finish);
    mesh.name = name;
    root.add(mesh);
    parts.push(mesh);
    return mesh;
  }
  function turn(name, profile, finish, segments = 96) {
    const points = profile.map(([r, y]) => new Vector2(r, y));
    return part(name, new LatheGeometry(points, segments), finish);
  }
  const body = turn(
    "Powder-coated spun steel with fluted heel",
    [
      [0.001, 0.03],
      [0.48, 0.03],
      [0.534, 0.043],
      [0.572, 0.069],
      [0.59, 0.106],
      [0.599, 0.144],
      [0.604, 0.19],
      [0.606, 0.24],
      [0.609, 0.32],
      [0.611, 0.42],
      [0.612, 0.53],
      [0.612, 0.64],
      [0.612, 0.73],
      [0.612, 0.82],
      [0.612, 1.19],
      [0.612, 1.77],
      [0.609, 2.08],
      [0.607, 2.149],
      [0.598, 2.21],
      [0.58, 2.266],
      [0.548, 2.324],
      [0.492, 2.394],
      [0.426, 2.472],
      [0.375, 2.556],
      [0.355, 2.61],
      [0.348, 2.66],
      [0.348, 2.716],
      [0.36, 2.731],
      [0.357, 2.751],
      [0.001, 2.751],
    ],
    powder,
    160,
  );
  const positions = body.geometry.attributes.position;
  for (let i = 0; i < positions.count; i++) {
    const y = positions.getY(i);
    if (y < 0.106 || y > 0.82) continue;
    const x = positions.getX(i),
      z = positions.getZ(i);
    const amount = Math.sin((Math.PI * (y - 0.106)) / 0.714) ** 1.6;
    const k =
      1 - amount * 0.019 * ((1 + Math.cos(Math.atan2(x, z) * 32)) / 2) ** 2;
    positions.setXYZ(i, x * k, y, z * k);
  }
  body.geometry.computeVertexNormals();
  turn(
    "Brushed steel heel trim",
    [
      [0.551, 0.047],
      [0.58, 0.064],
      [0.586, 0.077],
      [0.583, 0.083],
    ],
    steel,
  );
  turn(
    "Recessed rubber foot",
    [
      [0.001, 0.004],
      [0.468, 0.004],
      [0.514, 0.012],
      [0.521, 0.031],
      [0.51, 0.044],
    ],
    rubber,
  );
  turn(
    "Brushed neck ferrule",
    [
      [0.345, 2.687],
      [0.365, 2.697],
      [0.37, 2.714],
      [0.37, 2.808],
      [0.363, 2.825],
    ],
    steel,
  );
  turn(
    "Silicone lid seal",
    [
      [0.355, 2.786],
      [0.379, 2.797],
      [0.38, 2.823],
      [0.368, 2.84],
    ],
    rubber,
  );
  turn(
    "Screw cap",
    [
      [0.01, 2.82],
      [0.383, 2.82],
      [0.408, 2.827],
      [0.423, 2.851],
      [0.426, 2.883],
      [0.417, 3.119],
      [0.421, 3.137],
      [0.412, 3.154],
      [0.383, 3.171],
      [0.23, 3.177],
      [0.01, 3.177],
    ],
    lid,
  );
  part("Machined vertical grip ribs", capKnurl(), lid);
  turn(
    "Lower cap bead",
    [
      [0.423, 2.854],
      [0.43, 2.862],
      [0.43, 2.874],
      [0.424, 2.884],
    ],
    handle,
  );
  part("Hinged carry bow", carryHandle(), handle);
  for (const side of [-1, 1]) {
    const pin = part(
      "Brushed hinge pin",
      new CylinderGeometry(0.052, 0.052, 0.022, 24),
      steel,
    );
    pin.rotation.x = Math.PI / 2;
    pin.position.set(side < 0 ? -.283 : .318, 3.139, .068);
  }
  const label = part(
    "Front specification label · 120 degree wrap",
    new CylinderGeometry(.615, .615, .79, 54, 1, true, -Math.PI / 3, 2 * Math.PI / 3),
    makeLabel(renderer, color),
  );
  label.position.y = 1.26;

  const ambient = new HemisphereLight(color("ambient-sky"), color("ambient-floor"), 1.1);
  const key = new DirectionalLight(color("key-light"), 2.5);
  const edge = new DirectionalLight(color("edge-light"), 2.4);
  const fill = new DirectionalLight(color("fill-light"), 0.9);
  key.position.set(-4, 6, 5);
  edge.position.set(2.8, 3.4, -2.5);
  fill.position.set(3.5, 2.9, 4.5);
  scene.add(ambient, key, edge, fill);

  // A mirrored instance reuses the identical, labelled meshes. Its fade is measured
  // below the floor in world space, so its silhouette tracks every drag angle.
  const reflectionStrength = { value: .65 };
  const mirror = new Group();
  mirror.name = "Floor reflection";
  mirror.scale.y = -1;
  const reflectedRoot = root.clone(true);
  const reflectedBase = base.clone(true);
  mirror.add(reflectedRoot, reflectedBase);
  scene.add(mirror);
  const reflectionMaterials = new Map();
  mirror.traverse((copy) => {
    if (!copy.isMesh) return;
    const source = copy.material;
    let reflected = reflectionMaterials.get(source);
    if (!reflected) {
      reflected = source.clone();
      reflected.transparent = true;
      reflected.depthWrite = false;
      reflected.onBeforeCompile = (shader) => {
        shader.uniforms.reflectionStrength = reflectionStrength;
        shader.vertexShader =
          "varying float vBelowFloor;\n" +
          shader.vertexShader.replace(
            "#include <project_vertex>",
            "#include <project_vertex>\n vBelowFloor = max(0., -(modelMatrix * vec4(transformed, 1.)).y);",
          );
        shader.fragmentShader =
          "uniform float reflectionStrength; varying float vBelowFloor;\n" +
          shader.fragmentShader.replace(
            "#include <alphamap_fragment>",
            "#include <alphamap_fragment>\n diffuseColor.a *= reflectionStrength * exp(-vBelowFloor * 1.22) * (1. - smoothstep(.72, 1.05, vBelowFloor));",
          );
      };
      reflectionMaterials.set(source, reflected);
    }
    copy.material = reflected;
  });

  const studyMeshes = [...parts, ...base.children, ...platter.children];
  const regularMaterials = studyMeshes.map((mesh) => mesh.material);
  const wireSurface = new MeshBasicMaterial({
    color: color("wire-base"),
    polygonOffset: true,
    polygonOffsetFactor: 2,
    polygonOffsetUnits: 2,
  });
  const wire = new LineBasicMaterial({ color: color("wire-light"), toneMapped: false });
  const topology = studyMeshes.map((mesh) => {
    const lines = surfaceLines(
      mesh.geometry,
      wire,
      mesh.name === "Machined vertical grip ribs",
    );
    mesh.add(lines);
    lines.visible = false;
    return lines;
  });
  function setLook(side, wireProof = false) {
    const dark = side === "right";
    backdrop.material.uniforms.campaign.value = Number(dark);
    floor.material.uniforms.campaign.value = Number(dark);
    shadow.material.uniforms.strength.value = dark ? 0.9 : 0.78;
    scene.environmentIntensity = dark ? 0.62 : 1.24;
    ambient.intensity = dark ? 0.35 : 1.5;
    key.intensity = dark ? 4.2 : 2.56;
    edge.intensity = dark ? 5.4 : 1.6;
    fill.intensity = dark ? 0.52 : 0.84;
    if (dark) {
      key.position.set(3.4, 4.5, 1.2);
      edge.position.set(-2.9, 2.8, -0.4);
    } else {
      key.position.set(-4.0, 6.0, 5.0);
      edge.position.set(2.8, 3.4, -2.5);
    }
    key.color.set(dark ? color("key-campaign") : color("key-studio"));
    edge.color.set(dark ? color("edge-campaign") : color("edge-studio"));
    mirror.visible = dark && !wireProof;
    floorShadow.visible = shadow.visible = !wireProof;
    floorShadow.material.uniforms.strength.value = dark ? 0.86 : 0.66;
    reflectedRoot.quaternion.copy(root.quaternion);
    reflectedRoot.position.copy(root.position);
    reflectedRoot.scale.copy(root.scale);
    wire.color.set(dark ? color("wire-campaign") : color("wire-studio"));
    wireSurface.color.set(dark ? color("wire-surface-campaign") : color("wire-surface-studio"));
    studyMeshes.forEach((mesh, i) => {
      const finish = regularMaterials[i];
      const surface = dark ? finish : (studioFinishes.get(finish) ?? finish);
      mesh.material = wireProof ? wireSurface : surface;
      topology[i].visible = wireProof;
    });
    label.visible = !wireProof;
  }
  setLook("left");
  return { scene, camera, root, setLook };
}
