'use strict';

/* ============================================================
   Wokyintosh dashboard
   ------------------------------------------------------------
   Five panels:
     · clock + date
     · weather and location
     · media stack  — one card per live source (Spotify, Music,
       YouTube in Chrome, a local file…), front card = the one
       playing, later cards dimmed behind it
     · provider usage — Claude Code and OpenCode spend, priced
       the way T3 Code prices it
     · CPU / RAM / DISK
   ============================================================ */

var $ = function (id) { return document.getElementById(id); };

function message(payload) {
  try {
    window.webkit.messageHandlers.woky.postMessage(payload);
  } catch (error) {
    /* opened in a plain browser: nothing to talk to */
  }
}

/* ---------- formatting ---------- */

function fmtTime(seconds, withHours) {
  var s = Math.max(0, Math.floor(Number(seconds) || 0));
  var h = Math.floor(s / 3600);
  var m = Math.floor(s / 60) % 60;
  var sec = s % 60;
  if (withHours || h > 0) {
    return h + ':' + String(m).padStart(2, '0') + ':' + String(sec).padStart(2, '0');
  }
  return String(m).padStart(2, '0') + ':' + String(sec).padStart(2, '0');
}

function money(value) {
  var v = Number(value) || 0;
  if (v >= 1000) return '$' + (v / 1000).toFixed(1) + 'k';
  if (v >= 100) return '$' + v.toFixed(0);
  if (v >= 10) return '$' + v.toFixed(1);
  return '$' + v.toFixed(2);
}

function percent(value) {
  var v = Number(value) || 0;
  return Math.max(0, Math.min(100, v));
}

function tokens(value) {
  var v = Math.max(0, Number(value) || 0);
  if (v >= 1e9) return (v / 1e9).toFixed(1) + 'B';
  if (v >= 1e6) return (v / 1e6).toFixed(1) + 'M';
  if (v >= 1e3) return Math.round(v / 1e3) + 'K';
  return String(Math.round(v));
}

/* ---------- clock ---------- */

var clockMode = 'digital';

function clockText(now) {
  return new Intl.DateTimeFormat('en-GB', {
    hour: '2-digit', minute: '2-digit', hour12: false
  }).format(now);
}

function flipCard(slot) {
  return document.querySelector('#flip .flip-card[data-slot="' + slot + '"]');
}

function setFlipDigit(card, digit, animate) {
  if (!card) return;
  var upper = card.querySelector('.flip-upper span');
  var lower = card.querySelector('.flip-lower span');
  var drop = card.querySelector('.flip-drop span');
  var rise = card.querySelector('.flip-rise span');
  var previous = card.dataset.value;

  if (!upper || !lower || !drop || !rise) return;

  if (!animate || !previous || previous === digit) {
    upper.textContent = digit;
    lower.textContent = digit;
    drop.textContent = digit;
    rise.textContent = digit;
    card.dataset.value = digit;
    card.classList.remove('flipping');
    return;
  }

  // Old top leaf folds down over the new number, then the new bottom leaf
  // swings up into place. The static halves swap at each leaf's midpoint.
  drop.textContent = previous;
  rise.textContent = digit;
  card.classList.remove('flipping');
  void card.offsetWidth;
  card.classList.add('flipping');
  card.dataset.value = digit;

  window.setTimeout(function () {
    upper.textContent = digit;
  }, 240);
  window.setTimeout(function () {
    lower.textContent = digit;
    card.classList.remove('flipping');
  }, 500);
}

function paintFlip(text, animate) {
  var digits = String(text).replace(/[^0-9]/g, '');
  if (digits.length < 4) return;
  // Leading zero stays put; the hour's first card only turns at 10:00.
  setFlipDigit(flipCard('h1'), digits.charAt(0), animate);
  setFlipDigit(flipCard('h2'), digits.charAt(1), animate);
  setFlipDigit(flipCard('m1'), digits.charAt(2), animate);
  setFlipDigit(flipCard('m2'), digits.charAt(3), animate);
}

function tickClock() {
  var now = new Date();
  var text = clockText(now);
  $('time').textContent = text;
  $('date').textContent = new Intl.DateTimeFormat('en-GB', {
    weekday: 'long', day: 'numeric', month: 'short', year: 'numeric'
  }).format(now).replace(',', ' ·');
  paintFlip(text, clockMode === 'flip');
}

