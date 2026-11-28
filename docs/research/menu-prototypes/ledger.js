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
    { id: 'codex', name: 'Codex', icon: 'square-terminal', five: win(74, local('2026-11-28T17:00')), week: win(42, local('2026-12-01T09:00')), cards: 1, expiry: local('2026-12-05T23:59'), newExpiry: local('2026-11-30T14:00') },
    { id: 'claude', name: 'Claude Code', icon: 'asterisk', five: win(0, local('2026-11-28T14:30')), week: win(61, local('2026-12-03T09:00')), cards: 0, expiry: null, newExpiry: local('2026-12-02T18:00') },
    { id: 'ag', name: 'Antigravity', icon: 'orbit', five: win(63, local('2026-11-28T16:00')), week: win(0, local('2026-11-30T08:00')), cards: 2, expiry: local('2026-12-03T12:00'), newExpiry: local('2026-12-01T18:00') }
  ];
  const findAgent = id => agents.find(a => a.id === id);
  const slots = { five: '5 小时', week: '周' };
  const slotKeys = Object.keys(slots);
  const demo = root.querySelector('[data-demo]');
  const targetPicker = demo.querySelector('[name="target"]');
  const eventPicker = demo.querySelector('[name="event"]');
  const panel = root.querySelector('.yl-panel');
  const notice = root.querySelector('[data-notice]');
  const live = root.querySelector('[data-live]');
  const modeRoot = root.querySelector('[data-modes]');
  const menus = new Map();
  const rows = root.querySelector('[data-rows]');
  const refresh = root.querySelector('[data-refresh]');
  const nodes = new Map();
  const timers = new Map();
  const prefs = { motion: true };
  const motionAllowed = matchMedia('(prefers-reduced-motion: no-preference)');
  const rotation = { playing: false, hovered: false, timer: null };
  const period = 4000;
  let noticeTimer, refreshTimer, revealTimer, resetReveal;
  let activeMode;

  function initial() {
    const accounts = {};
    for (const a of agents) {
      accounts[a.id] = {
        five: { ...a.five }, week: { ...a.week }, lastReset: null, muted: false,
        grants: 0, seen: 0, recent: [], announcedAt: 0, readAnnouncement: false
      };
    }
    return {
      tick: 0, panelOpen: false, active: null, expanded: null,
      target: 'claude', event: 'announce', accounts,
      pinned: ['codex', 'claude'], pool: agents.map(a => a.id), focus: 'codex', cycleId: 'claude'
    };
  }
  let state = initial();
  const now = () => base + state.tick * minute;
  const resetLabel = at => at === null ? '时间未知' :
    (day.format(at) === day.format(now()) ? '今天' : weekday.format(at)) + ' ' + clock.format(at);
  const expiryLabel = at => day.format(at) + ' ' + clock.format(at);
  const icon = name => `<i data-lucide="${name}" aria-hidden="true"></i>`;
  const unread = a => a.grants - a.seen;
  const level = pct => pct === null ? 'unknown' : pct === 0 ? 'empty' : pct <= 10 ? 'low' : 'normal';
  const slotState = (pct, at) => pct === 0 && at !== null && at <= now() ? 'waiting' : level(pct);
  const visibleFill = pct => pct > 0 ? Math.max(pct / 100, .17) : 0;
  const dotCount = pct => pct > 0 ? Math.ceil(pct * .03) : 0;
  const shownMode = () => activeMode.dataset.mode;

  function signalFor(a) {
    const blocked = slotKeys.filter(k => a[k].pct === 0);
    if (blocked.length) {
      // With two exhausted windows, the later reset determines when work can resume.
      const key = blocked.sort((x, y) => (a[y].at ?? Infinity) - (a[x].at ?? Infinity))[0];
      if (a[key].at !== null && a[key].at <= now()) {
        return { tone: 'waiting', full: slots[key] + '到点待确认' };
      }
      return { tone: 'blocked', full: slots[key] + '额度用尽' };
    }
    if (slotKeys.some(k => a[k].pct === null)) return { tone: 'unknown', full: '读数暂缺' };
    const low = slotKeys.filter(k => a[k].pct <= 10).sort((x,y) => a[x].pct - a[y].pct)[0];
    if (low) return { tone: 'low', full: slots[low] + '余量偏低' };
    if (a.lastReset === 'restored') return { tone: 'recovered', full: '额度已恢复' };
    if (a.lastReset === 'routine') return { tone: 'recovered', full: '额度已重置' };
    return { tone: 'ready', full: '可用' };
  }

  function visibleMode() {
    return modeRoot.querySelector('[data-mode]:not([hidden])') || modeRoot.querySelector('[data-mode]');
  }
  const activeMenu = () => menus.get(shownMode());

  function priorityId() {
    const pending = agents.filter(meta => unread(state.accounts[meta.id]) > 0);
    pending.sort((a, b) => state.accounts[b.id].recent[0] - state.accounts[a.id].recent[0]);
    return pending[0]?.id ?? resetReveal ?? state.focus;
  }

  function moveChoice(mode, id) {
    if (mode === 'events') {
      state.focus = id;
    } else {
      const key = mode === 'rotate' ? 'pool' : 'pinned';
      const existing = state[key];
      if (existing.includes(id)) {
        if (existing.length === 1) return;
        state[key] = existing.filter(value => value !== id);
      } else {
        state[key] = [...existing, id].slice(mode === 'pinned' ? -2 : -agents.length);
      }
      if (!state.pool.includes(state.cycleId)) state.cycleId = state.pool[0];
      if (state.pool.length === 1) rotation.playing = false;
    }
    const selected = mode === 'events' ? [state.focus] : mode === 'pinned' ? state.pinned : state.pool;
    live.textContent = '已选择 ' + selected.map(id => findAgent(id).name).join('、');
    renderMenus();
    save();
  }

  function openFromMenu(meta, moveFocus = false) {
    state.panelOpen = true;
    state.active = meta.id;
    state.accounts[meta.id].lastReset = null;
    if (state.expanded !== meta.id) state.expanded = null;
    render();
    if (moveFocus) nodes.get(meta.id).summary.focus();
    save();
  }

  function buildMenu(section) {
    const mode = section.dataset.mode;
    const group = section.querySelector('[data-signals]');
    const chooser = section.querySelector('[data-choices]');
    const menu = { group, buttons: new Map(), choices: new Map(), clock: section.querySelector('[data-clock]') };
    menus.set(mode, menu);
    for (const meta of agents) {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'yl-signal cursor-interaction';
      button.dataset.id = meta.id;
      button.setAttribute('aria-controls', panel.id);
      const slot = key => `<span class="yl-mini" data-slot="${key}">
        <span class="yl-fill"></span><span class="yl-dot"></span><span class="yl-dot"></span><span class="yl-dot"></span></span>`;
      button.innerHTML = `<span class="yl-glyph" aria-hidden="true">${icon(meta.icon)}</span>
        <span class="yl-dual" aria-hidden="true">${slot('five')}${slot('week')}</span>
        <span class="yl-badge-slot" aria-hidden="true"><span class="yl-ticket-mini" hidden></span></span>`;
      group.append(button);
      const markers = Object.fromEntries(slotKeys.map(key => [key, button.querySelector(`[data-slot="${key}"]`)]));
      menu.buttons.set(meta.id, { button, markers, ticket: button.querySelector('.yl-ticket-mini') });
      button.addEventListener('click', () => {
        if (state.panelOpen && state.active === meta.id) closePanel();
        else openFromMenu(meta);
      });
      button.addEventListener('keydown', e => {
        if (e.key !== 'ArrowDown') return;
        e.preventDefault();
        openFromMenu(meta, true);
      });

      const choice = document.createElement('button');
      choice.type = 'button';
      choice.className = 'yl-choice cursor-interaction';
      choice.dataset.id = meta.id;
      choice.innerHTML = icon(meta.icon) + meta.name;
      choice.addEventListener('click', () => moveChoice(mode, meta.id));
      chooser.append(choice);
      menu.choices.set(meta.id, choice);
    }
    if (mode !== 'rotate') return;
    menu.play = section.querySelector('[data-cycle]');
    menu.step = section.querySelector('[data-step]');
    menu.play.addEventListener('click', () => {
      rotation.playing = !rotation.playing;
      renderMenus();
    });
    menu.step.addEventListener('click', () => { nextAgent(); save(); });
    group.addEventListener('pointerenter', () => { rotation.hovered = true; armRotation(); });
    group.addEventListener('pointerleave', () => { rotation.hovered = false; armRotation(); });
    group.addEventListener('focusin', armRotation);
    group.addEventListener('focusout', () => queueMicrotask(armRotation));
  }

  function describeReading(key, reading) {
    const status = slotState(reading.pct, reading.at);
    if (status === 'unknown') return slots[key] + '额度未知';
    if (status === 'waiting') return slots[key] + '额度 0%，到点待确认';
    return slots[key] + '额度 ' + reading.pct + '%';
  }

  function renderMenus() {
    const time = clock.format(now());
    for (const [mode, menu] of menus) {
      const chosen = mode === 'pinned' ? state.pinned : mode === 'rotate' ? state.pool : [state.focus];
      const shown = mode === 'pinned' ? state.pinned : [mode === 'rotate' ? state.cycleId : priorityId()];
      menu.clock.textContent = time;
      for (const meta of agents) {
        const a = state.accounts[meta.id];
        const n = menu.buttons.get(meta.id);
        const choice = menu.choices.get(meta.id);
        const isSelected = state.panelOpen && state.active === meta.id;
        n.button.hidden = !shown.includes(meta.id);
        n.button.dataset.selected = String(isSelected);
        n.button.setAttribute('aria-expanded', String(isSelected));
        const cardText = unread(a) ? '，未读充值卡 ' + unread(a) + ' 张' : '';
        const summary = `${meta.name} · ${describeReading('five', a.five)} · ${describeReading('week', a.week)}${cardText}`;
        n.button.setAttribute('aria-label', summary + (isSelected ? '，收起清单' : '，查看清单'));
        n.button.dataset.tooltip = summary;
        n.ticket.hidden = unread(a) === 0;
        for (const key of slotKeys) {
          const { pct, at } = a[key], marker = n.markers[key];
          marker.dataset.level = slotState(pct, at);
          marker.style.setProperty('--fill', visibleFill(pct));
          marker.querySelectorAll('.yl-dot').forEach((dot, i) => {
            dot.toggleAttribute('data-lit', i < dotCount(pct));
          });
        }
        choice.setAttribute('aria-pressed', String(chosen.includes(meta.id)));
        choice.setAttribute('aria-disabled', String(mode !== 'events' && chosen.length === 1 && chosen.includes(meta.id)));
      }
      if (menu.play) {
        menu.play.textContent = rotation.playing ? '暂停轮询' : '开始轮询';
        menu.play.disabled = menu.step.disabled = state.pool.length < 2;
      }
    }
    armRotation();
  }

  function focusMenu(id) {
    const menu = activeMenu();
    const requested = menu.buttons.get(id).button;
    const target = requested.hidden ? menu.group.querySelector('.yl-signal:not([hidden])') : requested;
    target?.focus({ preventScroll: true });
  }

  function armRotation() {
    clearTimeout(rotation.timer);
    const group = menus.get('rotate').group;
    if (!rotation.playing || shownMode() !== 'rotate' || state.panelOpen || document.hidden ||
      rotation.hovered || group.contains(document.activeElement) || state.pool.length < 2) return;
    rotation.timer = setTimeout(nextAgent, period);
  }

  function nextAgent() {
    const next = (state.pool.indexOf(state.cycleId) + 1) % state.pool.length;
    state.cycleId = state.pool[next];
    renderMenus();
    motion(activeMenu().buttons.get(state.cycleId).button, 'cycleIn', 250);
  }

  function revealEvent(id, effect) {
    if (rotation.playing && shownMode() === 'rotate' && !state.panelOpen && state.pool.includes(id) &&
        !rotation.hovered && !activeMenu().group.contains(document.activeElement)) {
      state.cycleId = id;
    }
    if (effect.kind === 'credit') return;
    clearTimeout(revealTimer);
    resetReveal = id;
    revealTimer = setTimeout(() => {
      resetReveal = null;
      if (shownMode() === 'events') renderMenus();
    }, period);
  }

  function motion(element, key, duration) {
    if (!prefs.motion || !motionAllowed.matches || element.closest('[hidden]')) return;
    const animations = timers.get(element) || {};
    clearTimeout(animations[key]);
    if (key in element.dataset) {
      delete element.dataset[key];
      void element.offsetWidth;
    }
    element.dataset[key] = '';
    animations[key] = setTimeout(() => {
      delete element.dataset[key];
      delete animations[key];
      if (!Object.keys(animations).length) timers.delete(element);
    }, duration);
    timers.set(element, animations);
  }

  function animateEvent(id, effect) {
    const menu = activeMenu().buttons.get(id);
    if (menu.button.hidden) return;
    if (effect.kind === 'credit') return motion(menu.ticket, 'drop', 600);
    const marker = menu.markers[effect.kind];
    marker.style.setProperty('--from', visibleFill(effect.previous));
    marker.querySelectorAll('.yl-dot').forEach((dot, i) => {
      dot.toggleAttribute('data-new', i >= dotCount(effect.previous));
      dot.style.setProperty('--delay', i * 85 + 'ms');
    });
    motion(marker, 'refill', 720);
  }

  function buildAgent(meta) {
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
    const n = { row, details, summary, bell, metrics: {} };
    for (const key of Object.keys(slots)) n.metrics[key] = row.querySelector(`[data-win="${key}"]`);
    nodes.set(meta.id, n);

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
  }

  function render() {
    root.dataset.motion = prefs.motion ? 'on' : 'off';
    panel.hidden = !state.panelOpen;
    targetPicker.value = state.target;
    eventPicker.value = state.event;
    const pocket = activeMode.querySelector('[data-pocket]');
    if (panel.parentElement !== pocket) pocket.append(panel);
    renderMenus();
    for (const m of agents) {
      const a = state.accounts[m.id], n = nodes.get(m.id);
      const status = signalFor(a);
      n.row.dataset.active = String(state.panelOpen && state.active === m.id);
      n.row.dataset.tone = status.tone;
      n.row.querySelector('.yl-state-label').textContent = status.full;
      for (const key of slotKeys) renderMetric(n.metrics[key], a[key], key);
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
    render(); focusMenu(to); save();
  }
  function acknowledge(id) {
    const a = state.accounts[id];
    a.seen = a.grants;
    a.readAnnouncement = Boolean(a.announcedAt);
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
      fx = { kind: 'credit' };
      message = '新到账 1 张充值卡';
      alert = message;
    } else if (event === 'announce') {
      if (!a.announcedAt) { a.announcedAt = state.tick; a.readAnnouncement = false; }
      message = '官方发卡公告，账户库存 ' + inventory(meta, a).total + ' 张';
    } else if (event === 'recoverFive' || event === 'recoverWeek') {
      const key = event === 'recoverFive' ? 'five' : 'week';
      if (a[key].pct !== 100) {
        fx = { kind: key, previous: a[key].pct };
        a[key] = win(100, now() + (key === 'five' ? 5 * 60 : 7 * 24 * 60) * minute);
        a.lastReset = null;
        const after = signalFor(a);
        if (after.tone === 'ready') {
          a.lastReset = ['blocked','waiting','low','unknown'].includes(before.tone) ? 'restored' : 'routine';
        }
        message = slots[key] + '额度已重置' + (after.tone === 'ready' ? '' : '，' + after.full);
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
    if (fx) revealEvent(id, fx);
    render();
    if (fx) animateEvent(id, fx);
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
      modelContent: { design: activeMode.dataset.variant, panelOpen: state.panelOpen, agents: statuses },
      privateContent: { version: 'compact-ledger-1', state }
    })?.catch?.(() => {});
  }
  function restore(snapshot) {
    const saved = snapshot?.privateContent;
    if (!['compact-ledger-1','agent-ledger-1'].includes(saved?.version) || !saved.state) return;
    const raw = saved.state, next = initial();
    const integer = (v, max) => Number.isSafeInteger(v) && v >= 0 && v <= max;
    if (!integer(raw.tick, 1_000_000)) return;
    next.tick = raw.tick;
    next.panelOpen = raw.panelOpen === true;
    next.active = next.panelOpen && findAgent(raw.active) ? raw.active : null;
    next.expanded = next.panelOpen && findAgent(raw.expanded) ? raw.expanded : null;
    if (findAgent(raw.target)) next.target = raw.target;
    if (Array.from(eventPicker.options).some(o => o.value === raw.event)) next.event = raw.event;
    for (const [key, max] of [['pinned', 2], ['pool', agents.length]]) {
      if (!Array.isArray(raw[key])) continue;
      const ids = [...new Set(raw[key].filter(findAgent))].slice(0,max);
      if (ids.length) next[key] = ids;
    }
    if (findAgent(raw.focus)) next.focus = raw.focus;
    if (next.pool.includes(raw.cycleId)) next.cycleId = raw.cycleId;
    else if (!next.pool.includes(next.cycleId)) next.cycleId = next.pool[0];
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
  const modeSections = modeRoot.querySelectorAll('[data-mode]');
  for (const section of modeSections) buildMenu(section);
  activeMode = visibleMode();
  const modeObserver = new MutationObserver(() => {
    const visible = visibleMode();
    if (visible === activeMode) return;
    rotation.playing = false;
    rotation.hovered = false;
    activeMode = visible;
    render();
  });
  for (const section of modeSections) modeObserver.observe(section, { attributeFilter: ['hidden'] });
  document.addEventListener('visibilitychange', armRotation);
  root.querySelector('[data-close]').addEventListener('click', closePanel);
  demo.addEventListener('change', () => {
    state.target = targetPicker.value; state.event = eventPicker.value; save();
  });
  for (const button of demo.querySelectorAll('[data-fire]')) {
    button.addEventListener('click', () => {
      const key = button.dataset.fire;
      applyEvent(targetPicker.value, key === 'custom' ? eventPicker.value : key);
    });
  }
  refresh.addEventListener('click', () => {
    for (const a of Object.values(state.accounts)) acceptGrant(a, a.recent[0]);
    render();
    clearTimeout(refreshTimer); refresh.dataset.syncing = '';
    refreshTimer = setTimeout(() => delete refresh.dataset.syncing, 700);
    live.textContent = '已核对三个账户的当前读数';
  });
  root.querySelector('[data-restart]').addEventListener('click', () => {
    clearNotice(); clearTimeout(refreshTimer); delete refresh.dataset.syncing;
    clearTimeout(revealTimer); resetReveal = null; rotation.playing = false;
    for (const [element, animations] of timers) {
      for (const [key,timer] of Object.entries(animations)) { clearTimeout(timer); delete element.dataset[key]; }
    }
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
