const $ = s => document.querySelector(s), view = $('#view'), screen = $('#screen')
const key = location.hash.slice(1) || location.pathname.split('/')[1]  // phones get it in the path
let L = {}, S = { tvs: [], scanning: true }, tv = null, page = 'home', step = 0, pass = '', pasting = false, drawn = '', failed = null, gone = false, quit = false, lost = 0, turn = 0
const h = s => String(s ?? '').replace(/[&<>"']/g, c => `&#${c.charCodeAt()};`)
// this device as that tv sees it
const me = () => tv?.me || L.ip
const t = (k, a = {}) => (L.t?.[k] ?? k).replace(/\{(\w+)\}/g, (_, x) => a[x] ?? '')

async function api(name, body = {}) {
  // a phone that slept leaves a request hanging: nobody answers it any more
  const stop = new AbortController(), timer = setTimeout(() => stop.abort(), name === 'state' ? 6000 : 30000)
  try {
    const r = await fetch('/api/' + name, { method: 'POST', headers: { 'X-Key': key }, body: JSON.stringify(body), signal: stop.signal })
    return await r.json()
  } finally { clearTimeout(timer) }
}

// ---- the drawn tv ----
const cat = (mood, extra = '') => `<div class="cat"><svg viewBox="150 60 724 800">
<g stroke="#fff4fa" fill="none" stroke-width="9">${mood === 'search' ? '<circle class="wave" cx="372" cy="178" r="60"/><circle class="wave b" cx="652" cy="178" r="60"/>' : ''}</g>
<g stroke="#fff4fa" stroke-width="22" stroke-linecap="round"><path d="M512 400L372 178M512 400L652 178"/></g><g fill="#fff4fa"><circle cx="372" cy="178" r="36"/><circle cx="652" cy="178" r="36"/></g><g fill="#ff7dba"><circle cx="372" cy="178" r="16"/><circle cx="652" cy="178" r="16"/></g>
<g transform="translate(0,22)" fill="#8e1550" opacity=".28"><path d="M300 520 292 330 438 440ZM724 520 732 330 586 440Z" stroke="#8e1550" stroke-width="40" stroke-linejoin="round"/><rect x="252" y="410" width="520" height="400" rx="200"/></g>
<g fill="#fff"><path d="M300 520 292 330 438 440ZM724 520 732 330 586 440Z" stroke="#fff" stroke-width="40" stroke-linejoin="round"/><rect x="252" y="410" width="520" height="400" rx="200"/></g>
<path d="M318 470 314 372 392 432ZM706 470 710 372 632 432Z" fill="#ffb3d6" stroke="#ffb3d6" stroke-width="14" stroke-linejoin="round"/>
<g fill="#ff9ccb" opacity=".8"><ellipse cx="368" cy="690" rx="34" ry="20"/><ellipse cx="656" cy="690" rx="34" ry="20"/></g>
${mood === 'happy' ? '<path d="M382 612q38-52 76 0M566 612q38-52 76 0" fill="none" stroke="#3b1230" stroke-width="18" stroke-linecap="round"/>'
    : mood === 'sad' ? '<g fill="#3b1230"><ellipse cx="420" cy="610" rx="30" ry="36"/><ellipse cx="604" cy="610" rx="30" ry="36"/></g><path d="M376 548l70-18M648 548l-70-18" stroke="#3b1230" stroke-width="11" stroke-linecap="round"/>'
    : '<g class="lids"><g fill="#3b1230"><ellipse cx="420" cy="600" rx="36" ry="48"/><ellipse cx="604" cy="600" rx="36" ry="48"/></g><g fill="#fff"><circle cx="432" cy="582" r="12"/><circle cx="616" cy="582" r="12"/></g></g>'}
<path d="M486 664q26-10 52 0-12 26-26 32-14-6-26-32Z" fill="#ff6fae"/><path d="M292 650l92 14M296 702l90-8M732 650l-92 14M728 702l-90-8" stroke="#e9a3c6" stroke-width="9" stroke-linecap="round"/>
${mood === 'happy' ? '<path d="M462 702q50 14 100 0-6 70-50 74-44-4-50-74Z" fill="#3b1230"/>' : mood === 'sad' ? '<path d="M476 738q36-26 72 0" fill="none" stroke="#3b1230" stroke-width="11" stroke-linecap="round"/>' : '<path d="M512 696q-12 28-42 24M512 696q12 28 42 24" fill="none" stroke="#3b1230" stroke-width="11" stroke-linecap="round"/>'}
</svg>${extra}</div>`
const bar = p => p == null ? '<div class="bar wait"><i></i></div>' : `<div class="bar"><i style="width:${Math.round(p * 100)}%"></i></div>`
const tabs = '<div class="tabs"><b></b><b class="dots"><i></i><i></i><i></i><i></i></b></div>'
const apps = (names, lit, cls = '') => `<div class="ui ${cls}">${tabs}<div class="apps">${names.map((n, i) => `<i${i === lit ? ' class="lit"' : ''}>${n}</i>`).join('')}</div></div>`
const power = '<div class="off"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.6" stroke-linecap="round"><path d="M12 3v8M6.6 6.6a8 8 0 1 0 10.8 0"/></svg></div>'
const devmode = on => `<div class="ui lgui"><div class="box"><h4>Developer Mode</h4><div class="row">Dev Mode Status<div class="switch ${on ? 'on' : 'flip'}"></div></div><div class="row">Key Server<div class="switch ${on ? 'flip' : ''}"></div></div>${on ? '<div class="row">Passphrase<span class="code lit">A1b2C3</span></div>' : ''}</div></div>`
const scenes = {
  samsung: [
    () => apps(['Apps', '', '', '', ''], 0),
    () => `<div class="ui"><div class="gear"><b>App Settings</b><span></span><span></span><span></span></div><div class="keys">${[1, 2, 3, 4, 5, 6, 7, 8, 9].map(n => `<span${n < 6 ? ` class="press" style="--n:${n - 1}"` : ''}>${n}</span>`).join('')}</div></div>`,
    () => `<div class="ui"><div class="box"><h4>Developer mode</h4><div class="row">Developer mode<div class="seg"><span class="on">On</span><span>Off</span></div></div><div class="row">Host PC IP<span class="ipbox">${h(me() || '192.168.1.10')}</span></div></div></div>`,
    () => power],
  lg: [
    () => apps(['Developer<br>Mode', '', '', '', ''], 0, 'lgui'),
    () => '<div class="ui lgui"><div class="box"><h4>Developer Mode</h4><div class="row">Email<span class="ipbox">you@mail.com</span></div><div class="row">Password<span class="ipbox">••••••••</span></div></div></div>',
    () => devmode(false),
    () => devmode(true)]
}
function draw(html) {
  if (html === drawn) return
  // same picture, only the bar moved
  const a = html.replace(/width:\d+%/, ''), b = drawn.replace(/width:\d+%/, '')
  if (a === b && screen.querySelector('.bar i')) screen.querySelector('.bar i').style.width = html.match(/width:(\d+%)/)?.[1]
  else screen.innerHTML = html
  drawn = html
}

// ---- pages ----
let shown = ''
function put(html, focus) {
  if (html === shown) return
  const fresh = html.replace(/<em>.*?<\/em>/g, '') !== shown.replace(/<em>.*?<\/em>/g, '')
  if (!fresh) { const e = view.querySelector('em'), m = html.match(/<em>(.*?)<\/em>/); if (e && m) e.textContent = m[1]; shown = html; return }
  shown = html
  view.innerHTML = html
  fit()
  const f = focus && view.querySelector(focus)
  if (f) f.focus()
}
// on a phone every title stays on one row: a long one gets smaller
function fit() {
  const e = view.querySelector('h1')
  if (!e) return
  e.style.cssText = 'white-space:nowrap'
  for (let n = parseFloat(getComputedStyle(e).fontSize); e.scrollWidth > e.clientWidth && n > 13; n -= .5) e.style.fontSize = n + 'px'
}
addEventListener('resize', fit)
document.fonts?.ready.then(fit)
const btn = (act, label, cls = 'go', data = '') => `<button type="button" class="${cls}" data-act="${act}" ${data}>${h(label)}</button>`
const ICON = {
  ok: '<svg viewBox="0 0 22 22" fill="none" stroke="#9ff0c0" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 11.5 9.5 16 17.5 7"/></svg>',
  now: '<svg class="spin" viewBox="0 0 22 22" fill="none" stroke="#f0559f" stroke-width="2.6" stroke-linecap="round"><path d="M11 3a8 8 0 1 1-8 8"/></svg>',
  wait: '<svg viewBox="0 0 22 22"><circle cx="11" cy="11" r="3" fill="#ffffff38"/></svg>'
}
const STEPS = { samsung: ['connect', 'download', 'sign', 'copy', 'install', 'open'], lg: ['connect', 'download', 'copy', 'install', 'open'] }
const pages = {
  home() {
    draw(cat(S.scanning ? 'search' : S.tvs.length ? 'happy' : 'calm'))
    const list = S.tvs.map((x, i) => `<button type="button" class="item" data-act="pick" data-i="${i}"><i class="make">${x.brand === 'lg' ? 'LG' : 'Samsung'}</i><span><b>${h(x.name)}</b><small>${h(t(x.dev ? 'dev_on' : 'dev_off'))} · ${h(x.ip)}</small></span><i class="chev">›</i></button>`).join('')
    put(`<h1>${h(S.tvs.length ? t('pick') : t('hello'))}</h1>${S.tvs.length ? '' : `<p>${h(t('tagline'))}</p>`}
      ${list ? `<div class="list">${list}</div>` : ''}${S.scanning ? `<div class="search"><i></i>${h(t('searching'))}…</div>` : S.tvs.length ? '' : `<p>${h(t('none'))}</p><p>${h(t('none_prep'))}</p><div class="acts">${btn('ready', 'Samsung', 'go', 'data-b="samsung"')}${btn('ready', 'LG', 'go', 'data-b="lg"')}</div>`}${L.phone === 'ios' && !S.tvs.length ? `<p class="note">${h(t('ios_net'))}</p>` : ''}
      <div class="acts">${S.scanning ? '' : btn('scan', t('again'), 'plain')}${btn('ip', t('by_ip'), 'plain')}</div>`)
  },
  ip() {
    draw(cat('calm'))
    put(`<h1>${h(t('by_ip'))}</h1>${failed ? `<p role="alert"><b>${h(failed.title)}.</b> ${h(failed.todo)}</p>` : ''}<form data-form="ip"><label for="ip">${h(t('ip'))}</label><input id="ip" inputmode="decimal" autocomplete="off" placeholder="192.168.1.20" value="${h(pass)}"></form>
      ${failed?.key === 'tv_silent' ? '' : `<p class="note">${h(L.find.samsung)}<br>${h(L.find.lg)}</p>`}
      ${failed?.key === 'tv_silent' ? `<p>${h(t('which'))}</p><div class="acts">${btn('brand', 'Samsung', 'go', 'data-b="samsung"')}${btn('brand', 'LG', 'go', 'data-b="lg"')}${btn('home', t('back'), 'plain')}</div>` : `<div class="acts">${btn('ipgo', t('next'))}${btn('home', t('back'), 'plain')}</div>`}`, '#ip')
  },
  device() {
    draw(cat('happy'))
    put(`<h1>${h(tv.name)}</h1><p>${h([tv.model, tv.ip].filter(Boolean).join(' · '))}</p><div class="acts">${btn('install', t('install'))}</div>
      <div class="acts more">${tv.brand === 'lg' ? btn('renew', t('renew'), 'plain') : ''}${btn('prep', t('prep'), 'plain')}${btn('remove', t('remove'), 'plain')}${btn('home', t('back'), 'plain')}</div>`)
  },
  prep() {
    const g = L.guide[tv.brand], a = g[step][0], b = g[step][1].replace('{ip}', me() || '?')
    draw(scenes[tv.brand][step]())
    const showIp = tv.brand === 'samsung' && step === 2
    put(`<div class="bars">${g.map((_, i) => `<i${i <= step ? ' class="on"' : ''}></i>`).join('')}</div><h1>${h(a)}</h1><p>${h(b)}</p>${showIp ? `<div><span class="ip">${h(me())}</span></div>` : ''}${tv.brand === 'lg' && step === 1 ? `<p>${btn('lgsite', 'webostv.developer.lge.com', 'plain')}</p>` : ''}
      <div class="acts">${btn('next', step === g.length - 1 ? t('prep_done') : t('next'))}${btn('prev', t('back'), 'plain')}</div>`)
  },
  pass() {
    draw(devmode(true))
    put(`<h1>${h(t('pass_title'))}</h1><p>${h(failed?.key === 'lg_passphrase' ? failed.title + '. ' + failed.todo : t('pass_help'))}</p><form data-form="pass"><input class="pass" id="pass" maxlength="6" autocomplete="off" autocapitalize="off" spellcheck="false" aria-label="${h(t('pass'))}"></form><div class="acts">${btn('passgo', t('next'))}${btn('device', t('back'), 'plain')}</div>`, '#pass')
  },
  signin() {
    draw(cat(pasting ? 'search' : 'calm'))
    const ios = L.phone === 'ios'
    put(pasting ? `<h1>${h(t('signin'))}</h1>${ios ? '' : `<div class="search"><i></i>${h(t('signin_wait'))}…</div>`}${failed ? `<p role="alert"><b>${h(failed.title)}.</b> ${h(failed.todo)}</p>` : ''}
      <p>${h(t(ios ? 'signin_copy' : 'signin_paste'))}</p><form data-form="token"><textarea id="token" aria-label="${h(t('paste'))}" placeholder="${h(t('paste'))}"></textarea></form><div class="acts">${btn('tokengo', t('next'))}${btn('signin2', t('signin_other'), 'plain')}${btn('device', t('back'), 'plain')}</div>`
      : `<h1>${h(t('signin'))}</h1><p>${h(t('signin_why'))}</p><div class="acts">${btn('signin', t('signin'))}${btn('device', t('back'), 'plain')}</div>`)
  },
  run() {
    const j = S.job, all = j.what === 'install' ? STEPS[j.brand] : ['connect'], at = all.indexOf(j.step)
    draw(cat('calm', bar(j.progress)))
    put(`<h1>${h(j.what === 'install' ? t('s_' + j.step) : t(j.what))}</h1><ol class="run">${all.map((x, i) => `<li class="${i < at ? 'ok' : i === at ? 'now' : ''}">${ICON[i < at ? 'ok' : i === at ? 'now' : 'wait']}${h(t('s_' + x))}${i === at ? `<em>${j.progress == null ? '' : Math.round(j.progress * 100) + '%'}</em>` : ''}</li>`).join('')}</ol>`)
  },
  done() {
    const j = S.job, r = j.result
    draw(cat('happy'))
    const [a, b, c] = j.what === 'install' ? [t('done', r), t('done_sub'), j.brand === 'samsung' ? t('done_sam') : r.hours ? t('done_hours', r) : t('done_lg')] : j.what === 'remove' ? [t('removed'), '', ''] : [t('renewed'), r.hours ? t('renewed_hours', r) : '', '']
    put(`<h1>${h(a)}</h1>${b ? `<p>${h(b)}</p>` : ''}${c ? `<p>${h(c)}</p>` : ''}<div class="acts">${btn('home', t('finish'))}</div>`)
  },
  error() {
    const e = S.job.error, prep = ['sam_dev_off', 'sam_dev_ip', 'sam_closed', 'sam_restart', 'lg_dev_off', 'lg_closed', 'lg_keyserver'].includes(e.key)
    draw(e.key === 'sam_restart' ? power : e.key === 'lg_keyserver' ? devmode(true) : e.key === 'sam_dev_ip' ? scenes.samsung[2]() : cat('sad'))
    put(`<h1>${h(e.title)}</h1><p>${h(e.todo)}</p>${e.why ? `<details><summary>${h(t('details'))}</summary><code>${h(e.why)}</code></details>` : ''}
      <div class="acts">${e.key === 'sam_other_author' ? btn('replace', t('replace')) : btn('retry', t('retry'))}${prep ? btn('prep', t('prep'), 'plain') : ''}${e.key === 'crash' ? btn('issues', 'GitHub', 'plain') : ''}${btn('device', t('back'), 'plain')}</div>`)
  }
}
function render() {
  if (gone) return
  document.body.classList.toggle('phone', !!L.phone)
  $('#quit').hidden = !L.phone
  $('#quit').textContent = t('quit')
  $('#brand').textContent = L.phone ? t('title') : `${t('title')} ${L.version}`
  $('#lang').textContent = t('lang')
  $('#foot').textContent = t('preview')
  document.documentElement.lang = L.lang
  document.title = t('title')
  const j = S.job
  if (j && (tv?.ip !== j.ip)) tv = S.tvs.find(x => x.ip === j.ip) || { ip: j.ip, brand: j.brand, name: j.brand === 'lg' ? 'LG TV' : 'Samsung TV', dev: true }
  if (j && page === 'job') {
    if (j.state === 'running') return pages.run()
    if (j.state === 'done') return pages.done()
    const k = j.error.key
    if (k === 'need_passphrase' || k === 'lg_passphrase') { failed = j.error; return pages.pass() }
    if (k === 'need_signin' || k === 'sam_expired') return pages.signin()
    return pages.error()
  }
  pages[page === 'job' ? 'home' : page]()
}
async function run(what, more = {}) {
  failed = null; pasting = false
  await api('start', { ip: tv.ip, brand: tv.brand, what, ...more })
  S = await api('state'); page = 'job'; render()
}
async function look(brand) {
  const r = await api('look', { ip: pass, brand })
  if (r.error) { failed = r.error; return render() }
  failed = null; tv = r.tv; go(tv.dev ? 'device' : 'prep')
}
function go(p) { page = p; step = 0; failed = null; pasting = false; render() }
const acts = {
  scan: async () => { await api('scan'); S = await api('state'); render() },
  home: async () => { await api('clear'); S = await api('state'); tv = null; pass = ''; go('home') },
  pick: e => { tv = S.tvs[e.dataset.i]; go(tv.dev ? 'device' : 'prep') },
  ip: () => { pass = ''; go('ip') },
  ipgo: () => { pass = $('#ip').value.trim(); look() },
  brand: e => { pass = $('#ip').value.trim(); look(e.dataset.b) },
  device: async () => { await api('clear'); S = await api('state'); go('device') },
  prep: async () => { await api('clear'); S = await api('state'); go('prep') },
  // no tv found yet: its steps, then a new search
  ready: e => { tv = { brand: e.dataset.b, ip: '', name: '' }; go('prep') },
  next: async () => {
    if (++step < L.guide[tv.brand].length) return render()
    step = 0
    if (tv.ip) return run('install')
    await acts.home(); acts.scan()
  },
  prev: () => { if (step) { step--; render() } else acts.home() },
  install: () => run('install'), remove: () => run('remove'), renew: () => run('renew'),
  retry: () => run(S.job.what), replace: () => run('install', { replace: true }),
  passgo: () => { const v = $('#pass').value.trim(); if (v) run(S.job?.what || 'install', { passphrase: v }) },
  // the paste box first: on a phone the other page comes up at once and this one may not hear the answer
  signin: () => { pasting = true; failed = null; render(); return api('signin').catch(() => 0) },
  signin2: () => api('signin', { paste: true }).catch(() => 0),
  tokengo: async () => { const r = await api('token', { text: $('#token').value }); failed = r.error || null; if (failed) return render(); pasting = false; S = await api('state'); render() },
  lgsite: () => api('open', { url: 'https://webostv.developer.lge.com' }),
  issues: () => api('open', { url: 'https://github.com/dzeliks/noonix-tv/issues' })
}
view.addEventListener('click', e => { const b = e.target.closest('[data-act]'); if (b) acts[b.dataset.act](b) })
view.addEventListener('submit', e => { e.preventDefault(); acts[e.target.dataset.form + 'go']() })
view.addEventListener('keydown', e => { if (e.key === 'Enter' && e.target.id === 'token') { e.preventDefault(); acts.tokengo() } })
$('#lang').addEventListener('click', async () => { L = await api('lang', { lang: L.lang === 'sr' ? 'en' : 'sr' }); shown = ''; drawn = ''; render() })
$('#quit').addEventListener('click', async () => { gone = quit = true; await api('quit').catch(() => 0); bye('page_bye', 'page_bye_sub') })
function bye(a, b) { draw(power); shown = ''; view.innerHTML = `<h1>${h(t(a))}</h1><p>${h(t(b))}</p>`; fit(); $('#quit').hidden = $('#lang').hidden = true }
addEventListener('pagehide', () => navigator.sendBeacon('/api/bye', key))
async function loop(my = ++turn) {
  try {
    const n = await api('state'), ran = S.job?.state
    if (my !== turn) return
    lost = 0
    S = n
    if (pasting && S.job && S.job.state === 'running') pasting = false
    if (ran === 'running' && S.job?.state !== 'running' && page !== 'job') page = 'job'
    render()
  } catch {
    if (gone || my !== turn) return
    // a phone wakes the installer a moment after the page
    if (L.phone && ++lost < (pasting ? 40 : 12)) return setTimeout(loop, 1000, my)
    gone = true
    return bye('page_bye', L.phone ? 'page_bye_sub' : 'page_lost')
  }
  if (gone) return
  setTimeout(loop, S.job?.state === 'running' || pasting || S.scanning ? 350 : 1200, my)
}
// back from the other app: asked again from here, also after it gave up
function back() {
  if (document.hidden || !L.phone || quit) return
  lost = 0
  if (gone) { gone = false; shown = ''; drawn = ''; $('#lang').hidden = false }
  loop()
}
document.addEventListener('visibilitychange', back)
addEventListener('pageshow', e => { if (e.persisted) back() })
; (async () => {
  L = await api('texts')
  S = await api('state')
  // the page was loaded again halfway (a phone short of memory does that): on with what was going on
  if (S.job) { page = 'job'; pasting = S.pasting } else { await api('scan'); S = await api('state') }
  render(); loop()
})()
