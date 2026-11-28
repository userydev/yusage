(() => {
  'use strict';
  const root = document.getElementById('yu-agent-ledger');
  if (!root) return;

  const minute = 60_000;
  const base = Date.parse('2026-11-28T14:12:00-08:00');
  const local = value => Date.parse(value + ':00-08:00');
  const zone = { timeZone: 'America/Los_Angeles' };
  const fmt = (locale, options) => new Intl.DateTimeFormat(locale, { ...zone, ...options });
  const clock = fmt('en-GB', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });
  const day = fmt('en-US', { month: '2-digit', day: '2-digit' });
  const weekday = fmt('zh-CN', { weekday: 'short' });
  const win = (pct, at) => ({ pct, at });
  const agents = [
    { id: 'codex', name: 'Codex', short: 'Codex', icon: 'square-terminal', five: win(74, local('2026-11-28T17:00')), week: win(42, local('2026-12-01T09:00')), cards: 1, expiry: local('2026-12-05T23:59'), newExpiry: local('2026-11-30T14:00') },
    { id: 'claude', name: 'Claude Code', short: 'Claude', icon: 'asterisk', five: win(0, local('2026-11-28T14:30')), week: win(61, local('2026-12-03T09:00')), cards: 0, expiry: null, newExpiry: local('2026-12-02T18:00') },
    { id: 'ag', name: 'Antigravity', short: 'AG', icon: 'orbit', five: win(63, local('2026-11-28T16:00')), week: win(0, local('2026-11-30T08:00')), cards: 2, expiry: local('2026-12-03T12:00'), newExpiry: local('2026-12-01T18:00') }
  ];
  const findAgent = id => agents.find(a => a.id === id);
  const slots = { five: '5 小时', week: '周' };
  const demo = root.querySelector('[data-demo]');
  const targetPicker = demo.querySelector('[name="target"]');
  const eventPicker = demo.querySelector('[name="event"]');
  const panel = root.querySelector('.yl-panel');
  const notice = root.querySelector('[data-notice]');
  const live = root.querySelector('[data-live]');
  const signals = root.querySelector('[data-signals]');
  const rows = root.querySelector('[data-rows]');
  const refresh = root.querySelector('[data-refresh]');
  const nodes = new Map();
  const timers = new Map();
  const prefs = { motion: true };
  let noticeTimer, refreshTimer;

  function initial() {
    const accounts = {};
    for (const a of agents) {
      accounts[a.id] = {
        five: { ...a.five }, week: { ...a.week }, lastReset: null, muted: false,
        grants: 0, seen: 0, recent: [], announcedAt: 0, readAnnouncement: false
      };
    }
    return { tick: 0, panelOpen: true, active: null, expanded: null, target: 'claude', event: 'credit', accounts };
  }
  let state = initial();
  const now = () => base + state.tick * minute;
  const resetLabel = at => at === null ? '时间未知' :
    (day.format(at) === day.format(now()) ? '今天' : weekday.format(at)) + ' ' + clock.format(at);
  const expiryLabel = at => day.format(at) + ' ' + clock.format(at);
  const icon = name => `<i data-lucide="${name}" aria-hidden="true"></i>`;
  const unread = a => a.grants - a.seen;
  const level = pct => pct === null ? 'unknown' : pct === 0 ? 'empty' : pct <= 10 ? 'low' : 'normal';
  const fxDuration = 760;

  function signalFor(a) {
    const keys = Object.keys(slots);
    const blocked = keys.filter(k => a[k].pct === 0);
    if (blocked.length) {
      // With two exhausted windows, the later reset determines when work can resume.
      const key = blocked.sort((x, y) => (a[y].at ?? Infinity) - (a[x].at ?? Infinity))[0];
      if (a[key].at !== null && a[key].at <= now()) {
        return { tone: 'waiting', brief: '待确认', full: slots[key] + '到点待确认' };
      }
      return { tone: 'blocked', brief: key === 'five' ? '5h尽' : '周尽', full: slots[key] + '额度用尽' };
    }
    if (keys.some(k => a[k].pct === null)) return { tone: 'unknown', brief: '未知', full: '读数暂缺' };
    const low = keys.filter(k => a[k].pct <= 10).sort((x,y) => a[x].pct - a[y].pct)[0];
    if (low) return { tone: 'low', brief: low === 'five' ? '5h低' : '周低', full: slots[low] + '余量偏低' };
    if (a.lastReset === 'restored') return { tone: 'recovered', brief: '已恢复', full: '额度已恢复' };
    if (a.lastReset === 'routine') return { tone: 'recovered', brief: '已重置', full: '额度已重置' };
    return { tone: 'ready', brief: '可用', full: '可用' };
  }

  function buildAgent(meta) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'yl-signal cursor-interaction';
    button.dataset.id = meta.id;
    button.setAttribute('aria-controls', panel.id);
    const longName = meta.id === 'claude' ? 'Claude' : meta.name;
    button.innerHTML = `<span class="yl-dual" aria-hidden="true"><span class="yl-mini"><b></b></span><span class="yl-mini"><b></b></span></span>
      <span class="yl-sig-name"><span class="yl-long">${longName}</span><span class="yl-compact">${meta.short}</span></span>
      <span class="yl-sig-state"><span class="yl-status-long"></span><span class="yl-status-short"></span></span><span class="yl-unread" hidden>${icon('ticket')}<span></span></span>`;
    signals.append(button);

    const row = document.createElement('section');
    row.className = 'yl-agent';
    row.dataset.id = meta.id;
    row.setAttribute('aria-labelledby', 'yl-name-' + meta.id);
    const metric = key => `<div class="yl-metric" data-win="${key}" role="group" aria-label="${slots[key]}额度">
      <strong class="yl-value"></strong><span class="yl-meter" aria-hidden="true"><b></b></span><span class="yl-reset"></span></div>`;
    row.innerHTML = `<div class="yl-metrics">
      <div class="yl-identity"><span aria-hidden="true" class="yl-mark">${icon(meta.icon)}</span><div><h2 id="yl-name-${meta.id}">${meta.name}</h2><span class="yl-state">${meta.id === 'ag' ? '<span class="yl-scope">Gemini</span>' : ''}<span class="yl-state-label"></span></span></div></div>
      ${metric('five')}${metric('week')}</div>
      <div class="yl-account"><details class="yl-cards"><summary class="yl-summary cursor-interaction">
        ${icon('ticket')}<span>充值卡</span><strong class="yl-count"></strong><span class="yl-card-hint"></span><i class="yl-chevron" data-lucide="chevron-right" aria-hidden="true"></i>
      </summary><div class="yl-log"><div class="yl-log-top"><strong>${meta.name} · 卡片记录</strong><span data-expiry></span></div><ul class="yl-history"></ul></div></details>
      <button type="button" class="yl-bell cursor-interaction"></button></div>`;
    rows.append(row);
    const details = row.querySelector('details');
    const summary = row.querySelector('summary');
    const bell = row.querySelector('.yl-bell');
    const n = { button, row, details, summary, bell, badge: button.querySelector('.yl-unread'), metrics: {} };
    for (const key of Object.keys(slots)) n.metrics[key] = row.querySelector(`[data-win="${key}"]`);
    nodes.set(meta.id, n);

    button.addEventListener('click', () => {
      if (state.panelOpen && state.active === meta.id) return closePanel();
      state.panelOpen = true;
      state.active = meta.id;
      state.accounts[meta.id].lastReset = null;
      if (state.expanded !== meta.id) state.expanded = null;
      render(); save();
    });
    button.addEventListener('keydown', e => {
      if (e.key !== 'ArrowDown') return;
      e.preventDefault();
      state.panelOpen = true; state.active = meta.id; state.expanded = null;
      state.accounts[meta.id].lastReset = null;
      render(); summary.focus(); save();
    });
    summary.addEventListener('click', e => {
      e.preventDefault();
      state.active = meta.id;
      state.expanded = state.expanded === meta.id ? null : meta.id;
      if (state.expanded) acknowledge(meta.id);
      render(); save();
    });
    bell.addEventListener('click', () => {
      const account = state.accounts[meta.id];
      account.muted = !account.muted;
      live.textContent = meta.name + (account.muted ? ' 已静音' : ' 已开启重置及到账提醒');
      render(); save();
    });
  }

  function renderMetric(el, reading, key) {
    const { pct, at } = reading;
    el.dataset.level = level(pct);
    el.style.setProperty('--fill', (pct ?? 0) / 100);
    el.querySelector('.yl-value').innerHTML = pct === null ? '—' : `${pct}<small>%</small>`;
    el.querySelector('.yl-reset').textContent = resetLabel(at);
    el.setAttribute('aria-label', `${slots[key]}额度，${pct === null ? '读数未知' : '剩余 ' + pct + '%'}，${at === null ? '重置时间未知' : '常规重置 ' + resetLabel(at)}`);
  }
  function inventory(meta, account) {
    const total = meta.cards + account.grants;
    const expires = [meta.expiry, account.grants ? meta.newExpiry : null].filter(Number.isFinite);
    return { total, firstExpiry: expires.length ? Math.min(...expires) : null };
  }
  function renderCards(meta, account, n) {
    const { total, firstExpiry } = inventory(meta, account);
    const added = unread(account);
    const freshNotice = account.announcedAt > 0 && !account.readAnnouncement;
    const hint = n.row.querySelector('.yl-card-hint');
    n.row.querySelector('.yl-count').textContent = total + ' 张';
    hint.dataset.kind = added ? 'credit' : 'normal';
    hint.textContent = added ? `新到账 ${added} 张` : freshNotice ? '官方发卡公告 · 未读' : firstExpiry ? day.format(firstExpiry) + ' 到期' : '暂无可用卡';
    n.summary.setAttribute('aria-label', `${meta.name} 的充值卡，库存 ${total} 张，${hint.textContent}`);
    n.details.open = state.panelOpen && state.expanded === meta.id;
    n.row.querySelector('[data-expiry]').textContent = firstExpiry ? '最早 ' + expiryLabel(firstExpiry) + ' 到期' : '无到期卡';
    const entries = account.recent.map(tick => ({ tick, from: '账户到账', text: '新增 1 张充值卡' }));
    if (account.announcedAt) entries.push({ tick: account.announcedAt, from: '官方公告', text: '已发布发卡公告' });
    entries.push({ tick: 0, from: '首次同步', text: `持有 ${meta.cards} 张` });
    entries.sort((a,b) => b.tick - a.tick);
    n.row.querySelector('.yl-history').innerHTML = entries.map(e =>
      `<li><span><span class="yl-source">${e.from}</span>${e.text}</span><time>${clock.format(base + e.tick * minute)}</time></li>`).join('');
    n.badge.hidden = added === 0;
    n.button.dataset.unread = String(added > 0);
    n.badge.lastElementChild.textContent = added > 9 ? '9+' : '+' + added;
  }

  function render() {
    root.dataset.motion = prefs.motion ? 'on' : 'off';
    panel.hidden = !state.panelOpen;
    root.querySelector('[data-clock]').textContent = clock.format(now());
    targetPicker.value = state.target;
    eventPicker.value = state.event;
    for (const m of agents) {
      const a = state.accounts[m.id], n = nodes.get(m.id);
      const status = signalFor(a);
      const active = state.panelOpen && state.active === m.id;
      n.button.dataset.selected = n.row.dataset.active = String(active);
      n.button.dataset.tone = n.row.dataset.tone = status.tone;
      n.button.setAttribute('aria-expanded', String(active || (state.panelOpen && !state.active)));
      const newCards = unread(a);
      n.button.setAttribute('aria-label', `${m.name}，${status.full}${newCards ? '，未读到账 ' + newCards + ' 张' : ''}，${active ? '收起面板' : '查看本栏'}`);
      n.button.querySelector('.yl-status-long').textContent = status.brief;
      n.button.querySelector('.yl-status-short').textContent = status.brief.replace(/^已/, '').replace('待确认', '待核');
      n.row.querySelector('.yl-state-label').textContent = status.full;
      const minis = n.button.querySelectorAll('.yl-mini');
      for (const [i,key] of ['five','week'].entries()) {
        minis[i].style.setProperty('--fill', (a[key].pct ?? 0) / 100);
        renderMetric(n.metrics[key], a[key], key);
      }
      renderCards(m, a, n);
      n.bell.innerHTML = icon(a.muted ? 'bell-off' : 'bell');
      n.bell.setAttribute('aria-pressed', String(!a.muted));
      n.bell.setAttribute('aria-label', m.name + ' 的额度重置和充值卡到账提醒');
    }
  }

  function closePanel() {
    if (!state.panelOpen) return;
    const to = state.active || 'codex';
    state.panelOpen = false; state.active = null; state.expanded = null;
    render(); nodes.get(to).button.focus({ preventScroll: true }); save();
  }
  function acknowledge(id) {
    const a = state.accounts[id];
    a.seen = a.grants;
    a.readAnnouncement = Boolean(a.announcedAt);
  }
  function animate(id, kind) {
    const b = nodes.get(id).button;
    clearTimeout(timers.get(id));
    delete b.dataset.fx;
    void b.offsetWidth;
    b.dataset.fx = kind;
    timers.set(id, setTimeout(() => { delete b.dataset.fx; timers.delete(id); }, fxDuration));
  }
  function clearNotice() {
    clearTimeout(noticeTimer);
    notice.hidden = true;
    notice.replaceChildren();
  }
  function notify(meta, message) {
    if (state.accounts[meta.id].muted) return;
    const from = document.createElement('small');
    from.textContent = '通知预览 · ' + meta.name;
    notice.replaceChildren(from, document.createTextNode(message));
    notice.hidden = false;
    noticeTimer = setTimeout(clearNotice, 4000);
  }

  // The synthetic feed supplies a monotonically increasing receipt number per account.
  function acceptGrant(a, tick) {
    if (!tick || tick <= (a.recent[0] ?? 0)) return false;
    a.grants += 1;
    a.recent = [tick, ...a.recent].slice(0, 4);
    return true;
  }
  function applyEvent(id, event) {
    const a = state.accounts[id], meta = findAgent(id);
    clearNotice();
    const before = signalFor(a);
    state.tick += 1;
    let fx, message, alert;
    if (event === 'credit') {
      if (!acceptGrant(a, state.tick)) return;
      fx = 'credit';
      message = '新到账 1 张充值卡';
      alert = message;
    } else if (event === 'announce') {
      if (!a.announcedAt) { a.announcedAt = state.tick; a.readAnnouncement = false; }
      message = '官方发卡公告，账户库存 ' + inventory(meta, a).total + ' 张';
    } else if (event === 'recoverFive' || event === 'recoverWeek') {
      const key = event === 'recoverFive' ? 'five' : 'week';
      if (a[key].pct !== 100) {
        a[key] = win(100, now() + (key === 'five' ? 5 * 60 : 7 * 24 * 60) * minute);
        a.lastReset = null;
        const after = signalFor(a);
        if (after.tone === 'ready') {
          a.lastReset = ['blocked','waiting','low','unknown'].includes(before.tone) ? 'restored' : 'routine';
        }
        message = slots[key] + '额度已重置' + (after.tone === 'ready' ? '' : '，' + after.full);
        fx = key;
        alert = message;
      } else message = slots[key] + '额度保持 100%';
    } else {
      a.lastReset = null;
      if (event === 'unknown') a.week = win(null, null);
      if (event === 'wait') a.five = win(0, now());
      if (event === 'low') a.five = win(8, a.five.at > now() ? a.five.at : now() + 300 * minute);
      if (event === 'emptyFive' || event === 'emptyWeek') {
        const key = event === 'emptyFive' ? 'five' : 'week';
        a[key] = win(0, a[key].at > now() ? a[key].at : now() + (key === 'five' ? 300 : 7 * 1440) * minute);
      }
      message = signalFor(a).full;
    }
    if (state.panelOpen && state.expanded === id) acknowledge(id);
    render();
    if (fx) animate(id, fx);
    if (alert && !a.muted) notify(meta, alert);
    else live.textContent = meta.name + ' · ' + message;
    save();
  }

  function save() {
    const statuses = agents.map(m => {
      const a = state.accounts[m.id];
      return { agent: m.name, status: signalFor(a).full, cards: inventory(m,a).total };
    });
    globalThis.openai?.setWidgetState?.({
      modelContent: { design: '双窗清单', panelOpen: state.panelOpen, agents: statuses },
      privateContent: { version: 'agent-ledger-1', state }
    })?.catch?.(() => {});
  }
  function restore(snapshot) {
    const saved = snapshot?.privateContent;
    if (saved?.version !== 'agent-ledger-1' || !saved.state) return;
    const raw = saved.state, next = initial();
    const integer = (v, max) => Number.isSafeInteger(v) && v >= 0 && v <= max;
    if (!integer(raw.tick, 1_000_000)) return;
    next.tick = raw.tick;
    next.panelOpen = raw.panelOpen !== false;
    next.active = next.panelOpen && findAgent(raw.active) ? raw.active : null;
    next.expanded = next.panelOpen && findAgent(raw.expanded) ? raw.expanded : null;
    if (findAgent(raw.target)) next.target = raw.target;
    if (Array.from(eventPicker.options).some(o => o.value === raw.event)) next.event = raw.event;
    for (const m of agents) {
      const rawA = raw.accounts?.[m.id], a = next.accounts[m.id];
      if (!rawA) return;
      for (const key of Object.keys(slots)) {
        const w = rawA[key];
        if (!w || (w.pct !== null && !integer(w.pct,100)) || (w.at !== null && !integer(w.at, 8.64e15))) return;
        a[key] = win(w.pct, w.at);
      }
      if (!integer(rawA.grants,raw.tick) || !integer(rawA.seen,rawA.grants) || !integer(rawA.announcedAt,raw.tick) || !Array.isArray(rawA.recent)) return;
      a.grants = rawA.grants; a.seen = rawA.seen; a.announcedAt = rawA.announcedAt;
      a.recent = rawA.recent.filter(t => t > 0 && integer(t, raw.tick)).slice(0,4);
      a.lastReset = ['restored', 'routine'].includes(rawA.lastReset) ? rawA.lastReset : null;
      for (const key of ['muted','readAnnouncement']) a[key] = rawA[key] === true;
    }
    state = next;
    render();
  }

  for (const m of agents) buildAgent(m);
  root.querySelector('[data-close]').addEventListener('click', closePanel);
  demo.addEventListener('change', () => {
    state.target = targetPicker.value; state.event = eventPicker.value; save();
  });
  demo.querySelector('[data-fire]').addEventListener('click', () => {
    state.target = targetPicker.value; state.event = eventPicker.value;
    applyEvent(state.target, state.event);
  });
  refresh.addEventListener('click', () => {
    for (const a of Object.values(state.accounts)) acceptGrant(a, a.recent[0]);
    render();
    clearTimeout(refreshTimer); refresh.dataset.syncing = '';
    refreshTimer = setTimeout(() => delete refresh.dataset.syncing, 700);
    live.textContent = '已核对三个账户的当前读数';
  });
  root.querySelector('[data-restart]').addEventListener('click', () => {
    clearNotice(); clearTimeout(refreshTimer); delete refresh.dataset.syncing;
    for (const [id, timer] of timers) { clearTimeout(timer); delete nodes.get(id).button.dataset.fx; }
    timers.clear();
    state = initial(); render(); live.textContent = '已还原示例'; save();
  });
  root.addEventListener('keydown', e => {
    if (e.key !== 'Escape' || !state.panelOpen || demo.contains(e.target)) return;
    e.preventDefault();
    if (!state.expanded) return closePanel();
    const id = state.expanded;
    state.expanded = null; render(); nodes.get(id).summary.focus(); save();
  });
  render();
  restore(globalThis.openai?.widgetState);
  window.addEventListener('openai:set_globals', e => restore(e.detail?.globals?.widgetState));
  if (globalThis.Tweak) {
    const tweak = new Tweak({ container: root, onChange: () => { root.dataset.motion = prefs.motion ? 'on' : 'off'; } });
    tweak.addToggle(prefs, 'motion', { label: '状态变化动效' });
  }
})();
