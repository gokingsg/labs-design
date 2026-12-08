import { parseNotes } from "./note-parser.js";

export function mountWorkflow(section, { listen, onDispose }) {
  const editor = section.querySelector("#meeting-note");
  const mirror = section.querySelector("#note-mirror");
  const results = section.querySelector("#note-results");
  const action = section.querySelector("#parse-note");
  const count = section.querySelector("#note-count");
  const status = section.querySelector("#note-state");
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  let playback = null;
  let frame = 0;

  function syncScroll() {
    mirror.scrollTop = editor.scrollTop;
    mirror.scrollLeft = editor.scrollLeft;
  }

  function reset() {
    cancelAnimationFrame(frame);
    playback = null;
    results.replaceChildren();
    mirror.textContent = editor.value + "\n";
    syncScroll();
    action.disabled = false;
    status.classList.remove("empty-result");
    count.textContent = "0 items";
    status.textContent = editor.value.trim()
      ? "Ready to extract."
      : "Enter a meeting note to begin.";
  }

  function makeRow([person, task, date]) {
    const row = document.createElement("li");
    row.className = "extracted-task";
    const owner = document.createElement("strong");
    const due = document.createElement("span");
    const copy = document.createElement("p");
    owner.textContent = person.text;
    due.textContent = date?.text ?? "No date given";
    copy.textContent = task.text;
    row.append(owner, due, copy);
    return row;
  }

  function prepareExtraction(note) {
    const source = document.createDocumentFragment();
    const steps = [];
    let from = 0;
    let skipped = 0;

    for (const parts of parseNotes(note)) {
      if (!parts) {
        skipped++;
        continue;
      }
      for (const part of [...parts].sort((a, b) => a.start - b.start)) {
        const mark = document.createElement("mark");
        mark.className = part.kind;
        mark.textContent = part.text;
        source.append(note.slice(from, part.start), mark);
        steps.push(mark);
        from = part.end;
      }
      steps.push(makeRow(parts));
    }
    source.append(note.slice(from) + "\n");
    mirror.replaceChildren(source);
    syncScroll();
    return { steps, skipped };
  }

  // Use one clock for the entire result. Dense notes can reveal several fields in
  // a frame, and a late frame catches up without adding more time to the sequence.
  function advance() {
    const run = playback;
    if (!run) return;
    const elapsed = performance.now() - run.started;
    const instant = reduced.matches || document.hidden || run.interval === 0;
    while (
      run.next < run.steps.length &&
      (instant || run.next * run.interval <= elapsed)
    ) {
      const item = run.steps[run.next++];
      const remaining = instant
        ? 0
        : Math.max(0, run.next * run.interval - elapsed);
      item.style.setProperty("--note-reveal-time", remaining + "ms");
      if (item.tagName === "MARK") {
        item.classList.add("matched");
      } else {
        results.append(item);
        run.rows++;
        count.textContent = run.rows + (run.rows === 1 ? " item" : " items");
      }
    }
    if (!instant && elapsed < run.steps.length * run.interval) {
      frame = requestAnimationFrame(advance);
      return;
    }
    const unmatched = run.skipped
      ? " " +
        run.skipped +
        (run.skipped === 1 ? " passage did" : " passages did") +
        " not match the formats."
      : "";
    status.textContent = "Extraction complete." + unmatched;
    action.disabled = false;
    playback = null;
  }

  listen(editor, "scroll", syncScroll, { passive: true });
  listen(editor, "input", reset);
  function syncPlayback() {
    cancelAnimationFrame(frame);
    advance();
  }
  listen(reduced, "change", syncPlayback);
  listen(document, "visibilitychange", syncPlayback);

  listen(action, "click", () => {
    const started = performance.now();
    reset();
    const note = editor.value;
    if (!note.trim()) {
      editor.focus();
      return;
    }

    const { steps, skipped } = prepareExtraction(note);
    if (!steps.length) {
      status.classList.add("empty-result");
      status.textContent = "No action items found";
      return;
    }
    const style = getComputedStyle(editor);
    const interval = Math.min(
      parseFloat(style.getPropertyValue("--motion-fast")),
      parseFloat(style.getPropertyValue("--motion-extraction")) / steps.length,
    );
    action.disabled = true;
    status.textContent = "Reading the note…";
    playback = { steps, skipped, started, interval, next: 0, rows: 0 };
    advance();
  });
  mirror.textContent = editor.value + "\n";
  onDispose(() => cancelAnimationFrame(frame));
}
