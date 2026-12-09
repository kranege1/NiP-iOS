const socket = io();
let revealedResults = false;
let screenVersion = 'NiP - V?';
const screenVersionEl = document.getElementById('screenVersion');

async function loadScreenVersion() {
  try {
    const res = await fetch('/api/version', { cache: 'no-store' });
    if (res.ok) {
      const data = await res.json();
      if (data && data.version) screenVersion = data.version;
    }
  } catch (e) {
    console.warn('[SCREEN] Version konnte nicht geladen werden', e);
  }
  if (screenVersionEl) screenVersionEl.textContent = screenVersion;
}

loadScreenVersion();

// Auto-refresh when coming back online after a disconnect (screen view)
let _screenWasOffline = false;
// --- Screen-Effekte: Übergänge und Fortschritt -------------------------
function ensureScreenFx() {
  if (document.getElementById('nip-screen-fx')) { return; }
  var style = document.createElement('style');
  style.id = 'nip-screen-fx';
  style.textContent = [
    '@keyframes nipFadeSlide{0%{opacity:0;transform:translateY(14px)}100%{opacity:1;transform:translateY(0)}}',
    '@keyframes nipRowIn{0%{opacity:0;transform:translateX(-12px)}100%{opacity:1;transform:translateX(0)}}',
    '@keyframes nipDots{0%,80%,100%{opacity:.25}40%{opacity:1}}',
    '.nip-fade-slide{animation:nipFadeSlide .45s cubic-bezier(.2,.9,.2,1) both}',
    '.nip-row-in{animation:nipRowIn .38s cubic-bezier(.2,.9,.2,1) both}',
    '.nip-progress{display:flex;align-items:center;gap:10px;font:600 20px -apple-system,system-ui,sans-serif;opacity:.9}',
    '.nip-progress .bar{height:8px;border-radius:4px;background:rgba(255,255,255,.16);flex:1;overflow:hidden}',
    '.nip-progress .bar>i{display:block;height:100%;border-radius:4px;background:linear-gradient(90deg,#ffd479,#ff9f43);transition:width .45s cubic-bezier(.2,.9,.2,1)}',
    '.nip-progress .dots span{display:inline-block;width:6px;height:6px;margin-left:4px;border-radius:50%;background:#fff;animation:nipDots 1.2s infinite}',
    '.nip-progress .dots span:nth-child(2){animation-delay:.2s}',
    '.nip-progress .dots span:nth-child(3){animation-delay:.4s}',
    '@keyframes nipRealPulse{0%,100%{box-shadow:0 0 0 1px rgba(74,222,128,.5)}50%{box-shadow:0 0 0 3px rgba(74,222,128,.95),0 0 28px rgba(74,222,128,.45)}}',
    '.nip-real-pulse{animation:nipRealPulse 1.8s ease-in-out infinite}',
    '@keyframes nipIdle{0%,100%{opacity:.45}50%{opacity:1}}',
    '.nip-idle{animation:nipIdle 1.6s ease-in-out infinite;font:600 18px -apple-system,system-ui,sans-serif}'
  ].join('');
  document.head.appendChild(style);
}

function showProgress(label, done, total) {
  ensureScreenFx();
  if (revealedResults) { return; }
  var percent = total > 0 ? Math.round((done / total) * 100) : 0;
  answersContainer.innerHTML =
    '<div class="nip-progress" style="flex-direction:column;align-items:stretch;gap:8px">' +
      '<div style="display:flex;justify-content:space-between;align-items:baseline">' +
        '<span>' + safeText(label) + '</span>' +
        '<span style="font-variant-numeric:tabular-nums">' + done + ' / ' + total + '</span>' +
      '</div>' +
      '<div class="bar"><i style="width:' + percent + '%"></i></div>' +
    '</div>';
}

function showVotingProgress(done, total) {
  ensureScreenFx();
  if (!answersContainer || !answersContainer.parentNode) { return; }
  var el = document.getElementById('nip-voting-progress');
  if (!el) {
    el = document.createElement('div');
    el.id = 'nip-voting-progress';
    el.style.cssText = 'margin:10px 0;padding:10px 14px;border-radius:12px;' +
      'background:rgba(255,255,255,.06);border:1px solid rgba(255,255,255,.1);';
    answersContainer.parentNode.insertBefore(el, answersContainer.nextSibling);
  }
  var percent = total > 0 ? Math.round((done / total) * 100) : 0;
  el.innerHTML =
    '<div style="display:flex;justify-content:space-between;align-items:baseline;' +
    'font:600 18px -apple-system,system-ui,sans-serif;margin-bottom:8px">' +
      '<span>Abgestimmt</span><span style="font-variant-numeric:tabular-nums">' + done + ' / ' + total + '</span>' +
    '</div>' +
    '<div class="bar" style="height:8px;border-radius:4px;background:rgba(255,255,255,.16);overflow:hidden">' +
      '<i style="display:block;height:100%;width:' + percent + '%;border-radius:4px;' +
      'background:linear-gradient(90deg,#ffd479,#ff9f43);transition:width .45s cubic-bezier(.2,.9,.2,1)"></i>' +
    '</div>';
}

function clearVotingProgress() {
  var el = document.getElementById('nip-voting-progress');
  if (el) { el.remove(); }
}

function animateQuestion() {
  if (!currentQuestionEl) { return; }
  var card = currentQuestionEl.closest('section') || currentQuestionEl.parentElement;
  if (!card) { return; }
  card.classList.remove('nip-fade-slide');
  void card.offsetWidth;
  card.classList.add('nip-fade-slide');
}

socket.on('disconnect', () => {
  console.warn('[SCREEN] Socket disconnected – will refresh on reconnect');
  _screenWasOffline = true;
});
document.addEventListener('DOMContentLoaded', function () {
  var box = document.getElementById('answersContainer');
  if (box && !box.textContent.trim()) {
    box.innerHTML = '<div class="nip-idle">Warte auf die erste Frage der Spielleitung …</div>';
  }
});

socket.on('connect', () => {
  if (_screenWasOffline) {
    console.log('[SCREEN] Reconnected – refreshing page');
    _screenWasOffline = false;
    try { location.reload(); } catch (e) { /* ignore */ }
    return; // stop further handler work on this tick
  }
});

// Client-side color palette + deterministic picker (matches server & main app)
const SCREEN_COLOR_PALETTE = ['#e91e63','#9c27b0','#3f51b5','#03a9f4','#009688','#8bc34a','#ff9800','#795548','#607d8b','#f44336'];
function getColorForName(name) {
    if (!name) return SCREEN_COLOR_PALETTE[0];
    // check lastPlayers for color field first
    if (Array.isArray(lastPlayers)) {
      const found = lastPlayers.find(p => p && p.name === name);
      if (found && found.color) return found.color;
    }
    // fallback: first palette color only; server is authoritative
    return SCREEN_COLOR_PALETTE[0];
}

