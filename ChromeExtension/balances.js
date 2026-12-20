// Only read account usage. Flow uses a form POST to query the balance. Never request notebook content, a runtime, or a generation.
async function read(url, request, headers = {}, body) {
  const response = await request(url, {
    credentials:'include', redirect:'manual', cache:'no-store', referrerPolicy:'no-referrer',
    signal:AbortSignal.timeout(14000), headers, method:body ? "POST":"GET", body
  });
  if (response.type === 'opaqueredirect' || [401,403].includes(response.status)) throw Error('login');
  if ([429,503].includes(response.status)) throw Error('limit');
  if (!response.ok) throw Error(response.status === 404 ? 'layout' : 'network');
  const text = await response.text();
  if (text.length > 5000000) throw Error('layout');
  return text;
}

export function decodeColab(text) {
  if (/^\s*</.test(text)) throw Error('login');
  let obj;
  try { obj = JSON.parse(text.trim().replace(/^\)\]\}'\s*/, '')); }
  catch { throw Error('layout'); }
  const amount = obj?.currentBalance;
  if (typeof amount !== 'number' && !(typeof amount === 'string' && /^\d+(\.\d+)?$/.test(amount))) throw Error('layout');
  const value = Number(amount);
  if (!Number.isFinite(value) || value < 0 || value > 1e9) throw Error('layout');
  return [{type:'colab',value:Math.round(value*100)/100}];
}

export async function requestColab(request = fetch) {
  return decodeColab(await read('https://colab.research.google.com/tun/m/ccu-info?authuser=0', request,
    {Accept:'application/json','X-Colab-Client-Agent':'yusage'}));
}

// Read only the labeled balance before the activity list. Never execute returned HTML.
function visibleLabels(html) {
  return html.replace(/<(script|style|svg|noscript|template)\b[^>]*>[\s\S]*?<\/\1\s*>/gi, ' ')
    .replace(/<!--[\s\S]*?-->/g, ' ').replace(/<[^>]*>/g, ' ')
    .replace(/&(?:nbsp|#160|#xA0);/gi, ' ').replace(/\s+/g, ' ').trim();
}

export function decodeOne(html) {
  const labels = visibleLabels(html).slice(0,1500).split(/\bYour\b.{0,30}?\bactivity\b/i,1)[0];
  const number = String.raw`(\d{1,3}(?:,\d{3}){1,2}|\d{1,9})(?![\d,.])`;
  const patterns = [
    'AI credits '+number+' add\\b',
    number+' (?:Google )?AI credits (?:remaining|available|left)\\b',
    '(?:Google )?AI credits (?:remaining|available|left|balance)[: ]+'+number,
    '(?:remaining|available) (?:Google )?AI credits[: ]+'+number
  ];
  for (const pattern of patterns) {
    const hit = labels.match(new RegExp('(?:^| )'+pattern,'i'));
    if (hit) return [{type:'ai',value:Number(hit[1].replaceAll(',',''))}];
  }
  throw Error('layout');
}

export async function requestOne(request = fetch) {
  return decodeOne(await read('https://one.google.com/ai/activity?hl=en',request));
}

// The form value is used once, only on the same origin. It never enters storage or native messages.
async function flowData(request) {
  const html = await read('https://flow.google.com/',request);
  const form = html.match(/"SNlM0e"\s*:\s*"([^"\\]+)"/)?.[1];
  if (!form) throw Error('login');
  const params = new URLSearchParams({rpcids:'nzlxg','source-path':'/',hl:'en',rt:'c'});
  const version = html.match(/"cfb2h"\s*:\s*"([\w.-]+)"/)?.[1];
  if (version) params.set('bl',version);
  const body = new URLSearchParams({'f.req':JSON.stringify([[['nzlxg','[]',null,'generic']]]),at:form});
  const raw = await read('https://flow.google.com/_/AiSandboxAngularFrontend/data/batchexecute?'+params,
    request,{'X-Same-Domain':'1'},body);
  for (const line of raw.split('\n')) {
    if (!line.startsWith('[[')) continue;
    let rows;
    try { rows = JSON.parse(line); } catch { continue; }
    const frame = rows.find(row => row?.[0]==='wrb.fr' && row[1]==='nzlxg');
    if (typeof frame?.[2]==='string') {
      try { return JSON.parse(frame[2]); } catch { throw Error('layout'); }
    }
    if (frame?.[5]?.[0] === 8) throw Error('limit');
  }
  throw Error('layout');
}

// nzlxg[0] is the total available in Flow, potentially including shared credits.
// Default zeros are omitted by protobuf. Require the full zero shape, never default malformed data.
export function decodeFlow(data, now = Date.now()) {
  if (!Array.isArray(data) || data.length < 7 || !Number.isInteger(data[2]) || !Number.isInteger(data[3])) {
    throw Error('layout');
  }
  const zero = data[0] === null && data[5] === null && Array.isArray(data[6]) &&
    (data[1] === null || Number.isInteger(data[1]));
  const value = zero ? 0 : data[0];
  if (!Number.isInteger(value) || value < 0 || value > 1e9) throw Error('layout');
  const row = {type:'flow',value};
  const reset = Array.isArray(data[6]) && data[6][0];
  if (Number.isInteger(reset) && reset*1000 > now && reset*1000-now <= 32*86400000) row.reset = reset;
  return [row];
}

export async function requestFlow(request = fetch) {
  return decodeFlow(await flowData(request));
}
