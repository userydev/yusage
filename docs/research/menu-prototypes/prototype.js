(() => {
  'use strict';
  const root = document.getElementById('yu-studio');
  if (!root) return;
  const scenarioPicker = root.querySelector('[data-scenario]');
  const cases = {
    initial: 0, announce: 3, credit: 6, clock: 18, recover: 20, offline: 8
  };
  const minute = 60000;
  const base = Date.parse('2026-11-28T14:12:00-08:00');
  const formatter = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'America/Los_Angeles', hour: '2-digit', minute: '2-digit', hourCycle: 'h23'
  });
  const weekday = new Intl.DateTimeFormat('zh-CN', { timeZone: 'America/Los_Angeles', weekday: 'short' });
  const calendarDate = new Intl.DateTimeFormat('en-US', { timeZone: 'America/Los_Angeles', month: '2-digit', day: '2-digit' });
  const stamp = date => formatter.format(date);
  const dateOf = local => Date.parse(local + ':00-08:00');
  const windowReading = (pct, at) => ({ pct, at: at ? dateOf(at) : null });
  const agents = [
    { id: 'codex', name: 'Codex', icon: 'square-terminal', five: windowReading(74, '2026-11-28T17:00'), week: windowReading(42, '2026-12-01T09:00') },
    { id: 'claude', name: 'Claude Code', icon: 'asterisk', five: windowReading(0, '2026-11-28T14:30'), week: windowReading(61, '2026-12-03T09:00') },
    { id: 'ag', name: 'Antigravity', icon: 'orbit', five: windowReading(63, '2026-11-28T16:00'), week: windowReading(0, '2026-11-30T08:00') }
  ];
  const view = { case: 'initial', muted: new Set(), read: new Set(), notified: new Set(), toast: null, busy: false, moving: false };
  const layouts = Array.from(root.querySelectorAll('[data-kind]')).map(el => ({
    el, kind: el.dataset.kind, open: true, page: 'home', selected: el.dataset.kind === 'time' ? 'claude' : 'codex'
  }));
  const prefs = Object.fromEntries(layouts.map(item => [item.kind, { motion: true }]));
  let stillTimer;
  const now = () => base + cases[view.case] * minute;
  const icon = name => `<i data-lucide="${name}" aria-hidden="true"></i>`;
  const cat = () => '<span class="yu-cat" aria-hidden="true"></span>';
  const labelDay = time => calendarDate.format(time) === calendarDate.format(now()) ? '今天' : weekday.format(time);
  function resetTime(time, full = false) {
    if (!time) return '时间未知';
    const day = labelDay(time);
    return `${full && day !== '今天' ? calendarDate.format(time) + ' ' : ''}${day} ${stamp(time)}`;
  }
  function distance(time) {
    if (!time) return '时间未知';
    const minutes = Math.ceil((time - now()) / minute);
    if (minutes <= 0) return '已到预计时间';
    if (minutes < 60) return `${minutes} 分钟后`;
    if (minutes < 1440) {
      const m = minutes % 60;
      return `${Math.floor(minutes / 60)} 小时${m ? ' ' + m + ' 分' : ''}后`;
    }
    return `${Math.floor(minutes / 1440)} 天 ${Math.floor(minutes % 1440 / 60)} 小时后`;
  }
  function readings() {
    return agents.map(agent => {
      if (agent.id === 'claude' && view.case === 'recover') {
        return { ...agent, five: windowReading(100, '2026-11-28T19:30') };
      }
      if (agent.id === 'ag' && view.case === 'offline') {
        return { ...agent, week: windowReading(null, null), stale: true };
      }
      return agent;
    });
  }
  // A later binding limit can still block use after the earlier one rolls over.
  function relevant(agent) {
    const windows = [['five', agent.five], ['week', agent.week]];
    const blocked = windows.filter(([, w]) => w.pct === 0);
    if (blocked.length) {
      const missing = blocked.find(([, w]) => w.at === null);
      const [key, win] = missing || blocked.sort((a, b) => b[1].at - a[1].at)[0];
      return { key, at: win.at, type: win.at === null ? 'unknown' : win.at <= now() ? 'waiting' : 'blocked' };
    }
    if (windows.some(([, w]) => w.pct === null)) return { type: 'unknown', at: null };
    const soonest = windows.filter(([, w]) => w.at !== null).sort((a,b) => a[1].at - b[1].at)[0];
    return soonest ? { key: soonest[0], at: soonest[1].at, type: 'regular' } : { type: 'unknown', at: null };
  }
  const windowName = key => key === 'week' ? '周额度' : '5 小时';
  function shortStatus(agent) {
    const bound = relevant(agent);
    if (bound.type === 'waiting') return '到点待确认';
    if (bound.type === 'unknown') return '读数不全';
    if (bound.type === 'blocked') return windowName(bound.key) + '已用完';
    return agent.id === 'ag' ? 'Gemini 模型组' : '可用';
  }
  function statusDetail(agent) {
    if (agent.stale) return '5 小时沿用 13:39 的读数，周额度和重置时间暂缺。';
    const bound = relevant(agent);
    if (bound.type === 'waiting') return '已到预计重置时间，等待服务方确认新额度。';
    if (bound.type === 'unknown') return '重置时间尚未返回。';
    if (agent.id === 'ag' && bound.type === 'blocked') return 'Gemini 模型组受周额度限制，5 小时窗口更新后仍需等待周重置。';
    if (bound.type === 'blocked') return `${bound.key === 'week' ? '周额度' : '5 小时额度'}已用完，预计${distance(bound.at)}重置。`;
    return '额度按各自的常规周期重置。';
  }
  const iconButton = (action, key, glyph, name, extra = '') =>
    `<button type="button" class="yu-icon cursor-interaction" data-act="${action}" data-key="${key}" aria-label="${name}" title="${name}" ${extra}>${icon(glyph)}</button>`;
  function bell(id, text = false) {
    const on = !view.muted.has(id);
    const name = agents.find(a => a.id === id).name + ' 的重置及到账提醒';
    return `<button type="button" class="${text ? 'yu-notifybtn' : 'yu-icon'} cursor-interaction" data-act="bell" data-agent="${id}" data-key="bell-${id}" aria-label="${name}" aria-pressed="${on}" title="${name} · ${on ? '已开启' : '已静音'}">${icon(on ? 'bell' : 'bell-off')}${text ? (on ? '提醒已开' : '已静音') : ''}</button>`;
  }
  function mark(agent) { return `<span class="yu-mark ${agent.id}">${icon(agent.icon)}</span>`; }
  function percent(win, full = false) {
    const missing = win.pct === null;
    const value = missing ? '—' : `${win.pct}<small>%</small>`;
    return `<div class="yu-percent ${missing ? 'unknown' : win.pct === 0 ? 'zero' : ''}">
      <span class="yu-value">${value}</span>
      <span class="yu-meter" aria-hidden="true"><span style="width:${win.pct ?? 0}%"></span></span>
      <span class="yu-reset" title="${resetTime(win.at, true)}">${win.at ? resetTime(win.at, full) : '重置时间未知'}</span></div>`;
  }
  const gauges = (agent, cls = 'yu-detail-quota') => `<div class="${cls}">
    <div class="yu-gauge"><span class="yu-tiny">5 小时剩余</span>${percent(agent.five, true)}</div>
    <div class="yu-gauge"><span class="yu-tiny">周额度剩余</span>${percent(agent.week, true)}</div></div>`;
  const cardTotal = () => view.case === 'credit' ? 2 : 1;
  const currentMessage = () => ['credit','announce'].includes(view.case) ? view.case : null;
  const unseen = () => !!currentMessage() && !view.read.has(currentMessage());
  function ticket() {
    const message = view.case === 'announce' ? 'Codex 发卡公告 · 本账户待核验'
      : view.case === 'credit' ? 'Codex 账户已确认 · 新增 1 张' : 'Codex · 账户库存';
    return `<button type="button" class="yu-ticket cursor-interaction" data-act="messages" data-key="messages" aria-label="查看重置卡消息">
      ${icon('ticket')}<span class="yu-ticket-text"><b>重置卡消息${unseen() ? ' · 未读' : ''}</b><small>${message}</small></span>
      <span class="yu-pill">${cardTotal()} 张</span>${icon('chevron-right')}</button>`;
  }
  const head = () => `<div class="yu-head"><div class="yu-brand">${icon('panels-top-left')}YUsage</div>
    <div class="yu-end"><span class="yu-stamp">${view.busy ? '正在刷新' : view.case === 'offline' ? '部分读数过期' : '刚刚更新'}</span>
    ${iconButton('refresh','refresh','refresh-cw','刷新演示读数')}</div></div>`;
  const foot = () => `<div class="yu-foot"><span class="yu-inline">${icon('clock-3')}${view.case === 'offline' ? '部分读数过期' : '常规重置时间'}</span><span>洛杉矶 · PST</span></div>`;
  const back = () => `<button type="button" class="yu-back cursor-interaction" data-act="back" data-key="back">${icon('chevron-left')}返回</button>`;
  function ledger(list) {
    const rows = list.map(a => `<div class="yu-ledger-row" role="row">
      <div role="rowheader"><button type="button" data-act="detail" data-agent="${a.id}" data-key="row-${a.id}" class="yu-agentbtn cursor-interaction" aria-label="查看 ${a.name} 的两个额度周期">${mark(a)}
      <span><span class="yu-agentname">${a.name}</span><span class="yu-subname ${relevant(a).type === 'regular' ? '' : 'yu-bottleneck'}">${a.id === 'ag' ? 'Gemini 组 · ' : ''}${shortStatus(a)}</span></span></button></div>
      <div role="cell">${percent(a.five)}</div><div role="cell">${percent(a.week)}</div><div role="cell">${bell(a.id)}</div></div>`).join('');
    return `${head()}<h2 class="yu-title">额度一览</h2>
      <div role="table" aria-label="各 agent 剩余额度与常规重置时间">
      <div class="yu-columns" role="row"><span role="columnheader">Agent</span><span role="columnheader">5 小时剩余</span><span role="columnheader">周额度剩余</span><span role="columnheader">提醒</span></div>
      ${rows}</div>${ticket()}${foot()}`;
  }
  function detail(a) {
    return `<div class="yu-head">${back()}${bell(a.id, true)}</div><h2 class="yu-title">${a.name}</h2>
      <span class="yu-stamp">${a.id === 'ag' ? 'Gemini 模型组 · ' : ''}常规额度与重置</span>
      ${gauges(a)}<p class="yu-detail-note">${statusDetail(a)}</p>${ticket()}${foot()}`;
  }
  function timetable(s, list) {
    const a = list.find(x => x.id === s.selected);
    const b = relevant(a);
    const title = { waiting:'到点待确认', blocked: '预计解除限制', regular: '常规重置', unknown:'尚待确认' }[b.type];
    const sorted = [...list].sort((x,y) => (relevant(x).at ?? Infinity) - (relevant(y).at ?? Infinity));
    const rows = sorted.map(item => {
      const event = relevant(item);
      const when = !event.at ? '时间未知' : labelDay(event.at) === '今天' ? stamp(event.at) : labelDay(event.at) + ' ' + stamp(event.at);
      const tag = event.type === 'regular' ? '常规重置' : event.type === 'unknown' ? '待核验' : event.type === 'waiting' ? '待确认' : windowName(event.key) + '受限';
      return `<button type="button" class="yu-time-row cursor-interaction ${a.id === item.id ? 'selected' : ''}" data-act="time-agent" data-agent="${item.id}" data-key="time-${item.id}" aria-pressed="${a.id === item.id}">
        <span class="yu-point" aria-hidden="true"></span><span class="yu-when">${when}</span><strong>${item.name}${item.id === 'ag' ? '<span class="yu-subname">Gemini 组</span>' : ''}</strong><small>${tag}</small></button>`;
    }).join('');
    return `${head()}<h2 class="yu-title">重置时刻表</h2>
      <div class="yu-hero"><strong class="yu-hour">${b.at ? stamp(b.at) : '—'}</strong>
      <div class="yu-hero-caption"><b>${b.type === 'waiting' ? '已到预计时间' : distance(b.at)}</b><small>${a.name} · ${title}${b.at && labelDay(b.at) !== '今天' ? ' · '+labelDay(b.at) : ''}</small></div></div>
      <div class="yu-timedetail"><div class="yu-sectionline"><b>${a.name}${a.id === 'ag' ? ' · Gemini 组' : ''}</b>${bell(a.id)}</div>${gauges(a)}</div>
      <div class="yu-schedule" role="group" aria-label="选择要查看的重置时刻">${rows}</div>${ticket()}${foot()}`;
  }
  function focusCard(s, list) {
    const a = list.find(x => x.id === s.selected);
    const switches = list.map(x => `<button type="button" class="yu-switch cursor-interaction" data-act="focus-agent" data-key="focus-${x.id}" data-agent="${x.id}" aria-pressed="${x.id === a.id}">${x.name}</button>`).join('');
    return `${head()}<div class="yu-switchers" role="group" aria-label="选择 agent">${switches}</div>
      <div class="yu-focus-hero"><div><h2 class="yu-title">${a.name}</h2><span class="yu-stamp">${a.id === 'ag' ? 'Gemini 模型组 · ' : ''}${shortStatus(a)}</span></div>
      <button type="button" class="yu-cat-button cursor-interaction" data-act="refresh" data-key="focus-cat" title="跑猫刷新" aria-label="点猫刷新">${cat()}</button></div>
      ${gauges(a, 'yu-gauges')}<div class="yu-sectionline"><span class="yu-tiny">常规重置 · 洛杉矶</span>${bell(a.id, true)}</div>${ticket()}
      <div class="yu-foot"><span class="yu-inline">${icon('activity')}${view.busy ? '读取中' : '点猫刷新'}</span><span>${a.stale ? '上次读数 13:39' : stamp(now())}</span></div>`;
  }
  function inbox() {
    const announcements = ['announce','credit'].includes(view.case);
    const msg = (type, time, title, text, cls='') => `<article class="yu-msg"><div class="yu-sectionline">
      <span class="yu-from ${cls}">${type}</span><span class="yu-localtime">${time}</span></div><b>${title}</b><p>${text}</p></article>`;
    const one = view.case === 'credit' ? msg('账户已确认','14:18','Codex 新增 1 张重置卡','库存由 1 张变为 2 张，新卡 11/30 14:00 到期。额度仍按原周期计算。') : '';
    const two = announcements ? msg('官方公告','14:15','部分 Codex 账户将获发重置卡',view.case === 'credit' ? '发放资格以账户实际记录为准。' : '当前账户库存仍为 1 张，尚未确认本轮到账。','public') : '';
    return `<div class="yu-head">${back()}<span class="yu-stamp">演示消息</span></div><h2 class="yu-title">重置卡消息</h2>
      <div class="yu-inventory"><div><b>Codex 账户库存</b><div class="yu-tiny">最早 ${view.case === 'credit' ? '11/30 14:00' : '12/05 23:59'} 到期 · PST</div></div><strong>${cardTotal()} <small style="font-size:13px">张</small></strong></div>
      ${one}${two}${msg('账户库存','14:12','首次读取 · 持有 1 张','已记录初始库存，本次读取保持静音。')}${foot()}`;
  }
  function render(targetFocus) {
    const last = document.activeElement?.closest('[data-key]');
    const previous = last ? { section: last.closest('[data-kind]')?.dataset.kind, key:last.dataset.key } : null;
    const list = readings();
    for (const s of layouts) {
      const a = list.find(x => x.id === s.selected);
      s.el.classList.toggle('yu-running', view.moving && prefs[s.kind].motion);
      const section = s.page === 'messages' ? inbox() : s.page === 'detail' ? detail(a) : s.kind === 'ledger' ? ledger(list) : s.kind === 'time' ? timetable(s,list) : focusCard(s,list);
      const notice = view.toast ? `<div class="yu-notice"><small>通知预览 · YUsage</small><b>${view.toast}</b></div>` : '';
      s.el.innerHTML = `<div class="yu-menu" aria-label="Mac 菜单栏">
        <span class="yu-menu-date">11月28日 周六</span><button type="button" class="yu-menubtn cursor-interaction" data-act="menu" data-key="menu" data-unread="${unseen()}" aria-label="${s.open ? '收起' : '打开'}额度面板" aria-expanded="${s.open}">${cat()}</button>
        ${icon('wifi')}${icon('battery-full')}<span class="yu-clock">${stamp(now())}</span></div>
        <section class="yu-panel" aria-label="${s.el.getAttribute('aria-label')}面板" ${s.open ? '' : 'hidden'}><div class="yu-inner">${section}</div></section>${notice}`;
    }
    globalThis.lucide?.createIcons({ attrs: { width:16, height:16 } });
    const anchor = targetFocus || previous;
    if (anchor?.section && anchor.key) {
      const el = layouts.find(s => s.kind === anchor.section)?.el.querySelector('[data-key="' + anchor.key + '"]');
      if (el && !el.closest('[hidden]')) el.focus({ preventScroll:true });
    }
  }
  const speak = txt => { root.querySelector('.yu-sr').textContent = txt; };
  function move(refreshing = false) {
    clearTimeout(stillTimer);
    view.busy = refreshing;
    view.moving = true;
    stillTimer = setTimeout(() => { view.moving = false; view.busy = false; render(); }, 1450);
  }
  function save() {
    globalThis.openai?.setWidgetState?.({
      modelContent:{ scenario:scenarioPicker.selectedOptions[0]?.textContent },
      privateContent:{ case:view.case, muted:[...view.muted], read:[...view.read], notified:[...view.notified], focus:layouts[2].selected, time:layouts[1].selected }
    })?.catch?.(() => {});
  }
  function restore(snapshot) {
    const d = snapshot?.privateContent;
    if (!d || !Object.hasOwn(cases, d.case)) return;
    view.case = d.case;
    scenarioPicker.value = d.case;
    for (const field of ['muted','read','notified']) if (Array.isArray(d[field])) view[field] = new Set(d[field].filter(x => typeof x === 'string'));
    for (const s of layouts.slice(1)) if (agents.some(a => a.id === d[s.kind])) s.selected = d[s.kind];
  }
  scenarioPicker.addEventListener('change', () => {
    const key = scenarioPicker.value;
    if (!Object.hasOwn(cases,key)) return;
    clearTimeout(stillTimer);
    Object.assign(view, { case:key, busy:false, moving:false, toast:null });
    const id = key === 'credit' ? 'codex' : key === 'recover' ? 'claude' : null;
    if (id && !view.notified.has(key)) {
      view.notified.add(key);
      if (!view.muted.has(id)) view.toast = key === 'credit' ? 'Codex 新增 1 张重置卡，现有 2 张' : 'Claude Code 的 5 小时额度已恢复，周额度剩余 61%';
      if (key === 'credit') move();
    }
    if (currentMessage() && layouts.some(s => !s.el.closest('[hidden]') && s.open && s.page === 'messages')) view.read.add(currentMessage());
    render();
    speak(view.toast || scenarioPicker.selectedOptions[0].textContent);
    save();
  });
  root.addEventListener('click', event => {
    const button = event.target.closest('button[data-act]');
    if (!button) return;
    const s = layouts.find(x => x.el.contains(button));
    if (!s) return;
    const action = button.dataset.act;
    const id = button.dataset.agent;
    let focus;
    if (action === 'menu') { s.open = !s.open; s.page='home'; focus = s.open ? 'refresh' : 'menu'; }
    if (action === 'detail') { s.selected=id; s.page='detail'; focus='back'; }
    if (action === 'focus-agent' || action === 'time-agent') s.selected = id;
    if (action === 'messages') { s.origin=s.page; s.page='messages'; if (currentMessage()) view.read.add(currentMessage()); focus='back'; }
    if (action === 'back') {
      const old = s.page;
      s.page = old === 'messages' ? (s.origin || 'home') : 'home';
      focus = old === 'messages' ? 'messages' : 'row-' + s.selected;
    }
    if (action === 'bell') {
      if (view.muted.has(id)) view.muted.delete(id); else view.muted.add(id);
      speak((agents.find(a => a.id === id).name) + (view.muted.has(id) ? '已静音' : '提醒已开启'));
    }
    if (action === 'refresh') {
      if (view.busy) return;
      move(true);
      speak('正在刷新演示读数');
    }
    render(focus ? { section:s.kind, key:focus } : null);
    if (action !== 'refresh') save();
  });
  root.addEventListener('keydown', event => {
    const s = layouts.find(x => x.el.contains(event.target));
    if (!s) return;
    if (event.key === 'Escape' && s.open) {
      event.preventDefault();
      s.el.querySelector(s.page === 'home' ? '[data-act="menu"]' : '[data-act="back"]').click();
      return;
    }
    const action = event.target.closest('[data-act]')?.dataset.act;
    const keys = action === 'focus-agent' ? ['ArrowLeft','ArrowRight'] : action === 'time-agent' ? ['ArrowUp','ArrowDown'] : [];
    const dir = keys.indexOf(event.key);
    if (dir < 0) return;
    event.preventDefault();
    const buttons = Array.from(s.el.querySelectorAll('[data-act="' + action + '"]'));
    const next = buttons[(buttons.indexOf(event.target) + (dir ? 1 : -1) + buttons.length) % buttons.length];
    next.focus(); next.click();
  });
  restore(globalThis.openai?.widgetState);
  render();
  window.addEventListener('openai:set_globals', event => {
    const globals = event.detail?.globals;
    if (globals && Object.hasOwn(globals,'widgetState')) { restore(globals.widgetState); render(); }
  });
  if (globalThis.Tweak) {
    for (const layout of layouts) {
      const tweak = new globalThis.Tweak({ container:layout.el, onChange:() => render() });
      tweak.addToggle(prefs[layout.kind], 'motion', { label:'跑猫动效' });
    }
  }
})();
