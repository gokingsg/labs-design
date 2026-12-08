const TOKEN_KEY = /^ALPHA_(?:[A-Z0-9_]*_)?TOKEN(?:_M2)?$/;
const WORKFLOW_KEY = /^ALPHA_[A-Z0-9_]*WORKFLOW[A-Z0-9_]*_ID$/;

function assignments(text) {
  return text.split(/\r?\n/).flatMap(line => {
    const match = /^\s*([A-Z][A-Z0-9_]*)\s*=\s*(.*?)\s*$/.exec(line);
    if (!match) return [];
    const [, key, raw] = match;
    const value = /^(["']).*\1$/.test(raw) ? raw.slice(1, -1) : raw;
    return [[key, value]];
  });
}

export function accessDefaults(template) {
  return Object.fromEntries(assignments(template).filter(([key, value]) =>
    WORKFLOW_KEY.test(key) && /^\d+$/.test(value)));
}

export function parseAlphaAccess(text, template) {
  const keys = new Set(assignments(template).map(([key]) => key));
  const config = Object.create(null);
  for (const [key, value] of assignments(text)) {
    if (!keys.has(key) || !value) continue;
    if (Object.hasOwn(config, key)) throw new Error('invalidConfiguration');
    if (TOKEN_KEY.test(key)) {
      if (!/^[A-Za-z0-9._~+/-]{12,4096}={0,2}$/.test(value)) throw new Error('invalidConfiguration');
      config[key] = value;
    } else if (WORKFLOW_KEY.test(key)) {
      if (!/^\d{1,12}$/.test(value)) throw new Error('invalidConfiguration');
      config[key] = value;
    }
  }
  return config;
}

export function hasAlphaToken(config) {
  return Object.keys(config).some(key => TOKEN_KEY.test(key) && config[key]);
}
