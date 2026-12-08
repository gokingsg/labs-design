/*
 * T36 · 团队共享排期的数据契约（待负责人审阅，见 docs/04 §团队共享排期 与 docs/STATUS.md）。
 * 本文件只放共享的常量与校验，不依赖服务端实现。排期字段沿用本机 CalendarItem，
 * owner 在团队模式下由团队中枢按成员令牌写入，客户端提交的 owner 被忽略。
 */

/** docs/03 §3 登记的团队共享端口：4620，占用时顺延到 4625。 */
export const TEAM_PORTS = Object.freeze([4620, 4621, 4622, 4623, 4624, 4625]);

export const teamLimits = Object.freeze({body: 64 * 1024, events: 2000, members: 50, joinAttempts: 10, nameLength: 40});

/** 本机服务在 state.team 中向页面公开的字段。令牌与令牌哈希永不出现在这里。 */
export const teamModes = Object.freeze(['off', 'host', 'member']);

export function teamMemberName(value) {
  const name = typeof value === 'string' ? value.trim().replace(/\s+/g, ' ') : '';
  if (!name || name.length > teamLimits.nameLength || /[\u0000-\u001f<>]/.test(name)) {
    throw Object.assign(new Error('成员名称需为 1–40 个字符。'), {status: 422});
  }
  return name;
}

const privateV4 = [/^10\./, /^192\.168\./, /^172\.(1[6-9]|2\d|3[01])\./, /^169\.254\./, /^127\./];

/**
 * 成员只能连接局域网内、端口在登记范围内的团队中枢，避免本机服务被用作访问任意外部地址的跳板。
 * 允许：私有 IPv4、本机回环、以 .local 结尾的 Bonjour 主机名。
 */
export function teamHubUrl(value) {
  let url;
  try { url = new URL(String(value ?? '').trim()); } catch { url = null; }
  const fail = () => { throw Object.assign(new Error('请输入局域网内的团队地址，例如 http://192.168.1.20:4620。'), {status: 422}); };
  if (!url || url.protocol !== 'http:' || url.username || url.password || url.pathname !== '/' || url.search || url.hash) fail();
  const host = url.hostname;
  const allowed = privateV4.some(pattern => pattern.test(host)) || host === 'localhost' || /^[a-z0-9-]+(\.[a-z0-9-]+)*\.local$/i.test(host);
  if (!allowed || !TEAM_PORTS.includes(Number(url.port))) fail();
  return `http://${host}:${url.port}`;
}
