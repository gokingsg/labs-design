// All angles are degrees. Flick velocity is measured in degrees per millisecond.
export function createTurntable(wake) {
  let idleAt = Infinity;
  let timer = 0;
  let lastFrame = 0;
  let velocity = 0;

  function stop() {
    clearTimeout(timer);
    timer = 0;
    idleAt = Infinity;
    velocity = lastFrame = 0;
  }

  function release(speed = 0) {
    stop();
    lastFrame = performance.now();
    idleAt = lastFrame + 3000;
    velocity = speed;
    // Wake the renderer at the idle boundary without drawing identical frames.
    timer = setTimeout(() => {
      timer = 0;
      wake();
    }, 3000);
    if (velocity) wake();
  }

  function advance(now) {
    if (!Number.isFinite(idleAt)) return 0;
    // Input can arrive later than the timestamp of its first animation frame.
    if (now <= lastFrame) {
      if (velocity) wake();
      return 0;
    }
    const previous = lastFrame;
    lastFrame = now;
    if (now >= idleAt) {
      velocity = 0;
      wake();
      return (now - Math.max(previous, idleAt)) * 0.006;
    }
    if (!velocity) {
      // A timer may wake just before the next frame timestamp crosses idleAt.
      if (!timer) wake();
      return 0;
    }
    const step = (now - previous) * velocity;
    velocity *= 0.92;
    if (Math.abs(velocity) < 0.0005) velocity = 0;
    else wake();
    return step;
  }

  return { stop, release, advance };
}
