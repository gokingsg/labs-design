import {lookup} from 'node:dns/promises';
import {request as http} from 'node:http';
import {request as https} from 'node:https';
import {BlockList,isIP} from 'node:net';

const reserved = new BlockList();
for (const [subnet, mask] of [['0.0.0.0',8],['10.0.0.0',8],['100.64.0.0',10],['127.0.0.0',8],['169.254.0.0',16],
  ['172.16.0.0',12],['192.0.0.0',24],['192.0.2.0',24],['192.31.196.0',24],['192.52.193.0',24],
  ['192.88.99.0',24],['192.168.0.0',16],['192.175.48.0',24],['198.18.0.0',15],['198.51.100.0',24],
  ['203.0.113.0',24],['224.0.0.0',4],['240.0.0.0',4]]) reserved.addSubnet(subnet,mask);

export function captureUrl(value) {
  const url = new URL(value);
  const name = url.hostname.replace(/\.$/,'');
  if (!['http:','https:'].includes(url.protocol) || url.username || url.password || url.port ||
      !name.includes('.') || /\.(?:localhost|local|internal|test|invalid)$/i.test(name) ||
      (isIP(name) && reserved.check(name))) throw new Error('请输入可公开访问的 HTTP 或 HTTPS 网页。');
  return url;
}

export function publicDownloader(signal) {
  const destinations = new Map();
  const responses = new Map();
  let remaining = 30 * 1024 * 1024;
  async function address(name) {
    if (!destinations.has(name)) {
      if (destinations.size >= 64) throw new Error('页面来源过多。');
      destinations.set(name,lookup(name,{family:4,all:true}).then(rows => {
        if (!rows.length || rows.some(row => reserved.check(row.address))) throw new Error('网页解析到非公开网络。');
        return rows[0].address;
      }));
    }
    return destinations.get(name);
  }
  async function download(target, headers) {
    const ip = await address(target.hostname);
    signal.throwIfAborted();
    return new Promise((resolve,reject) => {
      const transport = target.protocol === 'https:' ? https : http;
      const query = transport(target, {agent:false,signal,family:4,autoSelectFamily:false,
        lookup:(_host,_options,done) => done(null,ip,4),
        headers:{'accept-encoding':'identity','user-agent':headers['user-agent'] || 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/145.0.0.0 Safari/537.36',
          ...(headers.accept ? {accept:headers.accept} : {}),...(headers.origin ? {origin:headers.origin} : {})}}, response => {
        const chunks = [];
        let total = 0;
        response.on('data', bytes => {
          total += bytes.length;
          remaining -= bytes.length;
          if (total > 6*1024*1024 || remaining < 0) response.destroy(new Error('网页素材超过捕获大小限制。'));
          else chunks.push(bytes);
        });
        response.on('error',reject);
        response.on('end',() => resolve({status:response.statusCode,body:Buffer.concat(chunks),
          headers:Object.fromEntries(['content-type','content-encoding','location','access-control-allow-origin','content-security-policy','cross-origin-resource-policy'].filter(key => response.headers[key]).map(key => [key,response.headers[key]]))}));
      });
      query.setTimeout(9000, () => query.destroy(new Error('网页请求超时。')));
      query.on('error',reject);
      query.end();
    });
  }
  async function request(raw, headers = {}, redirects = 0) {
    const url = captureUrl(raw);
    if (responses.size >= 600 && !responses.has(url.href)) throw new Error('网页请求数超过捕获限制。');
    if (!responses.has(url.href)) responses.set(url.href,download(url,headers));
    const result = await responses.get(url.href);
    if (![301,302,303,307,308].includes(result.status)) return {url, result};
    if (redirects === 5 || !result.headers.location) throw new Error('网页重定向过多。');
    return request(new URL(result.headers.location,url).href,headers,redirects+1);
  }
  return request;
}
