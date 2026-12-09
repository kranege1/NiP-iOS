//
//  MobileTheme.swift
//  NiP
//
//  iOS-Theme für die Web-Oberfläche im Spieler- und Admin-Modus.
//
//  Hintergrund: Im Web-CSS fehlt `button.admin` eine Textfarbe (deshalb der
//  blaue System-Buttontext), Weiß auf #4CAF50 erreicht nur 2,8:1 Kontrast und
//  die Sprach-Chips stehen in einer nicht umbrechenden Zeile. Das Skript wird
//  nach dem Laden injiziert und korrigiert Kontrast, Größen und Umbruch.
//

import Foundation
import WebKit

enum MobileTheme {
    static let css = """
    :root { color-scheme: dark; }

    html, body {
        overflow-x: hidden !important;
        -webkit-text-size-adjust: 100%;
    }

    body {
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif !important;
        -webkit-font-smoothing: antialiased;
        background-attachment: scroll !important;
        padding: 16px !important;
    }

    h1, h2, h3 {
        font-family: inherit !important;
        letter-spacing: -0.4px;
        text-shadow: 0 1px 4px rgba(0, 0, 0, 0.7) !important;
    }

    /* --- Buttons: Systemschrift, Mindesthöhe 44 pt, kein harter Schatten --- */
    button {
        font-family: inherit !important;
        color: #ffffff !important;
        text-shadow: none !important;
        border-radius: 14px !important;
        box-shadow: none !important;
        min-height: 44px;
        letter-spacing: -0.2px;
        -webkit-tap-highlight-color: transparent;
    }

    button:active { filter: brightness(0.9); }

    /* Grün war zu hell für weiße Schrift: dunkleres Grün = 5,1:1 statt 2,8:1 */
    button.primary,
    button.random,
    button.admin {
        background: #2E7D32 !important;
        color: #ffffff !important;
        font-size: 17px !important;
        font-weight: 600 !important;
    }

    button.reset {
        background: #2C2C2E !important;
        color: #ffffff !important;
        font-size: 17px !important;
        font-weight: 600 !important;
    }

    /* Abstimmungs-Buttons: neutral statt Blau, damit die Auswahl ruhig wirkt */
    button.voting-option {
        background: #2C2C2E !important;
        color: #ffffff !important;
        border: 1px solid rgba(255, 255, 255, 0.14) !important;
        font-size: 17px !important;
        font-weight: 600 !important;
        padding: 14px 16px !important;
    }

    button.admin-toggle {
        background: #C77700 !important;
        color: #ffffff !important;
        font-weight: 600 !important;
    }

    /* --- Sprach-Chips: 3er-Raster statt abgeschnittener Zeile --- */
    #adminView #readQuestionBtnGroup {
        display: grid !important;
        grid-template-columns: repeat(3, minmax(0, 1fr)) !important;
        gap: 8px !important;
        width: 100% !important;
        margin: 0 !important;
    }

    #readQuestionBtnGroup .lang-btn {
        background: #2C2C2E !important;
        color: #ffffff !important;
        width: 100% !important;
        max-width: none !important;
        margin: 0 !important;
        padding: 10px 4px !important;
        min-height: 44px !important;
        font-size: 13px !important;
        font-weight: 600 !important;
        line-height: 1.15 !important;
        white-space: normal !important;
        display: inline-flex !important;
        align-items: center;
        justify-content: center;
        gap: 5px;
    }

    #readQuestionBtnGroup .lang-btn .icon {
        width: 14px !important;
        height: 14px !important;
        margin-right: 0 !important;
        flex: 0 0 auto;
    }

    /* --- Eingabefelder im System-Look --- */
    input[type="text"],
    input[type="number"],
    textarea,
    select {
        font-family: inherit !important;
        font-size: 17px !important;
        color: #ffffff !important;
        -webkit-text-fill-color: #ffffff !important;
        background: #1C1C1E !important;
        border: 1px solid rgba(255, 255, 255, 0.14) !important;
        border-radius: 12px !important;
        padding: 12px 14px !important;
        min-height: 48px;
        box-sizing: border-box;
    }

    textarea { padding-right: 56px !important; }

    input::placeholder,
    textarea::placeholder {
        color: rgba(235, 235, 245, 0.4) !important;
        -webkit-text-fill-color: rgba(235, 235, 245, 0.4) !important;
    }

    /* --- Enge Zeilen entzerren --- */
    #areaFilter {
        min-width: 0 !important;
        flex: 1 1 auto !important;
        max-width: 100% !important;
    }

    #botCountInput {
        width: 72px !important;
        min-width: 72px !important;
        padding: 12px 6px !important;
        text-align: center;
    }

    #setBotsBtn {
        background: #2C2C2E !important;
        width: auto !important;
        margin: 0 !important;
        padding: 12px 16px !important;
        font-size: 16px !important;
    }

    #toggleRealAnswerBtn {
        width: auto !important;
        margin: 0 !important;
        padding: 12px 16px !important;
        white-space: nowrap !important;
    }

    /* Lange Beschriftungen sauber umbrechen statt über den Rand zu laufen */
    button, label, h1, h2, h3, h4 {
        overflow-wrap: break-word;
        word-break: normal;
    }

    #submitRealBtn {
        font-size: 17px !important;
        line-height: 1.25 !important;
        padding: 12px 14px !important;
    }

    /* Web-Bedienelemente, die die App nativ anbietet, ausblenden. */
    #topLeftControls, #appVersion { display: none !important; }

    /* Punkte-Tabelle: horizontale Kopfzeile, ruhigere Abstände */
    .actions-table {
        width: 100% !important;
        max-width: 100% !important;
        margin: 12px auto !important;
        border-collapse: separate !important;
        border-spacing: 0 !important;
        background: rgba(28, 28, 30, 0.88) !important;
        border-radius: 14px !important;
        overflow: hidden !important;
    }

    .actions-table thead th {
        background: transparent !important;
        color: rgba(235, 235, 245, 0.55) !important;
        font: 600 10px -apple-system, system-ui, sans-serif !important;
        text-transform: uppercase;
        letter-spacing: 0.01em;
        white-space: normal !important;
        padding: 8px 4px !important;
        border-bottom: 0.5px solid rgba(255, 255, 255, 0.14) !important;
    }

    .actions-table thead th.vertical {
        height: auto !important;
        padding: 8px 4px !important;
        white-space: normal !important;
    }

    .actions-table th,
    .actions-table td { box-sizing: border-box !important; }

    .actions-table thead th:nth-child(1) { width: 40% !important; }
    .actions-table thead th:nth-child(2) { width: 18% !important; }
    .actions-table thead th:nth-child(3) { width: 21% !important; }
    .actions-table thead th:nth-child(4) { width: 21% !important; }

    .actions-table thead th.vertical .rotated-label {
        transform: none !important;
        writing-mode: horizontal-tb !important;
        font-size: 0 !important;
        line-height: 1.15 !important;
        white-space: nowrap !important;
    }

    /* Kürzere Beschriftungen, damit nichts abgeschnitten wird. */
    .actions-table thead th.vertical .rotated-label::after {
        font-size: 9px !important;
        font-weight: 600;
        letter-spacing: 0.02em;
    }

    .actions-table thead th:nth-child(2) .rotated-label::after { content: "Punkte"; }
    .actions-table thead th:nth-child(3) .rotated-label::after { content: "Gesendet"; }
    .actions-table thead th:nth-child(4) .rotated-label::after { content: "Stimme"; }

    .actions-table tbody td {
        padding: 12px 8px !important;
        font-size: 15px !important;
        border-top: 0.5px solid rgba(255, 255, 255, 0.08) !important;
    }

    .actions-table tbody tr {
        height: auto !important;
    }

    .actions-table tbody tr:nth-child(even) {
        background: transparent !important;
    }

    .actions-table .name-cell {
        font-weight: 600;
        width: 42% !important;
    }

    .actions-table .points-cell {
        width: 16% !important;
        max-width: 16% !important;
    }

    .actions-table .status-cell {
        width: 21% !important;
        max-width: 21% !important;
    }

    /* Bereichs-Label (z. B. SPRACHEN) ruhiger und kleiner. */
    #currentQuestionArea {
        font-size: 17px !important;
        letter-spacing: 0.16em !important;
        text-transform: uppercase !important;
        opacity: 0.75 !important;
        margin-top: 2px !important;
        margin-bottom: 14px !important;
    }

    /* Antwortfeld: größer, klarere Schrift, X sauber im Feld. */
    #answerSection .input-wrapper {
        position: relative !important;
        display: block !important;
    }

    #answerInput,
    input[type="text"],
    textarea {
        caret-color: #FF9F0A !important;
        -webkit-user-select: text !important;
        user-select: text !important;
        touch-action: manipulation !important;
    }

    #answerInput {
        font-size: 17px !important;
        line-height: 1.35 !important;
        min-height: 58px !important;
        padding: 14px 48px 14px 16px !important;
        border-radius: 14px !important;
    }

    #answerSection .input-wrapper .clear-btn,
    #clearAnswerBtn {
        position: absolute !important;
        right: 10px !important;
        top: 50% !important;
        bottom: auto !important;
        transform: translateY(-50%) !important;
        width: 30px !important;
        height: 30px !important;
        border-radius: 15px !important;
        font-size: 17px !important;
        line-height: 1 !important;
        display: flex !important;
        align-items: center !important;
        justify-content: center !important;
        margin: 0 !important;
    }

    /* Werkzeugzeile: Ikons sauber unter dem Antwortfeld. */
    .nip-tools-row {
        display: flex !important;
        align-items: center !important;
        justify-content: center !important;
        gap: 12px !important;
        margin: 12px auto 0 !important;
    }

    .nip-tool-btn {
        width: 38px !important;
        height: 38px !important;
        padding: 0 !important;
        margin: 0 !important;
        border: none !important;
        border-radius: 19px !important;
        background: rgba(255, 255, 255, 0.10) !important;
        color: rgba(235, 235, 245, 0.85) !important;
        display: flex !important;
        align-items: center !important;
        justify-content: center !important;
        box-shadow: none !important;
    }

    .nip-tool-btn .icon {
        width: 19px !important;
        height: 19px !important;
        fill: none;
        stroke: currentColor;
    }

    #nip-ai-btn.nip-tool-btn {
        background: rgba(255, 255, 255, 0.14) !important;
    }

    #toggleObscureBtn.nip-tool-btn {
        background: rgba(255, 255, 255, 0.10) !important;
    }

    /* Nur die Teile zeigen, die zur aktuellen Phase gehören. */
    body.nip-phase-question #votingSection { display: none !important; }
    body.nip-phase-voting #answerSection { display: none !important; }
    body.nip-phase-results #answerSection,
    body.nip-phase-results #votingSection,
    body.nip-phase-results #waitingMessage { display: none !important; }

    /* Ergebnis-Karte: kompakt, Initialen rechts, alles auf einem Bildschirm. */
    .result-card {
        max-height: 88vh !important;
        display: flex !important;
        flex-direction: column !important;
        width: min(92vw, 640px) !important;
        padding: 16px !important;
        gap: 10px !important;
    }

    #resultList {
        overflow-y: auto !important;
        -webkit-overflow-scrolling: touch;
        display: flex !important;
        flex-direction: column !important;
        gap: 8px !important;
        padding-right: 2px;
    }

    .result-item {
        display: flex !important;
        align-items: center !important;
        gap: 10px !important;
        padding: 10px 12px !important;
        border-radius: 12px !important;
        background: rgba(255, 255, 255, 0.06) !important;
        border: 1.5px solid transparent !important;
    }

    .result-item.correct {
        border-color: rgba(52, 199, 89, 0.9) !important;
        background: rgba(52, 199, 89, 0.12) !important;
    }

    .result-item .letter-block {
        flex: 0 0 auto;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        min-width: 48px;
        padding: 5px 7px;
        border-radius: 10px;
        background: rgba(255, 255, 255, 0.12);
    }

    .result-item .letter-block .letter {
        font: 700 15px -apple-system, system-ui, sans-serif;
        line-height: 1;
        color: rgba(235, 235, 245, 0.98);
    }

    .result-item .letter-block .author {
        margin-top: 3px;
        font: 600 9px -apple-system, system-ui, sans-serif;
        line-height: 1.1;
        max-width: 64px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
    }

    .result-item .text {
        flex: 1 1 auto;
        min-width: 0;
        font-size: clamp(13px, 3.6vw, 16px) !important;
        line-height: 1.25 !important;
        overflow-wrap: anywhere;
        color: #fff;
    }

    .result-voters {
        flex: 0 0 auto;
        display: flex !important;
        flex-wrap: wrap !important;
        gap: 4px !important;
        justify-content: flex-end;
        max-width: 30%;
    }

    .vote-initial {
        font: 600 10px -apple-system, system-ui, sans-serif;
        padding: 3px 5px;
        border-radius: 6px;
        background: rgba(255, 255, 255, 0.10);
        letter-spacing: 0.02em;
    }

    /* Viele Antworten: etwas kompakter. */
    .result-card.many .result-item {
        padding: 6px 10px !important;
    }

    .result-card.many .result-item .text {
        font-size: 13px !important;
    }

    .result-card.many .result-item .letter {
        min-width: 22px;
        height: 22px;
        font-size: 12px;
    }

    /* Abstimmungsoptionen: Buchstabe als Badge am linken Rand. */
    .voting-option {
        display: flex !important;
        align-items: center !important;
        gap: 12px !important;
        padding: 10px 14px !important;
        text-align: left !important;
    }

    .voting-letter {
        flex: 0 0 auto;
        min-width: 26px;
        height: 26px;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        border-radius: 8px;
        background: rgba(255, 255, 255, 0.14);
        color: rgba(235, 235, 245, 0.92);
        font: 600 14px -apple-system, system-ui, sans-serif;
        letter-spacing: 0;
    }

    .voting-text {
        flex: 1;
        text-align: left;
        overflow-wrap: anywhere;
    }

    /* Der Spielername steht in der nativen App in der Navigationsleiste (im Browser bleibt er sichtbar). */
    body.nip-native-app #playerNameInHeader { display: none !important; }

    /* Sekundärtexte lesbar halten */
    #questionAreaLabel { color: rgba(255, 255, 255, 0.75) !important; }
    """

