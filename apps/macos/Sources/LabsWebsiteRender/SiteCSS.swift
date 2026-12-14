import LabsWebsiteCore

enum SiteCSS {
    static func make(_ style: SiteStyle, appearance: WebsiteAppearance? = nil) -> String {
        ":root {\n" + StyleTokens.declarations(style, appearance: appearance) + "\n}\n\n" + rules + "\n"
    }

    static let coverArt = """
    .cover-art {
      width: 100%; aspect-ratio: 3 / 2; border-radius: var(--radius);
      --field: color-mix(in srgb, var(--block-paper) 84%, var(--action-bg));
      --line-art: color-mix(in srgb, var(--block-ink) 66%, var(--action-bg));
      background:
        radial-gradient(circle at 72% 28%, var(--action-bg) 0 12%, transparent 12.3%),
        repeating-radial-gradient(circle at 26% 96%, transparent 0 2.1%, var(--line-art) 2.2% 2.5%, transparent 2.6% 3.4%) 0 100% / 100% 100%,
        var(--field);
    }
    """

    private static let rules = """
    *, *::before, *::after { box-sizing: border-box; }
    body {
      margin: 0;
      background: var(--paper);
      color: var(--ink);
      font: var(--body-weight) var(--body)/var(--leading) var(--font-body);
      overflow-wrap: anywhere;
    }
    :where(h1, h2, h3, p, blockquote, ul, ol, hr) { margin: 0; }
    :where(ul, ol) { padding: 0; list-style: none; }
    :where(h1, h2, h3) {
      font-family: var(--font-title);
      font-weight: var(--title-weight);
      line-height: 1.16;
      white-space: pre-line;
    }
    h1 { font-size: var(--h1); }
    h2 { font-size: var(--h2); }
    h3 { font-size: var(--h3); }
    :where(p, blockquote) { white-space: pre-line; }
    a { color: inherit; text-underline-offset: .18em; }
    :where(a, summary):focus-visible { outline: 2px solid currentColor; outline-offset: 3px; }
    img { display: block; max-width: 100%; height: auto; border-radius: var(--radius); }
    hr { width: 100%; border: 0; border-top: 1px solid var(--block-line); }

    .block {
      --max: 1120px;
      --gutter: 48px;
      --inset: 0px;
      --pad: calc(var(--space) * 4);
      --gap: var(--space);
      --align: start;
      --block-ink: var(--ink);
      --block-subtle: var(--subtle);
      --block-line: var(--line);
      --block-paper: var(--paper);
      --block-card: var(--surface);
      --action-bg: var(--accent);
      --action-ink: var(--on-accent);
      background: var(--block-paper);
      color: var(--block-ink);
      text-align: var(--align);
    }
    .draft-slot { border: 1px dashed currentColor; padding: var(--space); opacity: .75; }
    .block__media .draft-slot { width: 100%; min-height: 12em; display: grid; place-items: center; }
    .block:not(:empty) { padding-block: var(--pad); }
    .block__inner {
      width: min(calc(100% - 2 * var(--gutter) + 2 * var(--inset)), var(--max));
      margin-inline: auto;
      padding-inline: var(--inset);
    }
    .width--narrow { --max: 720px; }
    .width--wide { --max: 1280px; }
    .width--full { --max: 100%; --inset: var(--gutter); }
    .spacing--compact { --pad: calc(var(--space) * 2); --gap: calc(var(--space) * .75); }
    .spacing--spacious { --pad: calc(var(--space) * 6); --gap: calc(var(--space) * 1.5); }
    .align--center { --align: center; }
    .align--trailing { --align: end; }
    .surface--muted { --block-paper: var(--muted); }
    .surface--inverse, .surface--accent {
      --block-subtle: var(--block-ink);
      --block-line: color-mix(in srgb, var(--block-ink) 38%, var(--block-paper));
      --block-card: color-mix(in srgb, var(--block-ink) 8%, var(--block-paper));
      --action-bg: var(--block-ink);
      --action-ink: var(--block-paper);
    }
    .surface--inverse { --block-paper: var(--inverse); --block-ink: var(--on-inverse); }
    .surface--accent { --block-paper: var(--accent); --block-ink: var(--on-accent); }

    .layout--stack .block__inner, .block__copy, .block__media {
      display: grid;
      gap: var(--gap);
      justify-items: var(--align);
    }
    .layout--split .block__inner {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      align-items: center;
      gap: calc(var(--gap) * 2.5);
    }
    .layout--split .block__inner:has(.block__media):has(.block__copy) {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
    .media--end .block__media { order: 1; }
    .block__media img { width: 100%; }
    .layout--bar .block__inner {
      display: flex;
      align-items: center;
      justify-content: var(--align);
      flex-wrap: wrap;
      gap: var(--gap);
    }
    .layout--bar .block__inner > * { min-width: 0; max-width: 100%; }
    .layout--bar .block__inner > :is(h1, h2, h3) { font-size: var(--h3); }
    .layout--bar .links { flex: 1 1 auto; }
    .links ul { display: flex; flex-wrap: wrap; gap: 8px 16px; justify-content: var(--align); }
    .links a { display: block; padding-block: 4px; }
    .layout--bar .links ul { gap: 8px 28px; }
    .layout--bar .links a { font-size: 16px; font-weight: 500; text-decoration: none; }
    .layout--bar .links a:hover { text-decoration: underline; }

    .eyebrow, .text--small, .item__meta { font-size: 14px; color: var(--block-subtle); }
    .eyebrow { font-weight: 700; letter-spacing: .08em; }
    .text--body, .text--lead { color: var(--block-subtle); }
    .text--lead { font-size: calc(var(--body) + 4px); }
    .text--quote { font: italic var(--title-weight) var(--h2)/1.36 var(--font-title); }
    .buttons { display: flex; flex-wrap: wrap; gap: 8px; justify-content: var(--align); }
    .button {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      min-height: 44px;
      max-width: 100%;
      padding: 8px 18px;
      border: 1px solid transparent;
      border-radius: var(--button-radius);
      font-weight: 600;
      font-size: 15px;
      line-height: 1.4;
      text-align: center;
      text-decoration: none;
    }
    .button--primary { background: var(--action-bg); color: var(--action-ink); }
    .button--primary:focus-visible { outline-color: var(--block-ink); }
    .button--secondary { border-color: currentColor; }
    .button--link, .button:hover { text-decoration: underline; }
    .button--link { padding-inline: 8px; }

    .columns--1 { --columns: 1; }
    .columns--2 { --columns: 2; }
    .columns--3 { --columns: 3; }
    .columns--4 { --columns: 4; }
    .columns--5 { --columns: 5; }
    .columns--6 { --columns: 6; }
    .items { width: 100%; display: grid; gap: var(--gap); }
    .items:is(.items--cards, .items--metrics, .items--steps, .items--logos, .items--gallery) {
      grid-template-columns: repeat(var(--columns), minmax(0, 1fr));
    }
    .items > li { min-width: 0; display: grid; align-content: start; gap: 8px; }
    .item__copy { display: grid; justify-items: var(--align); gap: 8px; min-width: 0; }
    .items--cards > li, .items--metrics > li {
      padding: var(--space);
      border: 1px solid var(--block-line);
      border-radius: var(--radius);
      background: var(--block-card);
    }
    .items--list > li { border-top: 1px solid var(--block-line); padding-top: var(--space); }
    .items--list > li:has(> :is(img, a)):has(> .item__copy) {
      grid-template-columns: minmax(0, 1fr) minmax(0, 2fr);
      gap: var(--gap);
      align-items: start;
    }
    :is(.items--cards, .items--list, .items--gallery) img { width: 100%; }
    .items--gallery img { aspect-ratio: 4 / 3; object-fit: cover; }
    .items--logos img {
      width: 100%; height: 96px; padding: 12px;
      object-fit: contain; background: var(--surface);
    }
    .items--metrics .item__meta {
      font: var(--title-weight) var(--h2)/1.16 var(--font-title);
      font-variant-numeric: tabular-nums;
      color: var(--block-ink);
    }
    .items--steps { counter-reset: step; }
    .items--steps > li { counter-increment: step; justify-items: var(--align); }
    .items--steps > li::before {
      content: counter(step, decimal-leading-zero);
      font-size: 1em; font-weight: 700; font-variant-numeric: tabular-nums; color: var(--block-subtle);
    }
    .items--faq summary { cursor: pointer; font-weight: 600; }

    :where(h1,h2,h3) { text-wrap: balance; }
    .text--lead { max-width: 42em; text-wrap: pretty; }
    [data-preset="nav"].layout--bar .links ul { justify-content: var(--align); }
    [data-preset="nav"] .links a { min-height: 40px; display: grid; align-items: center; }
    .items--steps > li {
      border-top: 2px solid var(--block-line);
      padding: var(--space) 0;
    }
    .items--steps .item__meta { color: var(--block-ink); font-weight: 600; letter-spacing: .04em; }
    .items--faq { gap: 0; border-bottom: 1px solid var(--block-line); }
    .items--faq > details { border-top: 1px solid var(--block-line); }
    .items--faq summary { padding-block: var(--space); }
    .items--faq details[open] > .item__copy { margin-top: 0; padding-bottom: var(--space); color: var(--block-subtle); }
    .items--cards > li:has(> img) {
      background: transparent;
      border: 0;
      padding: 0;
      gap: var(--space);
    }
    .items--cards > li:has(> img) p { color: var(--block-subtle); }
    .button--primary:hover { filter: brightness(1.08); }
    .button--secondary:hover { background: color-mix(in srgb, currentColor 8%, transparent); }
    @media (prefers-reduced-motion: no-preference) {
      .button { transition: filter .18s, background-color .18s; }
    }
    .block[class*="crop--"] :is(.block__inner, .item__copy) img { width: 100%; height: auto; object-fit: cover; aspect-ratio: auto; }
    .block.crop--landscape .block__inner img { aspect-ratio: 16 / 9; }
    .block.crop--portrait .block__inner img { aspect-ratio: 4 / 5; }
    .block.crop--square .block__inner img { aspect-ratio: 1; }
    .block.crop--contain .block__inner img { aspect-ratio: 4 / 3; object-fit: contain; }
    @media (min-width: 721px) and (max-width: 960px) {
      .block { --gutter: 24px; }
      .items:is(.items--cards, .items--steps, .items--gallery) {
        grid-template-columns: repeat(min(var(--columns), 2), minmax(0, 1fr));
      }
    }
    @media (max-width: 720px) {
      h1 { font-size: var(--h1-mobile); }
      h2, .text--quote, .items--metrics .item__meta { font-size: var(--h2-mobile); }
      .block { --gutter: 16px; --pad: calc(var(--space) * 2.5); --gap: calc(var(--space) * .75); }
      .spacing--compact { --pad: calc(var(--space) * 1.25); --gap: calc(var(--space) * .5); }
      .spacing--spacious { --pad: calc(var(--space) * 3.5); --gap: var(--space); }
      .layout--split .block__inner:has(.block__media):has(.block__copy) { grid-template-columns: minmax(0, 1fr); }
      .layout--split .block__inner { gap: calc(var(--gap) * 1.5); }
      .media--end .block__media { order: 0; }
      .layout--bar .links { flex-basis: 100%; order: 1; overflow-x: auto; }
      [data-preset="nav"].layout--bar .block__inner { justify-content: space-between; }
      [data-preset="nav"].layout--bar .links ul { gap: 0 16px; justify-content: var(--align); }
      .layout--bar .links ul { flex-wrap: wrap; justify-content: var(--align); }
      .layout--bar .links li { max-width: 100%; white-space: normal; }
      .button { padding-inline: 14px; }
      .button--link { padding-inline: 8px; }
      .items:is(.items--cards, .items--steps) { grid-template-columns: minmax(0, 1fr); }
      .items:is(.items--metrics, .items--logos, .items--gallery) { grid-template-columns: repeat(min(var(--columns), 2), minmax(0, 1fr)); }
      .items--list > li:has(> :is(img, a)):has(> .item__copy) { grid-template-columns: minmax(0, 1fr); }
    }
    """
}
