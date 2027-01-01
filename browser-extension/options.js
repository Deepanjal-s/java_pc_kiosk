const status = document.querySelector('[role=status]');

// Asks the kiosk at once. A wrong code would only be noticed by missing pages in the class.
async function check() {
  const {pairingToken} = await chrome.storage.local.get('pairingToken');
  if (!pairingToken) return;
  let answer;
  try {
    const {ok} = await fetch('http://127.0.0.1:48731/kiosk/policy', {
      headers: {Authorization: 'Bearer ' + pairingToken}, signal: AbortSignal.timeout(5000), cache: 'no-store'});
    answer = ok ? 'The kiosk accepts it.' : 'But the kiosk does NOT accept it. Copy the code again.';
  } catch {
    answer = 'But the kiosk does not answer. Start the kiosk, then reload this page.';
  }
  status.textContent = 'Pairing token saved. ' + answer;
}

document.querySelector('form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const token = new FormData(event.currentTarget).get('token').trim();
  if (!/^[A-Za-z0-9_-]{32,128}$/.test(token)) {
    status.textContent = 'Enter the token configured on this kiosk.';
    return;
  }
  await chrome.storage.local.set({pairingToken: token});
  event.target.reset();
  await check();
});
void check();
