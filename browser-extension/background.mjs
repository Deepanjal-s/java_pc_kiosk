import {cleanAddress, cleanTitle} from './address.mjs';
import {browserRules, domainOf, isBlocked} from './policy.mjs';

const base = 'http://127.0.0.1:48731/kiosk/';
let refresh;

// The setup of a PC can give the token by a policy of the browser. Otherwise it is the one saved on the options page.
async function token() {
  try {
    const {pairingToken} = await chrome.storage.managed.get('pairingToken');
    if (pairingToken) return pairingToken;
  } catch { /* no policy for this extension */ }
  return (await chrome.storage.local.get('pairingToken')).pairingToken;
}

async function bridge(path, body) {
  const pairingToken = await token();
  if (!pairingToken) throw new Error('Browser is not paired');
  return fetch(base + path, {
    method: body ? 'POST' : 'GET',
    headers: {Authorization: 'Bearer ' + pairingToken},
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(10000), // many tabs at once and a slow disk
    cache: 'no-store',
  });
}

async function apply(policy) {
  const previous = await chrome.declarativeNetRequest.getSessionRules();
  await chrome.declarativeNetRequest.updateSessionRules({
    removeRuleIds: previous.map((rule) => rule.id),
    addRules: browserRules(policy?.rules ?? []),
  });
  await chrome.storage.session.set({policy});
  await chrome.alarms.clear('policy-expiry');
  if (policy) await chrome.alarms.create('policy-expiry', {when: policy.expires});
}

function sync() {
  if (refresh) return refresh;
  refresh = (async () => {
    try {
      const response = await bridge('policy');
      if (!response.ok) throw new Error('Browser policy unavailable');
      const policy = await response.json();
      await apply(policy.leaseMs > 0
        ? {...policy, expires: Date.now() + Math.min(300000, policy.leaseMs)} : null);
    } catch {
      const {policy} = await chrome.storage.session.get('policy');
      if (!policy || Date.now() >= policy.expires) await apply(null);
    }
  })().finally(() => { refresh = undefined; });
  return refresh;
}

async function start() {
  if (!await chrome.alarms.get('policy-sync')) {
    await chrome.alarms.create('policy-sync', {periodInMinutes: 0.5});
  }
  await sync();
}

// The first page can be open before the extension is ready. The kiosk leaves out a page that it has already.
async function startWithPage() {
  await start();
  for (const {id, url, title} of await chrome.tabs.query({active: true})) {
    await visit({url, tabId: id, frameId: 0, timeStamp: Date.now()}, 'OPENED', {title: cleanTitle(title, url)});
  }
}

chrome.runtime.onInstalled.addListener(startWithPage);
chrome.runtime.onStartup.addListener(startWithPage);
chrome.alarms.onAlarm.addListener(sync);
chrome.storage.onChanged.addListener((_changes, area) => { if (area === 'local') void start(); });

async function visit(details, action, page = {}) {
  if (details.frameId !== 0 || details.tabId < 0) return false;
  const domain = domainOf(details.url);
  if (!domain) return false;
  await sync(); // the browser, the class or the student can be new
  const {policy} = await chrome.storage.session.get('policy');
  if (!policy || Date.now() >= policy.expires) return false;
  const blocked = isBlocked(domain, policy.rules);
  if (action === 'BLOCKED' && !blocked) return false;
  if (action === 'OPENED' && blocked) {
    await leave(details.tabId, domain);
    action = 'BLOCKED';
  }
  try {
    return (await bridge('event', {domain, action, session: policy.session, url: cleanAddress(details.url),
      time: Math.round(details.timeStamp), ...page})).ok;
  } catch {
    return false; // bridge unavailable
  }
}

// The browser itself does not stop the first page after its start, a page that was open before the rule
// and a site that works offline. A reload would open such a site again.
async function leave(tabId, domain) {
  try {
    const tab = await chrome.tabs.get(tabId);
    if (domainOf(tab.url) === domain) await chrome.tabs.update(tabId, {url: 'about:blank'});
  } catch { /* tab closed */ }
}

const pause = (milliseconds) => new Promise((resolve) => { setTimeout(resolve, milliseconds); });

// The title follows a moment after the page. The kiosk saves the visit without it after two seconds.
async function sendTitle(tabId, address, id) {
  for (let attempt = 0; attempt < 7; attempt++) {
    await pause(250);
    try {
      const tab = await chrome.tabs.get(tabId);
      if (cleanAddress(tab.url) !== address) return;
      const title = cleanTitle(tab.title, tab.url);
      if (title) {
        await bridge('event', {visit: id, title});
        return;
      }
    } catch {
      return; // tab closed or bridge unavailable
    }
  }
}

// The last address of each tab and the change without a reload that is waiting to be sent.
const lastAddress = new Map();
const waiting = new Map();

async function opened(details) {
  if (details.frameId !== 0) return;
  void sendWaiting(details.tabId);
  const address = cleanAddress(details.url);
  lastAddress.set(details.tabId, address);
  const id = crypto.randomUUID();
  if (await visit(details, 'OPENED', {visit: id})) await sendTitle(details.tabId, address, id);
}

// Sites such as YouTube change the page without a reload, some several times in a row. Only the last one counts.
function changed(details) {
  if (details.frameId !== 0) return;
  clearTimeout(waiting.get(details.tabId)?.timer);
  waiting.set(details.tabId, {details, timer: setTimeout(() => void sendWaiting(details.tabId, true), 1000)});
}

async function sendWaiting(tabId, stillOpen = false) {
  const next = waiting.get(tabId);
  if (!next) return;
  clearTimeout(next.timer);
  waiting.delete(tabId);
  const address = cleanAddress(next.details.url);
  if (address === lastAddress.get(tabId)) return;
  lastAddress.set(tabId, address);
  let title = null;
  if (stillOpen) {
    try {
      const tab = await chrome.tabs.get(tabId);
      if (cleanAddress(tab.url) === address) title = cleanTitle(tab.title, tab.url);
    } catch { /* tab closed */ }
  }
  await visit(next.details, 'OPENED', {title});
}

chrome.webNavigation.onBeforeNavigate.addListener((details) => visit(details, 'BLOCKED'));
chrome.webNavigation.onCommitted.addListener(opened);
chrome.webNavigation.onHistoryStateUpdated.addListener(changed);
chrome.webNavigation.onReferenceFragmentUpdated.addListener(changed);
chrome.tabs.onRemoved.addListener((tabId) => {
  void sendWaiting(tabId);
  lastAddress.delete(tabId);
});
