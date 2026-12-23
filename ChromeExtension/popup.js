const el = id => document.getElementById(id);
const msg = (key, value) => chrome.i18n.getMessage(key, value);
const locale = chrome.i18n.getUILanguage();
document.documentElement.lang = locale;
for (const element of document.querySelectorAll('[data-msg]')) element.textContent = msg(element.dataset.msg);
el('flowTip').title = msg('flowTip');
const stamp = ms => new Date(ms).toLocaleString(locale, {month:'numeric', day:'numeric', hour:'2-digit', minute:'2-digit',hour12:false});
let busy = false, timer;
async function render() {
  const {gemini, ai, flow, colab, checks = {}} = await chrome.storage.local.get(['gemini','ai','flow','colab','checks']);
  if (gemini) {
    for (const id of ['short','week']) {
      const row = el(id);
      const left = Math.round((100-gemini[id+'Used'])*100)/100;
      row.querySelector('strong').textContent = left+'%';
      const meter = row.querySelector('meter');
      meter.hidden = false;
      meter.value = left;
      const due = gemini[id+'Reset'] * 1000;
      row.querySelector('time').textContent = !due ? msg('unknown') :
        due <= Date.now() ? msg('pending') : msg('resets',stamp(due));
    }
  }
  const message = {bridge:msg('bridge'),paused:msg('paused'),login:msg('login'),
    layout:msg('layout'),limit:msg('limit'),network:msg('network')};
  const common = gemini?.value != null && (!ai || gemini.captured > ai.captured) ? gemini : ai;
  for (const [id, reading] of Object.entries({ai:common,flow,colab})) {
    const check = checks[id !== 'ai' ? id : common && common === gemini ? 'gemini' : 'one'];
    const note = message[check?.status] || (check?.status === 'ok' && check?.fields && !check.fields.includes(reading?.type) ? msg('missing') : '');
    el(id).textContent = reading?.value?.toLocaleString(locale) ?? '—';
    const time = reading ? stamp(reading.captured) : msg('waiting');
    const reset = reading?.reset*1000;
    const detail = note || (reset ? (reset>Date.now() ? msg('resets',stamp(reset)) : msg('pending')) : '');
    el(id+'Time').textContent = detail ? time+' · '+detail : time;
    el(id).title = reading?.reset ? msg('resets',stamp(reading.reset*1000)) : time;
  }
  const note = message[checks.gemini?.status];
  el('status').textContent = 'Gemini · '+(note || (gemini ? stamp(gemini.captured) : msg('first')));
  const delay = Math.max(0, ...Object.values(checks).map(item=>item.last+30000)) - Date.now();
  if (busy) el('status').textContent = msg('busy');
  el('refresh').disabled = busy || delay > 0;
  clearTimeout(timer);
  if (delay > 0) timer = setTimeout(render, delay + 100);
}
el('refresh').onclick = async () => {
  busy = true;
  el('refresh').disabled = true;
  el('status').textContent = msg('busy');
  try { await chrome.runtime.sendMessage({type:'refresh'}); } finally { busy = false; await render(); }
};
chrome.storage.onChanged.addListener(render);
render();
