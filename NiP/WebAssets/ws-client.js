/*
 * ws-client.js – minimaler Ersatz für socket.io-client.
 *
 * Die Web-Oberfläche erwartet `io()` mit emit/on. Hier wird daraus eine
 * einfache WebSocket-Verbindung zum lokalen Host-Server. Wird vom Server
 * unter /socket.io/socket.io.js ausgeliefert.
 */
(function () {
  if (window.io) { return; }

  var activeSocket = null;
  var socketID = null;
  var ownName = null;
  var awaitingSubmission = false;
  var gamePhase = 'idle';

  function playerId() {
    var id = null;
    try { id = localStorage.getItem('nip_player_id'); } catch (e) {}
    if (!id) {
      id = 'p-' + Math.random().toString(36).slice(2) + '-' + Date.now().toString(36);
      try { localStorage.setItem('nip_player_id', id); } catch (e) {}
    }
    return id;
  }

  function Socket() {
    this.id = null;
    this.connected = false;
    this._handlers = {};
    this._queue = [];
    this._attempts = 0;
    this._closed = false;
    this._connect();
  }

  Socket.prototype.on = function (event, handler) {
    (this._handlers[event] = this._handlers[event] || []).push(handler);
    return this;
  };

  Socket.prototype.off = function (event, handler) {
    var list = this._handlers[event] || [];
    this._handlers[event] = handler ? list.filter(function (h) { return h !== handler; }) : [];
    return this;
  };

  Socket.prototype.emit = function (event) {
    activeSocket = this;
    var args = Array.prototype.slice.call(arguments, 1);

    // Stabile Kennung mitschicken, damit der Server denselben Spieler
    // nach einem Reconnect wiedererkennt (Punkte bleiben erhalten).
    if (event === 'playerJoin' && args[0] && typeof args[0] === 'object') {
      args[0].playerId = playerId();
      // Host-Gerät: Name der Spielleitung automatisch markieren.
      if (/[?&]host=1/.test(window.location.search)) {
        var hostName = String(args[0].playerName || '').replace(/^\*+/, '');
        if (hostName) { args[0].playerName = '*' + hostName.slice(0, 9); }
      }
      ownName = args[0].playerName || null;
      try {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip) {
          window.webkit.messageHandlers.nip.postMessage({
            type: 'playerName',
            name: args[0].playerName
          });
        }
      } catch (error) { /* nativ nicht verfügbar */ }
    }
    if (event === 'submitAnswer') {
      awaitingSubmission = true;
      lastSubmittedText = String(args[0] || '');
      // Eigene Antwort nach dem Senden verbergen (Wartezeit).
      hideOwnAnswer();
    }
    if (event === 'submitVote') { gamePhase = 'voting'; }
    var message = { e: event, d: args };
    if (this.connected && this._ws && this._ws.readyState === 1) {
      this._ws.send(JSON.stringify(message));
    } else {
      this._queue.push(message);
    }
    return this;
  };

  Socket.prototype.disconnect = function () {
    this._closed = true;
    if (this._ws) { this._ws.close(); }
    return this;
  };

  Socket.prototype._fire = function (event, data) {
    (this._handlers[event] || []).forEach(function (handler) {
      try { handler(data); } catch (error) { console.error('[ws-client]', error); }
    });
  };

  Socket.prototype._flush = function () {
    var self = this;
    var pending = this._queue;
    this._queue = [];
    pending.forEach(function (message) { self._ws.send(JSON.stringify(message)); });
  };

  Socket.prototype._connect = function () {
    var self = this;
    var protocol = window.location.protocol === 'https:' ? 'wss://' : 'ws://';
    var isAdminPage = new URLSearchParams(window.location.search).has('admin');
    var ws = new WebSocket(protocol + window.location.host + '/ws' + (isAdminPage ? '?admin=1' : ''));
    this._ws = ws;

    ws.onopen = function () {
      self.connected = true;
      self._attempts = 0;
      self.id = 'local-' + Math.random().toString(36).slice(2, 8);
      self._fire('connect');
      self._flush();
    };

    ws.onclose = function () {
      self.connected = false;
      self._fire('disconnect');
      self._retry();
    };

    ws.onerror = function () { /* onclose folgt */ };

    ws.onmessage = function (message) {
      var payload;
      try { payload = JSON.parse(message.data); } catch (error) { return; }
      var args = payload.d || [];
      self._fire(payload.e, args[0]);


      // KI-Status für diesen Spieler: Button ein-/ausblenden.
      if (payload.e === 'aiStatus') {
        setupAIButton(!!(args[0] && args[0].allowed));
      }

      if (payload.e === 'aiSuggestion') {
        var suggestion = String(args[0] || '');
        var field = document.getElementById('answerInput');
        if (field && suggestion) {
          field.value = suggestion;
          field.dispatchEvent(new Event('input', { bubbles: true }));
          field.focus();
        }
        resetAIButton('KI-Vorschlag übernommen');
      }

      if (payload.e === 'aiSuggestionError') {
        showToast(String(args[0] || 'Die KI konnte nichts liefern.'));
        resetAIButton('✨ KI-Antwort aus Stichworten');
      }


      // Eigene Client-ID merken (für Activity-Rollen)
      // Vorlesen: Der Host schickt fertiges Audio – der Screen spielt es ab.
      if (payload.e === 'speak' && isScreenPage()) {
        var speakData = args[0] || {};
        if (window.__nipSpeakAudio) {
          try { window.__nipSpeakAudio.pause(); } catch (e) { }
          window.__nipSpeakAudio = null;
        }
        if (speakData.url) {
          try {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip) {
              window.webkit.messageHandlers.nip.postMessage({ type: 'speakStop' });
            }
          } catch (e) { }
          try {
            var player = new Audio(String(speakData.url));
            window.__nipSpeakAudio = player;
            player.play().catch(function () { /* Autoplay blockiert */ });
          } catch (error) { }
        } else {
          try {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip) {
              window.webkit.messageHandlers.nip.postMessage({
                type: 'speak',
                text: String(speakData.text || ''),
                language: String(speakData.language || 'de-DE'),
                local: !!speakData.local
              });
            }
          } catch (error) { }
        }
        return;
      }

      if (payload.e === 'clientId') {
        var myId = String(args[0] || '');
        if (myId) {
          socketID = myId;
          try { self.id = myId; } catch (error) { }
        }
      }

      // ACTIVITY: Deutender bekommt eigene Steuerung, Rest sieht den Namen.
      if (payload.e === 'questionSent') {
        setupActivityRound(args[0] || {});
      }

      if (payload.e === 'votingStarted') {
        updateActivityState('voting');
      }

      if (payload.e === 'revealAnswers') {
        enableBestAnswerPicking();
      }

      if (payload.e === 'activityStatus') {
        var status = args[0] || {};
        var statusEl = document.getElementById('nip-activity-status');
        var got = Number(status.submitted || 0);
        var total = Number(status.total || 0);
        if (statusEl) {
          statusEl.textContent = got >= total && total > 0
            ? 'Alle haben geantwortet – starte jetzt die Abstimmung.'
            : 'Antworten: ' + got + ' / ' + total + ' – warte noch …';
        }
        if (got < total) {
          showToast('Es fehlen noch Antworten (' + got + '/' + total + ').');
        }
      }

      if (payload.e === 'bestAnswerChosen') {
        var choice = args[0] || {};
        if (choice.letter) {
          showToast('Beste Antwort: ' + choice.letter + (choice.name ? ' (' + choice.name + ')' : ''));
        }
      }

      // Ergebnis gesehen: Erst bestätigen, wenn der Spieler das Overlay
      // wirklich schließt – so wartet die Automatik auf alle.
      if (payload.e === 'revealAnswers') {
        setTimeout(function () {
          var closeBtn = document.getElementById('resultClose');
          if (closeBtn) {
            closeBtn.addEventListener('click', function () {
              self.emit('ackResults');
            }, { once: true });
          }
        }, 0);
      }

      // Antwort schon vorhanden: Feld schütteln und Hinweis zeigen.
      if (payload.e === 'answerDuplicate') {
        bloop();
        haptic('warning');
        restoreOwnAnswer();
        shakeAnswerField(args[0]);
        return;
      }

      // Echte Antwort getippt: Punkte bestätigen und als erledigt markieren.
      if (payload.e === 'answerIsReal') {
        acceptRealAnswer(args[0]);
        return;
      }

      // Eigene Antwort gewählt: Auswahl zurückholen und sanft warnen.
      if (payload.e === 'voteRejected') {
        handleVoteRejected(args[0]);
        return;
      }

      // Kompletter Neustart: Namen vergessen und neu beitreten lassen.
      if (payload.e === 'fullReset') {
        try {
          localStorage.removeItem('np_playerName');
          localStorage.removeItem('np_lastAnswer');
          localStorage.removeItem('nip_player_id');
        } catch (error) { /* ignore */ }
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip) {
            window.webkit.messageHandlers.nip.postMessage({ type: 'playerName', name: '' });
          }
        } catch (error) { /* ignore */ }
        window.location.reload();
        return;
      }

      // Warten, sobald die eigene Antwort eingegangen ist (auch nach Reconnect).
      if (payload.e === 'updateSubmitted') {
        var data = args[0] || {};
        if (gamePhase === 'question' && ownName && Array.isArray(data.submitted) &&
            data.submitted.indexOf(ownName) !== -1) {
          awaitingSubmission = false;
          showWaitingForOthers('Warte auf die anderen Spieler');
        }
      }

      // Eigene Stimme ist abgegeben: auf die anderen warten.
      if (payload.e === 'votingUpdate') {
        var voteData = args[0] || {};
        var votes = voteData.votes || {};
        if (gamePhase === 'voting' && ownName && votes[ownName]) {
          showWaitingForOthers('Warte auf die anderen Stimmen');
        }
      }

      if (payload.e === 'votingStarted') {
        applyPhase('voting');
        hideWaitingForOthers();
      }
      if (payload.e === 'nameChanged') {
        var freshName = args[0];
        if (freshName) {
          try { localStorage.setItem('np_playerName', freshName); } catch (e) { }
          ownName = freshName;
          var nameInput = document.getElementById('playerName');
          if (nameInput) { nameInput.value = freshName; }
          var headerSpan = document.getElementById('playerNameInHeader');
          if (headerSpan) { headerSpan.textContent = '(' + freshName + ')'; }
          try {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip) {
              window.webkit.messageHandlers.nip.postMessage({ type: 'playerName', name: freshName });
            }
          } catch (e) { }
          showToast('Dein neuer Name: ' + freshName);
          if (activeSocket) { activeSocket._fire('nameChanged', freshName); }
        }
        return;
      }

      if (payload.e === 'renameRequired') {
        try {
          localStorage.removeItem('np_playerName');
          localStorage.removeItem('np_lastAnswer');
          localStorage.removeItem('np_last_seq');
          localStorage.removeItem('np_outbox_v1');
        } catch (error) { }
        try { if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip) {
          window.webkit.messageHandlers.nip.postMessage({ type: 'playerName', name: '' });
        } } catch (error) { }
        showToast('Die Spielleitung hat einen neuen Namen angefordert.');
        setTimeout(function () { window.location.reload(); }, 600);
        return;
      }

      if (payload.e === 'questionSent') {
        applyPhase('question');
        hideWaitingForOthers();
        applySprachenHint(args[0] || {});
      }
      if (payload.e === 'revealAnswers') {
        applyPhase('results');
        hideWaitingForOthers();
        showWaitingForOthers('Warte auf die nächste Frage');
      }
      if (payload.e === 'fullReset') {
        applyPhase(null);
        hideWaitingForOthers();
      }

      // Neue Frage oder neues Spiel: alle Geräte auf denselben Stand
      // bringen – niemand darf in der Abstimmung von vorhin hängen bleiben.
      if (payload.e === 'questionSent' || payload.e === 'adminReset') {
        resetToQuestionStep();
      }
    };
  };

  Socket.prototype._retry = function () {
    if (this._closed) { return; }
    var self = this;
    this._attempts += 1;
    var delay = Math.min(10000, 400 * this._attempts);
    window.setTimeout(function () { self._connect(); }, delay);
  };

  function ensureToastStyle() {
    if (document.getElementById('nip-hint-style')) { return; }
    var style = document.createElement('style');
    style.id = 'nip-hint-style';
    style.textContent =
      '@keyframes nip-shake{' +
      '0%,100%{transform:translateX(0)}' +
      '15%{transform:translateX(-8px)}30%{transform:translateX(7px)}' +
      '45%{transform:translateX(-5px)}60%{transform:translateX(4px)}' +
      '75%{transform:translateX(-2px)}}' +
      '.nip-shake{animation:nip-shake .5s ease-in-out}' +
      '.nip-toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%);' +
      'background:rgba(28,28,30,.96);color:#fff;padding:10px 16px;border-radius:14px;' +
      'font:600 14px -apple-system,system-ui,sans-serif;z-index:9999;' +
      'box-shadow:0 8px 24px rgba(0,0,0,.45);transition:opacity .25s;max-width:86vw;text-align:center}';
    document.head.appendChild(style);
  }

  function showToast(text) {
    ensureToastStyle();
    var old = document.getElementById('nip-toast');
    if (old) { old.remove(); }
    var toast = document.createElement('div');
    toast.id = 'nip-toast';
    toast.className = 'nip-toast';
    toast.textContent = text;
    document.body.appendChild(toast);
    setTimeout(function () {
      toast.style.opacity = '0';
      setTimeout(function () { toast.remove(); }, 300);
    }, 2400);
  }

  function resetAIButton() {
    var button = document.getElementById('nip-ai-btn');
    if (!button) { return; }
    button.disabled = false;
    button.style.opacity = '';
  }

  function ensureActivityStyle() {
    if (document.getElementById('nip-activity-style')) { return; }
    var style = document.createElement('style');
    style.id = 'nip-activity-style';
    style.textContent =
      '.nip-activity-card{max-width:420px;margin:16px auto 0;padding:16px;border-radius:16px;' +
      'background:rgba(28,28,30,.9);border:1px solid rgba(255,159,10,.4);text-align:center;}' +
      '.nip-activity-card .role{font:600 12px -apple-system,system-ui,sans-serif;letter-spacing:.12em;' +
      'text-transform:uppercase;color:rgba(235,235,245,.6);}' +
      '.nip-activity-card .hold{display:flex;align-items:center;justify-content:center;min-height:64px;' +
      'margin:6px 0 10px;padding:14px;border-radius:14px;border:1px dashed rgba(255,159,10,.55);' +
      'background:rgba(255,159,10,.10);color:rgba(235,235,245,.85);' +
      'font:600 15px -apple-system,system-ui,sans-serif;user-select:none;-webkit-user-select:none;' +
      '-webkit-touch-callout:none;touch-action:none;}' +
      '.nip-activity-card .hold.shown{font:800 30px -apple-system,system-ui,sans-serif;color:#fff;' +
      'border-style:solid;background:rgba(255,159,10,.18);overflow-wrap:anywhere;}' +
      '.nip-activity-card .hint{font:400 14px -apple-system,system-ui,sans-serif;color:rgba(235,235,245,.75);margin-bottom:12px;}' +
      '.nip-activity-card button{width:100%;padding:12px;border:none;border-radius:12px;' +
      'background:#FF9F0A;color:#1C1C1E;font:700 16px -apple-system,system-ui,sans-serif;}' +
      '.nip-activity-card .status{margin-top:10px;font:500 13px -apple-system,system-ui,sans-serif;' +
      'color:rgba(235,235,245,.7);}' +
      'body.nip-activity-active #answerSection,body.nip-activity-active #votingSection,' +
      'body.nip-activity-active #currentQuestion{display:none !important;}' +
      '.nip-best-answer .result-item{cursor:pointer;}' +
      '.nip-best-answer .result-item.nip-picked{border-color:rgba(255,159,10,.9) !important;' +
      'background:rgba(255,159,10,.14) !important;}' +
      '.nip-best-hint{text-align:center;font:600 14px -apple-system,system-ui,sans-serif;' +
      'color:#FF9F0A;margin:6px 0 10px;}';
    document.head.appendChild(style);
  }

  function isActivityArea(area) {
    return String(area || '').toLowerCase().indexOf('activity') !== -1;
  }

  function activityTerm(payload) {
    var text = payload && payload.question ? String(payload.question) : '';
    return text;
  }

  function setupActivityRound(payload) {
    var area = payload && payload.area ? String(payload.area) : '';
    var active = payload && payload.activityPlayer ? payload.activityPlayer : null;
    var inActivity = isActivityArea(area) || !!active;
    if (!inActivity) {
      document.body.classList.remove('nip-activity-active', 'nip-activity-watcher');
      var oldPanel = document.getElementById('nip-activity-panel');
      if (oldPanel) { oldPanel.remove(); }
      return;
    }

    ensureActivityStyle();
    var me = active && socketID && String(active.socketId) === String(socketID);

    if (me) {
      document.body.classList.add('nip-activity-active');
      document.body.classList.remove('nip-activity-watcher');

      var question = document.getElementById('currentQuestion');
      if (question) { question.style.display = 'none'; }

      var panel = document.getElementById('nip-activity-panel');
      if (!panel) {
        panel = document.createElement('div');
        panel.id = 'nip-activity-panel';
        panel.className = 'nip-activity-card';
        var areaSection = document.getElementById('answerSection');
        if (areaSection && areaSection.parentNode) {
          areaSection.parentNode.insertBefore(panel, areaSection);
        } else {
          document.body.appendChild(panel);
        }
      }
      var termText = activityTerm(payload) || '—';
      panel.innerHTML = '<div class="role">Du bist dran</div>'
        + '<div class="hold" id="nip-hold">👆 Gedrückt halten</div>'
        + '<div class="hint">Nur du siehst den Begriff. Halte das Feld gedrückt, um ihn zu lesen &#8211; die anderen raten mit.</div>'
        + '<button id="nip-activity-done">Deutung beenden → Abstimmung</button>'
        + '<div class="status" id="nip-activity-status"></div>';

      // Begriff nur zeigen, solange das Feld gedrückt wird.
      var hold = document.getElementById('nip-hold');
      if (hold) {
        var showTerm = function (event) {
          if (event && event.cancelable) { event.preventDefault(); }
          hold.textContent = termText;
          hold.classList.add('shown');
        };
        var hideTerm = function () {
          hold.textContent = '👆 Gedrückt halten';
          hold.classList.remove('shown');
        };
        ['pointerdown', 'touchstart'].forEach(function (name) {
          hold.addEventListener(name, showTerm, { passive: false });
        });
        ['pointerup', 'pointercancel', 'pointerleave', 'touchend', 'touchcancel'].forEach(function (name) {
          hold.addEventListener(name, hideTerm);
        });
      }

      var done = document.getElementById('nip-activity-done');
      if (done) {
        done.addEventListener('click', function () {
          if (activeSocket) { activeSocket.emit('activityDone'); }
        });
      }
      return;
    }

    // Zuschauer: nur der Name, kein Begriff
    document.body.classList.remove('nip-activity-active');
    document.body.classList.add('nip-activity-watcher');
    var oldPanel2 = document.getElementById('nip-activity-panel');
    if (oldPanel2) { oldPanel2.remove(); }

    var name = active && active.name ? String(active.name) : 'Jemand';
    var questionEl = document.getElementById('currentQuestion');
    if (questionEl) {
      questionEl.style.display = 'block';
      questionEl.textContent = name + ' deutet gerade – schreib auf, welcher Begriff gemeint ist.';
    }
  }

  function updateActivityProgress(data) {
    var statusEl = document.getElementById('nip-activity-status');
    if (!statusEl) { return; }
    var players = Array.isArray(data.players) ? data.players : [];
    var submitted = Array.isArray(data.submitted) ? data.submitted : [];
    var humans = players.filter(function (p) { return p && !p.isBot && !p.offline; });
    var total = humans.length;
    if (!total) { return; }
    var done = humans.filter(function (p) { return submitted.indexOf(p.name) !== -1; }).length;
    statusEl.textContent = done >= total
      ? 'Alle haben geantwortet – du kannst die Abstimmung starten.'
      : 'Antworten: ' + done + ' / ' + total + ' …';
  }

  function updateActivityState(state) {
    var status = document.getElementById('nip-activity-status');
    if (!status) { return; }
    if (state === 'voting') {
      status.textContent = 'Die anderen stimmen jetzt ab …';
    }
  }

  function enableBestAnswerPicking() {
    ensureActivityStyle();
    var overlay = document.getElementById('resultOverlay');
    if (!overlay || !document.body.classList.contains('nip-activity-active')) { return; }

    window.setTimeout(function () {
      var list = document.getElementById('resultList');
      if (!list) { return; }

      if (!document.getElementById('nip-best-hint')) {
        var hint = document.createElement('div');
        hint.id = 'nip-best-hint';
        hint.className = 'nip-best-hint';
        hint.textContent = 'Tippe die beste Antwort an (keine Punkte).';
        list.parentNode.insertBefore(hint, list);
      }

      var items = list.querySelectorAll('.result-item');
      Array.prototype.forEach.call(items, function (item) {
        item.classList.add('nip-pickable');
        item.addEventListener('click', function () {
          var letterEl = item.querySelector('.letter');
          var letter = letterEl ? String(letterEl.textContent || '').trim() : '';
          if (!letter || !activeSocket) { return; }
          Array.prototype.forEach.call(list.querySelectorAll('.result-item'), function (other) {
            other.classList.remove('nip-picked');
          });
          item.classList.add('nip-picked');
          activeSocket.emit('bestAnswer', letter);
        });
      });
    }, 120);
  }

  function ensureToolsStyle() {
    if (document.getElementById('nip-tools-style')) { return; }
    var style = document.createElement('style');
    style.id = 'nip-tools-style';
    style.textContent =
      '.nip-tools-row{display:flex;align-items:center;justify-content:center;gap:12px;margin:12px auto 0;}' +
      '.nip-tools-row .nip-tool-btn{width:38px;height:38px;padding:0;margin:0;border:none;border-radius:19px;' +
      'background:rgba(255,255,255,.12);color:rgba(235,235,245,.9);display:flex;align-items:center;' +
      'justify-content:center;box-shadow:none;}' +
      '.nip-tools-row .nip-tool-btn .icon{width:19px;height:19px;fill:none;stroke:currentColor;stroke-width:1.8;}' +
      '.nip-tools-row #nip-ai-btn{background:rgba(255,255,255,.16);}';
    document.head.appendChild(style);
  }

  function ensureToolsRow() {
    var section = document.getElementById('answerSection');
    if (!section) { return null; }

    var row = document.getElementById('nip-tools-row');
    if (!row) {
      ensureToolsStyle();
      row = document.createElement('div');
      row.id = 'nip-tools-row';
      row.className = 'nip-tools-row';

      var input = document.getElementById('answerInput');
      var wrapper = input ? input.closest('.input-wrapper') : null;
      if (wrapper && wrapper.parentNode) {
        wrapper.parentNode.insertBefore(row, wrapper.nextSibling);
      } else {
        section.appendChild(row);
      }
    }

    var eye = document.getElementById('toggleObscureBtn');
    if (eye && eye.parentNode !== row) { row.appendChild(eye); }
    return row;
  }

  function setupAIButton(allowed) {
    var existing = document.getElementById('nip-ai-btn');
    if (!allowed) {
      if (existing) { existing.remove(); }
      return;
    }
    if (existing) { return; }

    var row = ensureToolsRow();
    if (!row) { return; }

    var input = document.getElementById('answerInput');
    var button = document.createElement('button');
    button.id = 'nip-ai-btn';
    button.type = 'button';
    button.className = 'nip-tool-btn';
    button.setAttribute('aria-label', 'KI-Antwort aus Stichworten');
    button.title = 'KI-Antwort aus Stichworten';
    button.innerHTML = '<svg class="icon" aria-hidden="true"><use href="/icons.svg#robot"></use></svg>';
    button.addEventListener('click', function () {
      var keywords = input ? input.value.trim() : '';
      if (!keywords) {
        showToast('Erst ein oder zwei Stichworte eingeben.');
        return;
      }
      if (!activeSocket) { return; }
      button.disabled = true;
      button.style.opacity = '0.45';
      activeSocket.emit('aiSuggest', keywords);
    });

    row.appendChild(button);
  }

  function decorateObscureButton() {
    var button = document.getElementById('toggleObscureBtn');
    if (!button || button.dataset.nipEye === '1') { return; }
    button.dataset.nipEye = '1';
    button.classList.add('nip-tool-btn');

    ensureToolsRow();

    function applyEye(obscured) {
      button.innerHTML = '<svg class="icon" aria-hidden="true"><use href="/icons.svg#'
        + (obscured ? 'eye-off' : 'eye') + '"></use></svg>';
      button.setAttribute('aria-label', obscured ? 'Sichtschutz aus' : 'Sichtschutz an');
      button.title = obscured ? 'Sichtschutz aus' : 'Sichtschutz an';
    }

    var observer = new MutationObserver(function () {
      var text = (button.textContent || '').trim();
      if (/Sichtschutz aus/i.test(text)) { applyEye(true); }
      else if (/Sichtschutz an/i.test(text)) { applyEye(false); }
    });
    observer.observe(button, { childList: true, characterData: true, subtree: true });

    applyEye(false);
  }

  function ensureWaitingStyle() {
    if (document.getElementById('nip-waiting-style')) { return; }
    var style = document.createElement('style');
    style.id = 'nip-waiting-style';
    style.textContent =
      '.nip-waiting{display:flex;align-items:center;justify-content:center;gap:10px;' +
      'margin:16px auto 4px;padding:10px 16px;border-radius:14px;' +
      'background:rgba(118,118,128,.20);color:rgba(235,235,245,.9);' +
      'font:600 14px -apple-system,system-ui,sans-serif;max-width:88%;}' +
      '.nip-waiting .dot{width:6px;height:6px;border-radius:50%;background:#fff;opacity:.3;' +
      'animation:nip-pulse 1.1s infinite ease-in-out;}' +
      '.nip-waiting .dot:nth-child(2){animation-delay:.18s}' +
      '.nip-waiting .dot:nth-child(3){animation-delay:.36s}' +
      '@keyframes nip-pulse{0%,80%,100%{opacity:.25;transform:scale(.85)}40%{opacity:1;transform:scale(1)}}';
    document.head.appendChild(style);
  }

  function applyPhase(name) {
    gamePhase = name || 'idle';
    var body = document.body;
    if (!body) { return; }
    body.classList.remove('nip-phase-question', 'nip-phase-voting', 'nip-phase-results');
    if (name) { body.classList.add('nip-phase-' + name); }
  }

  function hideWaitingForOthers() {
    var el = document.getElementById('nip-waiting');
    if (el) { el.remove(); }
    awaitingSubmission = false;
  }

  function isScreenPage() {
    return /screen\.html$/i.test(window.location.pathname);
  }

  function applySprachenHint(data) {
    var area = String((data && data.area) || '').toUpperCase();
    var existing = document.getElementById('nip-sprachen-hint');
    if (area.indexOf('SPRACHEN') === -1) {
      if (existing) { existing.remove(); }
      return;
    }
    if (!existing) {
      existing = document.createElement('div');
      existing.id = 'nip-sprachen-hint';
      existing.style.cssText = 'margin:10px auto 0;max-width:520px;padding:10px 14px;border-radius:12px;' +
        'background:rgba(255,212,121,.12);border:1px solid rgba(255,212,121,.35);' +
        'color:#ffe9b8;font:600 14px -apple-system,system-ui,sans-serif;text-align:center;';
      var anchor = document.getElementById('currentQuestion');
      if (anchor && anchor.parentNode) {
        anchor.parentNode.insertBefore(existing, anchor.nextSibling);
      } else {
        document.body.appendChild(existing);
      }
    }
    existing.textContent = 'Hör zu – die Spielleitung liest den Satz vor. Schreib ihn so auf, wie du ihn hörst.';
  }

  var lastSubmittedText = '';

  function restoreOwnAnswer() {
    var section = document.getElementById('answerSection');
    if (section) { section.style.display = 'block'; }
    var input = document.getElementById('answerInput');
    if (input) {
      input.value = lastSubmittedText;
      input.placeholder = 'Hier kreativ lügen...';
      input.disabled = false;
    }
    var waiting = document.getElementById('waitingMessage');
    if (waiting) { waiting.style.display = 'none'; }
  }

  function hideOwnAnswer() {
    var section = document.getElementById('answerSection');
    if (section) { section.style.display = 'none'; }
    var input = document.getElementById('answerInput');
    if (input) {
      input.value = '';
      input.placeholder = 'Antwort gesendet';
    }
    var waiting = document.getElementById('waitingMessage');
    if (waiting) {
      waiting.textContent = 'Antwort gesendet – warte auf die anderen …';
      waiting.style.display = 'block';
    }
  }

  function showWaitingForOthers(message) {
    if (isScreenPage()) { return; }
    var existing = document.getElementById('nip-waiting');
    if (existing) {
      var label = existing.querySelector('.label');
      if (label) { label.textContent = message || 'Warte auf die anderen Spieler'; }
      return;
    }

    ensureWaitingStyle();

    var banner = document.createElement('div');
    banner.id = 'nip-waiting';
    banner.className = 'nip-waiting';

    var text = document.createElement('span');
    text.className = 'label';
    text.textContent = message || 'Warte auf die anderen Spieler';
    banner.appendChild(text);

    for (var i = 0; i < 3; i++) {
      var dot = document.createElement('span');
      dot.className = 'dot';
      banner.appendChild(dot);
    }

    var anchor = document.getElementById('playerAnsweredHeader') ||
                 document.getElementById('submittedList');
    if (anchor && anchor.parentNode) {
      anchor.parentNode.insertBefore(banner, anchor);
      banner.scrollIntoView({ behavior: 'smooth', block: 'center' });
    } else {
      document.body.appendChild(banner);
    }
  }

  function shakeElement(el) {
    if (!el) { return; }
    ensureToastStyle();
    el.classList.remove('nip-shake');
    void el.offsetWidth;
    el.classList.add('nip-shake');
    setTimeout(function () { el.classList.remove('nip-shake'); }, 600);
  }

  function shakeAnswerField(message) {
    var input = document.getElementById('answerInput');
    var wrapper = input ? (input.closest('.input-wrapper') || input) : null;
    shakeElement(wrapper);
    showToast(message || 'Diese Antwort gibt es schon – formuliere sie anders.');
  }

  function acceptRealAnswer(message) {
    showToast(message || 'Das war die echte Antwort!');

    var section = document.getElementById('answerSection');
    if (section) { section.style.display = 'none'; }

    var waiting = document.getElementById('waitingMessage');
    if (waiting) {
      waiting.textContent = 'Richtig geraten! Warte auf die anderen …';
      waiting.style.display = 'block';
    }

    var input = document.getElementById('answerInput');
    if (input) { input.value = ''; }
  }

  function handleVoteRejected(message) {
    ensureToastStyle();
    bloop();
    haptic('warning');

    var waiting = document.getElementById('waitingMessage');
    if (waiting) { waiting.style.display = 'none'; }

    var section = document.getElementById('votingSection');
    if (section) {
      section.style.display = 'block';
      section.classList.remove('nip-shake');
      void section.offsetWidth; // Animation neu starten
      section.classList.add('nip-shake');
      setTimeout(function () { section.classList.remove('nip-shake'); }, 600);
    }

    showToast(message || 'Das ist deine eigene Antwort – bitte wähle eine andere.');
  }

  function resetToQuestionStep() {
    var hide = ['votingSection', 'answersListWrapper', 'waitingMessage', 'activitySelectOverlay'];
    hide.forEach(function (id) {
      var el = document.getElementById(id);
      if (el) el.style.display = 'none';
    });

    // Ergebnis-Overlay wird über die Klasse 'show' gesteuert.
    ['resultOverlay', 'adminOverlay'].forEach(function (id) {
      var el = document.getElementById(id);
      if (!el) { return; }
      el.classList.remove('show');
      el.setAttribute('aria-hidden', 'true');
      el.style.display = '';
    });

    var list = document.getElementById('answersList');
    if (list) list.innerHTML = '';

    var answerSection = document.getElementById('answerSection');
    if (answerSection) answerSection.style.display = 'block';

    var question = document.getElementById('currentQuestion');
    if (question) question.style.display = 'block';

    // Auswahl aus der letzten Abstimmung entfernen
    var options = document.getElementById('votingOptions');
    if (options) options.innerHTML = '';

    // Antwortfeld der letzten Runde leeren.
    var input = document.getElementById('answerInput');
    if (input) { input.value = ''; }

    // Nach oben, damit die neue Frage sichtbar ist (nicht das alte Ende).
    window.scrollTo(0, 0);
  }

  // Neue Sitzung (z. B. nach Komplett-Reset) → alten Namen und alten Kram verwerfen.
  (function resetStaleSession() {
    try {
      var request = new XMLHttpRequest();
      request.open('GET', '/api/session', false);
      request.send(null);
      var data = JSON.parse(request.responseText || '{}');
      var session = data && data.session ? String(data.session) : '';
      if (!session) { return; }

      var stored = null;
      try { stored = localStorage.getItem('nip_session'); } catch (error) { }

      if (stored !== session) {
        try {
          localStorage.removeItem('np_playerName');
          localStorage.removeItem('np_lastAnswer');
          localStorage.removeItem('np_last_seq');
          localStorage.removeItem('np_outbox_v1');
          localStorage.setItem('nip_session', session);
        } catch (error) { /* Speicher nicht verfügbar */ }
      }
    } catch (error) { /* Server nicht erreichbar */ }
  })();

  function limitPlayerName() {
    var input = document.getElementById('playerName');
    if (!input) { return; }
    input.setAttribute('maxlength', '10');
    input.addEventListener('input', function () {
      if (input.value.length > 10) { input.value = input.value.slice(0, 10); }
    });
  }

  function decorateAnswerArea() {
    if (isScreenPage()) { return; }
    limitPlayerName();
    decorateObscureButton();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', decorateAnswerArea);
  } else {
    decorateAnswerArea();
  }

  window.io = function () { return new Socket(); };
})();