/* ---------- theme ---------- */

function setTheme(name) {
  var theme = String(name || 'auto');
  var root = document.documentElement;
  root.dataset.theme = theme;
  ['--ink', '--paper', '--paper2', '--white'].forEach(function (key) {
    root.style.removeProperty(key);
  });
  document.querySelectorAll('.theme-list button').forEach(function (button) {
    button.classList.toggle('active', button.dataset.theme === theme);
  });
}

function setDesign(name) {
  var design = String(name || 'studio');
  document.documentElement.dataset.design = design;
  document.querySelectorAll('.design-list button').forEach(function (button) {
    button.classList.toggle('active', button.dataset.design === design);
  });
}

function setClock(name) {
  var mode = name === 'flip' ? 'flip' : 'digital';
  clockMode = mode;
  document.documentElement.dataset.clock = mode;
  document.querySelectorAll('.clock-list button').forEach(function (button) {
    button.classList.toggle('active', button.dataset.clock === mode);
  });
  if (mode === 'flip') tickClock();
}

function wireTheme() {
  setTheme('auto');
  setDesign('studio');
  setClock('digital');

  document.querySelectorAll('.theme-list button').forEach(function (button) {
    button.addEventListener('click', function () {
      setTheme(button.dataset.theme);
      // Native owns persistence: the web view has no lasting storage.
      message({ cmd: 'theme', name: button.dataset.theme });
    });
  });

  document.querySelectorAll('.design-list button').forEach(function (button) {
    button.addEventListener('click', function () {
      setDesign(button.dataset.design);
      message({ cmd: 'design', name: button.dataset.design });
    });
  });

  document.querySelectorAll('.clock-list button').forEach(function (button) {
    button.addEventListener('click', function () {
      setClock(button.dataset.clock);
      message({ cmd: 'clock', name: button.dataset.clock });
    });
  });

  var panel = $('settings');
  $('settings-btn').addEventListener('click', function () {
    panel.classList.toggle('hidden');
  });
  $('settings-close').addEventListener('click', function () {
    panel.classList.add('hidden');
  });
  panel.addEventListener('click', function (event) {
    if (event.target === panel) panel.classList.add('hidden');
  });
}

/* ============================================================
   Media stack
   ------------------------------------------------------------
   Cards are keyed by control_target and reused across pushes, so
   switching only changes data-depth and the CSS transition does
   the animation. The native roster arrives ordered (playing
   sources first); this script decides which card is in front.
   ============================================================ */

var IDLE_ITEM = {
  control_target: '',
  app: '',
  track: 'Nothing playing',
  artist: 'Start something in Spotify, Music or a browser tab',
  duration: 0,
  position: 0,
  state: 'stopped',
  artwork_url: ''
};

var cards = new Map();       // target → card record
var rosterTargets = [];      // native order, playing first
var frontTarget = '';
var pinnedTarget = '';       // set when the user picks a card by hand
var lastPlaying = new Set();
var dotsKey = '';
var wheelAt = 0;
var volumeTimer = 0;
var volumePending = null;

