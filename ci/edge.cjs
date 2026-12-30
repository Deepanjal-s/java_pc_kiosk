// The browser extension in real Edge, with a stand-in for the kiosk. Usage: node edge.cjs <browser.exe> <extension folder>
const http = require('http'), fs = require('fs'), os = require('os'), path = require('path');
const puppeteer = require('puppeteer-core');
const [exe, extension] = process.argv.slice(2), S = 'S3cretValue99', A = 'http://a.test', sleep = (s) => new Promise((r) => setTimeout(r, s * 1000));
let failed = 0; const ok = (what, good, detail) => { if (!good) failed++; console.log(`${good ? 'PASS' : 'FAIL'} | ${what}${good ? '' : ' | ' + JSON.stringify(detail)}`); };
const events = [], raw = [];
http.createServer((q, s) => { let b = ''; q.on('data', (d) => { b += d; }); q.on('end', () => {
  if (q.url.endsWith('policy')) return s.end(JSON.stringify({leaseMs: 100000, session: 's', rules: [{domain: 'blocked.test', blocked: true}]}));
  raw.push(b); events.push(JSON.parse(b)); s.statusCode = 204; s.end(); }); }).listen(48731, '127.0.0.1');
http.createServer((q, s) => { const u = new URL(q.url, 'http://x');
  if (u.pathname === '/redirect') { s.statusCode = 302; s.setHeader('location', '/landed?token=' + S); return s.end(); }
  s.setHeader('content-type', 'text/html'); s.end(`<title>Page ${u.pathname}</title>ok`); }).listen(8099, '127.0.0.1');
(async () => {
  const b = await puppeteer.launch({executablePath: exe, headless: false, pipe: true, enableExtensions: true, userDataDir: fs.mkdtempSync(path.join(os.tmpdir(), 'edge-')),
    args: ['--no-first-run', '--host-resolver-rules=MAP *.test 127.0.0.1:8099', ...(process.env.EXTRA ? [process.env.EXTRA] : [])]});
  console.log('browser', await b.version());
  const id = await b.installExtension(path.resolve(extension)); await sleep(2);
  const o = await b.newPage(); await o.goto(`chrome-extension://${id}/options.html`); await o.type('[name=token]', 't'.repeat(40)); await o.click('button'); await sleep(2);
  const p = await b.newPage();
  const step = async (f, w = 2.5) => { events.length = 0; await f().catch(() => {}); await sleep(w); return events.filter((e) => e.domain).map((e) => ({...e, title: e.title ?? events.find((t) => t.visit === e.visit && !t.domain)?.title})); };
  const one = (what, v, url, title, action = 'OPENED') => ok(what, v.length === 1 && v[0].url === url && v[0].action === action && (!title || v[0].title === title), v);
  one('normal page with title', await step(() => p.goto(A + '/normal?page=2')), A + '/normal?page=2', 'Page /normal');
  one('search words stay', await step(() => p.goto(A + '/search?q=how+do+plants+grow')), A + '/search?q=how+do+plants+grow');
  one('redirect: only the last page', await step(() => p.goto(A + '/redirect')), A + '/landed?token=removed', 'Page /landed');
  one('token removed', await step(() => p.goto(A + '/x?a=1&token=' + S)), A + '/x?a=1&token=removed');
  one('page change without reload', await step(() => p.evaluate(() => { history.pushState(0, '', '/watch?v=1'); document.title = 'Video 1'; })), A + '/watch?v=1', 'Video 1');
  one('blocked page', await step(() => p.goto('http://blocked.test/video?key=' + S)), 'http://blocked.test/video?key=removed', null, 'BLOCKED');
  await o.goto('chrome://extensions');
  await o.evaluate(() => new Promise((r) => chrome.developerPrivate.updateProfileConfiguration({inDeveloperMode: true}, r)));
  await o.evaluate((x) => new Promise((r) => chrome.developerPrivate.updateExtensionConfiguration({extensionId: x, incognitoAccess: true}, r)), id);
  const h = await b.newPage(); for (let i = 0; i < 20; i++) { try { await h.goto(`chrome-extension://${id}/options.html`); break; } catch { await sleep(0.5); } } await sleep(3);
  one('InPrivate window, extension allowed there', await step(() => h.evaluate((u) => chrome.windows.create({incognito: true, url: u}).then(() => 0), A + '/private?session=' + S), 4), A + '/private?session=removed', 'Page /private');
  ok(`the secret was never sent (${raw.length} messages)`, !raw.some((r) => r.includes(S)));
  await b.close(); process.exit(failed);
})().catch((e) => { console.log('FAIL | script | ' + e.message.split('\n')[0]); process.exit(1); });
