export function mountSectionMotion(root, { watch }) {
  const sections = root.querySelectorAll(
    "main > section:not(.tour), .site-footer",
  );
  if ("IntersectionObserver" in window) {
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (!entry.isIntersecting) continue;
          entry.target.dataset.entered = "";
          observer.unobserve(entry.target);
        }
      },
      { threshold: 0 },
    );
    sections.forEach((section) => watch(observer, section));
  }
}
