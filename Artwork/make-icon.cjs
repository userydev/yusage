#!/usr/bin/env node
// YUsage 应用图标：生成 SVG 源文件，并用 Chrome 栅格化成 iconset。
//   node Artwork/make-icon.cjs          生成 SVG 和 Artwork/YUsage.iconset/*.png
//   node Artwork/make-icon.cjs --svg    只生成 SVG
// 构图：Grok 式断环 + 斜刃，四个 agent（金色四角星 Gemini、Codex 圆、Claude 方块、Antigravity 环）组成 Y，
// 环、方块、圆三个中心在斜刃所在的 45° 斜线上。打进 app 的是深色版；浅色版留给以后做外观切换。
// 用了 SVG 滤镜和遮罩，sips 渲染不可靠，所以 PNG 由 Chrome（Playwright）出，打包脚本只调 iconutil。
const fs = require('fs'), path = require('path');
const {execFileSync} = require('child_process');
const dir = __dirname;
const f = n => +(+n).toFixed(4);

// Apple 连续圆角（824/1024 底砖，圆角 185.4）
const K = [[-1.52866483,0],[-1.08849323,0],[-0.86840689,0.02123191],[-0.63149399,0.074911],
  [-0.37282392,0.166411],[-0.166411,0.37282392],[-0.074911,0.63149399],[-0.02123191,0.86840689],[0,1.08849323],[0,1.52866483]];
function squircle(x0, y0, x1, y1, r) {
  const maps = [(u, v) => [x1 + u * r, y0 + v * r], (u, v) => [x1 - v * r, y1 + u * r],
                (u, v) => [x0 - u * r, y1 - v * r], (u, v) => [x0 + v * r, y0 - u * r]];
  let d = '';
  maps.forEach((m, i) => {
    const p = K.map(([u, v]) => m(u, v).map(f));
    d += i ? ` L${p[0]}` : `M${p[0]}`;
    for (let j = 1; j < 10; j += 3) d += ` C${p[j]} ${p[j + 1]} ${p[j + 2]}`;
  });
  return d + ' Z';
}
const ringD = (cx, cy, ro, ri) =>
  `M${f(cx + ro)} ${f(cy)} A${ro} ${ro} 0 1 0 ${f(cx - ro)} ${f(cy)} A${ro} ${ro} 0 1 0 ${f(cx + ro)} ${f(cy)} Z ` +
  `M${f(cx + ri)} ${f(cy)} A${ri} ${ri} 0 1 1 ${f(cx - ri)} ${f(cy)} A${ri} ${ri} 0 1 1 ${f(cx + ri)} ${f(cy)} Z`;
// 斜刃：沿左下到右上的细长刀锋，中间最宽、两头尖
function blade(cx, cy, L, W) {
  const u = [Math.SQRT1_2, -Math.SQRT1_2], n = [Math.SQRT1_2, Math.SQRT1_2];
  const P = (s, t) => [cx + u[0] * s + n[0] * t, cy + u[1] * s + n[1] * t], q = p => `${f(p[0])} ${f(p[1])}`;
  return `M${q(P(-L, 0))} C${q(P(-L * .35, W * .66))} ${q(P(L * .35, W * .66))} ${q(P(L, 0))} ` +
         `C${q(P(L * .35, -W * .66))} ${q(P(-L * .35, -W * .66))} ${q(P(-L, 0))} Z`;
}
const STAR = 'M25.5 17.625 C27 20.625 28.375 21.875 31.5 23.25 C28.375 24.625 27 25.875 25.5 28.875 ' +
             'C24 25.875 22.625 24.625 19.5 23.25 C22.625 21.875 24 20.625 25.5 17.625 Z';

const AGENTS = {gemini:['#FFE28C', '#E09A12'], codex:['#A897FF', '#5B44E4'], claude:['#FFA27E', '#E0603C'], anti:['#6BE49A', '#18A657']};
const PAL = {
  dark:  {tile:['#26272C', '#08090B'], glow:'rgba(255,255,255,.05)', rimTop:'rgba(255,255,255,.18)', edge:'#3C3D43',
          mark:['#FFFFFF', '#BFC0C7'], markShadow:.6, agentShadow:.5, colorGlow:.55},
  light: {tile:['#FFFEFB', '#EEE9E0'], glow:'rgba(255,255,255,.5)', rimTop:'rgba(255,255,255,1)', edge:'#D5CEC2',
          mark:['#4C4E56', '#0E0F12'], markShadow:.3, agentShadow:.18, colorGlow:.4},
};
// 64 格。断环中线半径 20、宽 3.1，沿斜刃方向切开 5.4；斜刃半长 25.5、最宽 2.9；Y 缩到 94%。
const G = {ring:{R:20, w:3.1, cut:5.4}, blade:{L:25.5, W:2.9}, emblem:.94};