    /// Injiziert das Theme nach dem Laden der Seite (sowohl nativ als auch im Browser).
    static var scriptSource: String {
        let literal = jsStringLiteral(css)
        return """
        (function () {
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.nip && document.body) {
                document.body.classList.add('nip-native-app');
            }
            if (document.getElementById('nip-ios-theme')) { return; }
            var style = document.createElement('style');
            style.id = 'nip-ios-theme';
            style.textContent = \(literal);
            document.head.appendChild(style);

            \(stepperScript)
            setupBotStepper();

            // Das Sprite kennt nur '#volume', das Markup fragt '#volume-2' an –
            // dadurch fehlten die Lautsprecher-Symbole in den Sprach-Chips.
            document.querySelectorAll('use').forEach(function (use) {
                var href = use.getAttribute('href') || use.getAttribute('xlink:href') || '';
                if (href.indexOf('#volume-2') !== -1) {
                    var fixed = href.replace('#volume-2', '#volume');
                    use.setAttribute('href', fixed);
                    use.setAttributeNS('http://www.w3.org/1999/xlink', 'xlink:href', fixed);
                }
            });
        })();
        """
    }

    static var userScript: WKUserScript {
        WKUserScript(source: scriptSource, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
    }

    /// Ersetzt das Bot-Zahlenfeld durch einen Stepper (−/+).
    private static let stepperScript = """
    function setupBotStepper() {
        var input = document.getElementById('botCountInput');
        var apply = document.getElementById('setBotsBtn');
        if (!input || !apply || document.getElementById('nip-bot-stepper')) { return; }

        var box = document.createElement('div');
        box.id = 'nip-bot-stepper';
        box.style.cssText = 'display:inline-flex;align-items:center;gap:8px;';

        function makeButton(label, delta) {
            var button = document.createElement('button');
            button.type = 'button';
            button.textContent = label;
            button.setAttribute('aria-label', delta > 0 ? 'Bot hinzufügen' : 'Bot entfernen');
            button.style.cssText = 'width:44px;height:44px;border-radius:12px;border:none;' +
                'background:#2C2C2E;color:#fff;font-size:22px;font-weight:600;line-height:1;' +
                'display:inline-flex;align-items:center;justify-content:center;';
            button.addEventListener('click', function () { change(delta); });
            return button;
        }

        var value = document.createElement('span');
        value.textContent = String(parseInt(input.value || '0', 10) || 0);
        value.style.cssText = 'min-width:22px;text-align:center;font:600 17px -apple-system,system-ui,sans-serif;color:#fff;';

        function change(delta) {
            var current = parseInt(input.value || '0', 10) || 0;
            var next = Math.max(0, Math.min(8, current + delta));
            input.value = String(next);
            value.textContent = String(next);
            apply.click();
        }

        box.appendChild(makeButton('−', -1));
        box.appendChild(value);
        box.appendChild(makeButton('+', 1));

        input.parentNode.insertBefore(box, input);
        input.style.display = 'none';
        apply.style.display = 'none';
    }
    """

    /// CSS als sicheres JS-String-Literal (JSON-Encoding ist gültiges JS).
    private static func jsStringLiteral(_ value: String) -> String {
        let data = (try? JSONEncoder().encode(value)) ?? Data("\"\"".utf8)
        return String(data: data, encoding: .utf8) ?? "\"\""
    }
}
