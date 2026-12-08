import { mountSignature } from "./signature.js";

const signature = document.querySelector("#root > .sea-v6");
if (signature) {
  mountSignature(signature);
  requestAnimationFrame(() => {
    document.documentElement.dataset.scRenderReady = "true";
  });
}