function icon(pk) {
  const p = PAL[pk], id = pk, tileD = squircle(6.25, 6.25, 57.75, 57.75, 11.59), {R, w, cut} = G.ring;
  const lg = (n, [a, b], x2, y2) => `<linearGradient id="${n}-${id}" x1="0" y1="0" x2="${x2}" y2="${y2}"><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`;
  let s = `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 64 64">\n  <title>YUsage</title>\n  <defs>\n`;
  s += `    ${lg('tile', p.tile, 0, 1)}\n    ${lg('mark', p.mark, 1, 1)}\n`;
  for (const [k, c] of Object.entries(AGENTS)) s += `    ${lg(k, c, .9, 1)}\n`;
  s += `    <linearGradient id="sheen-${id}" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".32"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>\n`;
  s += `    <radialGradient id="glow-${id}" cx=".3" cy=".18" r=".75"><stop stop-color="${p.glow}"/><stop offset="1" stop-color="${p.glow}" stop-opacity="0"/></radialGradient>\n`;
  s += `    <linearGradient id="rim-${id}" x1="0" y1="0" x2="0" y2="1"><stop stop-color="${p.rimTop}"/><stop offset=".12" stop-color="${p.rimTop}" stop-opacity="0"/></linearGradient>\n`;
  s += `    <clipPath id="clip-${id}"><path d="${tileD}"/></clipPath>\n`;
  s += `    <mask id="cut-${id}" maskUnits="userSpaceOnUse" x="0" y="0" width="64" height="64"><rect width="64" height="64" fill="#fff"/>` +
       `<rect x="-8" y="${f(32 - cut / 2)}" width="80" height="${cut}" fill="#000" transform="rotate(-45 32 32)"/></mask>\n`;
  s += `    <filter id="ms-${id}" filterUnits="userSpaceOnUse" x="0" y="0" width="64" height="64">` +
       `<feDropShadow dx="0" dy=".5" stdDeviation=".45" flood-color="#000" flood-opacity="${f(p.markShadow * .6)}"/>` +
       `<feDropShadow dx="0" dy="1.4" stdDeviation="1.3" flood-color="#000" flood-opacity="${f(p.markShadow * .5)}"/></filter>\n`;
  // agent 下面用自身颜色晕开的柔光 + 一层淡接触影
  s += `    <filter id="lift-${id}" filterUnits="userSpaceOnUse" x="0" y="0" width="64" height="64" color-interpolation-filters="sRGB">` +
       `<feGaussianBlur in="SourceGraphic" stdDeviation="1.8" result="b"/><feOffset in="b" dy="2" result="bo"/>` +
       `<feComponentTransfer in="bo" result="glow"><feFuncA type="linear" slope="${p.colorGlow}"/></feComponentTransfer>` +
       `<feDropShadow in="SourceGraphic" dx="0" dy=".35" stdDeviation=".35" flood-color="#000" flood-opacity="${p.agentShadow}" result="c"/>` +
       `<feMerge><feMergeNode in="glow"/><feMergeNode in="c"/></feMerge></filter>\n  </defs>\n`;
  s += `  <path d="${tileD}" fill="url(#tile-${id})"/>\n  <path d="${tileD}" fill="url(#glow-${id})"/>\n`;
  s += `  <path d="${tileD}" fill="none" stroke="url(#rim-${id})" stroke-width="1" clip-path="url(#clip-${id})"/>\n`;
  s += `  <path d="${tileD}" fill="none" stroke="${p.edge}" stroke-width=".2"/>\n`;
  s += `  <g id="grok" fill="url(#mark-${id})" filter="url(#ms-${id})">` +
       `<path mask="url(#cut-${id})" fill-rule="evenodd" d="${ringD(32, 32, R + w / 2, R - w / 2)}"/>` +
       `<path d="${blade(32, 32, G.blade.L, G.blade.W)}"/></g>\n`;
  const shapes = {gemini:`<path transform="translate(-.375 .625)" d="${STAR}"`, codex:`<circle cx="40.75" cy="23.25" r="4.5"`,
                  claude:`<rect x="28" y="28" width="8" height="8" rx="1.1"`, anti:`<path fill-rule="evenodd" d="${ringD(23.25, 40.75, 5, 2.625)}"`};
  const ids = {gemini:'gemini', codex:'codex', claude:'claude', anti:'antigravity'};
  s += `  <g id="agents" filter="url(#lift-${id})"><g transform="translate(32 32) scale(${G.emblem}) translate(-32 -32)">\n`;
  for (const [k, el] of Object.entries(shapes)) s += `    <g id="${ids[k]}">${el} fill="url(#${k}-${id})"/>${el} fill="url(#sheen-${id})"/></g>\n`;
  return s + `  </g></g>\n</svg>\n`;
}

