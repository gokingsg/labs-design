import {
  ACESFilmicToneMapping,
  MathUtils,
  PCFSoftShadowMap,
  SRGBColorSpace,
  WebGLRenderer,
} from "three";
import { createProduct } from "./product.js";
import { createArch } from "./arch.js";

export function createStudy(canvas, kind, context) {
  const renderer = new WebGLRenderer({
    canvas,
    context,
    antialias: true,
    alpha: false,
  });
  renderer.outputColorSpace = SRGBColorSpace;
  renderer.toneMapping = ACESFilmicToneMapping;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = PCFSoftShadowMap;
  const properties = getComputedStyle(canvas);
  const color = (name) => properties.getPropertyValue(`--color-signature-${kind}-${name}`).trim();
  const model =
    kind === "product" ? createProduct(renderer, color) : createArch(renderer, color);
  return { renderer, model, width: 0, height: 0 };
}

export function sizeStudy(study, width, height, ratio) {
  const {
    renderer,
    model: { camera },
  } = study;
  ratio = Math.min(2, ratio);
  if (
    width === study.width &&
    height === study.height &&
    renderer.getPixelRatio() === ratio
  )
    return;
  study.width = width;
  study.height = height;
  renderer.setDrawingBufferSize(width, height, ratio);
  renderer.setViewport(0, 0, width, height);
  if (camera.isPerspectiveCamera) {
    camera.aspect = width / height;
  } else {
    const center = (camera.right + camera.left) / 2;
    const halfWidth = ((camera.top - camera.bottom) * width) / (2 * height);
    camera.left = center - halfWidth;
    camera.right = center + halfWidth;
  }
  camera.updateProjectionMatrix();
}

// Only the scissor rectangle changes between passes. Both use the full-size
// viewport, the same camera and the same mesh transforms for this frame.
export function drawStudy(study, split, angle, wireProof = false) {
  const { renderer, model, width, height } = study;
  const cut = Math.round((width * split) / 100);
  model.root.rotation.y = MathUtils.degToRad(angle);
  renderer.setScissorTest(true);
  function pass(side, x, w) {
    if (w <= 0) return;
    model.setLook(side, wireProof);
    renderer.setScissor(x, 0, w, height);
    renderer.render(model.scene, model.camera);
  }
  pass("left", 0, cut);
  pass("right", cut, width - cut);
  renderer.setScissorTest(false);
}