function makeCard(target) {
  var el = document.createElement('section');
  el.className = 'media-card classic-box';
  el.dataset.target = target;
  el.dataset.depth = '3';
  if (!target) el.classList.add('empty');

  el.innerHTML = [
    '<div class="art-frame">',
    '  <img class="artwork hidden" alt="">',
    '  <div class="fallback-art">',
    '    <div class="fallback-moon"></div>',
    '    <div class="fallback-city"></div>',
    '    <div class="fallback-road"></div>',
    '  </div>',
    '  <div class="art-dither"></div>',
    '</div>',
    '<div class="media-info">',
    '  <div class="eyebrow"><span class="source-name">—</span><span class="state-tag">IDLE</span></div>',
    '  <div class="track">Nothing playing</div>',
    '  <div class="artist"></div>',
    '  <div class="progress-shell" title="Click or drag to seek"><div class="progress-fill"></div></div>',
    '  <div class="media-bottom">',
    '    <div class="controls">',
    '      <button type="button" data-act="prev" title="Previous">◀◀</button>',
    '      <button type="button" data-act="playpause" title="Play / pause">▶</button>',
    '      <button type="button" data-act="next" title="Next">▶▶</button>',
    '    </div>',
    '    <div class="volume">',
    '      <button type="button" data-act="mute" title="Mute system audio">♪</button>',
    '      <input class="vol" type="range" min="0" max="100" step="1" value="50" aria-label="Volume">',
    '    </div>',
    '    <div class="media-meta"><span class="elapsed">--:-- / --:--</span></div>',
    '  </div>',
    '</div>'
  ].join('');

  var rec = {
    target: target,
    el: el,
    art: el.querySelector('.artwork'),
    source: el.querySelector('.source-name'),
    tag: el.querySelector('.state-tag'),
    track: el.querySelector('.track'),
    artist: el.querySelector('.artist'),
    shell: el.querySelector('.progress-shell'),
    fill: el.querySelector('.progress-fill'),
    play: el.querySelector('[data-act="playpause"]'),
    elapsed: el.querySelector('.elapsed'),
    volume: el.querySelector('.vol'),
    mute: el.querySelector('[data-act="mute"]'),
    duration: 0,
    position: 0,
    updatedAt: Date.now(),
    state: 'stopped',
    artURL: '',
    scrubbing: false,
    seekedAt: 0
  };

  wireCard(rec);
  $('stack').appendChild(el);
  // Commit the depth-3 starting style so the card animates into place rather
  // than appearing already at its final depth.
  el.getBoundingClientRect();
  return rec;
}

function paintTimeline(rec) {
  var position = rec.position;
  if (rec.state === 'playing' && !rec.scrubbing) {
    position += (Date.now() - rec.updatedAt) / 1000;
  }

  if (rec.duration > 0) {
    position = Math.max(0, Math.min(rec.duration, position));
    var withHours = rec.duration >= 3600;
    rec.fill.style.width = (position / rec.duration * 100) + '%';
    rec.elapsed.textContent = fmtTime(position, withHours) + ' / ' + fmtTime(rec.duration, withHours);
  } else {
    rec.fill.style.width = '0%';
    rec.elapsed.textContent = '--:-- / --:--';
  }
}

function paintCard(rec, item) {
  var state = item.state || 'stopped';
  var duration = Number(item.duration) || 0;
  var position = Number(item.position) || 0;

  // A probe can race a seek: keep the local position briefly rather than
  // letting the bar snap back and forth.
  var justSeeked = Date.now() - rec.seekedAt < 1500;
  if (!justSeeked || Math.abs(position - rec.position) < 2) {
    rec.position = position;
    rec.updatedAt = Date.now();
  }
  rec.duration = duration;
  rec.state = state;

  rec.source.textContent = item.app || '—';
  rec.tag.textContent = state === 'playing' ? 'NOW PLAYING' : (state === 'paused' ? 'PAUSED' : 'IDLE');
  rec.track.textContent = item.track || 'Nothing playing';
  rec.artist.textContent = item.artist || '';
  rec.play.textContent = state === 'playing' ? '❚❚' : '▶';

  rec.shell.classList.toggle('disabled', duration <= 0);
  rec.shell.title = duration > 0
    ? 'Click or drag to seek'
    : 'Seeking needs the page to allow JavaScript from Apple Events';

  var url = item.artwork_url || '';
  if (url !== rec.artURL) {
    rec.artURL = url;
    rec.art.onload = function () { rec.art.classList.remove('hidden'); };
    rec.art.onerror = function () { rec.art.classList.add('hidden'); };
    if (url) {
      rec.art.classList.add('hidden');
      rec.art.src = url;
    } else {
      rec.art.removeAttribute('src');
      rec.art.classList.add('hidden');
    }
  }

  paintTimeline(rec);
}

function togglePlay(target) {
  var rec = cards.get(target);
  if (!rec || !target) return;

  if (rec.state === 'playing') {
    rec.position += (Date.now() - rec.updatedAt) / 1000;
    rec.state = 'paused';
  } else {
    rec.state = 'playing';
  }
  rec.updatedAt = Date.now();
  rec.play.textContent = rec.state === 'playing' ? '❚❚' : '▶';
  paintTimeline(rec);
  message({ cmd: 'playpause', target: target });
}

