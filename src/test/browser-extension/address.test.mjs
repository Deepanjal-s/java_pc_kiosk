import assert from 'node:assert/strict';
import {test} from 'node:test';
import {cleanAddress, cleanTitle, isSecretName} from '../../../browser-extension/address.mjs';

const secret = 'S3cretValue99';
const site = 'https://example.org';

test('ordinary addresses stay as they are', () => {
  for (const address of [`${site}/`, `${site}/a/b.html?page=2&sort=name`,
    'https://www.google.com/search?q=how+do+plants+grow&hl=en', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10s',
    'https://en.wikipedia.org/wiki/Token_ring', `${site}/?keyword=key&postcode=560001&author=Rao&q=pass%20the%20ball`,
    `${site}/%E0%A4%B9?q=%E0%A4%AD%E0%A4%BE&empty=&flag`, `${site}/join/us`, `${site}/reset/password`,
    'https://docs.google.com/document/d/1AbC-dEf_123/edit', `${site}:8443/x`, `${site}/#/lesson/3`, `${site}/#!/lesson/3?x=1`]) {
    assert.equal(cleanAddress(address), address);
  }
});

test('names of secrets are recognised, similar words are not', () => {
  for (const name of ['token', 'code', 'password', 'session', 'key', 'auth', 'access_token', 'accessToken', 'ACCESSTOKEN',
    'id_token', 'api_key', 'apikey', 'X-Amz-Signature', 'X-Amz-Credential', 'PHPSESSID', 'jsessionid', 'sessionid', 'sid',
    'otp', 'pin', 'ticket', 'authcode', 'auth_code', 'user[password]', 'user%5Bpassword%5D', '%74oken', '%2574oken',
    'client_secret', 'SAMLResponse', 'oobCode', 'authkey', 'token1', 'pwd', 'tok%65n', 'pass']) {
    assert.equal(isSecretName(name), true, name);
  }
  for (const name of ['q', 'keyword', 'keywords', 'postcode', 'zipcode', 'author', 'authors', 'page', 'v', 'shipping',
    'spinner', 'monkey', 'compass', 'design', 'side', 'id', 'encoder', 'opinion']) {
    assert.equal(isSecretName(name), false, name);
  }
});

test('no secret is left in an address, wherever it stands', () => {
  const nested = encodeURIComponent(`https://other.example/cb?token=${secret}&x=1`);
  for (const address of [`${site}/?token=${secret}`, `${site}/?a=1&Password=${secret}&b=2`, `${site}/?a=1;session=${secret}`,
    `https://user:${secret}@example.org/`, `https://${secret}@example.org/`, `${site}/#access_token=${secret}&type=x`,
    `${site}/#/login?code=${secret}`, `${site}/#!/reset/${secret}`, `${site}/?next=${nested}`,
    `${site}/?next=${encodeURIComponent(nested)}`, `${site}/?next=%2Flogin%3Fkey%3D${secret}`,
    `${site}/?next=${encodeURIComponent(`https://user:${secret}@other.example/`)}`,
    `${site}/?data=${encodeURIComponent(JSON.stringify({user: 1, token: secret}))}`, `${site}/page;jsessionid=${secret}?x=1`,
    `${site}/password-reset/${secret}`, `${site}/invite/${secret}/accept`, `${site}/token=${secret}`,
    `${site}/?next=${encodeURIComponent(`${site}/reset/${secret}`)}`, `${site}/?token=${secret}=${secret}`,
    `${site}/?%74oken=${secret}`, `${site}/?x=eyJhbGciOi.${secret}.${secret}`, `${site}/eyJhbGciOi.${secret}.${secret}`,
    `${site}/?x=ghp_${secret}`, `${site}/?user=${secret}@mail.example`, `${site}/?user=${secret}%40mail.example`,
    `${site}/u/${secret}@mail.example/x`, `${site}/${secret}%40mail.example`, `${site}/?${secret}@mail.example`,
    `${site}/?next=%2Flogin%3Ftoken%3D${secret}%ZZ`, `${site}/?next=%2Flogin%3Ftoken%3D${secret}%E0%A4`, `${site}/?next=%2Freset%2F${secret}%`,
    `${site}/file/abCD12#${secret}`, `${site}/#room=1a2b,${secret}`]) {
    const clean = cleanAddress(address);
    assert.ok(!clean.includes(secret), `${address} became ${clean}`);
    assert.ok(clean.startsWith(`${site}/`), clean);
  }
  assert.equal(cleanAddress(`${site}/a?x=1&token=abc&y=2`), `${site}/a?x=1&token=removed&y=2`);
});

test('long addresses are cut, others are refused', () => {
  assert.equal(cleanAddress(`${site}/?q=${'a'.repeat(5000)}`).length, 500);
  assert.ok(!cleanAddress(`${site}/?q=${'a'.repeat(480)}&token=${secret}`).includes(secret));
  for (const address of ['file:///home/x', 'chrome://settings', 'edge://newtab', 'data:text/html,x', 'x', undefined]) {
    assert.equal(cleanAddress(address), null);
  }
});

test('a cut never leaves half a character or a secret', () => {
  for (let i = 0; i < 12; i++) {
    const hindi = cleanAddress(`${site}/${'a'.repeat(i)}${'पाठ😀'.repeat(200)}`);
    assert.ok(hindi.length > 488 && hindi.length <= 500, hindi.length);
    assert.doesNotThrow(() => decodeURIComponent(hindi));
    const next = encodeURIComponent(`https://other.example/cb?token=${secret}&x=${'é'.repeat(4000)}`);
    assert.ok(!cleanAddress(`${site}/?${'a'.repeat(i)}=1&next=${next}`).includes(secret));
  }
  assert.equal(cleanAddress(`${site}/?q=100%&x=%E0%A4`), `${site}/?q=100%&x=%E0%A4`);
});

test('a title keeps its words and loses its secrets', () => {
  assert.equal(cleanTitle('  How plants\n grow - Wikipedia ', site), 'How plants grow - Wikipedia');
  assert.equal(cleanTitle('पौधे', site), 'पौधे');
  assert.equal(cleanTitle('Inbox (3) - asha@mail.example', site), 'Inbox (3) - removed');
  assert.equal(cleanTitle(`Sign in token=${secret} now`, site), 'Sign in token=removed now');
  assert.equal([...cleanTitle('😀'.repeat(400), site)].length, 300);
  for (const title of ['', undefined, `example.org/?token=${secret}`, `https://example.org/reset/${secret}`,
    `example.org/reset/${secret}`]) assert.equal(cleanTitle(title, `${site}/x`), null);
});
