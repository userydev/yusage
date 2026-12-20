const el = id => document.getElementById(id);
const stamp = ms => new Date(ms).toLocaleString('zh-CN', {month:'numeric', day:'numeric', hour:'2-digit', minute:'2-digit',hour12:false});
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
      row.querySelector('time').textContent = !due ? '重置时间未知' :
        due < Date.now() ? '到点待确认' : stamp(due)+' 重置';
    }
  }
  const message = {bridge:'未连接本机 YUsage',paused:'监控已暂停',login:'登录已失效',
    layout:'未识别余额',limit:'限流暂停',network:'网络不可用'};
  const common = gemini?.value != null && (!ai || gemini.captured > ai.captured) ? gemini : ai;
  for (const [id, reading] of Object.entries({ai:common,flow,colab})) {
    const check = checks[id !== 'ai' ? id : common && common === gemini ? 'gemini' : 'one'];
    const note = message[check?.status] || (check?.status === 'ok' && check?.fields && !check.fields.includes(reading?.type) ? '未返回' : '');
    el(id).textContent = reading?.value?.toLocaleString() ?? '—';
    const time = reading ? stamp(reading.captured) : '等待读数';
    const reset = reading?.reset*1000;
    const detail = note || (reset ? (reset>Date.now() ? stamp(reset)+' 重置' : '到点待确认') : '');
    el(id+'Time').textContent = detail ? time+' · '+detail : time;
    el(id).title = reading?.reset ? stamp(reading.reset*1000)+' 重置' : time;
  }
  const note = message[checks.gemini?.status];
  el('status').textContent = 'Gemini · '+(note || (gemini ? stamp(gemini.captured) : '等待首次查询'));
  const delay = Math.max(0, ...Object.values(checks).map(item=>item.last+30000)) - Date.now();
  if (busy) el('status').textContent = '查询中…';
  el('refresh').disabled = busy || delay > 0;
  clearTimeout(timer);
  if (delay > 0) timer = setTimeout(render, delay + 100);
}
el('refresh').onclick = async () => {
  busy = true;
  el('refresh').disabled = true;
  el('status').textContent = '查询中…';
  try { await chrome.runtime.sendMessage({type:'refresh'}); } finally { busy = false; await render(); }
};
chrome.storage.onChanged.addListener(render);
render();
