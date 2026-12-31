import assert from 'node:assert/strict';
import {beforeEach, test} from 'node:test';

// A small stand-in for the browser and the kiosk.
const listeners = {};
const event = (name) => ({addListener: (listener) => { listeners[name] = listener; }});
const area = (values) => ({
  get: async (key) => ({[key]: values[key]}),
  set: async (next) => { Object.assign(values, JSON.parse(JSON.stringify(next))); },
});
const local = {pairingToken: 'T'.repeat(40)};
const session = {};
let managed; // what a policy of the browser gives, undefined without one
let kiosk;
let tabs;
let rules;

globalThis.chrome = {
  storage: {local: area(local), session: area(session), onChanged: event('stored'),
    managed: {get: async () => { if (!managed) throw new Error('Managed storage manifest not found'); return managed; }}},
  alarms: {get: async () => ({}), create: async () => {}, clear: async () => {}, onAlarm: event('alarm')},
  declarativeNetRequest: {
    getSessionRules: async () => rules,
    updateSessionRules: async ({addRules}) => { rules = addRules; },
  },
  runtime: {onInstalled: event('installed'), onStartup: event('startup')},
  tabs: {
    get: async (id) => tabs[id],
    update: async (id, {url}) => { tabs[id] = {url, title: ''}; },
    query: async () => Object.entries(tabs).map(([id, tab]) => ({id: Number(id), ...tab})),
    onRemoved: event('removed'),
  },
  webNavigation: {onBeforeNavigate: event('before'), onCommitted: event('committed'),
    onHistoryStateUpdated: event('history'), onReferenceFragmentUpdated: event('fragment')},
};
globalThis.fetch = async (address, {headers, body}) => {
  if (!kiosk.on) throw new TypeError('Failed to fetch');
  assert.equal(headers.Authorization, 'Bearer ' + (managed?.pairingToken ?? local.pairingToken));
  if (address.endsWith('/policy')) return {ok: true, json: async () => kiosk.policy};
  kiosk.events.push(JSON.parse(body));
  return {ok: true};
};
await import('../../../browser-extension/background.mjs');

const details = (url, tabId = 1) => ({url, tabId, frameId: 0, timeStamp: Date.now()});
async function open(url, title = 'A page') {
  tabs[1] = {url, title};
  await Promise.all([listeners.before(details(url)), listeners.committed(details(url))]);
}
const pages = (action) => kiosk.events.filter((sent) => sent.action === action).map((sent) => sent.url);

beforeEach(() => {
  managed = undefined;
  delete session.policy;
  tabs = {};
  rules = [];
  kiosk = {on: true, events: [], policy: {leaseMs: 300000, session: 'one', rules: [{domain: 'blocked.example', blocked: true}]}};
});

test('the first page after the start of the browser counts', async () => {
  await open('https://example.org/first');
  assert.deepEqual(pages('OPENED'), ['https://example.org/first']);
  assert.equal(kiosk.events[1].title, 'A page');
  assert.equal(rules.length, 1);
});

test('a page that was open before the extension was ready counts, a listed one is left', async () => {
  tabs = {1: {url: 'https://example.org/home', title: 'Home'}, 2: {url: 'https://blocked.example/x', title: 'X'},
    3: {url: 'edge://newtab/', title: 'New tab'}, 4: {}};
  await listeners.startup();
  assert.deepEqual(kiosk.events.map(({url, action, title}) => [url, action, title]),
    [['https://example.org/home', 'OPENED', 'Home'], ['https://blocked.example/x', 'BLOCKED', 'X']]);
  assert.equal(tabs[2].url, 'about:blank');
});

test('the first page of the next student has the new session', async () => {
  await open('https://example.org/a');
  kiosk.policy = {...kiosk.policy, session: 'two'};
  await open('https://example.org/b');
  assert.deepEqual(kiosk.events.filter((sent) => sent.domain).map((sent) => sent.session), ['one', 'two']);
});

test('a listed site that opened anyway is left and reported as blocked', async () => {
  await open('https://www.blocked.example/first');
  assert.equal(tabs[1].url, 'about:blank');
  assert.deepEqual(pages('OPENED'), []);
  assert.ok(pages('BLOCKED').length > 0);
});

test('a site listed while it is open is left at its next page', async () => {
  kiosk.policy.rules = [];
  await open('https://blocked.example/video-1');
  kiosk.policy.rules = [{domain: 'blocked.example', blocked: true}];
  tabs[1].url = 'https://blocked.example/video-2';
  listeners.history(details(tabs[1].url));
  await new Promise((resolve) => { setTimeout(resolve, 1200); });
  assert.equal(tabs[1].url, 'about:blank');
  assert.deepEqual(pages('BLOCKED'), ['https://blocked.example/video-2']);
});

test('another page in the tab is not closed', async () => {
  tabs[1] = {url: 'https://example.org/next', title: ''};
  await listeners.committed(details('https://blocked.example/before'));
  assert.equal(tabs[1].url, 'https://example.org/next');
});

test('a place on the same page is no new page', async () => {
  await open('https://example.org/long');
  listeners.fragment(details('https://example.org/long#part-2'));
  await new Promise((resolve) => { setTimeout(resolve, 1200); });
  assert.deepEqual(pages('OPENED'), ['https://example.org/long']);
});

test('listed sites stay blocked while the kiosk is away, at most until the lease ends', async () => {
  await listeners.alarm();
  kiosk.on = false;
  await listeners.alarm();
  assert.equal(rules.length, 1);
  session.policy.expires = Date.now() - 1;
  await listeners.alarm();
  assert.equal(rules.length, 0);
});

test('without a class nothing is sent and nothing is blocked', async () => {
  await open('https://example.org/in-class');
  kiosk.policy = {leaseMs: 0};
  kiosk.events = [];
  await open('https://blocked.example/after');
  assert.deepEqual(kiosk.events, []);
  assert.equal(rules.length, 0);
  assert.equal(tabs[1].url, 'https://blocked.example/after');
});

test('a token given by a policy of the browser is used, an empty policy changes nothing', async () => {
  managed = {pairingToken: 'P'.repeat(40)};
  await open('https://example.org/policy');
  managed = {};
  await open('https://example.org/saved');
  assert.deepEqual(pages('OPENED'), ['https://example.org/policy', 'https://example.org/saved']);
});
