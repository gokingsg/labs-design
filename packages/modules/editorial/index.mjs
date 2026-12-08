// 迁入 Sea Cloud design-canvas packages/modules/editorial/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, Fragment as _Fragment, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfTextBlock } from '../tab-switcher/index.mjs';
import { WfBody, WfLink, WfShell, wfItems, wfLink, wfText } from '../src/wireframe.mjs';
export function Editorial({ variant, content }) {
    const statement = variant === 'statement-block';
    const title = (statement && wfText(content, 'statementTitle')) || wfText(content, 'headline');
    const description = wfText(content, 'description');
    const paragraphs = wfItems(content, 'paragraphs');
    const action = wfLink(content, 'action');
    const placeholderLink = wfText(content, 'linkLabel');
    return (_jsxs(WfShell, { as: "article", className: `dc-editorial${statement ? ' dc-editorial-statement' : ''}`, label: title, children: [_jsxs("div", { className: "dc-editorial-reading", children: [title && _jsx("h2", { children: title }), statement ? _jsx(WfBody, { text: description, className: "dc-editorial-summary" }) : (_jsxs(_Fragment, { children: [description && _jsx(WfBody, { text: description }), paragraphs.map((paragraph, index) => _jsx(WfTextBlock, { text: wfText(paragraph, 'description') }, index))] }))] }), action ? _jsx(WfLink, { link: action, className: "dc-editorial-action" })
                : statement && placeholderLink && _jsx("span", { className: "dc-editorial-action", children: placeholderLink })] }));
}