// --- Spieler: Sound-Feedback, fliegendes +Punkte, Endstand ----------------
(function setupPlayerExtras() {
  var audioCtx = null;
  var lastPoints = null;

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

  function blip(freq, duration, type, gainValue) {
    var ctx = ensureAudio();
    if (!ctx) { return; }
    var osc = ctx.createOscillator();
    var gain = ctx.createGain();
    osc.type = type || 'sine';
    var t0 = ctx.currentTime;
    osc.frequency.setValueAtTime(freq, t0);
    osc.frequency.exponentialRampToValueAtTime(freq * 1.6, t0 + duration * 0.8);
    gain.gain.setValueAtTime(0.0001, t0);
    gain.gain.exponentialRampToValueAtTime(gainValue || 0.14, t0 + 0.01);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + duration);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(t0);
    osc.stop(t0 + duration + 0.05);
  }

  function haptic(kind) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip) {
        window.webkit.messageHandlers.nip.postMessage({ type: 'haptic', kind: kind });
      }
    } catch (e) { }
  }

  function bloop() {
    var ctx = ensureAudio();
    if (!ctx) { return; }
    var osc = ctx.createOscillator();
    var gain = ctx.createGain();
    var t0 = ctx.currentTime;
    osc.type = 'sine';
    osc.frequency.setValueAtTime(260, t0);
    osc.frequency.exponentialRampToValueAtTime(165, t0 + 0.16);
    gain.gain.setValueAtTime(0.0001, t0);
    gain.gain.exponentialRampToValueAtTime(0.14, t0 + 0.01);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + 0.18);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(t0);
    osc.stop(t0 + 0.22);
  }

  function plop() { blip(420, 0.12, 'sine', 0.12); haptic('light'); }
  function ding() { blip(880, 0.28, 'triangle', 0.16); setTimeout(function () { blip(1320, 0.3, 'sine', 0.1); }, 90); haptic('success'); }

  function styles() {
    if (document.getElementById('nip-player-fx')) { return; }
    var s = document.createElement('style');
    s.id = 'nip-player-fx';
    s.textContent = [
      '@keyframes nipFly{0%{opacity:0;transform:translateY(30px) scale(.7)}25%{opacity:1;transform:translateY(0) scale(1.15)}',
      '100%{opacity:0;transform:translateY(-120px) scale(1)}}',
      '.nip-flying{position:fixed;z-index:2147483200;font:900 32px -apple-system,system-ui,sans-serif;',
      'color:#8ef0a4;text-shadow:0 4px 18px rgba(0,0,0,.55);pointer-events:none;animation:nipFly 1.5s ease-out forwards}',
      'button,.voting-option{transition:transform .12s cubic-bezier(.2,.9,.2,1) !important;}',
      'button:active,.voting-option:active{transform:scale(0.96) !important;}'
    ].join('');
    document.head.appendChild(s);
  }

  function flyDelta(delta) {
    styles();
    var target = null;
    var rows = document.querySelectorAll('#playersList li, #playersList .player-row, #playersList div');
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].textContent && ownName && rows[i].textContent.indexOf(ownName) !== -1) {
        target = rows[i];
        break;
      }
    }
    var x = target ? (target.getBoundingClientRect().right - 70) : (window.innerWidth - 90);
    var y = target ? (target.getBoundingClientRect().top + 6) : (window.innerHeight - 180);
    var el = document.createElement('div');
    el.className = 'nip-flying';
    el.textContent = (delta > 0 ? '+' : '') + delta;
    el.style.left = Math.max(12, x) + 'px';
    el.style.top = Math.max(12, y) + 'px';
    document.body.appendChild(el);
    setTimeout(function () { el.remove(); }, 1600);
  }

  // Plop beim Absenden & leichtes Haptic bei Abstimmung
  Socket.prototype.emit = (function (original) {
    return function (event, ...args) {
      if (event === 'submitAnswer') { plop(); }
      if (event === 'submitVote') { haptic('light'); }
      return original.call(this, event, ...args);
    };
  })(Socket.prototype.emit);

  // Punkteänderung: Ding + fliegendes Delta
  socket.on('pointsUpdate', function (points) {
    if (!ownName || !points || typeof points[ownName] !== 'number') { return; }
    var value = points[ownName];
    if (lastPoints !== null && value !== lastPoints) {
      var delta = value - lastPoints;
      if (delta > 0) { ding(); flyDelta(delta); }
    }
    lastPoints = value;
  });

  socket.on('answerIsReal', function () { ding(); });

  // Endstand am Spielerhandy
  function hideFinal() {
    var el = document.getElementById('nip-final');
    if (el) { el.remove(); }
  }

  socket.on('gameOver', function (payload) {
    hideFinal();
    var standings = (payload && payload.standings) || [];
    if (!standings.length) { return; }
    var el = document.createElement('div');
    el.id = 'nip-final';
    el.style.cssText = 'position:fixed;inset:0;z-index:2147483000;display:flex;flex-direction:column;' +
      'align-items:center;justify-content:center;gap:8px;padding:26px;' +
      'background:radial-gradient(circle at 50% 30%,#202a44,#06080d);color:#fff;' +
      'font-family:-apple-system,system-ui,sans-serif;';
    var html = '<div style="font-size:26px;font-weight:900;margin-bottom:10px">Endstand</div>';
    standings.forEach(function (p, i) {
      var medal = i === 0 ? '🥇' : (i === 1 ? '🥈' : (i === 2 ? '🥉' : (i + 1) + '.'));
      html += '<div style="display:flex;align-items:center;gap:10px;width:min(420px,92vw);' +
        'padding:10px 14px;border-radius:12px;background:rgba(255,255,255,.07);' +
        'border:1px solid rgba(255,255,255,.12)">' +
        '<span style="width:34px">' + medal + '</span>' +
        '<span style="flex:1;font-weight:700;color:' + (p.color || '#fff') + '">' + String(p.name || '') + '</span>' +
        '<span style="font-weight:900">' + (p.points || 0) + '</span></div>';
    });
    var best = (payload && payload.bestLie) || {};
    if (best.text) {
      html += '<div style="margin-top:14px;padding:12px 16px;border-radius:12px;background:rgba(255,255,255,.06);' +
        'max-width:min(420px,92vw);text-align:center;font-size:14px">🏆 Beste Lüge: <b style="color:#ffd479">' +
        String(best.name || '') + '</b> – „' + String(best.text) + '"</div>';
    }
    el.innerHTML = html;
    document.body.appendChild(el);
    ding();
  });

  ['questionSent', 'roundAborted', 'fullReset'].forEach(function (name) {
    socket.on(name, hideFinal);
  });

  socket.on('roundAborted', function () {
    hideFinal();
    if (typeof hideWaitingForOthers === 'function') { hideWaitingForOthers(); }
    showToast('Runde wurde abgebrochen.');
  });
})();

