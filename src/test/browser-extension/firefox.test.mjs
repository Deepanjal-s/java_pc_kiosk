import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {join, resolve} from 'node:path';
import {after, before, test} from 'node:test';

// Runs a real Firefox ESR, without a window and with a new profile:
//   FIREFOX_ESR=/folder/of/unpacked/firefox node --test src/test/browser-extension/firefox.test.mjs
// The policies go into the "distribution" folder there. No page leaves this computer: all sites are made up.
const folder = process.env.FIREFOX_ESR;
const skip = folder ? false : 'FIREFOX_ESR is not set';
const root = resolve(import.meta.dirname, '../../..');
const token = 'T'.repeat(40);
const events = [];
const refused = [];
let work;
let policies;
let sites;
let kiosk;
let browser;

const listen = (server, port) => new Promise((done, fail) => { server.once('error', fail).listen(port, '127.0.0.1', done); });

async function until(what, find, seconds = 20) {
  for (const end = Date.now() + seconds * 1000; Date.now() < end;) {
    const found = await find();
    if (found) return found;
    await new Promise((done) => { setTimeout(done, 100); });
  }
  assert.fail(`${what} did not happen. Events: ${JSON.stringify(events)}`);
}

// Firefox with a first page, and a connection to steer it.
async function start(address) {
  const child = spawn(join(folder, 'firefox'), ['--headless', '--no-remote', '--profile', join(work, 'profile'),
    '--remote-debugging-port', '0', '--remote-allow-system-access', address], {env: {...process.env, HOME: work, MOZ_CRASHREPORTER_DISABLE: '1'}});
  const ended = new Promise((done) => { child.once('exit', done); });
  let text = '';
  child.stderr.on('data', (part) => { text += part; });
  child.stdout.resume();
  const at = await until('The start of Firefox', () => /listening on (ws:\S+)/.exec(text)?.[1], 30);
  const socket = new WebSocket(at + '/session');
  await new Promise((done, fail) => { socket.onopen = done; socket.onerror = fail; });
  const answers = new Map();
  socket.onmessage = ({data}) => { const answer = JSON.parse(data); answers.get(answer.id)?.(answer); };
  let last = 0;
  const send = (method, params = {}) => new Promise((done, fail) => {
    const id = ++last;
    answers.set(id, (answer) => (answer.type === 'success' ? done(answer.result) : fail(new Error(answer.message))));
    socket.send(JSON.stringify({id, method, params}));
  });
  await send('session.new', {capabilities: {}});
  const tab = async () => (await send('browsingContext.getTree')).contexts[0];
  return {
    send,
    tab,
    open: async (url) => send('browsingContext.navigate', {context: (await tab()).context, url, wait: 'complete'}),
    run: async (expression) => send('script.evaluate',
      {expression, target: {context: (await tab()).context}, awaitPromise: false}),
    stop: async () => { void send('browser.close').catch(() => {}); await ended; },
    kill: () => child.kill('SIGKILL'),
  };
}

const sent = (action, url) => events.find((event) => event.action === action && event.url === url);
// The title comes with the page or a moment later under the same number.
const titled = (url, title) => () => events.some((event) => event.title === title
  && (event.url === url || (event.visit && event.visit === sent('OPENED', url)?.visit)));

before(async () => {
  if (skip) return;
  policies = join(folder, 'distribution/policies.json');
  assert.ok(!existsSync(policies), `${policies} exists already`);
  work = mkdtempSync(join(tmpdir(), 'kiosk-firefox-'));
  kiosk = createServer(async (request, response) => {
    let body = '';
    for await (const part of request) body += part;
    if (request.headers.authorization !== 'Bearer ' + token) {
      refused.push(request.url);
      response.writeHead(401).end();
    } else if (request.url === '/kiosk/policy') {
      response.end(JSON.stringify({leaseMs: 300000, session: 'one', rules: [{domain: 'blocked.example', blocked: true}]}));
    } else {
      events.push(JSON.parse(body));
      response.end();
    }
  });
  await listen(kiosk, 48731);
  // Firefox asks this server for every page.
  sites = createServer((request, response) => {
    const {pathname} = new URL(request.url, 'http://x.example');
    response.writeHead(200, {'Content-Type': 'text/html'}).end(`<!doctype html><title>Page ${pathname}</title><p>Text`);
  });
  await listen(sites, 0);
  const {port} = sites.address();
  execFileSync(join(root, 'firefox/build.sh'));
  execFileSync('mkdir', ['-p', join(work, 'profile'), join(folder, 'distribution')]);
  writeFileSync(join(work, 'profile/user.js'), Object.entries({'network.proxy.type': 1, 'network.proxy.http': '127.0.0.1',
    'network.proxy.http_port': port, 'network.proxy.ssl': '127.0.0.1', 'network.proxy.ssl_port': port,
    'extensions.background.idle.timeout': 2000})
    .map(([name, value]) => `user_pref(${JSON.stringify(name)}, ${JSON.stringify(value)});\n`).join(''));
  writeFileSync(policies, readFileSync(join(root, 'firefox/policies.json'), 'utf8')
    .replace('@XPI@', join(root, 'firefox/out/kiosk.xpi')).replace('@TOKEN@', token));
});

