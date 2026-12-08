export function mountChrome(root, { listen, onDispose }) {
  const nav = root.querySelector("#navigation");
  const menu = root.querySelector(".mobile-menu");
  if (nav && menu) mountMenu(nav, menu, listen);

  const dialog = root.querySelector("#detail");
  if (dialog) mountDialog(root, dialog, listen);

  if (root.parentElement?.id !== "root") return;
  const page = root.ownerDocument.documentElement;
  const previousPadding = page.style.scrollPaddingTop;
  function scrollPadding() {
    page.style.scrollPaddingTop = getComputedStyle(root).getPropertyValue("--nav-h");
  }
  scrollPadding();
  listen(window, "resize", scrollPadding);
  onDispose(() => { page.style.scrollPaddingTop = previousPadding; });
}

function mountMenu(nav, menu, listen) {
  function setMenu(open) {
    nav.classList.toggle("open", open);
    menu.setAttribute("aria-expanded", String(open));
    menu.setAttribute("aria-label", open ? "Close navigation" : "Open navigation");
    menu.querySelector("use")?.setAttribute("href", open ? "#i-close" : "#i-menu");
  }

  listen(menu, "click", () => setMenu(!nav.classList.contains("open")));
  listen(nav, "click", (event) => {
    if (event.target.closest("a")) setMenu(false);
  });
  listen(document, "click", (event) => {
    if (nav.classList.contains("open") && !event.composedPath().includes(menu.closest(".mast"))) setMenu(false);
  });
  listen(document, "keydown", (event) => {
    if (event.key === "Escape" && nav.classList.contains("open")) {
      setMenu(false);
      menu.focus();
    }
  });
  listen(matchMedia("(min-width:681px)"), "change", (event) => {
    if (event.matches) setMenu(false);
  });
}

function mountDialog(root, dialog, listen) {
  for (const button of root.querySelectorAll("[data-compare]")) {
    listen(button, "click", () => {
      dialog.showModal();
      dialog.scrollTop = 0;
    });
  }

  listen(dialog.querySelector(".close-dialog"), "click", () => dialog.close());
  listen(dialog, "click", (event) => {
    if (event.target === dialog) dialog.close();
  });
}