// --- Klick-Feedback: Rolle/Beitreten glühen + Spinner ---------------------
(function setupClickFeedback() {
  function styles() {
    if (document.getElementById('nip-click-fx')) { return; }
    var style = document.createElement('style');
    style.id = 'nip-click-fx';
    style.textContent = [
      '@keyframes nipBtnGlow{0%,100%{box-shadow:0 0 0 0 rgba(255,159,67,.0)}50%{box-shadow:0 0 0 6px rgba(255,159,67,.35)}}',
      '.nip-click-glow{animation:nipBtnGlow 1s ease-in-out 2;border-color:#ff9f43 !important;position:relative}',
      '.nip-click-glow::after{content:"";position:absolute;inset:-6px;border-radius:14px;border:2px solid rgba(255,159,67,.9);',
      'box-shadow:0 0 22px rgba(255,159,67,.55);pointer-events:none}',
      '.nip-btn-spinner{display:inline-block;width:16px;height:16px;margin-right:8px;vertical-align:-3px;',
      'border:2px solid rgba(255,255,255,.35);border-top-color:#fff;border-radius:50%;animation:nipSpin .8s linear infinite}',
      '@keyframes nipSpin{to{transform:rotate(360deg)}}'
    ].join('');
    document.head.appendChild(style);
  }

  function mark(button, label) {
    if (!button || button.dataset.nipBusy === '1') { return; }
    styles();
    button.dataset.nipBusy = '1';
    button.classList.add('nip-click-glow');
    var original = button.innerHTML;
    button.innerHTML = '<span class="nip-btn-spinner"></span>' + (label || button.textContent || 'Wird geladen …');
    button.disabled = true;
    button.setAttribute('aria-busy', 'true');
    // Nach einiger Zeit zurücksetzen, falls der Wechsel nicht erfolgt.
    setTimeout(function () {
      if (!button.isConnected) { return; }
      button.dataset.nipBusy = '0';
      button.disabled = false;
      button.classList.remove('nip-click-glow');
      button.innerHTML = original;
      button.removeAttribute('aria-busy');
    }, 8000);
  }

  function wire() {
    styles();
    var join = document.getElementById('joinGameBtn');
    if (join && !join.dataset.nipWired) {
      join.dataset.nipWired = '1';
      join.addEventListener('click', function () {
        setTimeout(function () { mark(join, 'Verbinde …'); }, 60);
      }, true);
    }
    // Rollen-Knöpfe der Web-Oberfläche (falls vorhanden)
    document.querySelectorAll('[data-role], .role-button, .roleCard').forEach(function (btn) {
      if (btn.dataset.nipWired) { return; }
      btn.dataset.nipWired = '1';
      btn.addEventListener('click', function () {
        setTimeout(function () { mark(btn, 'Wechsle …'); }, 60);
      }, true);
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', wire);
  } else {
    wire();
  }
  setTimeout(wire, 1200);
})();