function sortPlayersForDisplay(list) {
  if (!Array.isArray(list)) return [];
  const norm = entry => {
    const raw = (typeof entry === 'string') ? entry : (entry && entry.name) || '';
    return raw.replace(/\s*\(offline\)\s*$/i, '');
  };
  const isBot = entry => {
    if (entry && typeof entry === 'object' && Object.prototype.hasOwnProperty.call(entry, 'isBot')) return !!entry.isBot;
    return norm(entry).trim().startsWith('#');
  };
  const clean = entry => norm(entry).replace(/^#/, '').trim().toLowerCase();
  return [...list].sort((a, b) => {
    const botA = isBot(a);
    const botB = isBot(b);
    if (botA !== botB) return botA ? 1 : -1;
    const ca = clean(a);
    const cb = clean(b);
    if (ca < cb) return -1;
    if (ca > cb) return 1;
    return 0;
  });
}

const SCREEN_SEQ_KEY = 'np_last_seq_screen';
let screenLastSeq = Number(localStorage.getItem(SCREEN_SEQ_KEY) || '0') || 0;
function persistScreenSeq(seq) {
  screenLastSeq = Math.max(screenLastSeq, Number(seq) || 0);
  localStorage.setItem(SCREEN_SEQ_KEY, String(screenLastSeq));
}

function safeText(t){ return (t===undefined || t===null) ? '' : String(t); }

// Log and request to be a screen view when connected
document.addEventListener('DOMContentLoaded', function () {
  var box = document.getElementById('answersContainer');
  if (box && !box.textContent.trim()) {
    box.innerHTML = '<div class="nip-idle">Warte auf die erste Frage der Spielleitung …</div>';
  }
});

socket.on('connect', () => {
  console.log('[SCREEN] socket connected', socket.id);
  socket.emit('screenConnect', { lastSeenSeq: screenLastSeq });
  console.log('[SCREEN] emitted screenConnect');
});

socket.on('_seq', (seq) => {
  persistScreenSeq(seq);
});

const currentQuestionEl = document.getElementById('currentQuestion');
const currentAreaEl = document.getElementById('currentArea');
const playersList = document.getElementById('playersList');
const answersContainer = document.getElementById('answersContainer');
const votesBox = document.getElementById('votesBox');
const votesPre = document.getElementById('votesPre');
const pointsBox = document.getElementById('pointsBox');
const pointsPre = document.getElementById('pointsPre');

let lastLettered = null; // store last shown answers [{letter,text}]
let lastVotes = {};
let lastRealIndex = -1;
let lastRealGuessers = [];
let lastQuestionText = '';
let playerPoints = {};
let lastPlayers = [];
let lastSubmitted = [];
let lastAdminHasReal = false;

socket.on('noGame', () => {
  console.log('[SCREEN] event noGame');
  currentQuestionEl.textContent = 'Kein laufendes Spiel';
});

socket.on('updateSubmitted', ({ players, submitted, adminHasRealAnswer }) => {
  console.log('[SCREEN] event updateSubmitted', { players, submitted, adminHasRealAnswer });
  // players: [{name, offline, color?}] or list of names
  const normalizedRaw = (players && players.length && typeof players[0] === 'object') ? players : (players || []).map(n => ({ name: n }));
  const normalized = sortPlayersForDisplay(normalizedRaw);
  lastPlayers = normalized;
  lastSubmitted = submitted || [];
  lastAdminHasReal = !!adminHasRealAnswer;
  renderPlayersActions(normalized, lastSubmitted, lastVotes, lastAdminHasReal);
  
  // Zeige Antworten nur, wenn ALLE Spieler eingegeben haben.
  // Nach dem Aufdecken darf dieser Zwischenstand die Ergebnisse nicht mehr überschreiben.
  const allSubmitted = normalized.length > 0 && normalized.every(p => lastSubmitted.includes(p.name));
  if (revealedResults) {
    return;
  }
  if (allSubmitted && lastLettered && lastLettered.length > 0) {
    renderAnswersWithVotes();
  } else if (!allSubmitted) {
    var totalPlayers = normalized.length;
    var answered = normalized.filter(function (p) { return lastSubmitted.includes(p.name); }).length;
    showProgress('Antworten eingegangen', answered, totalPlayers);
  }
});

// When voting starts, capture player names to keep vote flags in sync even if updateSubmitted was missed
socket.on('votingStarted', (data = {}) => {
  console.log('[SCREEN] event votingStarted', data);
  if (Array.isArray(data.lettered) && data.lettered.length) {
    lastLettered = data.lettered.map(function (a) {
      return {
        letter: a.letter,
        text: a.text,
        name: (a.name && a.name !== 'Echte Definition') ? a.name : ''
      };
    });
    revealedResults = false;
    renderAnswersWithVotes();
  }
  const playerNames = Array.isArray(data.playerNames) ? data.playerNames.filter(Boolean) : [];
  if (playerNames.length) {
    // Keep existing lastPlayers if available (they have colors); only update names
    if (!lastPlayers || lastPlayers.length === 0) {
      lastPlayers = sortPlayersForDisplay(playerNames.map(n => ({ name: n })));
    }
    renderPlayersActions(lastPlayers, lastSubmitted, lastVotes, lastAdminHasReal);
  }
});

function renderPlayersActions(players, submitted, votes = {}, adminHasReal = false) {
  const sortedPlayers = sortPlayersForDisplay(players || []);
  if (!sortedPlayers || sortedPlayers.length === 0) {
    playersList.innerHTML = 'Warte auf Spieler...';
    return;
  }

  const playerItems = sortedPlayers.map(p => {
    const raw = typeof p === 'string' ? p : (p && p.name) || '';
    const baseName = raw.replace(/\s*\(offline\)\s*$/i, '');
    const hasOfflineTag = /\(offline\)/i.test(raw);
    const offline = typeof p === 'object' ? !!p.offline : hasOfflineTag;
    const display = offline && !hasOfflineTag ? `${baseName} (offline)` : raw || baseName;
    const color = (typeof p === 'object' && p.color) ? p.color : undefined;
    return { name: baseName, display, offline, color };
  });

  const tableHead = `<table class="actions-table"><thead><tr>
      <th>Spieler</th>
      <th class="vertical"><span class="rotated-label">Punkte</span></th>
      <th class="vertical"><span class="rotated-label">Gesendet</span></th>
      <th class="vertical"><span class="rotated-label">Abgestimmt</span></th>
  </tr></thead><tbody>`;

  // Admin row (show admin sent flag) — screen is read-only but we display status
  let adminRow = '';
  if (typeof adminHasReal !== 'undefined') {
    const adminSentHtml = `<span class="${adminHasReal ? 'status-yes' : 'status-no'}">${adminHasReal ? '✔' : '✖'}</span>`;
    adminRow = `<tr style="background:#222;"><td class="name-cell"><strong>Admin</strong></td><td class="points-cell">-</td><td class="status-cell">${adminSentHtml}</td><td class="status-cell">-</td></tr>`;
  }

  const rows = playerItems.map(p => {
    const sent = submitted.includes(p.name);
    const voted = !!votes && Object.prototype.hasOwnProperty.call(votes, p.name);
    const points = playerPoints[p.name] || 0;
    const sentHtml = `<span class="${sent ? 'status-yes' : 'status-no'}">${sent ? '✔' : '✖'}</span>`;
    const voteHtml = `<span class="${voted ? 'status-yes' : 'status-no'}">${voted ? '✔' : '✖'}</span>`;
    const color = (p && p.color) ? p.color : getColorForName(p.name);
    return `<tr><td class="name-cell"><span style="color:${color}">${p.display}</span></td><td class="points-cell">${points}</td><td class="status-cell">${sentHtml}</td><td class="status-cell">${voteHtml}</td></tr>`;
  }).join('');

  const tableFoot = `</tbody></table>`;
  const html = tableHead + adminRow + rows + tableFoot;

  const allSent = playerItems.length > 0 && playerItems.every(p => submitted.includes(p.name));
  const allVoted = playerItems.length > 0 && playerItems.every(p => votes && Object.prototype.hasOwnProperty.call(votes, p.name));
  const statusParts = [];
  if (allSent) statusParts.push('<span class="badge success">✔ Alle gesendet</span>');
  if (allVoted) statusParts.push('<span class="badge info">🗳 Alle abgestimmt</span>');
  const statusHtml = statusParts.length ? `<div class="actions-status">${statusParts.join(' ')}</div>` : '';

  playersList.innerHTML = html + statusHtml;

  // If screen should play sounds? keep screen silent — admin sounds remain in admin UI
}

socket.on('updatePlayers', (list) => {
  // Store player data including colors for rendering
  lastPlayers = sortPlayersForDisplay(list || []);
  if (lastSubmitted.length > 0 || Object.keys(lastVotes).length > 0) {
    renderPlayersActions(lastPlayers, lastSubmitted, lastVotes, lastAdminHasReal);
  }
});

socket.on('questionSent', (data) => {
  console.log('[SCREEN] event questionSent', data);
  const q = (typeof data === 'string') ? data : (data.question || '');
  const area = (typeof data === 'object') ? (data.area || '') : '';
  const activityPlayer = (typeof data === 'object') ? (data.activityPlayer || null) : null;
  const areaLower = String(area || '').toLowerCase();
  const isActivityArea = areaLower.includes('activity');
  const isSprachenArea = areaLower.includes('sprachen');

  // Immer die echte Frage zeigen – der Screen soll mitlaufen können.
  currentQuestionEl.textContent = safeText(q) || '— keine Frage —';
  lastQuestionText = currentQuestionEl.textContent;
  animateQuestion();
  clearVotingProgress();
  currentAreaEl.textContent = area ? '' + area : '';
  answersContainer.innerHTML = '— warte auf Antworten —';
  revealedResults = false;
  lastLettered = null;
  lastVotes = {};
  votesBox.style.display = 'none';
  if (pointsBox) pointsBox.style.display = 'none';

  // If ACTIVITY round, show selection overlay on screen as well
  const isActivityWithPlayer = (isActivityArea || !!activityPlayer) && !!activityPlayer;
  if (isActivityWithPlayer) {
    try {
      const fromPayload = (data && Array.isArray(data.activityCandidates)) ? data.activityCandidates : null;
      const playersArr = fromPayload && fromPayload.length
        ? fromPayload
        : (lastPlayers && lastPlayers.length) ? lastPlayers.map(p => (p && p.name) || (typeof p === 'string' ? p : '')) : [];
      const winner = activityPlayer && activityPlayer.name ? activityPlayer.name : null;
      showActivitySelection(playersArr, winner);
    } catch (e) { console.warn('[SCREEN] activity overlay failed', e); }
  }
});

// Activity selection overlay logic for screen
function showActivitySelection(players, winnerName) {
  const overlay = document.getElementById('activitySelectOverlay');
  const ticker = document.getElementById('activitySelectTicker');
  if (!overlay || !ticker) return;

  const items = (Array.isArray(players) && players.length) ? players.filter(Boolean) : [];
  if (!items.length && winnerName) items.push(winnerName);
  if (!items.length) return;

  overlay.classList.add('show');
  overlay.setAttribute('aria-hidden', 'false');
  ticker.classList.remove('winner');
  ticker.classList.add('fast');

  let idx = 0;
  ticker.textContent = items[0];
  ticker.style.color = getColorForName(items[0]);
  let interval = 80;
  let spins = 40 + Math.floor(Math.random() * 20);
  let step = 0;
  const timer = setInterval(() => {
    idx = (idx + 1) % items.length;
    ticker.textContent = items[idx];
    ticker.style.color = getColorForName(items[idx]);
    step += 1;
    if (step > spins * 0.6) interval += Math.floor((step - spins * 0.6) / 2);
    if (step >= spins) {
      clearInterval(timer);
      const final = winnerName && items.includes(winnerName) ? winnerName : items[Math.floor(Math.random() * items.length)];
      ticker.textContent = final;
      ticker.style.color = getColorForName(final);
      ticker.classList.remove('fast');
      ticker.classList.add('winner');
    }
  }, interval);

  const onClose = () => {
    overlay.classList.remove('show');
    overlay.setAttribute('aria-hidden', 'true');
    ticker.classList.remove('winner');
  };

  const observer = new MutationObserver(() => {
    if (ticker.classList.contains('winner')) {
      observer.disconnect();
    }
  });
  observer.observe(ticker, { attributes: true, attributeFilter: ['class'] });
}

socket.on('showAllAnswers', (lettered) => {
  console.log('[SCREEN] event showAllAnswers', lettered);
  // lettered: [{letter, text}]
  lastLettered = lettered || [];
  
  // Zeige Antworten nur, wenn alle Spieler eingegeben haben
  const allSubmitted = lastPlayers.length > 0 && lastPlayers.every(p => lastSubmitted.includes(p.name));
  if (allSubmitted) {
    renderAnswersWithVotes();
  } else {
    console.log('[SCREEN] showAllAnswers empfangen, aber nicht alle haben gesendet - warte noch');
    answersContainer.innerHTML = '— warte auf alle Antworten —';
  }
});

socket.on('revealAnswers', (data) => {
  const { lettered, realIndex } = data || {};
  revealedResults = true;
  lastRealIndex = (typeof realIndex === 'number') ? realIndex : -1;
  lastRealGuessers = Array.isArray(data && data.realGuesses) ? data.realGuesses : [];
  clearVotingProgress();
  console.log('[SCREEN] event revealAnswers', { lettered, realIndex });
  // Show answers with indicator for real; display which players submitted which answer
  // preserve submitter names if present (some server emissions include `name`)
    lastLettered = (lettered || []).map((a, i) => ({
      letter: a.letter,
      text: a.text,
      name: (a.name && a.name !== 'Echte Definition') ? a.name : (a.submitterName && a.submitterName !== 'Echte Definition' ? a.submitterName : ''),
      isReal: (typeof realIndex === 'number' && i === realIndex)
    }));
  // hide vote-counts area (we'll show submitter names instead)
  if (votesBox) votesBox.style.display = 'none';
  try {
    renderAnswersWithVotes(realIndex, true);
  } catch (error) {
    console.error('[SCREEN] render failed', error);
    var fallback = '';
    (lastLettered || []).forEach(function (a) {
      fallback += '<div style="padding:6px 0;">' + a.letter + ': ' + safeText(a.text) + '</div>';
    });
    answersContainer.innerHTML = fallback || ('Renderfehler: ' + (error && error.message));
  }
});

socket.on('votingUpdate', (payload) => {
  try {
    if (!revealedResults) {
      var progressNames = lastPlayers ? lastPlayers.map(function (p) { return p.name; }) : [];
      var progressVotes = (payload && payload.votes) ? payload.votes : {};
      var votedCount = progressNames.filter(function (n) { return progressVotes[n]; }).length;
      if (progressNames.length) { showVotingProgress(votedCount, progressNames.length); }
    }
  } catch (error) { }
  console.log('[SCREEN] event votingUpdate', { payload, lastPlayersLength: lastPlayers.length });
  const voteMap = payload && typeof payload === 'object' && payload.votes ? payload.votes : (payload || {});
  const playerNames = payload && Array.isArray(payload.playerNames) ? payload.playerNames.filter(Boolean) : [];
  const playerObjs = payload && Array.isArray(payload.players) ? payload.players : [];
  console.log('[SCREEN] votingUpdate parsed', { votes: Object.keys(voteMap).length, playerNames });
  lastVotes = voteMap || {};
  if (votesBox) votesBox.style.display = 'block';
  renderAnswersWithVotes();
  // Use lastPlayers with colors if available, otherwise fall back to playerNames
  if (playerObjs.length) {
    lastPlayers = playerObjs;
  } else if ((!lastPlayers || lastPlayers.length === 0) && playerNames.length) {
    lastPlayers = playerNames.map(n => ({ name: n }));
  }
  const tablePlayers = (lastPlayers && lastPlayers.length)
    ? lastPlayers
    : (playerObjs.length ? playerObjs : (playerNames.length ? playerNames.map(n => ({ name: n })) : Object.keys(lastVotes || {}).map(name => ({ name }))));
  console.log('[SCREEN] rendering actions table with', { playerCount: tablePlayers.length, voteCount: Object.keys(lastVotes).length });
  renderPlayersActions(tablePlayers, lastSubmitted, lastVotes, lastAdminHasReal);
});

socket.on('pointsUpdate', (points) => {
  console.log('[SCREEN] event pointsUpdate', points);
  playerPoints = points || {};
  // update actions table to reflect points
  renderPlayersActions(lastPlayers, lastSubmitted, lastVotes, lastAdminHasReal);
});

function voterInitials(name) {
  const clean = String(name || '').replace(/^[*#]+/, '').trim();
  const parts = clean.split(/\s+/).filter(Boolean);
  if (parts.length >= 2) { return (parts[0][0] + parts[1][0]).toUpperCase(); }
  return clean.slice(0, 2).toUpperCase();
}

function ensureScreenStyles() {
  if (document.getElementById('nip-screen-style')) { return; }
  const style = document.createElement('style');
  style.id = 'nip-screen-style';
  style.textContent =
    '.author-chip{display:inline-flex;align-items:center;justify-content:center;min-width:30px;' +
    'padding:2px 6px;margin-right:6px;border-radius:7px;background:rgba(255,255,255,.10);' +
    'font:600 12px -apple-system,system-ui,sans-serif;letter-spacing:.04em;vertical-align:middle;}' +
    '.vote-initial{display:inline-flex;align-items:center;justify-content:center;min-width:24px;height:22px;' +
    'padding:0 5px;border-radius:6px;background:rgba(255,255,255,.12);' +
    'font:600 11px -apple-system,system-ui,sans-serif;letter-spacing:.04em;}';
  document.head.appendChild(style);
}

function staggerOptions(reveal) {
  try {
    ensureScreenFx();
    var rows = answersContainer ? answersContainer.children : null;
    if (!rows) { return; }
    Array.prototype.forEach.call(rows, function (row, index) {
      row.style.animation = 'none';
      void row.offsetWidth;
      row.style.animation = 'nipRowIn .38s cubic-bezier(.2,.9,.2,1) ' + (index * 0.055) + 's both';
    });
  } catch (error) { }
}

function renderAnswersWithVotes(realIndex, reveal = false) {
  ensureScreenStyles();
  if (!lastLettered || lastLettered.length === 0) {
    answersContainer.innerHTML = '— noch keine Antworten —';
    return;
  }

  // count votes per letter (only used when not in reveal mode)
  const counts = {};
  if (!reveal) Object.values(lastVotes || {}).forEach(l => { counts[l] = (counts[l] || 0) + 1; });

  answersContainer.innerHTML = '';
  lastLettered.forEach((a, i) => {
    const container = document.createElement('div');
    container.style.display = 'flex';
    container.style.alignItems = 'flex-start';
    container.style.gap = '12px';
    container.style.marginBottom = '8px';

    const pre = document.createElement('pre');
    pre.style.flex = '1';
    pre.style.margin = '0';
    const isRealAnswer = (typeof realIndex === 'number' && i === realIndex);
    const mark = isRealAnswer ? ' ★' : '';
    
    // Grüne Markierung für richtige Antwort
    if (isRealAnswer) {
      pre.classList.add('correct-answer');
    }

    if (reveal) {
      const submitter = a.name ? (a.name) : '';
      const color = isRealAnswer ? '#fff' : (submitter ? getColorForName(submitter) : '#fff');
      const authorChip = submitter
        ? '<span class="author-chip" style="color:' + color + '">' + voterInitials(submitter) + '</span>'
        : '<span class="author-chip" style="color:#34C759">ECHT</span>';
      pre.innerHTML = '<span class="letter" style="color:' + color + '">' + a.letter + '</span>'
        + authorChip + ' ' + safeText(a.text) + mark;
      
      // Show voter stickers in reveal mode
      const votersDiv = document.createElement('div');
      votersDiv.style.display = 'flex';
      votersDiv.style.flexWrap = 'wrap';
      votersDiv.style.gap = '6px';
      votersDiv.style.alignItems = 'center';
      votersDiv.style.minWidth = '60px';
      
      const votesForThis = Object.entries(lastVotes || {})
        .filter(([, letter]) => letter === a.letter)
        .map(([voterName]) => voterName);
      
      if (votesForThis.length > 0) {
        votesForThis.forEach((voter) => {
          const badge = document.createElement('span');
          badge.title = voter;
          badge.className = 'vote-initial';
          badge.textContent = voterInitials(voter);
          badge.style.color = getColorForName(voter);
          votersDiv.appendChild(badge);
        });
      }
      
      container.appendChild(pre);
      container.appendChild(votersDiv);
      answersContainer.appendChild(container);
    } else {
      // Vor der Auflösung: nur Buchstabe und Text – keine Autoren, keine
      // Stimmzahlen (die echte Antwort hätte sonst kein Autor und würde auffallen).
      pre.innerHTML = '<span class="letter">' + a.letter + '</span> ' + safeText(a.text);
      answersContainer.appendChild(pre);
    }
    if (isRealAnswer) { container.classList.add('nip-real-pulse'); }
  });
  staggerOptions(reveal);
  fitLiveAnswers();
}

function fitLiveAnswers() {
  if (!answersContainer) { return; }
  var items = answersContainer.querySelectorAll('pre');
  if (!items.length) { return; }
  // Erst auf Standard zurücksetzen, dann bei Bedarf schrittweise verdichten
  items.forEach(function (el) {
    el.style.fontSize = '';
    el.style.padding = '';
    el.style.margin = '';
  });
  var steps = [
    { font: 'clamp(14px,1.6vw,19px)', pad: '5px 10px', margin: '2px 0' },
    { font: 'clamp(13px,1.35vw,16px)', pad: '4px 9px', margin: '2px 0' },
    { font: 'clamp(12px,1.15vw,14px)', pad: '3px 8px', margin: '1px 0' }
  ];
  for (var i = 0; i < steps.length; i++) {
    if (answersContainer.scrollHeight <= answersContainer.clientHeight + 2) { break; }
    var s = steps[i];
    items.forEach(function (el) {
      el.style.fontSize = s.font;
      el.style.padding = s.pad;
      el.style.margin = s.margin;
    });
  }
}
window.addEventListener('resize', fitLiveAnswers);

socket.on('roundEnded', () => {
  console.log('[SCREEN] event roundEnded');
  currentQuestionEl.textContent = '— Runde beendet —';
  currentAreaEl.textContent = '';
  // clear answers and hide vote/points displays
  lastLettered = null;
  lastVotes = {};
  if (answersContainer) answersContainer.innerHTML = '';
  if (votesBox) votesBox.style.display = 'none';
  if (pointsBox) pointsBox.style.display = 'none';
});

// Fallback logging
socket.on('connect_error', (err) => console.error('[SCREEN] Socket connect error', err));

console.log('Screen client loaded (script evaluated)');

// Reload button in header (top-right)
const reloadBtn = document.getElementById('reloadBtn');
if (reloadBtn) {
  reloadBtn.addEventListener('click', () => {
    location.reload();
  });
}

// Vorlese-Knopf: Frage + Antworten werden satzweise vom Host gestreamt.
(function setupReadAllButton() {
  var queue = [];
  var playing = false;
  var expected = 0;
  var playButton = null;

  function setLabel(text) {
    if (playButton) { playButton.textContent = text; }
  }

  function setHint(text) {
    var hint = document.getElementById('nip-read-hint');
    if (hint) { hint.textContent = text || ''; }
  }

  function playNext() {
    if (queue.length === 0) {
      playing = false;
      setLabel('🔊 Vorlesen');
      return;
    }
    playing = true;
    var item = queue.shift();
    setLabel('Liest vor …');
    var audio = new Audio(item.url);
    activeAudio = audio;
    audio.onended = playNext;
    audio.onerror = playNext;
    audio.play().catch(playNext);
  }

  function enqueue(url, reason, index) {
    if (reason) { setHint('Systemstimme (' + reason + ')'); }
    queue.push({ url: url });
    if (index === 0) { setHint(''); }
    if (!playing) { playNext(); }
  }

  function mount() {
    var reload = document.getElementById('reloadBtn');
    if (!reload || document.getElementById('nip-read-all')) { return; }

    var button = document.createElement('button');
    button.id = 'nip-read-all';
    button.type = 'button';
    button.textContent = '🔊 Vorlesen';
    button.style.cssText = 'margin-right:8px;padding:8px 12px;border-radius:10px;' +
      'border:1px solid rgba(255,255,255,.25);background:rgba(255,255,255,.08);' +
      'color:#fff;font:600 14px -apple-system,system-ui,sans-serif;';
    reload.parentNode.insertBefore(button, reload);
    playButton = button;

    if (!document.getElementById('nip-read-hint')) {
      var hint = document.createElement('div');
      hint.id = 'nip-read-hint';
      hint.style.cssText = 'font:500 11px -apple-system,system-ui,sans-serif;color:rgba(255,180,120,.95);' +
        'margin-top:4px;text-align:right;';
      reload.parentNode.insertBefore(hint, reload.nextSibling);
    }

    // Chunks vom Server einsammeln
    socket.on('scoreReveal', function (payload) {
    try { window.nipShowScoreReveal(payload || {}); } catch (error) { }
  });

  // Punkte-Overlay schließen, sobald weitergegangen wird.
  ['questionSent', 'adminReset', 'fullReset'].forEach(function (eventName) {
    socket.on(eventName, function () {
      try { if (window.nipHideScoreReveal) { window.nipHideScoreReveal(); } } catch (error) { }
    });
  });

  socket.on('speakChunk', function (payload) {
      if (!payload || payload.error) { return; }
      if (payload.reason) { setHint('Systemstimme (' + payload.reason + ')'); }
      if (payload.url) { enqueue(payload.url, '', payload.index); }
    });

    socket.on('speakDone', function () {
      if (!playing && queue.length === 0) { setLabel('🔊 Vorlesen'); }
    });

    var isReading = false;
    var activeAudio = null;

    function stopReading(hintText) {
      queue = [];
      playing = false;
      isReading = false;
      if (activeAudio) {
        try { activeAudio.pause(); } catch (error) { }
        activeAudio = null;
      }
      setLabel('🔊 Vorlesen');
      if (hintText) { setHint(hintText); }
    }

    button.addEventListener('click', function () {
      // Zweiter Druck: Vorlesen stoppen.
      if (isReading) {
        fetch('/api/speak/all?stop=1').catch(function () { });
        stopReading('Vorlesen gestoppt');
        return;
      }
      queue = [];
      playing = false;
      isReading = true;
      setLabel('Liest vor … (nochmal zum Stoppen)');
      setHint('');
      fetch('/api/speak/all?lang=de-DE').then(function (response) {
        return response.json();
      }).then(function (data) {
        if (data && data.blocked === 'sprachen') {
          stopReading('In SPRACHEN wird der Satz nur über die Sprachknöpfe gelesen.');
          return;
        }
        if (data && data.local) {
          setLabel('Liest vor … (nochmal zum Stoppen)');
          setHint('');
          return;
        }
        if (!data || !data.streaming) {
          stopReading('Vorlesen nicht verfügbar');
        }
      }).catch(function () {
        stopReading('Vorlesen fehlgeschlagen');
      });
    });

    // Server-Stopp (z. B. vom Host) oder neue Frage beendet das Vorlesen.
    socket.on('speakStop', function () { stopReading(''); });
    ['questionSent', 'votingStarted', 'adminReset', 'fullReset'].forEach(function (name) {
      socket.on(name, function () { if (isReading) { stopReading(''); } });
    });

  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', mount);
  } else {
    mount();
  }
})();

// Punkte-Animation 2.0: Liste aller Spieler, neue Punkte krachen in die alten.
(function setupScoreReveal() {
  var overlay = null;
  var canvas = null;
  var ctx2d = null;
  var particles = [];
  var rafId = null;
  var audioCtx = null;
  var timers = [];

  function ensureAudio() {
    if (!audioCtx) {
      try {
        var Ctx = window.AudioContext || window.webkitAudioContext;
        if (Ctx) { audioCtx = new Ctx(); }
      } catch (e) { audioCtx = null; }
    }
    if (audioCtx && audioCtx.state === 'suspended') {
      try { audioCtx.resume(); } catch (e) {}
    }
    return audioCtx;
  }

  function tone(freq, start, dur, gainValue, type) {
    var ctx = ensureAudio();
    if (!ctx) { return; }
    var osc = ctx.createOscillator();
    var gain = ctx.createGain();
    osc.type = type || 'sine';
    var t0 = ctx.currentTime + start;
    osc.frequency.setValueAtTime(freq, t0);
    osc.frequency.exponentialRampToValueAtTime(Math.max(40, freq * 0.985), t0 + dur);
    gain.gain.setValueAtTime(0.0001, t0);
    gain.gain.exponentialRampToValueAtTime(gainValue || 0.16, t0 + 0.02);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(t0);
    osc.stop(t0 + dur + 0.05);
  }


  // ---------------------------------------------------------------
  // Kurze, gemeinfreie Melodien für den Sieger-/Punkte-Screen
  // (max. ~10 s, als Klavier-/Celesta-Synthese)
  // ---------------------------------------------------------------
  var NOTE_INDEX = { C: 0, 'C#': 1, D: 2, 'D#': 3, E: 4, F: 5, 'F#': 6, G: 7, 'G#': 8, A: 9, 'A#': 10, B: 11 };

  function noteFreq(name) {
    var match = /^([A-G]#?)(-?\d)$/.exec(name);
    if (!match) { return 440; }
    var semitone = NOTE_INDEX[match[1]];
    var octave = parseInt(match[2], 10);
    var midi = (octave + 1) * 12 + semitone;
    return 440 * Math.pow(2, (midi - 69) / 12);
  }

  function pianoNote(freq, start, dur, velocity, brightness) {
    var ctx = ensureAudio();
    if (!ctx) { return; }
    var t0 = ctx.currentTime + start;
    var master = ctx.createGain();
    var peak = (velocity || 0.14);
    master.gain.setValueAtTime(0.0001, t0);
    master.gain.exponentialRampToValueAtTime(peak, t0 + 0.012);
    master.gain.exponentialRampToValueAtTime(0.0001, t0 + Math.max(0.35, dur * 1.15));
    master.connect(ctx.destination);

    var harmonics = brightness === 'celesta' ? [1, 3, 5] : [1, 2, 3, 4];
    harmonics.forEach(function (h, i) {
      var osc = ctx.createOscillator();
      var gain = ctx.createGain();
      osc.type = i === 0 ? 'triangle' : 'sine';
      osc.frequency.setValueAtTime(freq * h, t0);
      gain.gain.setValueAtTime(0.9 / (i + 1.6), t0);
      osc.connect(gain);
      gain.connect(master);
      osc.start(t0);
      osc.stop(t0 + Math.max(0.4, dur * 1.4));
    });
  }

  var MELODIES = [
    { name: 'Für Elise (Beethoven)', style: 'piano', notes: [
      ['E5', .16], ['D#5', .16], ['E5', .16], ['D#5', .16], ['E5', .16], ['B4', .16], ['D5', .16], ['C5', .16],
      ['A4', .55], ['C4', .16], ['E4', .16], ['A4', .16], ['B4', .55], ['E4', .16], ['G#4', .16], ['B4', .16],
      ['C5', .55]
    ]},
    { name: 'Ode an die Freude (Beethoven)', style: 'piano', notes: [
      ['E4', .28], ['E4', .28], ['F4', .28], ['G4', .28], ['G4', .28], ['F4', .28], ['E4', .28], ['D4', .28],
      ['C4', .28], ['C4', .28], ['D4', .28], ['E4', .28], ['E4', .42], ['D4', .18], ['D4', .7]
    ]},
    { name: 'Prelude C-Dur (Bach)', style: 'piano', notes: [
      ['C4', .22], ['E4', .22], ['G4', .22], ['C5', .22], ['E5', .22], ['G4', .22], ['C5', .22], ['E5', .22],
      ['D4', .22], ['F4', .22], ['A4', .22], ['D5', .22], ['F5', .22], ['A4', .22], ['D5', .22], ['F5', .4]
    ]},
    { name: 'Rondo alla Turca (Mozart)', style: 'piano', notes: [
      ['B4', .12], ['A4', .12], ['G#4', .12], ['A4', .12], ['C5', .18], ['B4', .12], ['A4', .12], ['G#4', .12],
      ['A4', .12], ['E5', .18], ['D5', .12], ['C5', .12], ['B4', .12], ['A4', .12], ['G#4', .12], ['A4', .5]
    ]},
    { name: 'Schicksalssinfonie (Beethoven)', style: 'piano', notes: [
      ['G4', .16], ['G4', .16], ['G4', .16], ['D#4', 1.1], ['F4', .16], ['F4', .16], ['F4', .16], ['D4', 1.1],
      ['G4', .16], ['G4', .16], ['G4', .16], ['D#4', .6], ['A#4', .3], ['G4', .5]
    ]},
    { name: 'Halle des Bergkönigs (Grieg)', style: 'piano', notes: [
      ['B3', .2], ['C#4', .2], ['D4', .2], ['E4', .2], ['F#4', .18], ['D4', .18], ['E4', .18], ['F#4', .16],
      ['G4', .16], ['E4', .16], ['F#4', .16], ['G4', .16], ['A4', .14], ['F#4', .14], ['G4', .14], ['A4', .6]
    ]},
    { name: 'Gymnopédie Nr. 1 (Satie)', style: 'piano', notes: [
      ['G3', .55], ['B3', .55], ['D4', .55], ['F#4', .9], ['D4', .55], ['G3', .55], ['B3', .55], ['D4', .55],
      ['A4', .9], ['F#4', .55], ['D4', .55]
    ]},
    { name: 'Clair de Lune (Debussy)', style: 'piano', notes: [
      ['D#5', .5], ['A#4', .5], ['F#4', .5], ['A#4', .5], ['D#5', .5], ['F#5', .5], ['A#5', .9],
      ['F#5', .5], ['D#5', .5]
    ]},
    { name: 'Tanz der Zuckerfee (Tschaikowski)', style: 'celesta', notes: [
      ['B5', .18], ['A5', .18], ['G5', .18], ['F#5', .18], ['G5', .18], ['B5', .18], ['A5', .18], ['G5', .18],
      ['F#5', .18], ['E5', .18], ['D5', .18], ['C5', .18], ['B4', .55]
    ]},
    { name: 'Zarathustra (R. Strauss)', style: 'piano', notes: [
      ['C3', .45], ['G3', .45], ['C4', .45], ['E4', .45], ['G4', .45], ['C5', 1.4], ['G4', .4], ['C5', 1.0]
    ]},
    { name: 'NiP-Siegerfanfare', style: 'piano', notes: [
      ['C5', .18], ['E5', .18], ['G5', .18], ['C6', .5], ['G5', .16], ['C6', .7], ['E5', .18], ['G5', .18],
      ['C6', 1.0]
    ]},
    { name: 'NiP-Crash-Jingle', style: 'piano', notes: [
      ['A4', .12], ['C5', .12], ['E5', .12], ['A5', .3], ['E5', .12], ['A5', .5], ['D5', .14], ['F#5', .14],
      ['A5', .14], ['D6', .9]
    ]}
  ];


  // ---------------------------------------------------------------
  // Echtes Klavier-Sampling (FluidR3_GM, MIT-Lizenz, Frank Wen)
  // Samples liegen als MP3 im Bundle unter /piano/<Note>.mp3
  // ---------------------------------------------------------------
  var pianoBuffers = {};
  var pianoSampleMidi = [];
  var pianoLoading = false;
  var pianoReady = false;

  function midiForNoteName(name) {
    var m = /^([A-G])(#|s)?(-?\d)$/.exec(name || '');
    if (!m) { return 60; }
    var key = m[1] + (m[2] ? '#' : '');
    return (parseInt(m[3], 10) + 1) * 12 + NOTE_INDEX[key];
  }

  function freqToMidi(freq) {
    return Math.round(69 + 12 * Math.log(freq / 440) / Math.LN2);
  }

  function nearestSampleMidi(midi) {
    if (!pianoSampleMidi.length) { return null; }
    var best = pianoSampleMidi[0];
    for (var i = 1; i < pianoSampleMidi.length; i++) {
      if (Math.abs(pianoSampleMidi[i] - midi) < Math.abs(best - midi)) { best = pianoSampleMidi[i]; }
    }
    return best;
  }

  function sampleFileName(midi) {
    var names = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
    var octave = Math.floor(midi / 12) - 1;
    return names[((midi % 12) + 12) % 12].replace('#', 's') + octave;
  }

  function loadPianoSamples() {
    if (pianoLoading || pianoReady) { return; }
    pianoLoading = true;
    var ctx = ensureAudio();
    if (!ctx) { pianoLoading = false; return; }
    fetch('/notes.json').then(function (r) { return r.json(); }).then(function (names) {
      // Nur die Noten laden, die in den Melodien vorkommen.
      pianoSampleMidi = names.map(function (n) { return midiForNoteName(n); });
      var needed = {};
      MELODIES.forEach(function (melody) {
        melody.notes.forEach(function (pair) {
          var midi = midiForNoteName(pair[0]);
          var sample = nearestSampleOf(midi, names);
          if (sample) { needed[sample] = true; }
        });
      });
      var list = Object.keys(needed);
      var remaining = list.length;
      list.forEach(function (file) {
        fetch('/' + file + '.mp3').then(function (r) { return r.arrayBuffer(); })
          .then(function (buf) { return ctx.decodeAudioData(buf); })
          .then(function (audioBuffer) {
            pianoBuffers[file] = audioBuffer;
          })
          .catch(function () { })
          .then(function () {
            remaining -= 1;
            if (remaining <= 0) { pianoReady = true; }
          });
      });
      if (list.length === 0) { pianoReady = true; }
      // Alle Samples zusätzlich im Hintergrund laden (nur was fehlt).
      names.forEach(function (file) {
        if (pianoBuffers[file]) { return; }
        fetch('/' + file + '.mp3').then(function (r) { return r.arrayBuffer(); })
          .then(function (buf) { return ctx.decodeAudioData(buf); })
          .then(function (audioBuffer) { pianoBuffers[file] = audioBuffer; })
          .catch(function () { });
      });
    }).catch(function () { pianoLoading = false; });
  }

  // Hilfsfunktion: nächster Sample-Name aus der Liste (ohne Midis zu kennen)
  function nearestSampleOf(midi, names) {
    var best = null, bestDist = 999;
    names.forEach(function (name) {
      var m = midiForNoteName(name);
      var dist = Math.abs(m - midi);
      if (dist < bestDist) { bestDist = dist; best = name; }
    });
    return best;
  }

  function playSample(midi, start, duration, velocity) {
    var ctx = ensureAudio();
    if (!ctx) { return false; }
    var sampleMidi = nearestSampleMidi(midi);
    if (sampleMidi === null) { return false; }
    var file = sampleFileName(sampleMidi);
    var buffer = pianoBuffers[file];
    if (!buffer) { return false; }

    var src = ctx.createBufferSource();
    src.buffer = buffer;
    src.playbackRate.value = Math.pow(2, (midi - sampleMidi) / 12);

    var gain = ctx.createGain();
    var vol = (typeof window.nipMusicVolume === 'function') ? window.nipMusicVolume() : 1;
    var peak = (velocity || 0.5) * (isFinite(vol) ? vol : 1);
    var t0 = ctx.currentTime + start;
    var release = Math.min(2.6, Math.max(0.5, duration * 1.6));
    gain.gain.setValueAtTime(0.0001, t0);
    gain.gain.exponentialRampToValueAtTime(peak, t0 + 0.006);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + release);

    src.connect(gain);
    gain.connect(ctx.destination);
    src.start(t0);
    src.stop(t0 + release + 0.1);
    return true;
  }

  function playMelody(melody) {
    if (!melody) { return; }
    var t = 0;
    var tempo = 1.0;
    melody.notes.forEach(function (pair) {
      var seconds = pair[1] * tempo;
      var midi = midiForNoteName(pair[0]);
      if (!playSample(midi, t, seconds, 0.55)) {
        // Fallback, falls Samples (noch) nicht geladen sind.
        pianoNote(noteFreq(pair[0]), t, seconds, 0.15, melody.style);
      }
      t += seconds;
    });
  }

  function thud() {
    var ctx = ensureAudio();
    if (!ctx) { return; }
    var osc = ctx.createOscillator();
    var gain = ctx.createGain();
    osc.type = 'sine';
    var t0 = ctx.currentTime;
    osc.frequency.setValueAtTime(160, t0);
    osc.frequency.exponentialRampToValueAtTime(45, t0 + 0.28);
    gain.gain.setValueAtTime(0.35, t0);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + 0.32);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(t0);
    osc.stop(t0 + 0.36);
  }

  function chime(points, delta) {
    var base = 300 + Math.min(points, 80) * 7;
    var notes = 3 + Math.min(Math.max(delta, 1), 8);
    for (var i = 0; i < notes; i++) {
      tone(base * Math.pow(1.16, i), 0.02 + i * 0.062, 0.42, 0.13 + Math.min(points, 60) / 600, 'triangle');
    }
    if (points >= 20) {
      tone(base * 2.2, notes * 0.062 + 0.05, 0.8, 0.10, 'sine');
    }
  }

  function fanfare() {
    [0, 0.16, 0.32, 0.52].forEach(function (offset, i) {
      var f = [523.25, 659.25, 783.99, 1046.5][i];
      tone(f, 0.9 + offset, 0.55, 0.16, 'triangle');
    });
  }

  function spawnBurst(x, y, color, amount) {
    for (var i = 0; i < amount; i++) {
      var angle = Math.random() * Math.PI * 2;
      var speed = 2 + Math.random() * 7;
      particles.push({
        x: x, y: y,
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed - 3,
        life: 1,
        color: color || '#ffd479',
        size: 2 + Math.random() * 4
      });
    }
  }

  function spawnConfetti(amount) {
    for (var i = 0; i < amount; i++) {
      particles.push({
        x: Math.random() * (window.innerWidth || 800),
        y: -20 - Math.random() * 200,
        vx: (Math.random() - 0.5) * 2.5,
        vy: 1 + Math.random() * 3,
        life: 1,
        color: ['#ffd479', '#ff7a7a', '#7ad4ff', '#9dff9d', '#d6a0ff'][i % 5],
        size: 3 + Math.random() * 4,
        confetti: true
      });
    }
  }

  function tickParticles() {
    if (!ctx2d || !canvas) { return; }
    var w = canvas.width, h = canvas.height;
    ctx2d.clearRect(0, 0, w, h);
    for (var i = particles.length - 1; i >= 0; i--) {
      var p = particles[i];
      p.x += p.vx;
      p.y += p.vy;
      p.vy += p.confetti ? 0.05 : 0.22;
      p.vx *= 0.995;
      p.life -= p.confetti ? 0.006 : 0.016;
      if (p.life <= 0 || p.y > h + 40) { particles.splice(i, 1); continue; }
      ctx2d.globalAlpha = Math.max(0, Math.min(1, p.life));
      ctx2d.fillStyle = p.color;
      ctx2d.fillRect(p.x, p.y, p.size, p.size * (p.confetti ? 1.6 : 1));
    }
    ctx2d.globalAlpha = 1;
    rafId = requestAnimationFrame(tickParticles);
  }

  // Samples direkt beim Laden vorbereiten (Wiedergabe startet nach Freigabe).
  setTimeout(function () { try { loadPianoSamples(); } catch (error) { } }, 700);

  // Samples laden, sobald Audio freigegeben ist.
  ['pointerdown', 'touchstart', 'keydown'].forEach(function (evt) {
    document.addEventListener(evt, function () { loadPianoSamples(); }, { passive: true, once: true });
  });

  // Audio freischalten, sobald irgendwo getippt wird (WebView-Policy).
  ['pointerdown', 'touchstart', 'keydown'].forEach(function (evt) {
    document.addEventListener(evt, function () { ensureAudio(); }, { passive: true });
  });

  function styles() {
    if (document.getElementById('nip-score2-styles')) { return; }
    var style = document.createElement('style');
    style.id = 'nip-score2-styles';
    style.textContent = [
      '@keyframes nipCrashIn{0%{transform:translateY(-160%) scale(2.6) rotate(-8deg);opacity:0}55%{transform:translateY(6%) scale(0.94) rotate(1.5deg);opacity:1}75%{transform:translateY(-3%) scale(1.05) rotate(-0.5deg)}100%{transform:translateY(0) scale(1) rotate(0);opacity:1}}',
      '@keyframes nipOldOut{0%{transform:translateY(0) scale(1);opacity:1}100%{transform:translateY(70%) scale(0.7) rotate(6deg);opacity:0;filter:blur(3px)}}',
      '@keyframes nipRowShake{0%,100%{transform:translateX(0) scale(1)}20%{transform:translateX(-9px) scale(1.04)}40%{transform:translateX(8px) scale(1.03)}60%{transform:translateX(-5px) scale(1.02)}80%{transform:translateX(4px) scale(1.01)}}',
      '@keyframes nipGlow{0%{box-shadow:0 0 0 2px rgba(255,212,121,.0)}30%{box-shadow:0 0 0 3px rgba(255,212,121,.95),0 0 60px rgba(255,212,121,.55)}100%{box-shadow:0 0 0 1px rgba(255,255,255,.14)}}',
      '@keyframes nipWinner{0%{transform:scale(1)}45%{transform:scale(1.07)}100%{transform:scale(1.03)}}'
    ].join('');
    document.head.appendChild(style);
  }

  function ensureTableStyles() {
    if (document.getElementById('nip-table-styles')) { return; }
    var style = document.createElement('style');
    style.id = 'nip-table-styles';
    style.textContent = [
      '.nip-thead{display:grid;grid-template-columns:38px minmax(0,1fr) minmax(150px,14vw) minmax(170px,16vw);column-gap:12px;',
      'padding:0 12px 6px;border-bottom:1px solid rgba(255,255,255,.14);margin-bottom:8px;}',
      '.nip-th{font-size:clamp(12px,1.2vw,15px);text-transform:uppercase;letter-spacing:.5px;color:rgba(255,255,255,.55);font-weight:800}',
      '.nip-trow{display:grid;grid-template-columns:38px minmax(0,1fr) minmax(150px,14vw) minmax(170px,16vw);column-gap:12px;',
      'align-items:center;padding:8px 12px;border-radius:12px;margin-bottom:5px;}',
      '.nip-tletter{font-weight:900;font-size:clamp(18px,2.5vw,26px)}',
      '.nip-tanswer{font-size:clamp(18px,2.6vw,28px);line-height:1.28;overflow-wrap:anywhere;min-width:0;font-weight:600;}',
      '.nip-tauthor{font-size:clamp(14px,1.8vw,20px);min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;}',
      '.nip-tvoters{font-size:clamp(13px,1.6vw,18px);min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;}',
      '@media (max-width:760px){',
      '.nip-thead{grid-template-columns:22px minmax(0,1fr);}',
      '.nip-thead .nip-th:nth-child(3),.nip-thead .nip-th:nth-child(4){display:none;}',
      '.nip-trow{grid-template-columns:22px minmax(0,1fr);row-gap:2px;}',
      '.nip-trow .nip-tauthor,.nip-trow .nip-tvoters{grid-column:2;white-space:normal;}',
      '.nip-trow .nip-tvoters{font-size:clamp(12px,1.9vw,14px);}',
      '.nip-trow .nip-tauthor::before{content:"Geschrieben: ";opacity:.55;font-size:11px;}',
      '.nip-trow .nip-tvoters::before{content:"Getippt: ";opacity:.55;font-size:11px;}',
      '}'
    ].join('');
    document.head.appendChild(style);
  }

  function buildResultsBlock() {
    if (!lastLettered || !lastLettered.length) { return null; }
    ensureTableStyles();

    var wrap = document.createElement('div');
    wrap.style.cssText = 'position:relative;z-index:2;width:min(1360px,calc(100vw - 28px));' +
      'box-sizing:border-box;margin-bottom:12px;padding:14px 18px;border-radius:18px;' +
      'background:rgba(255,255,255,.045);border:1px solid rgba(255,255,255,.09);' +
      'overflow:hidden;';
    wrap.id = 'nip-results-wrap';

    var question = document.createElement('div');
    question.textContent = lastQuestionText || '';
    question.style.cssText = 'font-size:clamp(22px,3.1vw,34px);font-weight:900;margin-bottom:14px;' +
      'color:rgba(255,255,255,.97);line-height:1.22;' +
      'animation:nipQuestionIn .55s cubic-bezier(.2,.9,.2,1) both;';
    wrap.appendChild(question);

    var head = document.createElement('div');
    head.className = 'nip-thead';
    ['#', 'Antwort', 'Geschrieben', 'Getippt'].forEach(function (label) {
      var el = document.createElement('div');
      el.className = 'nip-th';
      el.textContent = label;
      head.appendChild(el);
    });
    wrap.appendChild(head);

    lastLettered.forEach(function (answer, index) {
      var isReal = !!answer.isReal || (index === lastRealIndex);
      var submitter = answer.name || '';
      var who = Object.keys(lastVotes || {}).filter(function (voter) { return lastVotes[voter] === answer.letter; });

      var row = document.createElement('div');
      row.className = 'nip-trow';
      row.style.background = isReal ? 'rgba(74,222,128,.16)' : 'rgba(255,255,255,.035)';
      row.style.border = '1px solid ' + (isReal ? 'rgba(74,222,128,.5)' : 'rgba(255,255,255,.06)');
      row.style.animation = 'nipRowIn .3s ease both';
      row.style.animationDelay = (index * 0.05) + 's';

      var letter = document.createElement('div');
      letter.className = 'nip-tletter';
      letter.textContent = answer.letter;
      letter.style.color = isReal ? '#8ef0a4' : 'rgba(255,255,255,.85)';
      row.appendChild(letter);

      var answerEl = document.createElement('div');
      answerEl.className = 'nip-tanswer';
      answerEl.textContent = answer.text;
      if (isReal) {
        var badge = document.createElement('span');
        badge.textContent = ' ✔ RICHTIG';
        badge.style.cssText = 'font-size:10px;font-weight:900;color:#8ef0a4;' +
          'border:1px solid rgba(74,222,128,.6);border-radius:6px;padding:0 5px;white-space:nowrap;margin-left:4px;';
        answerEl.appendChild(badge);
      }
      row.appendChild(answerEl);

      var authorEl = document.createElement('div');
      authorEl.className = 'nip-tauthor';
      if (isReal) {
        authorEl.textContent = 'ECHT';
        authorEl.style.color = '#8ef0a4';
        authorEl.style.fontWeight = '800';
      } else if (submitter) {
        authorEl.textContent = submitter;
        authorEl.style.color = getColorForName(submitter);
        authorEl.style.fontWeight = '800';
      } else {
        authorEl.textContent = '—';
        authorEl.style.color = 'rgba(255,255,255,.4)';
      }
      row.appendChild(authorEl);

      var votersEl = document.createElement('div');
      votersEl.className = 'nip-tvoters';
      votersEl.title = who.join(', ');
      if (who.length) {
        who.forEach(function (voter, i) {
          if (i > 0) {
            var sep = document.createElement('span');
            sep.textContent = ', ';
            sep.style.color = 'rgba(255,255,255,.5)';
            votersEl.appendChild(sep);
          }
          var nameSpan = document.createElement('span');
          nameSpan.textContent = voter;
          nameSpan.style.color = getColorForName(voter);
          nameSpan.style.fontWeight = '700';
          votersEl.appendChild(nameSpan);
        });
      } else {
        votersEl.textContent = '—';
        votersEl.style.color = 'rgba(255,255,255,.35)';
      }
      row.appendChild(votersEl);

      wrap.appendChild(row);
    });

    return wrap;
  }

  function buildGuesserNote() {
    if (!lastRealGuessers || !lastRealGuessers.length) { return null; }
    var note = document.createElement('div');
    note.style.cssText = 'position:relative;z-index:2;width:min(1360px,calc(100vw - 28px));' +
      'box-sizing:border-box;margin:2px 0 10px;font-size:clamp(14px,2vw,19px);' +
      'color:rgba(255,255,255,.88);text-align:center;';
    note.appendChild(document.createTextNode('Richtig getippt: '));
    lastRealGuessers.forEach(function (name, i) {
      if (i > 0) { note.appendChild(document.createTextNode(', ')); }
      var span = document.createElement('span');
      span.textContent = name;
      span.style.cssText = 'color:' + getColorForName(name) + ';font-weight:900;';
      note.appendChild(span);
    });
    note.appendChild(document.createTextNode(' (+2 Punkte)'));
    return note;
  }

  var lastListEl = null;
  var lastResultsEl = null;

  function fitToScreen() {
    if (!overlay) { return; }
    var content = document.getElementById('nip-score-content');
    if (!content) { return; }

    var titleEl = document.getElementById('nip-score-title');
    var chromeHeight = (titleEl ? titleEl.offsetHeight : 40) + 40;
    var avail = window.innerHeight - chromeHeight;

    function reset() {
      overlay.classList.remove('nip-tight');
      content.style.transform = '';
      content.style.transformOrigin = 'top center';
      if (lastListEl) { lastListEl.style.display = ''; }
      if (lastResultsEl) {
        lastResultsEl.style.maxHeight = '';
        lastResultsEl.style.overflow = 'hidden';
      }
    }

    function resultsHeight() {
      return lastResultsEl ? lastResultsEl.offsetHeight : 0;
    }

    function scoresHeight() {
      return lastListEl ? lastListEl.offsetHeight : 0;
    }

    reset();

    // Passt alles inklusive Punkte-Liste?
    if (resultsHeight() + scoresHeight() + 60 <= avail) { return; }

    // Punkte-Liste ausblenden (gewünscht, wenn es eng wird).
    if (lastListEl) { lastListEl.style.display = 'none'; }
    if (resultsHeight() <= avail) { return; }

    // Kompaktere Tabelle
    overlay.classList.add('nip-tight');
    if (resultsHeight() <= avail) { return; }

    // Notfall: nur die Ergebnistabelle proportional verkleinern
    var scale = Math.max(0.55, avail / resultsHeight());
    if (lastResultsEl) {
      lastResultsEl.style.transformOrigin = 'top center';
      lastResultsEl.style.transform = 'scale(' + scale + ')';
    }
  }

  function buildOverlay(rows) {
    styles();
    if (overlay) { overlay.remove(); }
    if (rafId) { cancelAnimationFrame(rafId); rafId = null; }
    particles = [];

    overlay = document.createElement('div');
    overlay.id = 'nip-score-reveal';
    overlay.style.cssText = [
      'position:fixed', 'left:0', 'top:0', 'width:100vw', 'height:100vh',
      'z-index:2147483000', 'display:flex', 'flex-direction:column',
      'align-items:center', 'justify-content:flex-start', 'overflow:hidden',
      'padding:18px 0 10px', 'box-sizing:border-box',
      'background:radial-gradient(circle at 50% 20%, #1b2438 0%, #0b0f17 55%, #05070b 100%)',
      'font-family:-apple-system,system-ui,sans-serif', 'color:#fff',
      'opacity:0', 'transition:opacity .3s ease'
    ].join(';');

    canvas = document.createElement('canvas');
    canvas.width = window.innerWidth || 800;
    canvas.height = window.innerHeight || 600;
    canvas.style.cssText = 'position:absolute;left:0;top:0;width:100%;height:100%;pointer-events:none;';
    overlay.appendChild(canvas);
    ctx2d = canvas.getContext('2d');

    var content = document.createElement('div');
    content.id = 'nip-score-content';
    content.style.cssText = 'position:relative;z-index:2;display:flex;flex-direction:column;' +
      'align-items:center;width:100%;box-sizing:border-box;padding:0 8px;';
    overlay.appendChild(content);

    var title = document.createElement('div');
    title.id = 'nip-score-title';
    title.textContent = 'Ergebnis & Punktestand';
    title.style.cssText = 'position:relative;z-index:2;font-size:clamp(24px,3.4vw,38px);font-weight:900;' +
      'letter-spacing:.5px;margin-bottom:12px;text-shadow:0 6px 30px rgba(255,212,121,.35);text-align:center;';
    content.appendChild(title);

    // Ergebnisblock: Frage + Antworten mit Autoren und Wählern
    var results = buildResultsBlock();
    lastResultsEl = results;
    if (results) { content.appendChild(results); }
    var guessNote = buildGuesserNote();
    if (guessNote) { content.appendChild(guessNote); }

    var list = document.createElement('div');
    list.style.cssText = 'position:relative;z-index:2;width:min(1160px,calc(100vw - 32px));box-sizing:border-box;display:flex;flex-direction:column;gap:8px;';
    content.appendChild(list);
    lastListEl = list;

    rows.forEach(function (row, index) {
      var item = document.createElement('div');
      item.style.cssText = [
        'display:flex', 'align-items:center', 'gap:16px', 'box-sizing:border-box', 'width:100%',
        'padding:9px 16px', 'border-radius:14px',
        'background:rgba(255,255,255,.055)', 'border:1px solid rgba(255,255,255,.10)',
        'opacity:0', 'transform:translateY(18px)',
        'transition:opacity .25s ease,transform .3s cubic-bezier(.2,.9,.2,1)'
      ].join(';');

      var dot = document.createElement('span');
      dot.style.cssText = 'width:18px;height:18px;border-radius:50%;flex:0 0 auto;background:' + (row.color || '#ffd479') + ';box-shadow:0 0 14px ' + (row.color || '#ffd479') + ';';

      var name = document.createElement('span');
      name.textContent = row.name;
      name.style.cssText = 'font-size:clamp(16px,3vw,22px);font-weight:800;flex:1 1 auto;';

      var delta = document.createElement('span');
      delta.textContent = row.delta > 0 ? ('+' + row.delta) : '';
      delta.style.cssText = 'font-size:20px;font-weight:900;color:#8ef0a4;opacity:0;transform:scale(.6);transition:all .3s cubic-bezier(.2,1.6,.4,1);min-width:54px;text-align:right;';

      // Punkte-Bühne: alte Zahl + krachende neue Zahl
      var stage = document.createElement('span');
      stage.style.cssText = 'position:relative;display:inline-block;min-width:78px;height:38px;text-align:right;font-variant-numeric:tabular-nums;flex:0 0 auto;';

      var oldEl = document.createElement('span');
      oldEl.textContent = String(row.old);
      oldEl.style.cssText = 'position:absolute;right:0;top:0;font-size:clamp(22px,4vw,28px);font-weight:800;color:rgba(255,255,255,.55);transform-origin:50% 100%;';

      var newEl = document.createElement('span');
      newEl.textContent = String(row.new);
      newEl.style.cssText = 'position:absolute;right:0;top:0;font-size:clamp(24px,4.6vw,32px);font-weight:900;color:#fff;opacity:0;';

      stage.appendChild(oldEl);
      stage.appendChild(newEl);

      item.appendChild(dot);
      item.appendChild(name);
      item.appendChild(delta);
      item.appendChild(stage);
      list.appendChild(item);

      var appearAt = 250 + index * 520;
      timers.push(setTimeout(function () {
        item.style.opacity = '1';
        item.style.transform = 'translateY(0)';
      }, appearAt));

      // Crash: neue Zahl fällt in die alte
      timers.push(setTimeout(function () {
        thud();
        oldEl.style.animation = 'nipOldOut .35s ease-in forwards';
        newEl.style.animation = 'nipCrashIn .55s cubic-bezier(.2,.9,.2,1) forwards';
        item.style.animation = 'nipRowShake .5s ease-in-out 1, nipGlow 1.1s ease-out 1';

        var rect = item.getBoundingClientRect();
        spawnBurst(rect.right - 60, rect.top + rect.height / 2, row.color, 26 + Math.min(row.new, 30));
        if (row.new >= 25) { spawnConfetti(60); }

        timers.push(setTimeout(function () { delta.style.opacity = '1'; delta.style.transform = 'scale(1)'; }, 160));
      }, appearAt + 300));
    });

    // Finale: Sieger hervorheben
    var last = rows[0];
    timers.push(setTimeout(function () {
      var firstRow = list.children[0];
      if (firstRow) { firstRow.style.animation = 'nipWinner .6s ease-in-out 1 forwards'; }
      spawnConfetti(160);
      if (last) { spawnBurst(window.innerWidth / 2, window.innerHeight * 0.35, last.color, 60); }
    }, 250 + rows.length * 520 + 500));

    // Immer eine kurze Melodie einspielen (zufällig aus der Liste).
    var melody = MELODIES[Math.floor(Math.random() * MELODIES.length)];
    timers.push(setTimeout(function () { playMelody(melody); }, 320));

    fitToScreen();
    setTimeout(fitToScreen, 60);
    setTimeout(fitToScreen, 700);
    setTimeout(fitToScreen, 250 + rows.length * 520 + 400);
    window.addEventListener('resize', fitToScreen);

    timers.push(setTimeout(function () { overlay.style.opacity = '1'; }, 20));
    timers.push(setTimeout(tickParticles, 30));

    // Punkteliste 3 s nach dem letzten Einschlag kompakter machen.
    var compactAt = 250 + rows.length * 520 + 900 + 3000;
    timers.push(setTimeout(function () {
      if (!list) { return; }
      list.style.gap = '4px';
      Array.prototype.forEach.call(list.children, function (item) {
        item.style.padding = '5px 14px';
        item.style.borderRadius = '12px';
        Array.prototype.forEach.call(item.children, function (child) {
          if (child.textContent && child.textContent.indexOf('+') !== 0) {
            child.style.fontSize = 'clamp(14px,2.2vw,18px)';
          }
          Array.prototype.forEach.call(child.children || [], function (inner) {
            inner.style.fontSize = 'clamp(15px,2.4vw,20px)';
          });
        });
      });
    }, compactAt));

    // Die Animation bleibt stehen, bis der Admin oder alle Spieler weiter sind.
    var hint = document.createElement('div');
    hint.textContent = 'Weiter, sobald alle bereit sind …';
    hint.style.cssText = 'position:relative;z-index:2;margin-top:14px;font-size:clamp(14px,1.6vw,19px);font-weight:600;' +
      'color:rgba(255,255,255,.55);letter-spacing:.3px;';
    overlay.appendChild(hint);

    document.body.appendChild(overlay);
  }

  function hideOverlay() {
    timers.forEach(function (t) { clearTimeout(t); });
    timers = [];
    if (!overlay) { return; }
    overlay.style.opacity = '0';
    var el = overlay;
    overlay = null;
    setTimeout(function () {
      el.remove();
      if (rafId) { cancelAnimationFrame(rafId); rafId = null; }
      canvas = null; ctx2d = null; particles = [];
    }, 400);
  }

  window.nipHideScoreReveal = hideOverlay;

  window.nipShowScoreReveal = function (payload) {
    var rows = (payload && payload.players) || [];
    if (!rows.length) { return; }
    timers.forEach(function (t) { clearTimeout(t); });
    timers = [];
    buildOverlay(rows);
  };
})();

// --- Musik-Lautstärke, Endstand (Podium), Rundenhistorie -------------------
(function setupScreenExtras() {
  var masterVolume = 0.7;

  function volume() { return masterVolume; }
  window.nipMusicVolume = function () { return volume(); };

  function podiumStyle() {
    if (document.getElementById('nip-podium-styles')) { return; }
    var s = document.createElement('style');
    s.id = 'nip-podium-styles';
    s.textContent = [
      '@keyframes nipPodiumIn{0%{transform:translateY(60px) scale(.9);opacity:0}100%{transform:translateY(0) scale(1);opacity:1}}',
      '@keyframes nipHistoryIn{0%{opacity:0;transform:translateX(-14px)}100%{opacity:1;transform:translateX(0)}}',
      '.nip-podium{position:fixed;inset:0;z-index:2147483100;display:flex;flex-direction:column;align-items:center;justify-content:center;',
      'background:radial-gradient(circle at 50% 30%,#202a44 0%,#0a0e16 60%,#04060a 100%);color:#fff;',
      'font-family:-apple-system,system-ui,sans-serif;opacity:0;transition:opacity .35s ease;overflow:hidden}',
      '.nip-podium h1{font-size:42px;font-weight:900;letter-spacing:1px;margin:0 0 26px;text-shadow:0 8px 34px rgba(255,212,121,.35)}',
      '.nip-stage{display:flex;align-items:flex-end;justify-content:center;gap:12px;margin-bottom:22px;width:min(760px,94vw)}',
      '.nip-step{border-radius:18px 18px 8px 8px;flex:1 1 0;min-width:0;padding:12px 8px;text-align:center;',
      'background:linear-gradient(180deg,rgba(255,255,255,.16),rgba(255,255,255,.05));border:1px solid rgba(255,255,255,.16);',
      'animation:nipPodiumIn .6s cubic-bezier(.2,.9,.2,1) both}',
      '.nip-step .name{font-size:clamp(14px,4vw,20px);font-weight:800;margin-bottom:6px;word-break:break-word}',
      '.nip-step .pts{font-size:clamp(22px,7vw,30px);font-weight:900;color:#ffd479}',
      '.nip-badge{font-size:30px;margin-bottom:6px}',
      '.nip-bestlie{margin-top:6px;padding:14px 20px;border-radius:14px;background:rgba(255,255,255,.07);',
      'border:1px solid rgba(255,255,255,.12);font-size:17px;max-width:min(680px,90vw);text-align:center}',
      '.nip-bestlie b{color:#ffd479}',
      '.nip-history{position:fixed;left:16px;bottom:16px;z-index:2147482800;display:flex;flex-direction:column;gap:6px;',
      'font:600 13px -apple-system,system-ui,sans-serif;color:rgba(255,255,255,.75);pointer-events:none}',
      '.nip-history.in-sidebar{position:static;margin-top:auto;padding-top:8px;gap:5px;font-size:12px;}',
      '.nip-history .item{background:rgba(8,10,16,.55);border:1px solid rgba(255,255,255,.12);',
      'padding:6px 10px;border-radius:10px;animation:nipHistoryIn .35s ease both}'
    ].join('');
    document.head.appendChild(s);
  }

  function showPodium(payload) {
    podiumStyle();
    try { if (window.nipHideScoreReveal) { window.nipHideScoreReveal(); } } catch (e) { }
    var old = document.getElementById('nip-podium');
    if (old) { old.remove(); }
    var standings = (payload && payload.standings) || [];
    var best = (payload && payload.bestLie) || {};

    var el = document.createElement('div');
    el.id = 'nip-podium';
    el.className = 'nip-podium';

    var title = document.createElement('h1');
    title.textContent = 'Endstand';
    el.appendChild(title);

    var stage = document.createElement('div');
    stage.className = 'nip-stage';
    // Podium: 2., 1., 3. — gestaffelt enthüllt in Reihenfolge 3 -> 2 -> 1
    [1, 0, 2].forEach(function (index) {
      var p = standings[index];
      if (!p) { return; }
      var step = document.createElement('div');
      step.className = 'nip-step';
      var height = index === 0 ? 190 : (index === 1 ? 150 : 120);
      step.style.height = height + 'px';
      var delay = index === 2 ? 0.15 : (index === 1 ? 0.85 : 1.55);
      step.style.animationDelay = delay + 's';
      var medal = index === 0 ? '🥇' : (index === 1 ? '🥈' : '🥉');
      step.innerHTML = '<div class="nip-badge">' + medal + '</div>' +
        '<div class="name" style="color:' + (p.color || '#fff') + '">' + safeText(p.name) + '</div>' +
        '<div class="pts">' + (p.points || 0) + '</div>';
      stage.appendChild(step);
    });
    el.appendChild(stage);

    // Kurzer Fanfaren-Akkord, wenn Platz 1 landet
    if (standings[0]) {
      setTimeout(function () { chime(standings[0].points || 20, 10); }, 1550);
    }

    // Vollständige Liste aller Spieler (auch ab Platz 4)
    if (standings.length > 0) {
      var all = document.createElement('div');
      all.style.cssText = 'display:flex;flex-direction:column;gap:5px;width:min(560px,92vw);' +
        'max-height:30vh;overflow:auto;margin-bottom:12px;';
      standings.forEach(function (p, index) {
        var row = document.createElement('div');
        row.style.cssText = 'display:flex;align-items:center;gap:10px;padding:6px 12px;' +
          'border-radius:10px;background:rgba(255,255,255,.06);border:1px solid rgba(255,255,255,.08);' +
          'font-size:clamp(13px,1.8vw,16px);animation:nipRowIn .3s ease both;' +
          'animation-delay:' + (index * 0.04) + 's;';
        var rank = document.createElement('span');
        rank.textContent = (index + 1) + '.';
        rank.style.cssText = 'width:26px;font-weight:800;color:rgba(255,255,255,.6);';
        var dot = document.createElement('span');
        dot.style.cssText = 'width:12px;height:12px;border-radius:50%;background:' + (p.color || '#ffd479') + ';';
        var name = document.createElement('span');
        name.textContent = p.name || '';
        name.style.cssText = 'flex:1 1 auto;font-weight:700;';
        var pts = document.createElement('span');
        pts.textContent = p.points || 0;
        pts.style.cssText = 'font-weight:900;color:#ffd479;font-variant-numeric:tabular-nums;';
        row.appendChild(rank);
        row.appendChild(dot);
        row.appendChild(name);
        row.appendChild(pts);
        all.appendChild(row);
      });
      el.appendChild(all);
    }

    if (best && best.text) {
      var lie = document.createElement('div');
      lie.className = 'nip-bestlie';
      lie.innerHTML = '🏆 Beste Lüge: <b>' + safeText(best.name || '') + '</b> – „' +
        safeText(best.text) + '" (' + (best.votes || 0) + ' Stimmen)';
      el.appendChild(lie);
    }

    document.body.appendChild(el);
    setTimeout(function () { el.style.opacity = '1'; }, 20);
    // Kleine Konfetti-Runde über die bestehende Score-Animation.
    try { window.nipShowScoreReveal({ players: standings.map(function (p) { return {
      name: p.name, color: p.color, old: p.points, new: p.points, delta: 0 }; }) }); } catch (e) { }
  }

  function hidePodium() {
    var el = document.getElementById('nip-podium');
    if (!el) { return; }
    el.style.opacity = '0';
    setTimeout(function () { el.remove(); }, 350);
  }

  function renderHistory(items) {
    podiumStyle();
    var el = document.getElementById('nip-history');
    if (!items || !items.length) {
      if (el) { el.remove(); }
      return;
    }
    var sidebar = document.querySelector('aside.players');
    if (!el) {
      el = document.createElement('div');
      el.id = 'nip-history';
      el.className = sidebar ? 'nip-history in-sidebar' : 'nip-history';
      (sidebar || document.body).appendChild(el);
    } else if (sidebar && el.parentNode !== sidebar) {
      el.className = 'nip-history in-sidebar';
      sidebar.appendChild(el);
    }
    el.innerHTML = items.map(function (item, index) {
      var q = safeText(item.question || '');
      if (q.length > 42) { q = q.slice(0, 40) + '…'; }
      var winner = safeText(item.winner || '—');
      var delta = item.delta ? (' +' + item.delta) : '';
      return '<div class="item">' + (index === items.length - 1 ? '▶ ' : '') + q +
        ' — <b style="color:#ffd479">' + winner + delta + '</b></div>';
    }).join('');
  }

  socket.on('musicVolume', function (payload) {
    var data = payload || {};
    if (typeof data.value === 'number') { masterVolume = Math.max(0, Math.min(1, data.value)); }
  });

  socket.on('history', function (payload) {
    renderHistory((payload && payload.items) || []);
  });

  socket.on('gameOver', function (payload) { showPodium(payload || {}); });

  ['fullReset', 'roundAborted', 'adminReset'].forEach(function (name) {
    socket.on(name, function () { hidePodium(); });
  });
  socket.on('questionSent', function () { hidePodium(); });
})();
