// 迁入 Sea Cloud design-canvas packages/modules/process-timeline/diagram.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
export function FlowDiagram({ media, resolveAsset }) {
    const url = media ? resolveAsset(media.asset) : undefined;
    if (url)
        return _jsx("img", { className: "dc-flow-graphic dc-flow-graphic--image", src: url, alt: media?.alt ?? '' });
    return (_jsxs("div", { className: "dc-flow-graphic", "aria-hidden": "true", children: [_jsx("span", {}), _jsx("span", {}), _jsx("span", {}), _jsx("span", {}), _jsx("span", {})] }));
}
