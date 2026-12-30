import {cleanAddress, cleanTitle} from './address.mjs';
import {browserRules, domainOf, isBlocked} from './policy.mjs';

const base = 'http://127.0.0.1:48731/kiosk/';
let refresh;
async function bridge(path, body) {
  const {pairingToken} = await chrome.storage.local.get('pairingToken');
  if (!pairingToken) throw new Error('Browser is not paired');
  return fetch(base + path, {
    method: body ? 'POST' : 'GET',
    headers: {Authorization: 'Bearer ' + pairingToken},
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(3000),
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
        ? {...policy, expires: Date.now() + Math.min(120000, policy.leaseMs)} : null);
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

chrome.runtime.onInstalled.addListener(start);
chrome.runtime.onStartup.addListener(start);
chrome.alarms.onAlarm.addListener(sync);
chrome.storage.onChanged.addListener((_changes, area) => { if (area === 'local') void start(); });

async function visit(details, action, page = {}) {
  if (details.frameId !== 0 || details.tabId < 0) return false;
  const domain = domainOf(details.url);
  if (!domain) return false;
  const {policy} = await chrome.storage.session.get('policy');
  if (!policy || Date.now() >= policy.expires) return false;
  if (isBlocked(domain, policy.rules) !== (action === 'BLOCKED')) return false;
  try {
    return (await bridge('event', {domain, action, session: policy.session, url: cleanAddress(details.url),
      time: Math.round(details.timeStamp), ...page})).ok;
  } catch {
    return false; // bridge unavailable
  }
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
const withoutAnchor = (address) => address?.replace(/#(?![!/]).*$/, '');

async function opened(details) {
  if (details.frameId !== 0) return;
  void sendWaiting(details.tabId);
  const address = cleanAddress(details.url);
  lastAddress.set(details.tabId, withoutAnchor(address));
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
  if (withoutAnchor(address) === lastAddress.get(tabId)) return;
  lastAddress.set(tabId, withoutAnchor(address));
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
