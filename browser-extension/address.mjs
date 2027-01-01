// Takes secrets out of page addresses and titles before they leave the browser.
const removed = 'removed';
const maxAddress = 500; // the kiosk keeps no more
const maxTitle = 300;
const maxInput = 8000; // cut before cleaning, so that a huge address cannot slow the browser down

// These parts mark a secret wherever they stand in a parameter name.
const secretPart = /token|passw|passphrase|passcode|secret|session|sess_?id|credential|signature|jwt|saml|oauth/;
const secretWords = new Set(['code', 'codes', 'key', 'keys', 'auth', 'otp', 'pin', 'pwd', 'pw', 'pass', 'sid',
  'sig', 'ticket', 'nonce', 'assertion', 'authorization', 'authentication', 'invite', 'invitation', 'magic']);
const secretEnding = /(code|key|auth|otp|ticket|pwd|sid)$/;
const ordinaryWords = new Set(['postcode', 'zipcode', 'barcode', 'keycode', 'sourcecode', 'monkey', 'turkey', 'hockey',
  'donkey', 'hotkey', 'jockey', 'whiskey', 'inside', 'outside']);

export function isSecretName(name) {
  const words = decode(name).replace(/([a-z0-9])([A-Z])/g, '$1 $2').toLowerCase().split(/[^a-z]+/).filter(Boolean);
  return secretPart.test(words.join('')) || words.some((word) => !ordinaryWords.has(word)
    && (secretWords.has(word) || secretEnding.test(word) || /^auth(?!or)/.test(word)));
}

function decode(text) {
  let value = text.replaceAll('+', ' ');
  for (let round = 0; round < 4 && value.includes('%'); round++) {
    // Piece by piece, so that a broken or cut percent sign does not hide a secret in the rest.
    const next = value.replace(/%[0-7][0-9a-f]|(%[89a-f][0-9a-f])+/gi, (piece) => {
      try { return decodeURIComponent(piece); } catch { return piece; }
    });
    if (next === value) break;
    value = next;
  }
  return value;
}

const knownSecrets = [
  /\beyJ[\w-]{5,}\.[\w-]+(\.[\w-]*)*/g, // signed web token
  /\b(gh[a-z]_|github_pat_|glpat-|sk-|sk_|pk_|rk_|sb_|sbp_|xox[a-z]-|AKIA|AIza|ya29\.)[\w.-]{8,}/g,
  /[\w.!#$%&'*+/=?^`{|}~-]+(@|%40|%2540)[a-z0-9-]+(\.[a-z0-9-]+)+/gi, // e-mail address
];

function withoutKnownSecrets(text) {
  return knownSecrets.reduce((value, pattern) => value.replace(pattern, removed), text);
}

// Works on the plain text of a value or title, which can hold an address or a list of parameters itself.
function cleanText(text) {
  return withoutKnownSecrets(text
    .replace(/(\w+:\/\/)[^\s/?#@]+@/g, '$1')
    .replace(/(["'])([^"']{1,100})\1(\s*:\s*)("[^"]*"?|'[^']*'?|[^\s,}\]]+)/g, (match, quote, name, colon) =>
      isSecretName(name) ? `${quote}${name}${quote}${colon}"${removed}"` : match)
    .replace(/([^\s?&#;=/"'{}<>,]{1,100})=([^\s&#;"'<>]*)/g, (match, name) =>
      isSecretName(name) ? `${name}=${removed}` : match)
    .replace(codeInPath, `$1${removed}`));
}

function cleanParameters(text) {
  return text.split(/([&;])/).map((part) => {
    if (part === '&' || part === ';' || !part) return part;
    const at = part.indexOf('=');
    if (at < 0) return cleanValue(part);
    const name = part.slice(0, at);
    return isSecretName(name) ? `${name}=${removed}` : `${cleanValue(name)}=${cleanValue(part.slice(at + 1))}`;
  }).join('');
}

function cleanValue(value) {
  const plain = decode(value);
  const clean = cleanText(plain);
  return clean === plain ? value : encodeURIComponent(clean);
}

// The part after a word such as "reset" or "invite" is a code if it has a digit, a capital letter or is long.
const codeInPath = new RegExp('(/[^/\\s?#]*(?:reset|invit|verif|confirm|activat|magic|token|passw|recover|unsubscribe'
  + '|one-time|session|join)[^/\\s?#]*/)(?=[^/\\s?#]*[0-9A-Z]|[^/\\s?#]{16})[^/\\s?#]{4,}', 'g');

function cleanPath(path) {
  return path.replace(codeInPath, `$1${removed}`).split('/').map((segment) => {
    const [first, ...parameters] = segment.split(';');
    const name = /^[^=]+=/.test(first) ? cleanParameters(first) : cleanValue(first);
    return [name, ...parameters.map(cleanParameters)].join(';');
  }).join('/');
}

function cleanFragment(fragment) {
  const at = fragment.indexOf('?');
  const clean = cleanPath(at < 0 ? fragment : fragment.slice(0, at));
  return at < 0 ? clean : `${clean}?${cleanParameters(fragment.slice(at + 1))}`;
}

// Not in the middle of a character such as %E0%A4%B9.
function cut(address) {
  for (let end = maxAddress; end > maxAddress - 12 && end < address.length; end--) {
    try {
      decodeURIComponent(address.slice(0, end));
      return address.slice(0, end);
    } catch { /* one shorter */ }
  }
  return address.slice(0, maxAddress);
}

export function cleanAddress(value) {
  let url;
  try { url = new URL(value.slice(0, maxInput)); } catch { return null; }
  if (!['http:', 'https:'].includes(url.protocol)) return null;
  const query = url.search ? `?${cleanParameters(url.search.slice(1))}` : '';
  // Behind # stands a page only with / or !. Anything else is a place on the page or a key, as on mega.nz.
  const fragment = /^#[!/]/.test(url.hash) ? `#${cleanFragment(url.hash.slice(1))}` : '';
  return cut(`${url.protocol}//${url.host}${cleanPath(url.pathname)}${query}${fragment}`);
}

export function cleanTitle(value, address) {
  const title = (value ?? '').slice(0, maxInput).replace(/\s+/g, ' ').trim();
  let host;
  try { ({host} = new URL(address)); } catch { return null; }
  // A browser shows the address, secrets included, as the title of a page without one.
  if (!title || /^\w+:\/\//.test(title) || /^[^\s/]+\/\S*$/.test(title)
    || title.toLowerCase().startsWith(host.replace(/^www\./, '')) || title.toLowerCase().startsWith(host)) return null;
  return [...cleanText(title)].slice(0, maxTitle).join('');
}
