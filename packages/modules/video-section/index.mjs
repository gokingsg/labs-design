// 迁入 Sea Cloud design-canvas packages/modules/video-section/index.tsx，使用 React JSX 运行时。
import { jsx as _jsx, Fragment as _Fragment, jsxs as _jsxs } from "react/jsx-runtime";
/** @jsxRuntime automatic */
import { useState } from 'react';
import { WfDiagram } from '../tab-switcher/index.mjs';
import { WfBody, WfLink, WfShell, wfLink, wfMedia, wfText } from '../src/wireframe.mjs';
const videoFile = /\.(?:mp4|webm|ogv)(?:[?#]|$)/iu;
export function VideoSection({ variant, content, resolveAsset }) {
    const [playing, setPlaying] = useState(false);
    const diagram = variant === 'diagram-and-playback-entry';
    const title = wfText(content, 'headline');
    const caption = wfText(content, 'caption');
    const linkLabel = wfText(content, 'linkLabel');
    const actionLabel = wfText(content, 'actionLabel');
    const playback = wfLink(content, 'playback');
    const captionLink = wfLink(content, 'captionLink');
    const icon = wfMedia(content, 'playIcon');
    const iconUrl = icon && resolveAsset(icon.asset);
    const poster = wfMedia(content, 'poster');
    const posterUrl = poster && resolveAsset(poster.asset);
    const media = wfMedia(content, 'media');
    const embed = playback && videoFile.test(playback.href);
    const playerLabel = wfText(content, 'playerLabel') ?? playback?.label;
    const playerFace = _jsxs(_Fragment, { children: [posterUrl && _jsx("img", { className: "dc-video-poster", src: posterUrl, alt: poster.alt }), iconUrl && _jsx("img", { className: "dc-video-icon", src: iconUrl, alt: "" }), playerLabel && _jsx("span", { children: playerLabel })] });
    const player = embed && playing ? (_jsx("video", { className: "dc-video-player", src: playback.href, poster: posterUrl, controls: true, autoPlay: true, playsInline: true, "aria-label": playback.label })) : playback ? (embed ? _jsx("button", { type: "button", className: "dc-video-player", onClick: () => setPlaying(true), "aria-label": playback.label, children: playerFace })
        : _jsx(WfLink, { className: "dc-video-player", link: playback, children: playerFace })) : _jsx("div", { className: "dc-video-player", children: playerFace });
    return (_jsx(WfShell, { className: `dc-video${diagram ? ' dc-video-diagram' : ''}`, label: title, children: diagram ? (_jsxs(_Fragment, { children: [_jsx("div", { className: "dc-video-preview", children: embed && playing ? player : _jsx(WfDiagram, { media: media, resolveAsset: resolveAsset }) }), _jsxs("div", { className: "dc-video-entry", children: [title && _jsx("h2", { children: title }), _jsx(WfBody, { text: wfText(content, 'description'), className: "dc-video-description" }), playback ? (embed ? _jsx("button", { type: "button", className: "dc-button", onClick: () => setPlaying(true), children: playback.label })
                            : _jsx(WfLink, { link: playback, button: true })) : actionLabel && _jsx("span", { className: "dc-button dc-video-placeholder-action", children: actionLabel })] })] })) : (_jsxs(_Fragment, { children: [player, _jsxs("div", { className: "dc-video-caption", children: [caption && _jsx("span", { className: "dc-video-caption-label", children: caption }), captionLink ? _jsx(WfLink, { className: "dc-video-link", link: captionLink })
                            : linkLabel && _jsx("span", { className: "dc-video-link", children: linkLabel })] })] })) }));
}
