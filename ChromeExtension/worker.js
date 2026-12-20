import {requestOne, requestFlow, requestColab} from './balances.js';
import {requestUsage} from './gemini.js';

const store = chrome.storage.local;
const alarm = 'yusage-google';
const interval = 10 * 60_000;
let pending;

async function send(data) {
  const response = await chrome.runtime.sendNativeMessage('work.ydev.yusage', data).catch(() => null);
  if (response?.paused) throw Error('paused');
  if (response?.ok !== true) throw Error('bridge');
}
async function deliver(data) {
  if (data.type === 'flow' && !data.reset) {
    const {flow} = await store.get('flow');
    if (flow?.value === data.value && flow.reset*1000 > Date.now()) data.reset = flow.reset;
  }
  await send(data);
  await store.set({[data.type]: {...data, captured:Date.now()}});
}
const sources = {
  gemini: async () => [await requestUsage(store)],
  flow: () => requestFlow(),
  one: () => requestOne(),
  colab: () => requestColab()
};

function failure(error, now, failures = 0) {
  const status = ['limit','layout','login','paused','bridge'].includes(error.message) ? error.message : 'network';
  const minutes = status === 'limit' ? Math.min(120,20 * 2 ** failures) : status === 'login' ? 60 :
    status === 'paused' ? 10 : Math.min(60,10 * 2 ** failures);
  return {last:now, status, failures:Math.min(5,failures+1), retry:now+minutes*60000};
}
async function refresh(manual) {
  const now = Date.now();
  const {checks = {}, last, retry, status, failures} = await store.get(['checks','last','retry','status','failures']);
  if (!checks.gemini && last) checks.gemini = {last,retry,status,failures};
  const due = Object.keys(sources).filter(key => {
    const old = checks[key];
    if (!old) return true;
    if (old.retry > now && (!manual || old.status === 'limit')) return false;
    return now - old.last >= (manual ? 30000 : interval-1000);
  });
  if (!due.length) return;
  try {
    await send({type:'check'});
  } catch (error) {
    for (const key of due) checks[key] = failure(error, now, checks[key]?.failures);
    await store.set({checks});
    return;
  }
  // One clock, separate retries. A failed balance check must not suppress Gemini.
  await Promise.all(due.map(async key => {
    try {
      const rows = await sources[key]();
      for (const row of rows) await deliver(row);
      checks[key] = {last:now, status:'ok', fields:rows.map(row => row.type)};
    } catch (error) {
      checks[key] = failure(error, now, checks[key]?.failures);
    }
  }));
  await store.set({checks});
}
function run(manual = false) {
  if (!pending) pending = refresh(manual).finally(() => { pending = undefined; });
  return pending;
}
async function ensureAlarm() {
  if (!(await chrome.alarms.get(alarm))) {
    await chrome.alarms.create(alarm, {periodInMinutes:10, delayInMinutes:10});
  }
}
async function start() {
  await ensureAlarm();
  await run();
}
chrome.runtime.onInstalled.addListener(start);
chrome.runtime.onStartup.addListener(start);
chrome.alarms.onAlarm.addListener(event => { if (event.name === alarm) return run(); });
chrome.runtime.onMessage.addListener((data, sender, reply) => {
  if (sender.id !== chrome.runtime.id) return;
  if (sender.url === chrome.runtime.getURL('popup.html') && data?.type === 'refresh') {
    run(true).then(() => reply(true), () => reply(false));
    return true;
  }
});
store.setAccessLevel({accessLevel:'TRUSTED_CONTEXTS'});
ensureAlarm();
