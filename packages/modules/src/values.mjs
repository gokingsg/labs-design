export function readItem(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value) ? value : {};
}

export function validLink(value) {
  if (typeof value !== 'string' || !value || /[\s\\\u0000-\u001f\u007f]/u.test(value)) return false;
  if (value[0] === '#') return true;
  try {
    const url = new URL(value);
    return ['https:', 'http:', 'mailto:', 'tel:'].includes(url.protocol) && !url.username && !url.password;
  } catch {
    return false;
  }
}

export const linkSchema = {
  safeParse(value) {
    const {label, href} = readItem(value);
    return typeof label === 'string' && label.trim() && validLink(href)
      ? {success:true, data:{label,href}} : {success:false};
  }
};

export const mediaValueSchema = {
  safeParse(value) {
    const {asset,alt} = readItem(value);
    return typeof asset === 'string' && /^asset:[a-z0-9-]{1,96}$/i.test(asset) && typeof alt === 'string'
      ? {success:true,data:{asset,alt}} : {success:false};
  }
};
