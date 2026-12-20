// Only read the usage view. A deployment may rotate the page's persisted query id.
// Bundle responses are treated as text, never imported, evaluated, stored or forwarded.
const account = 'https://gemini.google.com';
const assets = 'https://www.gstatic.com/bg3/boq-bard-web/islands/assets/';
const endpoint = account + '/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery';
const variables = {
  includeUsageLimits: true,
  g1Request: {entrypoints: ['UPGRADE_BANNER', 'AI_CREDITS_UPSELL_CARD', 'UPGRADE_AND_CREDITS_BANNER']
    .map(suffix => 'GEMINI_USAGE_SETTINGS_' + suffix)},
  workspaceRequest: {recommendationsForSurfaceRequests: [{
    recommendationSurface: {rpOnramp: 'GEMINI_CHAT_USAGE_LIMITS_UPSELL', version: '1'},
    maxRecommendationCount: 1
  }]}
};

function extractId(text) {
  return /[,{]\s*id\s*:\s*["'\x60]([a-z0-9.+_=/:-]{3,512})["'\x60]\s*,\s*(?:metadata\s*:\s*\{[^}]{0,400}\}\s*,\s*)?name\s*:\s*["'\x60]UsagePageQuery["'\x60]/i.exec(text)?.[1];
}

export async function discover(get) {
  const html = await get(account + '/usage');
  const files = new Set();
  for (const match of html.matchAll(/(?:@messages\/assets\/|\/bg3\/boq-bard-web\/islands\/assets\/)((?:UsagePage[\w-]*|islands-[\w-]+)\.js)/g)) {
    files.add(match[1]);
  }
  if (!files.size) throw Error('layout');
  let budget = 9;
  // Follow a bounded set of fixed-origin static dependencies belonging to the usage page.
  for (const file of files) {
    if (budget-- === 0) break;
    const source = await get(assets + file);
    const id = extractId(source);
    if (id) return id;
    const entry = file.startsWith('islands-');
    if (!entry && !file.startsWith('usage-')) continue;
    const chunks = Array.from(source.matchAll(/["'\x60]\.\/([\w-]+\.js)["'\x60]/g), m => m[1]);
    for (const prefix of entry ? ['usage-'] : ['UsagePageSurface-', 'UsagePageLoading-', 'UsagePage', 'shared-']) {
      for (const name of chunks) if (name.startsWith(prefix)) files.add(name);
    }
  }
  throw Error('layout');
}

function poolsIn(data) {
  const nodes = [data];
  for (let i = 0; i < nodes.length && i < 500; i++) {
    const node = nodes[i];
    if (!node || typeof node !== 'object') continue;
    const pools = node.getUsageInfo?.pools;
    if (Array.isArray(pools) && pools.length) return pools;
    if (nodes.length < 500) nodes.push(...Object.values(node).slice(0, 500));
  }
}

export function decodeGemini(text) {
  let frames;
  try { frames = JSON.parse(text.trim().replace(/^\)\]\}'\s*/, '')); }
  catch { throw Error('layout'); }
  for (const frame of [frames].flat()) {
    const pools = poolsIn(frame?.data);
    if (!pools) continue;
    const result = {type:'gemini'};
    for (const [period, type] of [['short','GXU_FIVE_HOURLY'], ['week','GXU_WEEKLY']]) {
      const matches = pools.filter(p => p?.poolType === type);
      const fraction = matches[0]?.percentageUsed;
      if (matches.length !== 1 || !Number.isFinite(fraction) || fraction < 0 || fraction > 1) throw Error('layout');
      result[period + 'Used'] = Math.round(fraction * 1e6) / 1e4;
      const reset = Date.parse(matches[0].gxu?.windowRefreshesAt);
      if (Number.isFinite(reset)) result[period + 'Reset'] = reset / 1000;
    }
    const credits = pools.find(p => p?.poolType === 'OVERAGE_CREDITS');
    for (const obj of [credits, ...Object.values(credits ?? {})]) {
      const amount = obj?.creditsRemaining;
      if (amount != null && /^\d{1,9}(\.\d+)?$/.test(String(amount))) {
        result.value = Number(amount);
        break;
      }
    }
    return result;
  }
  throw Error('layout');
}

export async function requestUsage(storage, request = fetch) {
  const deadline = AbortSignal.timeout(22000);
  async function get(url) {
    const asset = url.startsWith(assets);
    const response = await request(url, {credentials: asset ? 'omit' : 'include',
      signal: deadline, redirect:'manual', referrerPolicy:'no-referrer', cache: asset ? 'default' : 'no-store'});
    if (response.type === 'opaqueredirect' || [401,403].includes(response.status)) throw Error('login');
    if (response.status === 429) throw Error('limit');
    if ([400,404,410].includes(response.status)) throw Error('layout');
    if (!response.ok) throw Error('network');
    const text = await response.text();
    if (text.length > 8000000) throw Error('layout');
    return text;
  }
  let {query} = await storage.get('query');
  for (let i = 0; i < 2; i++) {
    const cached = Boolean(query);
    try {
      if (!query) query = await discover(get);
      const params = new URLSearchParams({query_signature:query, variables:JSON.stringify(variables)});
      const result = decodeGemini(await get(endpoint + '?' + params));
      if (!cached) await storage.set({query});
      return result;
    } catch (error) {
      if (!cached || error.message !== 'layout') throw error;
      await storage.remove('query');
      query = null;
    }
  }
  throw Error('layout');
}
