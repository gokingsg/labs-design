// A dependency-free ZIP STORE writer. This module packages already-validated
// presentation HTML; it deliberately does not rewrite CSS, scripts, CSP or images.
const MiB = 1024 * 1024;
const MAX_HTML_BYTES = 32 * MiB;
const MAX_ARCHIVE_BYTES = 50 * MiB;
const REDACTED = '[已移除敏感数据]';
const isPlainObject = value => value !== null && typeof value === 'object' &&
  (Object.getPrototypeOf(value) === Object.prototype || Object.getPrototypeOf(value) === null);
const fail = (message, tooLarge = false) => {
  throw Object.assign(new TypeError(message), {
    status: tooLarge ? 413 : 400,
    code: tooLarge ? 'PRESENTATION_ARCHIVE_TOO_LARGE' : 'PRESENTATION_ARCHIVE_INPUT',
  });
};

const crcTable = Uint32Array.from({length: 256}, (_, index) => {
  let crc = index;
  for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  return crc >>> 0;
});
function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) crc = crcTable[(crc ^ byte) & 255] ^ (crc >>> 8);
  return (crc ^ 0xffffffff) >>> 0;
}

// Reports are user-facing, not an export of the entire service response. Preserve
// design_notes/errors, but never ship credentials, embedded image bytes or hidden
// render/source contexts accidentally nested in a report. Do not call toJSON or
// getters supplied by callers. The caller's object is never mutated.
const privateKey = /secret|password|passwd|credential|authorization|cookie|base64|api[_-]?key|access[_-]?token|refresh[_-]?token|^(?:token|html|editable|qualityContext|sourceFiles|screenshots?|png|assets|assets_json)$/i;
function publicReport(report) {
  const active = new Set();
  let nodes = 0, stringBytes = 0;
  function visit(value, depth = 0) {
    if (++nodes > 100000 || depth > 64) fail('审查报告结构过大或嵌套过深。', true);
    if (value === null || typeof value === 'boolean') return value;
    if (typeof value === 'number' && Number.isFinite(value)) return value;
    if (typeof value === 'string') {
      stringBytes += Buffer.byteLength(value, 'utf8');
      if (stringBytes > MAX_ARCHIVE_BYTES) fail('审查报告超过归档大小限制。', true);
      return value
        .replace(/data:[^\s"'<>]*;base64,[a-z0-9+/=_-]*/gi, REDACTED)
        .replace(/\bBearer\s+[a-z0-9._~+/-]+=*/gi, REDACTED)
        .replace(/\b(?:sk|sk-proj)-[a-z0-9_-]{16,}\b/gi, REDACTED)
        .replace(/(?:^|(?<=[\s:"'=(]))[a-z0-9+/]{128,}={0,2}(?=$|[\s"'),;])/gi, REDACTED);
    }
    if (!Array.isArray(value) && !isPlainObject(value)) fail('审查报告必须只包含 JSON 数据。');
    if (Array.isArray(value) && value.length > 100000) fail('审查报告数组过大。', true);
    if (active.has(value)) fail('审查报告不能包含循环引用。');
    active.add(value);
    const output = Array.isArray(value) ? [] : Object.create(null);
    for (const key of Object.keys(value)) {
      const descriptor = Object.getOwnPropertyDescriptor(value, key);
      if (!descriptor || !('value' in descriptor)) fail('审查报告不能包含访问器。');
      // Redact the value before traversing, including non-JSON private contexts.
      if (!Array.isArray(value) && privateKey.test(key)) output[key] = REDACTED;
      else output[key] = visit(descriptor.value, depth + 1);
    }
    active.delete(value);
    return output;
  }
  return visit(report);
}

function readme(title) {
  return `${title ? `${title}\n\n` : ''}离线幻灯片使用说明\n\n` +
    '这是一份 ZIP 格式的 HTML 演示文稿交付包，提供 PPT 样式的幻灯片展示。\n' +
    '它不是 PowerPoint 的 .pptx 文件，也不是可编辑 PPTX；请勿仅改后缀当作 PPTX 使用。\n\n' +
    '1. 先完整解压 ZIP 到本地文件夹，不要在压缩包预览窗口中直接运行。\n' +
    '2. 使用较新的 Chrome、Edge、Safari 或 Firefox 打开根目录 index.html。\n' +
    '3. 使用页面提供的导航控件或方向键切换幻灯片（以实际页面支持为准）。\n' +
    '4. 需要 PDF 时，使用页面的打印功能，或浏览器“打印 / 保存为 PDF”；\n' +
    '   建议选择横向、开启背景图形，并在保存前检查分页与边距。\n\n' +
    '文件说明：\n' +
    '- index.html：原始自包含演示页面；原 CSS、脚本和内嵌 data URL 图片保持不变。\n' +
    '- design-report.json：设计与审查报告，敏感凭据及嵌入式图像数据已做脱敏。\n' +
    '- README.txt：本说明。\n\n' +
    '离线与浏览器限制：\n' +
    '本包不拆分资源、不另行下载字体或图片。自包含页面可断网打开；若原页面仍引用\n' +
    '远程资源，断网时该资源可能不可用。浏览器本地文件安全限制或原页面 CSP 可能\n' +
    '影响某些功能；不同浏览器的字体、打印分页也可能不同。无需关闭浏览器安全设置。\n' +
    '本归档步骤只负责封装，不代表重新进行了页面安全、内容事实或视觉质量审查。\n';
}

function zipStore(entries) {
  // Fixed names only; bit 11 signals UTF-8 for both entry names and comments.
  const local = [], central = [];
  let offset = 0, centralSize = 0;
  for (const [name, data] of entries) {
    const filename = Buffer.from(name, 'utf8'), checksum = crc32(data);
    const header = Buffer.alloc(30);
    header.writeUInt32LE(0x04034b50, 0);
    header.writeUInt16LE(20, 4);
    header.writeUInt16LE(0x0800, 6);
    header.writeUInt16LE(0, 8); // STORE
    header.writeUInt16LE(0x0021, 12); // 1980-01-01; deterministic, no invalid DOS date
    header.writeUInt32LE(checksum, 14);
    header.writeUInt32LE(data.length, 18);
    header.writeUInt32LE(data.length, 22);
    header.writeUInt16LE(filename.length, 26);
    local.push(header, filename, data);
    const directory = Buffer.alloc(46);
    directory.writeUInt32LE(0x02014b50, 0);
    directory.writeUInt16LE(20, 4);
    directory.writeUInt16LE(20, 6);
    directory.writeUInt16LE(0x0800, 8);
    directory.writeUInt16LE(0x0021, 14);
    directory.writeUInt32LE(checksum, 16);
    directory.writeUInt32LE(data.length, 20);
    directory.writeUInt32LE(data.length, 24);
    directory.writeUInt16LE(filename.length, 28);
    directory.writeUInt32LE(offset, 42);
    central.push(directory, filename);
    offset += header.length + filename.length + data.length;
    centralSize += directory.length + filename.length;
  }
  const size = offset + centralSize + 22;
  if (size > MAX_ARCHIVE_BYTES) fail('ZIP 交付包超过 50 MiB 限制。', true);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(centralSize, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...local, ...central, end], size);
}

/** Package validated self-contained HTML as a real ZIP (not an editable PPTX).
 * @param {{html: string, report: object, title?: string}} options
 * @returns {Buffer} ZIP bytes. No filesystem, network, subprocess or dependencies.
 * Throws status 400 / PRESENTATION_ARCHIVE_INPUT for invalid inputs, or
 * status 413 / PRESENTATION_ARCHIVE_TOO_LARGE for bounded-size violations.
 */
export function createPresentationArchive(options) {
  if (!isPlainObject(options)) fail('归档参数必须是对象。');
  const {html, report, title} = options;
  if (typeof html !== 'string' || !html.trim()) fail('演示 HTML 必须是非空字符串。');
  if (Buffer.byteLength(html, 'utf8') > MAX_HTML_BYTES) fail('演示 HTML 超过 32 MiB 限制。', true);
  if (!isPlainObject(report)) fail('必须提供 plain object 格式的审查报告。');
  if (title !== undefined && (typeof title !== 'string' || title.length > 200)) fail('可选标题必须是最多 200 字符的字符串。');
  const safeTitle = title?.replace(/[\u0000-\u001f\u007f]/g, ' ').trim();
  const reportJSON = JSON.stringify(publicReport(report), null, 2) + '\n';
  const entries = [
    ['index.html', Buffer.from(html, 'utf8')],
    ['README.txt', Buffer.from(readme(safeTitle), 'utf8')],
    ['design-report.json', Buffer.from(reportJSON, 'utf8')],
  ];
  if (entries.reduce((sum, [, data]) => sum + data.length, 0) > MAX_ARCHIVE_BYTES) fail('交付内容超过 50 MiB 限制。', true);
  return zipStore(entries);
}
