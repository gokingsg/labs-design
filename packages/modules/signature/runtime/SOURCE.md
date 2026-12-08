# 来源

本目录与 `../../compute-selector/service-map.js`、`isometric.js` 拷贝自
`~/Codex/Sea Cloud/design-canvas/packages/modules/signature/runtime` 与 `compute-selector`（只读源项目），T36 迁入，未改逻辑。

- `client.js` 不参与 Labs 构建。Labs 入口为 `../../src/site-runtime.mjs`，在水合后对每个 `.sea-v6` 调用 `mountSignature`。
- `inside/live.js` 依赖 three@0.180.0，单独打包为 `site-inside.js`（全局名 `SeaCloudInsideRuntime`），由 `inside-sea.js` 在画廊接近视口时按需加载。