function sendVolume(level) {
  volumePending = level;
  if (volumeTimer) return;
  volumeTimer = setTimeout(function () {
    volumeTimer = 0;
    if (volumePending !== null) {
      message({ cmd: 'volume', arg: volumePending });
      volumePending = null;
    }
  }, 90);
}

function wireCard(rec) {
  var shell = rec.shell;
  var dragging = false;
  var downPosition = 0;

  function secondsAt(event) {
    if (!(rec.duration > 0)) return null;
    var rect = shell.getBoundingClientRect();
    if (!(rect.width > 0)) return null;
    var fraction = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width));
    return fraction * rec.duration;
  }

  function show(position) {
    rec.position = position;
    rec.updatedAt = Date.now();
    rec.seekedAt = Date.now();
    paintTimeline(rec);
  }

  shell.addEventListener('pointerdown', function (event) {
    var position = secondsAt(event);
    if (position === null) return;
    event.preventDefault();
    dragging = true;
    rec.scrubbing = true;
    downPosition = position;
    try { shell.setPointerCapture(event.pointerId); } catch (error) { /* ignore */ }
    show(position);
    message({ cmd: 'seekTo', arg: position, target: rec.target });
  });

  shell.addEventListener('pointermove', function (event) {
    if (!dragging) return;
    var position = secondsAt(event);
    if (position !== null) show(position);
  });

  function endScrub(event) {
    if (!dragging) return;
    dragging = false;
    rec.scrubbing = false;
    var position = secondsAt(event);
    if (position === null) return;
    show(position);
    // A plain click already sent this position on pointerdown.
    if (Math.abs(position - downPosition) > 0.6) {
      message({ cmd: 'seekTo', arg: position, target: rec.target });
    }
  }

  shell.addEventListener('pointerup', endScrub);
  shell.addEventListener('pointercancel', function () {
    dragging = false;
    rec.scrubbing = false;
  });

  rec.play.addEventListener('click', function () { togglePlay(rec.target); });

  rec.el.querySelector('[data-act="prev"]').addEventListener('click', function () {
    message({ cmd: 'prev', target: rec.target });
  });
  rec.el.querySelector('[data-act="next"]').addEventListener('click', function () {
    message({ cmd: 'next', target: rec.target });
  });

  rec.mute.addEventListener('click', function () { message({ cmd: 'mute' }); });

  rec.volume.addEventListener('input', function (event) {
    var level = Number(event.target.value);
    document.querySelectorAll('.vol').forEach(function (other) {
      if (other !== event.target && other !== document.activeElement) other.value = level;
    });
    sendVolume(level);
  });
}

function paintDots() {
  var host = $('stack-dots');
  var key = rosterTargets.join('|');
  if (key !== dotsKey) {
    dotsKey = key;
    host.innerHTML = '';
    rosterTargets.forEach(function (target) {
      var dot = document.createElement('button');
      dot.type = 'button';
      dot.className = 'dot';
      dot.dataset.target = target;
      dot.addEventListener('click', function () { promote(target); });
      host.appendChild(dot);
    });
  }

  var names = rosterTargets.map(function (target) {
    var rec = cards.get(target);
    return rec ? rec.track.textContent : 'Source';
  });
  Array.prototype.forEach.call(host.children, function (dot, index) {
    dot.classList.toggle('active', rosterTargets[index] === frontTarget);
    dot.title = names[index] || 'Source';
  });

  document.querySelector('.stack-nav').classList.toggle('solo', rosterTargets.length <= 1);
}

function applyOrder() {
  var order = [frontTarget].concat(rosterTargets.filter(function (target) {
    return target !== frontTarget;
  }));

  order.forEach(function (target, index) {
    var rec = cards.get(target);
    if (!rec) return;
    rec.el.dataset.depth = String(Math.min(index, 3));
  });

  paintDots();
}

function promote(target) {
  if (!rosterTargets.includes(target)) return;
  pinnedTarget = target;
  frontTarget = target;
  applyOrder();
}

function cycle(step) {
  if (rosterTargets.length < 2) return;
  var index = rosterTargets.indexOf(frontTarget);
  if (index < 0) index = 0;
  var next = (index + step + rosterTargets.length) % rosterTargets.length;
  promote(rosterTargets[next]);
}

