import assert from 'node:assert/strict';
import {test} from 'node:test';

const local = {};
const status = {textContent: ''};
let submit;
let answer;
globalThis.document = {querySelector: (name) => name === 'form'
  ? {addEventListener: (_event, listener) => { submit = listener; }} : status};
globalThis.FormData = class { constructor(form) { this.form = form; } get() { return this.form.token; } };
globalThis.chrome = {storage: {local: {get: async () => local, set: async (next) => { Object.assign(local, next); }}}};
globalThis.fetch = async () => answer();
await import('../../../browser-extension/options.js');

async function save(token) {
  const form = {token, reset() {}};
  await submit({preventDefault() {}, currentTarget: form, target: form});
  return status.textContent;
}

test('the page says at once whether the kiosk accepts the code', async () => {
  assert.equal(status.textContent, '');
  assert.match(await save('short'), /^Enter the token/);
  answer = async () => ({ok: true});
  assert.equal(await save('T'.repeat(40)), 'Pairing token saved. The kiosk accepts it.');
  answer = async () => ({ok: false});
  assert.match(await save('T'.repeat(40)), /^Pairing token saved\. But .*NOT accept/);
  answer = async () => { throw new TypeError('Failed to fetch'); };
  assert.match(await save('T'.repeat(40)), /^Pairing token saved\. But .*not answer/);
});
