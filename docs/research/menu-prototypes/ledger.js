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
  const win = (pct, at) => ({ pct, at });
  const agents = [
    { id: 'codex', name: 'Codex', icon: 'square-terminal', five: win(74, local('2026-11-28T17:00')), week: win(42, local('2026-12-01T09:00')), cards: 1, expiry: local('2026-12-05T23:59'), newExpiry: local('2026-11-30T14:00') },
    { id: 'claude', name: 'Claude Code', icon: 'asterisk', five: win(0, local('2026-11-28T14:30')), week: win(61, local('2026-12-03T09:00')), cards: 0, expiry: null, newExpiry: local('2026-12-02T18:00') },
    { id: 'ag', name: 'Antigravity', icon: 'orbit', five: win(63, local('2026-11-28T16:00')), week: win(0, local('2026-11-30T08:00')), cards: 2, expiry: local('2026-12-03T12:00'), newExpiry: local('2026-12-01T18:00') }
  ];
  const findAgent = id => agents.find(a => a.id === id);
  const slots = { five: '5 小时', week: '周' };
  const slotKeys = Object.keys(slots);
  const windows = { five: { cells: 5, minutes: 60 }, week: { cells: 7, minutes: 1440 } };
  const heatRows = 4;
  const heatWindows = {
    five: { columns: 15, minutes: 5, span: '近 5 小时', interval: '5 分钟', caption: '5 分/格' },
    week: { columns: 14, minutes: 180, span: '近 7 天', interval: '3 小时', caption: '3 时/格' }
  };
  // Each group is one chronological column of example activity levels.
  const activity = {
    codex: {
      five: '0000 0010 0400 0001 0100 0012 2100 0001 2010 0020 0300 1240 0321 2430 0124',
      week: '0000 0001 0010 1001 0200 0012 0110 0012 3201 0103 2314 0030 1234 0132'
    },
    claude: {
      five: '0001 0020 1000 0103 0020 3001 1200 0311 2140 0023 1244 2431 0432 3434 4434',
      week: '0010 0000 0120 2010 1200 0330 1010 2100 1042 0320 2012 0240 0132 0341'
    },
    ag: {
      five: '0100 0001 0120 0000 1040 0210 2300 0140 0123 1200 0031 1420 0214 2341 0342',
      week: '0000 0100 0201 0100 3010 0230 0130 3004 1230 0244 1432 2034 4134 4423'
    }
  };
  const sampleRate = [0, 100, 300, 650, 1100];
  const tokenCount = new Intl.NumberFormat('zh-CN');
  const cardLifetime = 3 * 1440;
  const demo = root.querySelector('[data-demo]');
  const targetPicker = demo.querySelector('[name="target"]');
  const eventPicker = demo.querySelector('[name="event"]');
  const inspector = demo.querySelector('[data-inspect]');
  const panel = root.querySelector('.yl-panel');
  const shapeOptions = Array.from(panel.querySelectorAll('[data-shape]'));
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

  function initial(pixelShape = 'square') {
    const accounts = {};
    for (const a of agents) {
      accounts[a.id] = {
        five: { ...a.five }, week: { ...a.week }, lastReset: null, muted: false,
        receipts: [], announcedAt: 0, readAnnouncement: false
      };
    }
    return {
      tick: 0, panelOpen: true, active: null, expanded: null, pixelShape,
      target: 'claude', event: 'announce', accounts,
      pinned: ['codex', 'claude'], pool: agents.map(a => a.id), focus: 'codex', cycleId: 'claude'
    };
  }
  let state = initial();
  const now = () => base + state.tick * minute;
  const expiryLabel = at => day.format(at) + ' ' + clock.format(at);
  const icon = name => `<i data-lucide="${name}" aria-hidden="true"></i>`;
  const liveReceipts = a => a.receipts.filter(receipt => receipt.until > state.tick);
  const unread = a => liveReceipts(a).reduce((sum, receipt) => sum + receipt.pending, 0);
  const level = pct => pct === null ? 'unknown' : pct === 0 ? 'empty' : pct <= 10 ? 'low' : 'normal';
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
    const pending = agents.flatMap(meta => {
      const latest = liveReceipts(state.accounts[meta.id]).find(receipt => receipt.pending);
      return latest ? [{ id: meta.id, tick: latest.tick }] : [];
    });
    pending.sort((a, b) => b.tick - a.tick);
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

  function squareMarkup(key) {
    const pixel = `<g class="yl-pixel">
      <rect class="yl-pixel-solid" width="4" height="4"></rect>
      <rect class="yl-pixel-hollow" x=".5" y=".5" width="3" height="3"></rect>
    </g>`;
    const pixels = pixel.repeat(windows[key].cells);
    const frame = 'M1.5 1.5H20.5V20.5H1.5Z';
    return `<svg class="yl-quota" data-slot="${key}" viewBox="0 0 22 22" aria-hidden="true" focusable="false">
      <path class="yl-rail" d="${frame}" pathLength="100"></path>
      <path class="yl-used" d="${frame}" pathLength="100"></path>${pixels}</svg>`;
  }

  function stackPositions(count, bottom) {
    // Both stacks share one three-column grid. The solid stack rests on the bottom row.
    const positions = [];
    for (let row = 0; count > 0; row += 1) {
      const inRow = Math.min(3, count);
      const y = 4 + (bottom ? 2 - row : row) * 5;
      const points = Array.from({ length: inRow }, (_, column) => [4 + column * 5, y]);
      if (bottom) positions.unshift(...points);
      else positions.push(...points);
      count -= inRow;
    }
    return positions;
  }

  function countdown(key, at) {
    const { cells, minutes } = windows[key];
    if (at === null) return { count: 0, phase: 'unknown', label: '重置时间未知' };
    const remaining = Math.ceil((at - now()) / minute);
    if (remaining <= 0) return { count: 0, phase: 'waiting', label: '到点待确认' };
    const steps = Math.ceil(remaining / minutes);
    const label = key === 'five' && remaining < 60 ? '剩 ' + remaining + ' 分钟'
      : '≤' + steps + (key === 'five' ? ' 小时' : ' 天') + '重置';
    return { count: Math.min(cells, steps), phase: 'running', label, remaining };
  }

  function readSquare(marker, reading, key) {
    const time = countdown(key, reading.at);
    const empty = windows[key].cells - time.count;
    const positions = [...stackPositions(empty, false), ...stackPositions(time.count, true)];
    const used = reading.pct === null ? null : 100 - reading.pct;
    marker.dataset.solid = time.count;
    marker.dataset.used = used ?? 'unknown';
    marker.dataset.timer = time.phase;
    marker.style.setProperty('--stroke-gap', 100 - (used ?? 0));
    const paint = marker.closest('[data-id]').dataset.id === 'ag' ? 'url(#yl-antigravity-ink)' : 'currentColor';
    for (const path of marker.querySelectorAll('path')) path.setAttribute('stroke', paint);
    marker.querySelectorAll('.yl-pixel').forEach((pixel, i) => {
      const [x, y] = positions[i];
      pixel.dataset.solid = String(i >= empty);
      pixel.dataset.row = (y - 4) / 5;
      pixel.setAttribute('transform', `translate(${x} ${y})`);
    });
    return time;
  }

  function markTicket(node, available, pending) {
    node.hidden = available === 0;
    node.toggleAttribute('data-unread', pending > 0);
  }

  function buildInspector() {
    inspector.innerHTML = slotKeys.map(key => `<div class="yl-inspect-reading">
      <b>${key === 'five' ? '5 小时' : '周额度'}</b>${squareMarkup(key)}
      <span class="yl-inspect-detail" data-detail="${key}"><span data-usage></span><span data-reset-label></span></span></div>`).join('') +
      `<div class="yl-inspect-cards"><b>充值卡</b><span class="yl-inspect-ticket" aria-hidden="true"><span class="yl-ticket-mini" hidden></span></span>
      <span data-card-total></span></div>`;
  }

  function renderInspector() {
    const meta = findAgent(state.target), a = state.accounts[meta.id];
    const { total } = inventory(meta, a);
    inspector.dataset.id = meta.id;
    inspector.setAttribute('aria-label', meta.name + ' 的菜单栏图标放大');
    demo.querySelector('[data-sim-clock]').textContent = day.format(now()) + ' ' + clock.format(now());
    for (const key of slotKeys) {
      const reading = a[key];
      const marker = inspector.querySelector(`[data-slot="${key}"]`);
      const time = readSquare(marker, reading, key);
      const usage = reading.pct === null ? '用量未知' : '已用 ' + (100 - reading.pct) + '%';
      const detail = inspector.querySelector(`[data-detail="${key}"]`);
      detail.querySelector('[data-usage]').textContent = usage;
      detail.querySelector('[data-reset-label]').textContent = time.label;
    }
    markTicket(inspector.querySelector('.yl-ticket-mini'), total, unread(a));
    inspector.querySelector('[data-card-total]').textContent = total ? total + ' 张可用' : '暂无可用卡';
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
      button.innerHTML = `<span class="yl-dual" aria-hidden="true">${squareMarkup('five')}${squareMarkup('week')}</span>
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
    const used = reading.pct === null ? '用量未知' : '已用 ' + (100 - reading.pct) + '%';
    return slots[key] + '额度 ' + used + '，' + countdown(key, reading.at).label;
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
        n.button.setAttribute('aria-expanded', String(state.panelOpen));
        const available = inventory(meta, a).total;
        const pending = unread(a);
        const cardText = '，充值卡 ' + available + ' 张' + (pending ? '，未读 ' + pending + ' 张' : '');
        const summary = `${meta.name} · ${describeReading('five', a.five)} · ${describeReading('week', a.week)}${cardText}`;
        n.button.setAttribute('aria-label', summary + (isSelected ? '，收起清单' : '，查看清单'));
        n.button.dataset.tooltip = summary;
        markTicket(n.ticket, available, pending);
        for (const key of slotKeys) readSquare(n.markers[key], a[key], key);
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
    const card = effect.kind === 'credit';
    const key = card ? 'drop' : 'refill';
    const target = card ? '.yl-ticket-mini' : `[data-slot="${effect.kind}"]`;
    if (!menu.button.hidden) motion(menu.button.querySelector(target), key, 650);
    if (state.target === id) motion(inspector.querySelector(target), key, 650);
    if (state.panelOpen) {
      const n = nodes.get(id);
      const element = card ? n.summary.querySelector('.yl-ticket-mini') : n.metrics[effect.kind].querySelector('.yl-value');
      motion(element, key, 650);
    }
  }

  function buildAgent(meta) {
    const row = document.createElement('section');
    row.className = 'yl-agent';
    row.dataset.id = meta.id;
    row.setAttribute('aria-labelledby', 'yl-name-' + meta.id);
    const metric = key => {
      const heat = heatWindows[key];
      return `<div class="yl-metric" data-win="${key}" role="group" aria-label="${slots[key]}额度">
      <div class="yl-readout">
        <span class="yl-window-label">${slots[key]}额度</span>
        <div class="yl-graphic">
          <div class="yl-heatmap" style="--heat-columns:${heat.columns};--heat-rows:${heatRows}" role="img">
            ${'<span class="yl-cell yl-heat-cell"></span>'.repeat(heat.columns * heatRows)}</div>
          <div class="yl-axis"><time class="yl-axis-start"></time><span class="yl-interval">${heat.caption}</span><time class="yl-axis-end"></time></div>
        </div>
        <div class="yl-figures">
          <div class="yl-remaining"><strong class="yl-value"></strong><span class="yl-remaining-label">剩余</span></div>
          <span class="yl-used-label"></span>
        </div>
        <div class="yl-timing"><time class="yl-reset"></time><span class="yl-countdown"></span></div>
      </div></div>`;
    };
    row.innerHTML = `<div class="yl-agent-head">
      <div class="yl-identity"><span aria-hidden="true" class="yl-mark">${icon(meta.icon)}</span>
        <div><h2 id="yl-name-${meta.id}">${meta.name}</h2>${meta.id === 'ag' ? '<span class="yl-scope">Gemini 模型组</span>' : ''}</div></div>
      <span class="yl-state"><span class="yl-state-label"></span></span></div>
      <div class="yl-metrics">${slotKeys.map(metric).join('')}</div>
      <div class="yl-account"><details class="yl-cards"><summary class="yl-summary cursor-interaction">
        <span class="yl-account-icon" aria-hidden="true"><span class="yl-empty-ticket">${icon('ticket')}</span><span class="yl-ticket-mini" hidden></span></span>
        <span class="yl-card-label">充值卡</span><strong class="yl-count"></strong><span class="yl-card-hint"></span><i class="yl-chevron" data-lucide="chevron-right" aria-hidden="true"></i>
      </summary><div class="yl-log"><div class="yl-log-top"><strong>${meta.name} · 卡片记录</strong><span data-expiry></span></div><ul class="yl-history"></ul></div></details>
      <button type="button" class="yl-bell cursor-interaction"></button></div>`;
    rows.append(row);
    const details = row.querySelector('details');
    const summary = row.querySelector('summary');
    const bell = row.querySelector('.yl-bell');
    const n = { row, details, summary, bell, metrics: {} };
    for (const key of slotKeys) n.metrics[key] = row.querySelector(`[data-win="${key}"]`);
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

  function renderHeatmap(graphic, id, key) {
    const map = graphic.querySelector('.yl-heatmap');
    const { columns, minutes, span, interval } = heatWindows[key];
    const length = columns * heatRows;
    const duration = minutes * minute;
    const nowBucket = Math.floor(now() / duration);
    if (map.dataset.bucket === String(nowBucket)) return;
    map.dataset.bucket = nowBucket;
    map.setAttribute('aria-label', `${span}用量，每格 ${interval}，按列从左到右，列内从上到下`);

    const dateFormatter = key === 'five' ? clock : day;
    for (const [selector, bucket] of [['.yl-axis-start', nowBucket - length], ['.yl-axis-end', nowBucket]]) {
      const time = graphic.querySelector(selector);
      const date = new Date(bucket * duration);
      time.dateTime = date.toISOString();
      time.textContent = dateFormatter.format(date);
    }

    const source = activity[id][key].replaceAll(' ', '');
    const sampleStart = Math.floor(base / duration) - length;
    Array.from(map.children).forEach((cell, index) => {
      const bucket = nowBucket - length + index;
      const shade = Number(source[bucket - sampleStart] ?? 0);
      cell.dataset.shade = shade;
      const from = bucket * duration;
      const to = from + duration;
      const firstDay = day.format(from);
      const lastDay = day.format(to);
      const end = (lastDay === firstDay ? '' : lastDay + ' ') + clock.format(to);
      cell.dataset.tooltip = `${firstDay} ${clock.format(from)}–${end} · ${tokenCount.format(sampleRate[shade] * minutes)} tokens`;
    });
  }

  function renderMetric(el, reading, key, id) {
    const { pct, at } = reading;
    const used = pct === null ? null : 100 - pct;
    const time = countdown(key, at);
    renderHeatmap(el.querySelector('.yl-graphic'), id, key);

    const detail = time.phase === 'running' ? '剩 ' + durationLabel(time.remaining) : time.label;
    const usage = used === null ? '用量未知' : `剩余 ${pct}%，已用 ${used}%`;
    const date = at === null ? '' : day.format(at) === day.format(now()) ? '今天' : day.format(at);
    const resetLabel = at === null ? '' : `重置 ${date} ${clock.format(at)}`;
    const timing = resetLabel ? `${resetLabel}，${detail}` : detail;
    el.dataset.level = level(pct);
    el.dataset.timer = time.phase;
    el.querySelector('.yl-value').innerHTML = pct === null ? '—' : `${pct}<small>%</small>`;
    el.querySelector('.yl-used-label').textContent = used === null ? '用量未知' : `已用 ${used}%`;
    const reset = el.querySelector('.yl-reset');
    reset.hidden = at === null;
    reset.textContent = resetLabel;
    reset.dateTime = at === null ? '' : new Date(at).toISOString();
    el.querySelector('.yl-countdown').textContent = detail;
    el.setAttribute('aria-label', `${slots[key]}额度，${usage}，${timing}`);
  }

  function durationLabel(minutes) {
    const days = Math.floor(minutes / 1440);
    const hours = Math.floor(minutes / 60) % 24;
    const rest = minutes % 60;
    return [days && days + ' 天', hours && hours + ' 时', rest && rest + ' 分'].filter(Boolean).join(' ');
  }
  function inventory(meta, account) {
    const initial = meta.expiry !== null && meta.expiry > now() ? meta.cards : 0;
    const receipts = liveReceipts(account);
    const total = receipts.reduce((sum, item) => sum + item.quantity, initial);
    const expiries = receipts.map(item => base + item.until * minute);
    if (initial) expiries.push(meta.expiry);
    return { total, firstExpiry: expiries.length ? Math.min(...expiries) : null };
  }
  function renderCards(meta, account, n) {
    const { total, firstExpiry } = inventory(meta, account);
    const added = unread(account);
    const freshNotice = account.announcedAt > 0 && !account.readAnnouncement;
    const hint = n.row.querySelector('.yl-card-hint');
    n.row.querySelector('.yl-count').textContent = total + ' 张';
    markTicket(n.summary.querySelector('.yl-ticket-mini'), total, added);
    n.summary.querySelector('.yl-empty-ticket').hidden = total > 0;
    hint.dataset.kind = added ? 'credit' : 'normal';
    hint.textContent = added ? `新到账 ${added} 张` : freshNotice ? '官方发卡公告 · 未读' :
      firstExpiry ? '最早到期 ' + expiryLabel(firstExpiry).replace(' ', '\u00a0') : '暂无可用卡';
    n.summary.setAttribute('aria-label', `${meta.name} 的充值卡，库存 ${total} 张，${hint.textContent}`);
    n.details.open = state.panelOpen && state.expanded === meta.id;
    n.row.querySelector('[data-expiry]').textContent = firstExpiry ? '最早 ' + expiryLabel(firstExpiry) + ' 到期' : '无到期卡';
    const entries = account.receipts.slice(0, 4).map(item => ({
      tick: item.tick, from: '账户到账', text: '新增 ' + item.quantity + ' 张充值卡'
    }));
    if (account.announcedAt) entries.push({ tick: account.announcedAt, from: '官方公告', text: '已发布发卡公告' });
    entries.push({ tick: 0, from: '首次同步', text: `持有 ${meta.cards} 张` });
    entries.sort((a,b) => b.tick - a.tick);
    n.row.querySelector('.yl-history').innerHTML = entries.map(e =>
      `<li><span><span class="yl-source">${e.from}</span>${e.text}</span><time>${clock.format(base + e.tick * minute)}</time></li>`).join('');
  }

  function renderShape() {
    panel.dataset.pixelShape = state.pixelShape;
    for (const button of shapeOptions) {
      button.setAttribute('aria-pressed', String(button.dataset.shape === state.pixelShape));
    }
  }

  function render() {
    root.dataset.motion = prefs.motion ? 'on' : 'off';
    renderShape();
    panel.hidden = !state.panelOpen;
    targetPicker.value = state.target;
    eventPicker.value = state.event;
    const pocket = activeMode.querySelector('[data-pocket]');
    if (panel.parentElement !== pocket) pocket.append(panel);
    renderMenus();
    renderInspector();
    for (const m of agents) {
      const a = state.accounts[m.id], n = nodes.get(m.id);
      const status = signalFor(a);
      n.row.dataset.active = String(state.panelOpen && state.active === m.id);
      n.row.dataset.tone = status.tone;
      n.row.querySelector('.yl-state-label').textContent = status.full;
      for (const key of slotKeys) renderMetric(n.metrics[key], a[key], key, m.id);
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
    for (const receipt of a.receipts) receipt.pending = 0;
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

  function advance(minutes) {
    clearNotice();
    clearTimeout(revealTimer);
    resetReveal = null;
    state.tick += minutes;
    // Retain recent history and every card that can still be used.
    for (const account of Object.values(state.accounts)) {
      account.receipts = account.receipts.filter((item, index) => index < 4 || item.until > state.tick);
    }
    render();
    live.textContent = '模拟时间 ' + day.format(now()) + ' ' + clock.format(now());
    save();
  }

  function applyEvent(id, event) {
    const a = state.accounts[id], meta = findAgent(id);
    clearNotice();
    const before = signalFor(a);
    state.tick += 1;
    let fx, message, alert;
    if (event === 'credit') {
      a.receipts.unshift({ tick: state.tick, until: state.tick + cardLifetime, quantity: 1, pending: 1 });
      fx = { kind: 'credit' };
      message = '新到账 1 张充值卡';
      alert = message;
    } else if (event === 'announce') {
      if (!a.announcedAt) { a.announcedAt = state.tick; a.readAnnouncement = false; }
      message = '官方发卡公告，账户库存 ' + inventory(meta, a).total + ' 张';
    } else if (event === 'recoverFive' || event === 'recoverWeek') {
      const key = event === 'recoverFive' ? 'five' : 'week';
      if (a[key].pct !== 100 || a[key].at === null || a[key].at <= now()) {
        fx = { kind: key };
        a[key] = win(100, now() + windows[key].cells * windows[key].minutes * minute);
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
      modelContent: { design: '横向热力图', mode: activeMode.dataset.variant, agents: statuses },
      privateContent: { version: 'square-ledger-1', state }
    })?.catch?.(() => {});
  }
  function restore(snapshot) {
    const saved = snapshot?.privateContent;
    const legacy = ['compact-ledger-1','agent-ledger-1'].includes(saved?.version);
    if ((!legacy && saved?.version !== 'square-ledger-1') || !saved.state) return;
    const raw = saved.state, next = initial();
    const integer = (v, max) => Number.isSafeInteger(v) && v >= 0 && v <= max;
    if (!integer(raw.tick, 1_000_000)) return;
    next.tick = raw.tick;
    next.panelOpen = raw.panelOpen === true;
    next.active = next.panelOpen && findAgent(raw.active) ? raw.active : null;
    next.expanded = next.panelOpen && findAgent(raw.expanded) ? raw.expanded : null;
    if (shapeOptions.some(button => button.dataset.shape === raw.pixelShape)) next.pixelShape = raw.pixelShape;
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
      if (!integer(rawA.announcedAt, raw.tick)) return;
      a.announcedAt = rawA.announcedAt;
      if (legacy) {
        if (!integer(rawA.grants, raw.tick) || !integer(rawA.seen, rawA.grants) || !Array.isArray(rawA.recent)) return;
        const until = Math.round((m.newExpiry - base) / minute);
        const recent = [...new Set(rawA.recent.filter(t => t > 0 && integer(t, raw.tick)))].sort((a, b) => b - a).slice(0, Math.min(4, rawA.grants));
        const pending = rawA.grants - rawA.seen;
        a.receipts = recent.map((tick, i) => ({ tick, until, quantity: 1, pending: Number(i < pending) }));
        const older = rawA.grants - recent.length;
        if (older) a.receipts.push({ tick: recent.at(-1) ?? 0, until, quantity: older, pending: Math.max(0, pending - recent.length) });
      } else {
        if (!Array.isArray(rawA.receipts) || !rawA.receipts.every(item => item && integer(item.tick, raw.tick) &&
          integer(item.until, 1_100_000) && integer(item.quantity, raw.tick) && integer(item.pending, item.quantity))) return;
        a.receipts = rawA.receipts.map(({ tick, until, quantity, pending }) => ({ tick, until, quantity, pending }))
          .sort((a, b) => b.tick - a.tick);
      }
      a.lastReset = ['restored', 'routine'].includes(rawA.lastReset) ? rawA.lastReset : null;
      for (const key of ['muted','readAnnouncement']) a[key] = rawA[key] === true;
    }
    state = next;
    render();
  }

  buildInspector();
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
  for (const button of shapeOptions) {
    button.addEventListener('click', () => {
      state.pixelShape = button.dataset.shape;
      renderShape();
      save();
    });
  }
  demo.addEventListener('change', () => {
    state.target = targetPicker.value; state.event = eventPicker.value;
    renderInspector(); save();
  });
  for (const button of demo.querySelectorAll('[data-fire]')) {
    button.addEventListener('click', () => {
      const key = button.dataset.fire;
      applyEvent(targetPicker.value, key === 'custom' ? eventPicker.value : key);
    });
  }
  for (const button of demo.querySelectorAll('[data-advance]')) {
    button.addEventListener('click', () => advance(Number(button.dataset.advance)));
  }
  refresh.addEventListener('click', () => {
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
    const panelOpen = state.panelOpen;
    state = initial(state.pixelShape);
    state.panelOpen = panelOpen;
    render(); live.textContent = '已还原示例'; save();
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
