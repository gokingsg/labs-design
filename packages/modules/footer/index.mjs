// 迁入 Sea Cloud design-canvas packages/modules/footer/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { WfBody, WfLink, WfShell, wfItems, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
export function Footer({ variant, content, resolveAsset }) {
    const brand = wfLink(content, 'brand');
    const logo = wfMedia(content, 'logo');
    const logoUrl = logo && resolveAsset(logo.asset);
    const subscription = wfLink(content, 'subscription');
    const subscriptionHeadline = wfText(content, 'subscriptionHeadline');
    const subscriptionLabel = wfText(content, 'subscriptionLabel');
    const isSubscription = variant === 'subscription-and-sitemap';
    const legalLinks = wfItems(content, 'legalLinks');
    const copyright = wfText(content, 'copyright');
    return (_jsxs(WfShell, { as: "footer", className: `dc-footer${isSubscription ? ' dc-footer--subscription' : ''}`, children: [isSubscription ? (_jsxs("div", { className: "dc-footer__signup", children: [subscriptionHeadline && _jsx("h2", { children: subscriptionHeadline }), subscriptionLabel && _jsxs("div", { className: "dc-footer__field-preview", "aria-hidden": "true", children: [subscriptionLabel, _jsx("span", { children: _jsx("span", {}) })] }), _jsx(WfLink, { button: true, link: subscription })] })) : (_jsxs("div", { className: "dc-footer__identity", children: [_jsx(WfLink, { link: brand, className: logoUrl ? 'dc-footer__logo' : 'dc-footer__brand', children: logoUrl && _jsx("img", { src: logoUrl, alt: logo?.alt || brand?.label }) }), _jsx(WfBody, { text: wfText(content, 'body') })] })), _jsx("div", { className: "dc-footer__groups", children: wfItems(content, 'groups').map((group, index) => {
                    const links = wfItems(group, 'links');
                    return (_jsxs("div", { className: "dc-footer__group", children: [_jsx("h3", { children: wfText(group, 'heading') }), links.length > 0 ? (_jsx("ul", { children: links.map((item, linkIndex) => {
                                    const link = wfLink(item, 'link');
                                    return link && _jsx("li", { children: _jsx(WfLink, { link: link }) }, linkIndex);
                                }) })) : (_jsxs("span", { className: "dc-footer__group-lines", "aria-hidden": "true", children: [_jsx("span", {}), _jsx("span", {}), _jsx("span", {})] }))] }, index));
                }) }), (legalLinks.length > 0 || copyright) && (_jsxs("div", { className: "dc-footer__legal", children: [copyright && _jsx("small", { children: copyright }), legalLinks.map((item, index) => _jsx(WfLink, { link: wfLink(item, 'link') }, index))] }))] }));
}
