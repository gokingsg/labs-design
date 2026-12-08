// 迁入 Sea Cloud design-canvas packages/modules/navigation/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfLink, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
export function Navigation({ variant, content, resolveAsset }) {
    const brand = wfLink(content, 'brand');
    const logo = wfMedia(content, 'logo');
    const logoUrl = logo && resolveAsset(logo.asset);
    const isUtility = variant === 'utility-band';
    const utilityLinks = wfItems(content, 'utilityLinks');
    const utilityLabel = wfText(content, 'utilityLabel');
    const links = wfItems(content, 'links');
    const action = wfLink(content, 'action');
    const renderLinks = () => links.map((item, index) => {
        const link = wfLink(item, 'link');
        return link && _jsx("li", { children: _jsx(WfLink, { className: "dc-navigation__link", link: link }) }, index);
    });
    return (_jsxs(WfShell, { as: "nav", label: "Site navigation", className: `dc-navigation${isUtility ? ' dc-navigation--utility' : ''}`, children: [isUtility && (utilityLinks.length > 0 || utilityLabel) && (_jsxs("div", { className: "dc-navigation__utility", children: [utilityLabel && _jsx("span", { children: utilityLabel }), utilityLinks.map((item, index) => (_jsx(WfLink, { className: "dc-navigation__link", link: wfLink(item, 'link') }, index)))] })), _jsxs("div", { className: "dc-navigation__main", children: [_jsx(WfLink, { link: brand, className: logoUrl ? 'dc-navigation__logo' : 'dc-navigation__brand', children: logoUrl && _jsx("img", { src: logoUrl, alt: logo?.alt || brand?.label }) }), _jsx("ul", { className: "dc-navigation__links", children: renderLinks() }), _jsx(WfLink, { button: true, link: action, className: "dc-navigation__action" }), _jsxs("details", { className: "dc-navigation__menu", children: [_jsx("summary", { "aria-label": "\u83DC\u5355 Menu", children: _jsx("span", { className: "dc-navigation__menu-icon", "aria-hidden": "true" }) }), _jsx("ul", { children: renderLinks() }), isUtility && utilityLinks.map((item, index) => _jsx(WfLink, { link: wfLink(item, 'link') }, index)), _jsx(WfLink, { button: true, link: action })] })] })] }));
}