after(() => {
  if (skip) return;
  browser?.kill();
  kiosk?.closeAllConnections();
  kiosk?.close();
  sites?.closeAllConnections();
  sites?.close();
  if (work) {
    rmSync(policies, {force: true});
    rmSync(work, {recursive: true, force: true, maxRetries: 10, retryDelay: 200});
  }
});

test('a new profile gets the extension and the token, and the first page counts', {skip}, async () => {
  browser = await start('http://lesson.example/first');
  await until('The first page', titled('http://lesson.example/first', 'Page /first'), 30);
});

test('a page with its title and a search count, a secret is removed', {skip}, async () => {
  await browser.open('http://lesson.example/plants');
  await until('The page', titled('http://lesson.example/plants', 'Page /plants'));
  await browser.open('http://search.example/search?q=how+do+plants+grow');
  await until('The search', () => sent('OPENED', 'http://search.example/search?q=how+do+plants+grow'));
  await browser.open('http://lesson.example/in?a=1&token=S3cretValue99');
  await until('The page with a secret', () => sent('OPENED', 'http://lesson.example/in?a=1&token=removed'));
  assert.ok(!JSON.stringify(events).includes('S3cretValue99'));
});

test('a page change without a reload counts', {skip}, async () => {
  await browser.run(`history.pushState(null, '', '/lesson-2'); document.title = 'Lesson 2'`);
  await until('The change', titled('http://lesson.example/lesson-2', 'Lesson 2'));
});

test('a blocked site does not open and is reported', {skip}, async () => {
  await browser.open('http://www.blocked.example/game').catch(() => {});
  await until('The report', () => sent('BLOCKED', 'http://www.blocked.example/game'));
  assert.ok(!sent('OPENED', 'http://www.blocked.example/game'));
  const {result} = await browser.run('document.title');
  assert.notEqual(result?.value, 'Page /game');
});

test('a page counts while the extension sleeps', {skip}, async () => {
  await new Promise((done) => { setTimeout(done, 5000); }); // Firefox stops it after two idle seconds here
  await browser.open('http://lesson.example/later');
  await until('The page', titled('http://lesson.example/later', 'Page /later'));
});

test('about:config is closed', {skip}, async () => {
  await browser.stop();
  browser = await start('about:config');
  const {context} = (await browser.send('browsingContext.getTree', {'moz:scope': 'chrome'})).contexts[0];
  await until('The refusal', async () => (await browser.send('script.evaluate', {target: {context}, awaitPromise: false,
    expression: 'gBrowser.selectedBrowser.documentURI?.spec'})).result?.value?.includes('blockedByPolicy'));
});

test('after a restart the extension is still there and a blocked first page is left', {skip}, async () => {
  await browser.stop();
  events.length = 0;
  browser = await start('http://blocked.example/start');
  await until('The report', () => sent('BLOCKED', 'http://blocked.example/start'), 30);
  await until('Leaving the page', async () => (await browser.tab()).url === 'about:blank');
  await browser.open('http://lesson.example/after');
  await until('The page', titled('http://lesson.example/after', 'Page /after'));
  await browser.stop();
  events.length = 0;
  browser = await start('http://lesson.example/again');
  await until('The first page', titled('http://lesson.example/again', 'Page /again'), 30);
  assert.deepEqual(refused, []);
});