// 16px 专版：平面，断环和斜刃约 1px，四个 agent 为 2×2 像素
function icon16(pk) {
  const p = PAL[pk], c = p.mark[pk === 'dark' ? 0 : 1];
  let s = `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">\n  <title>YUsage</title>\n`;
  s += `  <defs><linearGradient id="t" x1="0" y1="0" x2="0" y2="1"><stop stop-color="${p.tile[0]}"/><stop offset="1" stop-color="${p.tile[1]}"/></linearGradient>` +
       `<mask id="cut" maskUnits="userSpaceOnUse" x="0" y="0" width="16" height="16"><rect width="16" height="16" fill="#fff"/>` +
       `<rect x="-4" y="6.6" width="24" height="2.8" fill="#000" transform="rotate(-45 8 8)"/></mask></defs>\n`;
  s += `  <path d="${squircle(1, 1, 15, 15, 2.9)}" fill="url(#t)" stroke="${p.edge}" stroke-width=".5"/>\n`;
  s += `  <path mask="url(#cut)" fill="${c}" fill-rule="evenodd" d="${ringD(8, 8, 5.6, 4.5)}"/>\n`;
  s += `  <path fill="${c}" d="${blade(8, 8, 6.6, 1.3)}"/>\n`;
  const px = (id, x, y, col) => `  <rect id="${id}" x="${x}" y="${y}" width="2" height="2" fill="${col}"/>\n`;
  s += px('gemini', 5, 5, AGENTS.gemini[1]) + px('codex', 9, 5, AGENTS.codex[1]) + px('claude', 7, 7, AGENTS.claude[1]) + px('antigravity', 5, 9, AGENTS.anti[1]);
  return s + '</svg>\n';
}

const sources = {
  'YUsage.svg': icon('dark'), 'YUsage-light.svg': icon('light'),
  'YUsage-16.svg': icon16('dark'), 'YUsage-16-light.svg': icon16('light'),
};
for (const [name, svg] of Object.entries(sources)) fs.writeFileSync(path.join(dir, name), svg);
if (process.argv.includes('--svg')) process.exit(0);

// iconset：16@1x 用 16px 专版，其余用主稿
const slots = [['icon_16x16.png', 'YUsage-16.svg', 16], ['icon_16x16@2x.png', 'YUsage.svg', 32],
  ['icon_32x32.png', 'YUsage.svg', 32], ['icon_32x32@2x.png', 'YUsage.svg', 64],
  ['icon_128x128.png', 'YUsage.svg', 128], ['icon_128x128@2x.png', 'YUsage.svg', 256],
  ['icon_256x256.png', 'YUsage.svg', 256], ['icon_256x256@2x.png', 'YUsage.svg', 512],
  ['icon_512x512.png', 'YUsage.svg', 512], ['icon_512x512@2x.png', 'YUsage.svg', 1024]];

function loadPlaywright() {
  for (const c of [process.env.PLAYWRIGHT_MODULE, 'playwright', 'playwright-core'].filter(Boolean)) { try { return require(c); } catch {} }
  console.error('make-icon: 找不到 playwright，设 PLAYWRIGHT_MODULE 指向它'); process.exit(2);
}
function launchOptions() {  // macOS 沙箱里用 chrome-headless-shell 加单进程模式
  const root = path.join(process.env.HOME || '', 'Library/Caches/ms-playwright');
  const shells = fs.existsSync(root) ? fs.readdirSync(root).filter(d => d.startsWith('chromium_headless_shell-')).sort().reverse() : [];
  for (const d of shells) {
    const exe = path.join(root, d, 'chrome-headless-shell-mac-arm64/chrome-headless-shell');
    if (fs.existsSync(exe)) return {executablePath: exe, args: ['--single-process', '--no-zygote']};
  }
  return {};
}