function wireStackChrome() {
  $('stack-next').addEventListener('click', function () { cycle(1); });
  $('stack-prev').addEventListener('click', function () { cycle(-1); });

  $('stack').addEventListener('click', function (event) {
    if (event.target.closest('button[data-act]')) return;
    var card = event.target.closest('.media-card');
    if (!card) return;
    if (card.dataset.depth !== '0') promote(card.dataset.target);
  });

  $('stack').addEventListener('wheel', function (event) {
    if (rosterTargets.length < 2) return;
    event.preventDefault();
    var now = Date.now();
    if (now - wheelAt < 360) return;
    wheelAt = now;
    cycle(event.deltaY > 0 ? 1 : -1);
  }, { passive: false });
}

function updateMedia(payload) {
  var items = (payload && Array.isArray(payload.items)) ? payload.items : [];
  if (!items.length) items = [IDLE_ITEM];

  var targets = items.map(function (item) { return item.control_target || ''; });
  var byTarget = new Map();
  items.forEach(function (item, index) { byTarget.set(targets[index], item); });

  // Cards for sources that went away.
  Array.from(cards.keys()).forEach(function (target) {
    if (targets.includes(target)) return;
    var rec = cards.get(target);
    if (rec) rec.el.remove();
    cards.delete(target);
  });

  targets.forEach(function (target) {
    if (!cards.has(target)) cards.set(target, makeCard(target));
  });

  // A hand-picked card stays in front while it exists, unless something new
  // starts playing — then the user has clearly moved on.
  if (pinnedTarget && !targets.includes(pinnedTarget)) pinnedTarget = '';

  var playingNow = new Set();
  items.forEach(function (item) {
    if (item.state === 'playing') playingNow.add(item.control_target || '');
  });
  if (pinnedTarget) {
    playingNow.forEach(function (target) {
      if (!lastPlaying.has(target) && target !== pinnedTarget) pinnedTarget = '';
    });
  }
  lastPlaying = playingNow;

  rosterTargets = targets;
  if (pinnedTarget) {
    frontTarget = pinnedTarget;
  } else {
    // Trust the playing state rather than the payload order, so a push that
    // arrives mid-switch still surfaces the source that is actually running.
    var playingTarget = '';
    items.forEach(function (item, index) {
      if (!playingTarget && item.state === 'playing') playingTarget = targets[index];
    });
    frontTarget = playingTarget || targets[0];
  }
  if (!targets.includes(frontTarget)) frontTarget = targets[0];

  items.forEach(function (item, index) {
    var rec = cards.get(targets[index]);
    if (rec) paintCard(rec, item);
  });

  applyOrder();
}

/* ============================================================
   Weather
   ============================================================ */

function weatherMeta(code) {
  var map = {
    0: ['clear', 'Clear'], 1: ['partly', 'Mostly clear'], 2: ['partly', 'Partly cloudy'],
    3: ['cloud', 'Cloudy'], 45: ['fog', 'Fog'], 48: ['fog', 'Fog'],
    51: ['drizzle', 'Drizzle'], 53: ['drizzle', 'Drizzle'], 55: ['drizzle', 'Drizzle'],
    61: ['rain', 'Rain'], 63: ['rain', 'Rain'], 65: ['rain', 'Heavy rain'],
    71: ['snow', 'Snow'], 73: ['snow', 'Snow'], 75: ['snow', 'Heavy snow'],
    80: ['rain', 'Showers'], 81: ['rain', 'Showers'], 82: ['rain', 'Heavy showers'],
    95: ['storm', 'Thunderstorm']
  };
  return map[code] || ['cloud', 'Weather'];
}

