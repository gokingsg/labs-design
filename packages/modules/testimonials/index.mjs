// 迁入 Sea Cloud design-canvas packages/modules/testimonials/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfShell, wfItems, wfText } from '../src/wireframe.mjs';
export function Testimonials({ variant, content }) {
    const collection = variant === 'quote-collection';
    const heading = wfText(content, 'heading');
    const quotations = wfItems(content, 'quotations');
    const visible = collection ? quotations : quotations.slice(0, 1);
    return (_jsxs(WfShell, { className: `dc-testimonials${collection ? ' dc-testimonials--collection' : ''}`, label: heading ?? 'Testimonials', children: [collection && heading && _jsx("h2", { children: heading }), _jsx("div", { className: "dc-testimonial-figures", children: visible.map((quotation, index) => {
                    const quote = wfText(quotation, 'quote');
                    return (_jsxs("figure", { className: "dc-testimonial", children: [_jsxs("blockquote", { children: [_jsx("p", { className: "dc-testimonial-quotation", children: quote }), _jsx(WfBody, { text: wfText(quotation, 'description'), className: "dc-testimonial-lines" })] }), _jsx("figcaption", { children: wfText(quotation, 'attribution') })] }, `${index}-${quote ?? ''}`));
                }) })] }));
}