(async () => {
  const pw = loadPlaywright(), out = path.join(dir, 'YUsage.iconset');
  const tmpRoot = fs.mkdtempSync(path.join(dir, '.make-icon-'));
  const tmpIconset = path.join(tmpRoot, 'YUsage.iconset');
  const tmpIcns = path.join(tmpRoot, 'YUsage.icns');
  let browser = null, backupDir = null, backup = null, published = false, exiting = false;

  const cleanupStaging = () => {
    fs.rmSync(tmpRoot, {recursive: true, force: true});
  };
  const cleanupBackupIfDone = () => {
    if (backupDir && fs.existsSync(backupDir)) {
      fs.rmSync(backupDir, {recursive: true, force: true});
    }
    backup = null;
    backupDir = null;
  };
  const restoreBackupOnInterrupt = () => {
    if (!backup || !fs.existsSync(backup)) {
      cleanupBackupIfDone();
      return;
    }
    if (published) {
      cleanupBackupIfDone();
      return;
    }
    if (!fs.existsSync(out)) {
      try {
        fs.renameSync(backup, out);
        cleanupBackupIfDone();
        return;
      } catch {}
    }
    console.error(`make-icon: 保留旧图标备份于 ${backup}`);
  };
  const onSignal = sig => {
    if (exiting) return;
    exiting = true;
    try {
      const proc = browser && typeof browser.process === 'function' ? browser.process() : null;
      if (proc) proc.kill();
    } catch {}
    cleanupStaging();
    restoreBackupOnInterrupt();
    process.exit(sig === 'SIGINT' ? 130 : sig === 'SIGTERM' ? 143 : 1);
  };

  process.on('SIGINT', onSignal);
  process.on('SIGTERM', onSignal);

  try {
    fs.mkdirSync(tmpIconset);
    browser = await pw.chromium.launch(launchOptions());
    try {
      const page = await browser.newPage();
      for (const [file, src, size] of slots) {
        const data = 'data:image/svg+xml;base64,' + Buffer.from(sources[src]).toString('base64');
        const png = await page.evaluate(async ([data, size]) => {
          const img = new Image(); img.src = data; await img.decode();
          const c = document.createElement('canvas'); c.width = c.height = size;
          c.getContext('2d').drawImage(img, 0, 0, size, size);
          return c.toDataURL('image/png').split(',')[1];
        }, [data, size]);
        fs.writeFileSync(path.join(tmpIconset, file), Buffer.from(png, 'base64'));
      }
    } finally {
      await browser.close();
      browser = null;
    }
    execFileSync('/usr/bin/iconutil', ['--convert', 'icns', '--output', tmpIcns, tmpIconset], {stdio: 'inherit'});
    if (fs.existsSync(out)) {
      backupDir = fs.mkdtempSync(path.join(dir, '.YUsage.iconset.backup-'));
      backup = path.join(backupDir, 'YUsage.iconset');
      fs.renameSync(out, backup);
    }
    try {
      fs.renameSync(tmpIconset, out);
      published = true;
    } catch (err) {
      if (backup && fs.existsSync(backup) && !fs.existsSync(out)) {
        try {
          fs.renameSync(backup, out);
          cleanupBackupIfDone();
        } catch (rollbackErr) {
          console.error(`make-icon: 回滚失败，备份保留于 ${backup}`);
          throw new Error(`${err.message}; rollback failed: ${rollbackErr.message}`);
        }
      }
      throw err;
    }
    cleanupBackupIfDone();
  } finally {
    process.off('SIGINT', onSignal);
    process.off('SIGTERM', onSignal);
    cleanupStaging();
    if (backupDir && fs.existsSync(backupDir) && (!backup || !fs.existsSync(backup))) {
      fs.rmSync(backupDir, {recursive: true, force: true});
    }
  }
  console.log(`make-icon: ${slots.length} 张 PNG → ${path.relative(process.cwd(), out)}`);
})().catch(err => {
  console.error(err && err.stack ? err.stack : err);
  process.exit(1);
});
