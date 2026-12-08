// 迁入 Sea Cloud design-canvas packages/modules/proof-strip/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useId } from 'react';
import { readList, readMedia, readRecord, readText } from '../src/content.mjs';
export function readProofContent(values) {
    const logos = readList(values.logos, (brand) => {
        const image = readMedia(readRecord(brand)?.image);
        return image && { image };
    });
    if (!logos?.length)
        return;
    return { title: readText(values.title), summary: readText(values.summary), logos };
}
export function ProofStrip({ content, resolveAsset }) {
    const titleId = useId();
    return (_jsx("section", { className: "sc-module sc-proof", "aria-labelledby": content.title ? titleId : undefined, children: _jsxs("div", { className: "sc-wrap sc-proof-inner", children: [content.summary && _jsx("p", { children: content.summary }), _jsxs("div", { className: "sc-proof-brands", children: [content.title && _jsx("h2", { id: titleId, children: content.title }), _jsx("ul", { role: "list", children: content.logos.map(({ image }, index) => {
                                const src = resolveAsset(image.asset);
                                return (_jsx("li", { children: src ? _jsx("img", { src: src, alt: image.alt }) : image.alt }, `${image.asset}-${index}`));
                            }) })] })] }) }));
}
