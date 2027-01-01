// Real Google Chrome of the student with the extension of the kit, on the student's screen. Orders come over http://127.0.0.1:9333.
// The extension is loaded and paired like in the guide: "Load unpacked", then the pairing code on its options page.
const http = require('http'), fs = require('fs'), puppeteer = require('puppeteer-core'), sleep = (s) => new Promise((r) => setTimeout(r, s * 1000));
// On Windows the test names the three places.
const kit = process.env.KIOSK_EXTENSION || '/opt/workshop-kiosk/edge-extension', code = fs.readFileSync(process.env.KIOSK_CODE || '/etc/workshop-kiosk/LabControlStudentAgent/pairing-code.txt', 'utf8').trim();
(async () => {
  const b = await puppeteer.launch({executablePath: process.env.KIOSK_BROWSER || '/opt/google/chrome/chrome', headless: false, pipe: true, enableExtensions: true, defaultViewport: null, userDataDir: process.argv[2], args: ['--no-first-run', '--password-store=basic']});
  const id = await b.installExtension(kit); await sleep(2);
  const o = await b.newPage(); await o.goto(`chrome-extension://${id}/options.html`); await o.type('[name=token]', code); await o.click('button'); await sleep(2);
  const paired = await o.evaluate(() => document.querySelector('[role=status]').textContent), page = await b.newPage(), manage = await b.newPage(); await manage.goto('chrome://extensions');
  const set = (on) => manage.evaluate((x, y) => chrome.management.setEnabled(x, y).then(() => chrome.developerPrivate.getExtensionInfo(x)).then((i) => i.state), id, on);
  const orders = {
    paired: async () => paired, version: () => b.version(),
    go: async (u) => { await page.bringToFront(); return page.goto(u, {timeout: 20000}).then(() => 'opened', (e) => e.message.split('\n')[0]); },
    off: () => set(false), on: () => set(true),
    private: async (u) => { const t = await b.newPage(); await t.goto(`chrome-extension://${id}/options.html`); const r = await t.evaluate((x) => chrome.windows.create({incognito: true, url: x}).then(() => 'opened', (e) => e.message), u); await t.close(); return r; },
    policy: async () => { const t = await b.newPage(); await t.goto('chrome://policy'); await sleep(1); const r = await t.evaluate(() => { const all = (n) => [n, ...[...n.querySelectorAll('*')].flatMap((e) => e.shadowRoot ? all(e.shadowRoot) : [])]; return all(document).map((n) => n.textContent).join(' '); }); await t.close(); return ['IncognitoModeAvailability', 'BrowserGuestModeEnabled', 'BrowserAddPersonEnabled'].filter((n) => r.includes(n)).join(' '); },
  };
  http.createServer(async (q, s) => { const u = new URL(q.url, 'http://x'); try { s.end(String(await orders[u.pathname.slice(1)](u.searchParams.get('u')) ?? 'ok')); } catch (e) { s.statusCode = 500; s.end(e.message); } }).listen(9333, '127.0.0.1');
  b.on('disconnected', () => process.exit(0));
})().catch((e) => { console.log('FAIL | the browser starts | ' + e.message.split('\n')[0]); process.exit(1); });