function weatherSVG(type) {
  var cloud = '<path class="wx-fill" d="M24 72h47c13 0 23-8 23-19 0-10-8-18-19-19-4-11-15-18-29-18-16 0-29 10-32 24C6 42 1 49 1 58c0 8 4 14 10 18 4 3 8 4 13 4z"/>';
  var cloudOutline = '<path class="wx-fill wx-outline" d="M24 72h47c13 0 23-8 23-19 0-10-8-18-19-19-4-11-15-18-29-18-16 0-29 10-32 24C6 42 1 49 1 58c0 8 4 14 10 18 4 3 8 4 13 4z"/>';
  var icons = {
    clear: '<svg viewBox="0 0 100 100"><circle class="wx-fill" cx="50" cy="50" r="20"/><path class="wx-stroke" d="M50 8v14M50 78v14M8 50h14M78 50h14M20 20l10 10M70 70l10 10M20 80l10-10M70 30l10-10"/></svg>',
    partly: '<svg viewBox="0 0 100 100"><circle class="wx-fill" cx="32" cy="30" r="19"/><g transform="translate(14 18) scale(.82)">' + cloudOutline + '</g></svg>',
    cloud: '<svg viewBox="0 0 100 100">' + cloud + '</svg>',
    fog: '<svg viewBox="0 0 100 100">' + cloud + '<path class="wx-stroke" d="M16 78h68M10 90h64"/></svg>',
    drizzle: '<svg viewBox="0 0 100 100">' + cloud + '<path class="wx-stroke" d="M28 78l-3 10M50 78l-3 10M72 78l-3 10"/></svg>',
    rain: '<svg viewBox="0 0 100 100">' + cloud + '<path class="wx-stroke" d="M24 76l-5 15M46 76l-5 15M68 76l-5 15M90 76l-5 15"/></svg>',
    snow: '<svg viewBox="0 0 100 100">' + cloud + '<path class="wx-stroke" d="M25 82h14M32 75v14M58 82h14M65 75v14"/></svg>',
    storm: '<svg viewBox="0 0 100 100">' + cloud + '<path class="wx-fill" d="M53 68L39 89h13l-5 11l23-26H56l7-6z"/></svg>'
  };
  return icons[type] || icons.cloud;
}

function updateWeather(data) {
  if (!data) return;
  var code = Number(data.weather_code);

  if (code === -1) {
    $('weather-temp').textContent = '--°C';
    $('weather-text').textContent = 'Offline';
    $('location-name').textContent = data.location || 'LOCAL';
    $('weather-icon').innerHTML = weatherSVG('cloud');
    return;
  }

  var meta = weatherMeta(code);
  $('weather-icon').innerHTML = weatherSVG(meta[0]);
  $('weather-temp').textContent = Math.round(Number(data.temperature) || 0) + '°C';
  $('weather-text').textContent = meta[1];
  $('location-name').textContent = data.location || 'LOCAL';
}

/* ============================================================
   Provider usage
   ------------------------------------------------------------
   The native monitor already prices each message and buckets it
   by local day, so this only formats seven numbers per provider.
   ============================================================ */

var usageState = null;

function barDayLabel(index) {
  var date = new Date();
  date.setDate(date.getDate() - (6 - index));
  return date.toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric' });
}

function paintBars(host, values) {
  if (host.children.length !== values.length) {
    host.innerHTML = '';
    values.forEach(function (_, index) {
      var bar = document.createElement('div');
      bar.className = 'bar';
      host.appendChild(bar);
    });
  }

  var peak = 0;
  values.forEach(function (value) { peak = Math.max(peak, Number(value) || 0); });

  Array.prototype.forEach.call(host.children, function (bar, index) {
    var value = Math.max(0, Number(values[index]) || 0);
    var share = peak > 0 ? (value / peak) * 100 : 0;
    bar.style.height = share > 0 ? Math.max(3, share) + '%' : '2px';
    bar.classList.toggle('today', index === values.length - 1);
    bar.classList.toggle('empty', value <= 0);
    bar.title = barDayLabel(index) + ' · ' + tokens(value) + ' tokens';
  });
}

function paintProvider(provider) {
  if (!provider || !provider.id) return;
  var id = provider.id;
  var block = document.querySelector('.provider[data-provider="' + id + '"]');
  if (!block) return;

  var available = provider.available !== false;
  block.classList.toggle('unavailable', !available);

  $(id + '-today').textContent = available ? money(provider.today_cost) : '—';
  $(id + '-week').textContent = available ? money(provider.week_cost) : '—';
  $(id + '-tokens').textContent = available ? tokens(provider.today_tokens) + ' TOK' : '';
  $(id + '-sessions').textContent = available
    ? (provider.sessions_today || 0) + ' SESS'
    : (provider.note || '');
  block.title = provider.model ? provider.label + ' · ' + provider.model : provider.label;

  paintBars($(id + '-bars'), provider.tokens_by_day || []);
}

