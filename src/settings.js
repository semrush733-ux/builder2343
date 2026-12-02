/*
 * BWP Billing - the app's own settings screen (src/settings.html).
 *
 * Talks to the native plugin through Capacitor (window.Capacitor.Plugins.BwpNative):
 *   getAppInfo()                 -> { appName, platform, version, build, homeUrl, lock, privacy,
 *                                     latestVersionUrl, shareText }
 *   setLockEnabled({ enabled })  -> asks for fingerprint / face / screen lock first
 *   setLockDelay({ seconds })    -> asks first while the lock is on
 *   setPrivacyScreen({ enabled })
 *   clearCache()
 *   closeSettings()              -> back to the portal page that was open
 *   share({ title, text }), openExternal({ url })
 *
 * Nothing here talks to the billing website. Written in conservative JavaScript so it also runs
 * on old Android System WebView versions.
 */
(function () {
  'use strict';

  var DELAY_LABELS = { 0: 'Immediately', 60: 'After 1 minute', 300: 'After 5 minutes', 900: 'After 15 minutes' };

  var plugin = null;
  try {
    var cap = window.Capacitor;
    plugin = cap && cap.Plugins && cap.Plugins.BwpNative ? cap.Plugins.BwpNative : null;
  } catch (e) {
    plugin = null;
  }

  var info = null;
  var busy = false;
  var statusTimer = null;

  function $(id) { return document.getElementById(id); }

  function call(method, args) {
    if (!plugin || typeof plugin[method] !== 'function') {
      return Promise.reject(new Error('This needs the latest version of the app.'));
    }
    try {
      return Promise.resolve(plugin[method](args || {}));
    } catch (e) {
      return Promise.reject(e);
    }
  }

  function messageOf(error, fallback) {
    var text = error && error.message ? String(error.message) : '';
    return text || fallback;
  }

  function say(text, ms) {
    var box = $('status');
    if (!box) { return; }
    if (statusTimer) { clearTimeout(statusTimer); statusTimer = null; }
    if (!text) {
      box.classList.remove('is-shown');
      return;
    }
    box.textContent = text;
    box.classList.add('is-shown');
    statusTimer = setTimeout(function () { box.classList.remove('is-shown'); }, ms || 2400);
  }

  function hostOf(url) {
    try { return new URL(url).hostname; } catch (e) { return ''; }
  }

  function setDisabled(row, control, disabled) {
    if (control) { control.disabled = disabled; }
    if (row) {
      if (disabled) { row.classList.add('is-disabled'); } else { row.classList.remove('is-disabled'); }
    }
  }

  function render() {
    if (!info) { return; }
    var lock = info.lock || {};
    var privacy = info.privacy || {};

    $('app-name').textContent = info.appName || 'BWP Billing';
    $('app-version').textContent = info.version ? 'Version ' + info.version + (info.build ? ' (build ' + info.build + ')' : '') : '';
    document.title = 'App settings';

    var lockSwitch = $('lock-enabled');
    lockSwitch.checked = !!lock.enabled;
    setDisabled($('lock-row'), lockSwitch, busy || (!lock.available && !lock.enabled));
    $('lock-text').textContent = lock.available || lock.enabled
      ? 'Ask for ' + (lock.method || 'your screen lock') + ' when you open the app.'
      : (lock.unavailableReason || 'Set up a screen lock on this phone to use App lock.');

    var delay = $('lock-delay');
    var seconds = typeof lock.delay === 'number' ? lock.delay : 60;
    delay.value = String(seconds);
    $('delay-value').textContent = DELAY_LABELS[seconds] || (Math.round(seconds / 60) + ' min');
    setDisabled($('delay-row'), delay, busy || !lock.enabled);

    var privacySwitch = $('privacy-enabled');
    privacySwitch.checked = !!privacy.enabled;
    setDisabled(privacySwitch.parentNode, privacySwitch, busy);
    $('privacy-text').textContent = privacy.text || "Hide the app's content in the recent apps screen.";

    $('share-app').hidden = !info.shareText;
    $('latest-version').hidden = !info.latestVersionUrl;
    $('site').textContent = hostOf(info.homeUrl);
  }

  function setBusy(value) {
    busy = value;
    render();
  }

  function load() {
    return call('getAppInfo').then(function (result) {
      info = result || {};
      $('group-security').hidden = false;
      $('group-app').hidden = false;
      $('not-in-app').hidden = true;
      render();
    }, function () {
      $('not-in-app').hidden = false;
    });
  }

  /* ------------------------------------------------------------------ actions */

  function onLockChange() {
    var lockSwitch = $('lock-enabled');
    var want = lockSwitch.checked;
    // Stays as it was until the phone has confirmed who is holding it.
    lockSwitch.checked = !want;
    if (busy || !info) { return; }
    setBusy(true);
    call('setLockEnabled', { enabled: want }).then(function (result) {
      info.lock.enabled = !!(result && result.enabled);
      say(info.lock.enabled ? 'App lock is on' : 'App lock is off');
    }, function (error) {
      say(messageOf(error, 'App lock was not changed.'), 3200);
    }).then(function () { setBusy(false); });
  }

  function onDelayChange() {
    var delay = $('lock-delay');
    var seconds = parseInt(delay.value, 10) || 0;
    if (busy || !info) { return; }
    var before = info.lock.delay;
    setBusy(true);
    call('setLockDelay', { seconds: seconds }).then(function (result) {
      info.lock.delay = result && typeof result.delay === 'number' ? result.delay : seconds;
      say('Lock after: ' + (DELAY_LABELS[info.lock.delay] || 'saved').toLowerCase());
    }, function (error) {
      info.lock.delay = before;
      say(messageOf(error, 'Not changed.'), 3200);
    }).then(function () { setBusy(false); });
  }

  function onPrivacyChange() {
    var privacySwitch = $('privacy-enabled');
    var want = privacySwitch.checked;
    if (busy || !info) { return; }
    setBusy(true);
    call('setPrivacyScreen', { enabled: want }).then(function (result) {
      info.privacy.enabled = !!(result && result.enabled);
      say(info.privacy.enabled ? 'Privacy screen is on' : 'Privacy screen is off');
    }, function (error) {
      say(messageOf(error, 'Not changed.'), 3200);
    }).then(function () { setBusy(false); });
  }

  function onClearCache() {
    if (busy) { return; }
    setBusy(true);
    call('clearCache').then(function () {
      say('Cache cleared. Fresh files load next time.', 2800);
    }, function (error) {
      say(messageOf(error, 'Could not clear the cache.'), 3200);
    }).then(function () { setBusy(false); });
  }

  function onShare() {
    if (!info || !info.shareText) { return; }
    call('share', { title: info.appName || 'BWP Billing', text: info.shareText }).then(null, function (error) {
      say(messageOf(error, 'Could not open the share sheet.'), 3200);
    });
  }

  function onLatest() {
    if (!info || !info.latestVersionUrl) { return; }
    call('openExternal', { url: info.latestVersionUrl }).then(null, function (error) {
      say(messageOf(error, 'Could not open the download page.'), 3200);
    });
  }

  function onBack() {
    call('closeSettings').then(null, function () {
      if (window.history.length > 1) { window.history.back(); }
    });
  }

  $('lock-enabled').addEventListener('change', onLockChange);
  $('lock-delay').addEventListener('change', onDelayChange);
  $('privacy-enabled').addEventListener('change', onPrivacyChange);
  $('clear-cache').addEventListener('click', onClearCache);
  $('share-app').addEventListener('click', onShare);
  $('latest-version').addEventListener('click', onLatest);
  $('back').addEventListener('click', onBack);

  // The phone's screen lock may have been changed in the system settings meanwhile.
  document.addEventListener('visibilitychange', function () {
    if (!document.hidden && !busy) { load(); }
  });

  window.__bwpSettings = { reload: load };
  load();
})();