function paintUsage() {
  var data = usageState;
  if (!data || !Array.isArray(data.providers)) return;

  $('usage-total').textContent = '7D ' + money(data.total_week_cost);
  data.providers.forEach(paintProvider);
}

/* ============================================================
   Native entry points
   ============================================================ */

window.WokyintoshNative = {
  updateSystem: function (data) {
    $('cpu').textContent = Math.round(Number(data.cpu) || 0) + '%';
    $('ram').textContent = Math.round(Number(data.ram) || 0) + '%';

    var free = Number(data.ssd_free_gb) || 0;
    $('ssd').textContent = free >= 1024 ? (free / 1024).toFixed(1) + ' TB' : Math.round(free) + ' GB';

    $('cpu-bar').style.width = percent(data.cpu) + '%';
    $('ram-bar').style.width = percent(data.ram) + '%';
    $('ssd-bar').style.width = percent(data.disk_used_pct) + '%';
  },

  updateMedia: updateMedia,

  updateUsage: function (data) {
    usageState = data || null;
    paintUsage();
  },

  updateWeather: updateWeather,

  updateVolume: function (data) {
    var level = Math.round(Number(data.volume) || 0);
    document.querySelectorAll('.vol').forEach(function (slider) {
      if (slider !== document.activeElement) slider.value = level;
    });
    document.querySelectorAll('[data-act="mute"]').forEach(function (button) {
      button.classList.toggle('muted', !!data.muted);
      button.textContent = data.muted ? '∅' : '♪';
    });
  },

  applyTheme: function (name) { setTheme(name); },

  applyDesign: function (name) { setDesign(name); },

  applyClock: function (name) { setClock(name); },

  updateWallpaperTheme: function (palette) {
    if (!palette) return;
    if (document.documentElement.dataset.theme !== 'wallpaper') return;
    var style = document.documentElement.style;
    if (palette.ink) style.setProperty('--ink', palette.ink);
    if (palette.paper) style.setProperty('--paper', palette.paper);
    if (palette.paper2) style.setProperty('--paper2', palette.paper2);
    if (palette.white) style.setProperty('--white', palette.white);
  }
};

/* ---------- boot ---------- */

tickClock();
setInterval(function () {
  tickClock();
  // Drift the timeline forward between snapshots.
  cards.forEach(function (rec) {
    if (rec.state === 'playing' || rec.scrubbing) paintTimeline(rec);
  });
}, 1000);

setInterval(function () {
  cards.forEach(paintTimeline);
}, 400);

document.addEventListener('keydown', function (event) {
  var settings = $('settings');
  if (event.key === 'Escape') {
    settings.classList.add('hidden');
    return;
  }
  if (event.metaKey && event.key === ',') {
    event.preventDefault();
    settings.classList.toggle('hidden');
    return;
  }
  if (!settings.classList.contains('hidden')) return;

  if (event.code === 'Space') {
    if (event.target instanceof HTMLInputElement) return;
    event.preventDefault();
    togglePlay(frontTarget);
    return;
  }

  if (event.code === 'ArrowUp' || event.code === 'ArrowDown') {
    if (rosterTargets.length < 2) return;
    event.preventDefault();
    cycle(event.code === 'ArrowDown' ? 1 : -1);
    return;
  }

  if (event.code === 'ArrowLeft' || event.code === 'ArrowRight') {
    var rec = cards.get(frontTarget);
    if (!rec || !(rec.duration > 0)) return;
    event.preventDefault();
    var delta = event.code === 'ArrowRight' ? 5 : -5;
    var target = Math.max(0, Math.min(rec.duration - 1, rec.position + delta));
    rec.position = target;
    rec.updatedAt = Date.now();
    rec.seekedAt = Date.now();
    paintTimeline(rec);
    message({ cmd: 'seekTo', arg: target, target: frontTarget });
  }
});

wireTheme();
wireStackChrome();
updateMedia({ items: [] });

document.title = 'Wokyintosh — UI Ready';
