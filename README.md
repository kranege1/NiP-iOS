# NiP – iOS-App

Native Hülle für das Partyspiel **Nobody is Perfect**. **Ein Gerät = eine Rolle:**
Spieler sehen nur ihr Spielfeld, die Spielleitung läuft auf einem eigenen Gerät
(idealerweise iPad), der Screen optional auf einem weiteren.

## Schnellstart

1. `NiP.xcodeproj` in Xcode öffnen
2. Scheme `NiP`, Ziel z. B. *iPhone 17* wählen
3. ⌘R

Voraussetzungen: Xcode 27+, iOS 18.0+, Bundle-ID `de.gerald.NiP`.

> Der Build muss aus Xcode heraus laufen. Ein `xcodebuild`-Aufruf aus einer
> Sandbox-Shell scheitert an den Swift-Macro-Caches (`swift-plugin-server`),
> weil er `~/Library/Caches` nicht schreiben darf.

## Spielanleitung

### Für Spieler (Kurzfassung)

1. **Beitreten:** App (Rolle *Spieler*) oder Web-Link/QR-Code im selben WLAN öffnen und Namen eingeben (max. 10 Zeichen).
2. **Flunkern:** Frage lesen und eine möglichst glaubwürdige falsche Antwort absenden. *(Bei **SPRACHEN**: genau zuhören und den Satz mitschreiben. Bei **ACTIVITY**: der aktive Spieler deutet, alle anderen raten den Begriff.)*
3. **Abstimmen:** Die echte Antwort unter den Vorschlägen finden und antippen (nicht die eigene).
4. **Punkte:** **+3 Punkte** pro Mitspieler, der auf deine Lüge hereinfällt · **+2 Punkte**, wenn du die echte Antwort wählst oder direkt errätst.
5. **Weiter:** Ergebnis ansehen und auf **Schließen** tippen, damit die nächste Runde startet.

### Für den Admin (Spielleitung)

1. **Lobby öffnen:** Auf dem Host-Gerät Rolle **Spielleitung** wählen. Mitspieler per Bonjour, **QR-Code** (Spiel/WLAN) oder Host-Adresse einladen; optional per **Bots**-Stepper Bots ergänzen.
2. **Spiel starten:** Unter **Automatik** Spielarten und Rundenzahl wählen, bestätigen, dass alle eingeloggt sind, und starten.
3. **Runde steuern:** Im Normalfall läuft alles automatisch (Antworten → Abstimmung → Ergebnis → nächste Runde). Hängt ein Spieler, jederzeit mit **Weiter** weiterschieben.
4. **Sonderrunden & Audio:**
   - **SPRACHEN:** Über die Sprechleiste eine Stufe (DE 0 – JA 5) abspielen; mit der ersten Antwort ist die Stufe fixiert.
   - **Vorlesen:** Über *Vorlesen & Musik* (oder Toolbar) Frage/Antworten am Screen vorlesen lassen.
5. **Spieler & Ende:** Über die Spielerliste Punkte korrigieren (`−`/`+`), KI-Hilfe freigeben, umbenennen oder entfernen. Mit **Spiel beenden (Endstand)** Podium zeigen; mit **Alles zurücksetzen** eine komplett neue Partie starten.

## Aufbau

25 Swift-Dateien unter `NiP/` sowie gebündelte Web-Assets unter `NiP/WebAssets/`:

| Datei | Aufgabe |
|---|---|
| `NiPApp.swift` | App-Einstieg |
| `ContentView.swift` | Rollenauswahl, Rollen-Shell, QR-Sheet, Fehler-Overlay |
| `AppRole.swift` | Rollen und ihre URLs |
| `WebTab.swift` | WKWebView pro Tab, Navigation, JS-Dialoge |
| `AppSettings.swift` | Einstellungen (Host-Adresse, TTS-Engine, Stimmen, Keys, Wake-Lock) |
| `SettingsView.swift` | Einstellungs-UI |
| `HostServer.swift`, `WebSocketFraming.swift`, `HostController.swift` | Lokaler HTTP/WebSocket-Server, Spiel-Zustandsautomat, Bonjour |
| `HostControlView.swift`, `AutoPlayView.swift`, `PlayerStatus.swift` | Native Spielleitung, Automatik-Steuerung, Spielerstatus |
| `HostBrowser.swift`, `NetworkInfo.swift`, `DiagnosticsView.swift` | Bonjour-Suche, Netzwerkinfos, Diagnose-Ansicht |
| `SpeechService.swift`, `GeminiSpeech.swift`, `DeepSeekSpeech.swift`, `CloudSpeech.swift` | Sprachausgabe (System, Gemini-TTS, DeepSeek-TTS, OpenAI-kompatibel) |
| `BotBrain.swift`, `TermPool.swift`, `RoomPersistence.swift` | KI-/Zufalls-Bots, Fragenpool (`terms.js`), Spielstand-Persistenz |
| `MobileTheme.swift`, `QRCodeView.swift`, `WebAssets.swift` | Web-CSS/JS-Injection, QR-Code-Generator, Asset-Auslieferung |

## Lokaler Server

Die Spielleitung hostet das Spiel selbst: `HostServer.swift` startet einen
`NWListener`, liefert die gebündelten Web-Dateien aus `WebAssets/` per HTTP aus
und spricht WebSocket (`/ws`). `ws-client.js` ersetzt dabei `socket.io-client`
und wird unter `/socket.io/socket.io.js` ausgeliefert, damit das bestehende
Frontend unverändert bleibt.

| Baustein | Datei | Stand |
|---|---|---|
| HTTP-Auslieferung der Assets | `HostServer.swift` | fertig |
| WebSocket-Handshake + Frames | `WebSocketFraming.swift` | fertig |
| Heartbeat (`ping`), damit die UI „Verbunden“ zeigt | `HostServer.swift` | fertig |
| Bonjour-Annonce `_nip._tcp` | `HostServer.swift` | fertig |
| Lobby: `playerJoin`, `updatePlayers`, `updatePlayersAdmin` | `HostServer.swift` | fertig |
| Runde: `sendQuestion`, `submitAnswer`, `submitRealAnswer` | `HostServer.swift` | fertig |
| Abstimmung: `startVoting`, `submitVote`, `votingUpdate` | `HostServer.swift` | fertig |
| Auswertung: `presentResults`, `revealAnswers`, `pointsUpdate` | `HostServer.swift` | fertig |
| Punkte: 3 pro gewähltem Fake, 2 für richtige Antwort | `HostServer.swift` | fertig |
| Bots (`setBots`, Antworten, Stimmen) | `HostServer.swift` | fertig |
| Activity-Spieler-Auswahl | `HostServer.swift` | fertig |
| Host-Suche auf Spieler- und Screen-Geräten | `HostBrowser.swift` | fertig |
| Fester Port 8080 + QR mit LAN-Adresse | `HostServer.swift`, `QRCodeView.swift` | fertig |
| Reconnect: 2 Minuten „offline“, Punkte/Farbe bleiben | `HostServer.swift` | fertig |

Der Host nimmt beim ersten Start einen freien Port, **merkt ihn sich** und
versucht ihn beim Neustart zuerst wieder zu belegen. So bleiben die Adressen
auf allen Geräten gültig. Klappt das nicht, wechselt der Port – die Host-Ansicht
lädt dann automatisch auf die neue Adresse um, Spieler bekommen in der
Fehleransicht „Neues Spiel suchen“. Damit kann
„Address already in use" nicht mehr auftreten – auch nicht direkt nach einem
Neustart.

Ein Host kann über mehrere Netzwerkschnittstellen (WLAN, AWDL, Peer-to-Peer)
mehrfach angekündigt werden. Die Suche prüft jeden Fund per `/api/version` und
fasst Einträge mit gleicher URL **oder gleicher IP** zu einem Eintrag zusammen.

Ist Bonjour nicht verfügbar (`ServiceNotRunning`), läuft der Server trotzdem
weiter und die Diagnose zeigt „Auffindbarkeit: nur per Adresse" mit einem
Verweis auf *Einstellungen → Datenschutz & Sicherheit → Lokales Netzwerk*.
Der Host versucht die Anmeldung bei jedem Serverstart und beim Zurückkehren in
den Vordergrund erneut – so repariert sich eine einmalig verweigerte Freigabe
von selbst. Gäste kommen notfalls über QR-Code oder Adresse rein. Spieler finden ihn über
`NetService` (`_nip._tcp`) – die fertige URL steht im TXT-Record, es wird also
nichts aufgelöst oder abgetippt.

Die Assets liegen flach im Bundle (Xcode synchronisiert den Ordner), deshalb
sucht `WebAssets.swift` zuerst ohne Unterordner.

## Rollen und ihre URLs

| Rolle | Adresse | Gerät | Zweck |
|---|---|---|---|
| Spieler | `/` | jedes iPhone | Name eingeben, beitreten, antworten – ohne Admin-Zugang |
| Spielleitung | `/?admin=1` | eigenes Gerät, ideal iPad | Begriff laden, Bots, Frage senden, auflösen |
| Screen | `/screen.html` | optional zweites iPad | Live-Ansicht für Beamer, inkl. Vollbild |

Beim ersten Start wählt man die Rolle; sie wird gespeichert und ist danach die
einzige Ansicht der App. Ein Wechsel ist nur über *Einstellungen → Rolle
wechseln* möglich (mit Rückfrage) und trennt die Verbindung.

Die Spielleitung hat zusätzlich einen QR-Button im Header (`/QR.html`).

## Design

Die native Oberfläche folgt den Apple Human Interface Guidelines:

| Element | Umsetzung |
|---|---|
| Navigation | `NavigationStack` mit Inline-Titel (Rolle + Host), Aktionen in der Toolbar |
| Rollenwahl | `List` mit `.insetGrouped`, Zeilen mit SF Symbol, Untertitel und Chevron |
| Einstellungen | `Form` mit Sections, Headern/Footern, `LabeledContent`, Standard-Toggle |
| Fehlerzustand | `ContentUnavailableView` mit „Erneut versuchen“ (`.borderedProminent`) |
| Farben | semantische Systemfarben (`Color(.systemBackground)`, `.secondary`, `.tertiary`), Tint `.orange` |
| Typografie | Dynamic Type über `.headline/.body/.caption`, keine fixen Punktgrößen |
| Bedienelemente | Toolbar-Buttons mit `Button(_:systemImage:)` → automatische Accessibility-Labels |

Die App läuft bewusst im Dark Mode, weil die Web-App dunkel ist und ein heller
Rahmen um dunklen Inhalt unruhig wirkt.

## Gerätename im WLAN

iOS 16+ gibt `UIDevice.name` nur noch als „iPhone" bzw. „iPad" zurück – der vom
Nutzer vergebene Gerätename ist ohne Sonder-Entitlement von Apple gesperrt.
Deshalb gibt es unter *Einstellungen → Gerät → Name im WLAN* ein eigenes Feld;
dieser Name steht im Bonjour-Eintrag und im TXT-Record und ist damit das, was
Spieler in der Liste sehen.

## Host-Adresse

Es gibt keine fest eingestellte Serveradresse mehr. Spieler und Screen finden
den Host automatisch über Bonjour. Nur wenn das Netz die Geräte trennt, lässt
sich unter *Einstellungen → Host-Adresse (optional)* eine Adresse eintragen —
leer bedeutet automatische Suche. Die Spielleitung sieht dieses Feld nicht,
weil sie selbst der Host ist.

## Expertenmodus entfernt

Die klassische Web-Admin-Seite wird nicht mehr geladen. Die Leitung ist komplett
nativ: Status, Sprachen (Vorlesen), Automatik, Diagnose, QR, Weiter schieben,
Antwort einblenden, Bots, Spieler und Reset. `/api/answer` liefert Frage und
echte Antwort für den reinen Host – sie verlässt das Gerät nicht.

## Sprachausgabe (nativ)

Unter *Leitung → Sprachen* liegen sechs Vorlese-Tasten (Deutsch, Englisch,
Litauisch, Griechisch, Ungarisch, Japanisch). Sie lesen die aktuelle Frage über
`AVSpeechSynthesizer` vor – die Web-Ausgabe (`speechSynthesis`) funktioniert im
WKWebView nicht. Fehlt eine Stimme auf dem Gerät, ist die Taste ausgegraut;
Zusätzliche Stimmen lassen sich unter *iOS-Einstellungen → Bedienungshilfen →
Gesprochene Inhalte → Stimmen* laden (Enhanced kostet ein paar MB, Premium bis
~500 MB). Unter *Einstellungen → Stimmen* wählt man pro Sprache die Stimme; die
App nimmt automatisch die beste installierte (Premium > Verbessert > Standard)
und spricht sie **über den Identifier** an – der häufige Fehler anderer Apps,
`AVSpeechSynthesisVoice(language:)` zu nutzen (liefert immer die Compact-Stimme),
tritt hier nicht auf. Neben jeder Sprache zeigt ▶ einen Hörtest; die Konsole
loggt Name und Qualität der gewählten Stimme. Nach dem Laden einer Stimme die App
neu starten (Stimmliste wird beim Start geladen).

## Spielleitung (nativ)

Die „Leitung"-Ansicht ist jetzt nativ: Status, Automatik-Steuerung, Diagnose,
QR sowie eine Spielerliste mit Punkte-Korrektur (−/+) und Entfernen per Wischen.
Bots laufen über einen Stepper. Die klassische Web-Admin-Seite erscheint nur
im nativen Bildschirm – dort gibt es
manuelle Fragenwahl, Sprachtasten und das Überschreiben der echten Antwort.

## Vorlesen über den Screen

- **Screen-Knopf „🔊 Vorlesen"** liest **Frage und alle Antworten** vor, mit
  expliziten Buchstaben („Antwort A: …", „Antwort B: …"). Der Host erzeugt die
  Audiodatei (`/api/speak/all`) mit seiner Engine und **schnellerer Sprechweise**
  (Systemstimme `rate 0.57`, Cloud `speed 1.2`); DeepSeek-TTS bietet keine
  Geschwindigkeitsregelung. Der Screen spielt die Datei ab.
- Die Sprach-Tasten in der Leitung gehen per `/api/speak` an den Server:

- Ist ein **Screen verbunden**, erzeugt der **Host** die Audiodatei mit seiner
  eingestellten Engine (Cloud → MP3, DeepSeek → WAV, Systemstimme → als WAV
  mitgeschnitten), legt sie unter `/api/speech/<id>` ab und schickt den Screen-
  Clients ein `speak`-Ereignis mit der URL. Die Screen-Seite spielt die Datei ab
  (`new Audio(url)`), sodass die **schöne Host-Stimme** aus der zentralen Anlage
  kommt.
- Ohne Screen (oder bei Fehlern bei der Erzeugung) spricht der **Host selbst**
  bzw. der Screen mit seiner Systemstimme.
- Die letzten fünf Audios werden vorgehalten, ältere verworfen.

## Ausgabe-Engine für die Sprachen

*Einstellungen → Sprachausgabe* wählt die Engine; die Vorlese-Tasten passen sich an:

| Engine | Sprachen |
|---|---|
| Apple (System) | Deutsch, Englisch, Litauisch, Griechisch, Ungarisch, Japanisch |
| DeepSeek | Mandarin, Kantonesisch, Englisch, Japanisch, Koreanisch, Malaiisch |
| Cloud (OpenAI-kompatibel) | wie Apple (alle Sprachen über eine Stimme) |

DeepSeek erkennt die Sprache am Text; deshalb bekommt der Begriff einen kurzen
Anlauf in der Zielsprache (z. B. 「用語：…」 für Japanisch). Key: eigener
DeepSeek-Key oder der bereits hinterlegte Bot-Key. Fällt DeepSeek aus, spricht
die Systemstimme.

## Antwortfeld

- Bereichs-Label klein und gesperrt (17 pt, uppercase)
- Eingabefeld 17 pt, „×" rechts mittig im Feld
- darunter eine ruhige Reihe mit zwei 38-pt-Ikonen: Auge (Sichtschutz,
  offen/durchgestrichen) und Roboter (KI), dezent grau

## Cloud-Stimme (optional)

*Einstellungen → Cloud-Stimme*: OpenAI-kompatible Sprachausgabe
(`POST /v1/audio/speech`, Standard `gpt-4o-mini-tts`, Stimme `alloy`). Sie spricht
viele Sprachen inkl. Deutsch, Griechisch, Ungarisch und Litauisch. Ist sie aus
oder schlägt der Aufruf fehl, spricht automatisch die beste Systemstimme.

Hinweis: Die DeepSeek-TTS (`/v1/tools/tts`, Stimmen `stella`/`tide`) kann nur
Chinesisch, Kantonesisch, Englisch, Japanisch, Koreanisch, Malaiisch, Arabisch,
Indonesisch, Thai und Vietnamesisch – kein Deutsch.

## KI-Antwort für ausgewählte Spieler

Die Spielleitung kann pro Spieler (Sternchen-Menü in der Spielerliste) die
**KI-Verfeinerung** freigeben. Diese Spieler sehen im Antwortbereich den Knopf
einem kleinen Roboter-Symbol oben rechts im Antwortfeld: Sie tippen ein bis
zwei Stichworte, der Server
formt daraus eine plausible, aber falsche Antwort und füllt das Feld. Dabei gilt
dieselbe Kette wie bei den Bots: **DeepSeek (mit Key) → Apple Foundation Models
(on-device) → Fehlermeldung**.

## ACTIVITY-Runden

- Der **deutende Spieler** sieht eine eigene Karte: „Du bist dran", ein
  **Haltefeld** und den Knopf **„Deutung beenden → Abstimmung"**. Der Begriff
  erscheint nur, solange das Haltefeld gedrückt wird (Pointer-/Touch-Events,
  `touch-action: none`); im Ruhezustand steht dort „👆 Gedrückt halten" und der
  Begriff ist nicht im DOM. Textbox und Sichtschutz sind ausgeblendet.
- **Alle anderen** sehen „‹Name› deutet gerade – schreib auf, welcher Begriff
  gemeint ist." und tippen wie gewohnt.
- Die Auswahl läuft über eine gemischte Warteschlange: Jeder ist einmal dran,
  erst danach wird neu gemischt – und nie zweimal direkt hintereinander.
- Beim Senden der Frage laufen auf allen Geräten die Namen durch
  (`activityPlayer` + `activityCandidates` im `questionSent`-Payload).
- Der Deutende **stimmt nicht ab** (Server lehnt mit Hinweis ab). Nach der
  Auflösung kann er im Ergebnis **eine Antwort als „Beste Antwort" markieren** –
  ohne Punkte, nur als Ehre (Broadcast `bestAnswerChosen`).
- Bei ACTIVITY ist der Begriff automatisch die echte Antwortoption – die
  Abstimmung hat also immer mindestens zwei Möglichkeiten.
- Kein Timer.

## Datenpflege `terms.js`

Stand: **1071 Einträge** (Ausgangslage 1430).

- 278 exakte Dubletten entfernt, 28 doppelte Antworten je Bereich entfernt
- 44 Länderzusätze bei RATE DIE STADT entfernt
- 21 TABU-Antworten neu formuliert (keine verbotenen Wortstämme), 2 Lösungswörter
  aus Antworten entfernt
- 178 generierte Schema-Fragen („Was passierte ‹Jahr›…", „Welches Land…",
  „Die ganze Mannschaft…", „Noch nicht…") aus Geschichte/Kultur entfernt
- **125 kuratierte, überprüfbare Einträge** ergänzt (Geschichte 35, Kultur 30,
  Natur 20, Wissenschaft 15, Geographie 15, SPRACHEN 10)
- 4 Fehlsortierungen umgehängt (Avatar, Agile, Aerial Yoga, Agathodaimon)

Verteilung: Geschichte 141 · Kultur 128 · Verschiedenes 196 · ACTIVITY 102 ·
TABU 99 · RATE DAS LAND 86 · RATE DIE STADT 92 · Wissenschaft 64 · SPRACHEN 60 ·
Natur 55 · Geographie 48.

Zusätzlich wurden **103 englische Vokabeln** aus Geschichte entfernt (Ewer,
Clew, Fain, Maim …) und durch **55 weitere überprüfbare Geschichts-Fragen**
ersetzt. `Bull Run` und `E-Girl / E-Boy` wurden nach Verschiedenes bzw. Kultur
umgehängt. Endstand: **1016 Einträge**, Geschichte 84.

Danach wurde die zweite Sammlung aus dem Repo (`public/terms/main.js`, 1047 Fragen,
17 Themen) gesichtet und **397 geprüfte Einträge** übernommen:
fünf neue Bereiche **ESSEN & TRINKEN (36), SPORT & SPIELE (33), MYTHOLOGIE (45),
INTERNET (36), BAUWERKE (38)** sowie Zuwachs für Kultur (+58), Wissenschaft (+71),
Geschichte (+31), Verschiedenes (+32), Natur (+14), Geographie (+3).
Verworfen: 186 zu kurze/Junk-Antworten, 288 bereits vorhandene Begriffe und
101 Einzelwort-Vokabeln. Die fünf neuen Bereiche wurden anschließend **kuratiert
und vollständig durch überprüfbare Faktenfragen ersetzt**:

| Bereich | Fragen | Beispiel |
|---|---:|---|
| ESSEN & TRINKEN | 35 | „Welches Gewürz färbt Curry gelb?" → Kurkuma |
| SPORT & SPIELE | 34 | „Wie lang ist ein Marathon?" → 42,195 Kilometer |
| MYTHOLOGIE | 35 | „Wer ist der griechische Göttervater?" → Zeus |
| INTERNET | 34 | „In welchem Jahr startete YouTube?" → 2005 |
| BAUWERKE | 26 | „Wer entwarf den Eiffelturm?" → Gustave Eiffel |

Stand: **1455 Einträge in 17 Bereichen**.

Neu: Bereich **FILM & SERIEN (35)** mit kuratierten, überprüfbaren Fragen
(„Wer spielte Jack Dawson in Titanic?" → Leonardo DiCaprio).

Alle weiteren Fragen-Pools im Repo wurden geprüft (`public/terms/main.js`,
`public/terms/OLD/main.js`, `public/terms/OLD/mmm.txt`, `NiP.zip`) – sie enthalten
keine verwertbaren neuen Inhalte: entweder schon vorhanden, Junk („Noch nicht")
oder englische Vokabeln. Die offiziellen Kartentexte des Ravensburger-Spiels sind
urheberrechtlich geschützt und nicht verfügbar.

### Gruppierung der Bereiche

Die Spielarten-Auswahl ist gruppiert:

- **Alle Spielarten** (Standard) – alles gemischt
- **Alle NiP-Bereiche** – nur klassische Runden (Geschichte, Kultur, Natur,
  Geographie, Wissenschaft, Verschiedenes, Mythologie, Bauwerke, Internet,
  Essen & Trinken, Sport & Spiele)
- **Nur Sonderrrunden** – TABU, RATE DAS LAND, RATE DIE STADT, ACTIVITY, SPRACHEN

Darunter folgen die Bereiche getrennt nach „NiP-Bereiche" und „Sonderrrunden";
die Fußzeile zeigt „N von 16 Bereichen aktiv".

## KI-Antworten je Gebiet

Der Roboter-Knopf und die Bots kennen das Gebiet und liefern passende Formen:

| Gebiet | Erwartete Antwort | Vorgabe im Prompt |
|---|---|---|
| RATE DIE STADT | Stadtname (1–3 Wörter) | „Nenne eine ANDERE Stadt, auf die höchstens EINES der Stichworte zutrifft" |
| RATE DAS LAND | Ländername | „Nenne ein ANDERES Land, auf das NICHT alle Stichworte zutreffen" |
| ACTIVITY | einzelner Begriff (1–3 Wörter) | „Nenne einen anderen plausiblen Begriff, kein Satz" |
| TABU | kurze Umschreibung (≤ 60 Zeichen) | wie normale Definition |
| SPRACHEN | falsche deutsche Bedeutung (Satz) | „Formuliere EINE falsche deutsche Bedeutung" |
| Geographie, Geschichte, Kultur, Natur, Wissenschaft, Verschiedenes | kurze falsche Definition (≤ 60 Zeichen) | „kurze, plausibel klingende, aber falsche Definition" |

Zusätzlich bekommt das Modell – wenn bekannt – die **echte Antwort** als verbotenen
Wert mit („Die richtige Antwort lautet X – verwende sie auf keinen Fall").
Ortsnamen werden nachträglich auf 1–3 Wörter gekürzt und von Satzzeichen befreit.

## KI-Bot-Antworten

Beim Senden einer Frage holt der Host Antworten in drei Stufen:

1. **DeepSeek** – wenn in *Einstellungen → KI für Bot-Antworten* ein API-Key steht
   (Modell default `deepseek-chat`). Timeout 3,5 s.
2. **Apple Foundation Models** – on-device, wenn kein Key gesetzt ist und das
   Gerät Apple Intelligence bietet (iOS 26+).
3. **Zufallsantworten** – eingebaute Vorlagen, falls beides nicht geht.

Bot-Stimmen bleiben unverändert zufällig.

## Bots und Spieler entfernen

- Bots werden beim Wiederherstellen der Sitzung **nicht** mehr als offline
  geladen; sie entstehen ausschließlich über den Bot-Stepper und gelten immer
  als online.
- Einzelne Spieler lassen sich vor dem Start entfernen: in der Automatik-Liste
  nach links wischen (oder lange drücken → Entfernen), ebenso in der Leitung.

## Bots

Statt Zahlenfeld und „Setze Bots" gibt es im Admin-UI einen Stepper (−/＋).
Jede Änderung wirkt sofort (0–8 Bots).

## Namenslänge

Spielernamen sind auf **10 Zeichen** begrenzt: im Eingabefeld (`maxlength`),
beim Namen der Spielleitung in den Einstellungen und zusätzlich hart im Server
(ältere Clients oder Direktaufrufe werden ebenfalls gekürzt).

## Gemini-Key prüfen

Beim Öffnen der Einstellungen und über den Knopf **„Key prüfen"** validiert der
Host den Gemini-Key gegen die Modell-Liste (`/v1beta/models`, kostet kein
TTS-Kontingent). Ergebnis: **grüner Haken** samt Meldung „Key gültig" oder
**rotes Kreuz** mit dem konkreten Fehler (HTTP-Status/API-Meldung). Der Check
prüft zusätzlich, ob ein **TTS-Modell** freigeschaltet ist, und übernimmt es
automatisch. „Stimme testen" spricht einen Satz, meldet die Antwortzeit und
zeigt bei Fehlern den konkreten Grund an (inkl. Antwort-Ausschnitt der API).
Timeouts: Key-Check 12 s, TTS-Erzeugung 45 s. Die TTS-Anfrage läuft über
**`streamGenerateContent` (SSE)**, damit sofort Daten fließen und die Verbindung
nicht in einen Timeout läuft; scheitert das, wird `generateContent` versucht.
Diagnose: `GET /api/tts/test` liefert `{ok, bytes/error, seconds}`.

## Offline-Sprachpaket (SPRACHEN)

Alle **60 SPRACHEN-Sätze** liegen vorproduziert in **6 Sprachen** als MP3 im
App-Bundle (`WebAssets/sprachen-audio/spr-<hash>-<sprache>.mp3`, 360 Dateien,
9,3 MB). Der Host erkennt sie über einen FNV-1a-Hash des Satzes und liefert die
Datei sofort aus (`/spr-<hash>-<sprache>.mp3`) – keine Synthese, keine
Wartezeit, unabhängig von den Stimmen des iPads. Fehlt ein Satz, greift die
Live-Erzeugung (Screen-Systemstimme) als Fallback.

Stimmen beim Erzeugen: Anna Premium (de), Ava Premium (en), Melina (el),
Tünde (hu), Kyoko (ja), Ona (lt). Der deutsche Satz wird bewusst mit der
Aussprache der Zielsprache gesprochen.

**Litauisch:** Die macOS-Stimme „Ona" liest lateinischen Text fast wie Deutsch,
weil sich die Schreibweisen ähneln. Deshalb wird der Satz für die litauischen
Dateien in **litauische Schreibweise** übertragen (sch→š, z→c, w→v, ei→ej,
ie→y, ch→h, ä/ö/ü→e/io/iu). Erst dadurch wird die litauische Aussprache
deutlich hörbar.

## UX-Details (aktueller Stand)

- **Leitung:** Phasen-Anzeige (Frage/Abstimmung/Ergebnis), Spinner + Sperre bei
  „Nächste Frage"/„Weiter schieben"/„Antwort einblenden".
- **Screen:** Frage blendet weich ein, Antwortzeilen erscheinen gestaffelt, die
  echte Antwort pulsiert grün, Fortschrittsbalken für Antworten (X/Y) und
  Stimmen (X/Y), Idle-Hinweis „Warte auf die erste Frage".
- **Spieler:** Button heisst jetzt „Antwort senden" (einmalig, keine
  Aktualisierung), SPRACHEN-Runden zeigen den Hinweis „Hör zu …".

## Vorlesen am Screen

- Knopf **„🔊 Vorlesen"** liest Frage + Antworten; erneutes Drücken **stoppt** sofort
  (Label: „Liest vor … (nochmal zum Stoppen)", Hinweis „Vorlesen gestoppt").
- In **SPRACHEN-Runden ist der Knopf blockiert** („In SPRACHEN wird der Satz nur
  über die Sprachknöpfe gelesen.") — die Geheimfrage wird dort nie vorgelesen.
- Stopp vom Host oder eine neue Runde beendet das Vorlesen ebenfalls
  (`speakStop` stoppt die lokale Systemstimme und laufende Audios).

## Klick-Feedback

- **Rollenauswahl:** gewählte Rolle leuchtet orange (Rahmen + Glow + Zeilen-Hintergrund),
  der Pfeil wird zum **Ladekreis**, dann wird gewechselt.
- **Spiel suchen/beitreten:** Zeile glüht, Ladekreis ersetzt den Pfeil; im Web
  zeigt „Beitreten" Glow + Spinner („Verbinde …").

## „Weiter" (Leitung) tut immer etwas

| Phase | Wirkung |
|---|---|
| Lobby | nächste Frage starten |
| Frage | Abstimmung starten; ohne Antworten → nächste Frage |
| Abstimmung | Ergebnis anzeigen |
| Ergebnis | nächste Frage starten (kein leerer Lobby-Zustand mehr) |

## Automatik ohne Timer

Die Automatik schaltet **sofort** weiter, sobald alle **online Mitspieler**
(inkl. einer mitspielenden Spielleitung `*Name`) und Bots geantwortet/gestimmt
bzw. das Ergebnis bestätigt haben. Es gibt **keine Sicherheits-Timer**: Hängt etwas
(z. B. ein Gast ist weg), drückt die Leitung einfach **„Weiter"**.

## Antwort-Prüfung (Dubletten & richtige Antwort)

Normalisierung vor jedem Vergleich: Kleinschreibung, Umlaute/Akzente entfernt,
Satzzeichen entfernt, deutsche/englische Artikel (der/die/das/ein/the …) ignoriert.

| Fall | Verhalten |
|---|---|
| genau wie die Antwort eines Mitspielers | **konsolidiert**: beide Antworten werden **eine** Option, Autoren erscheinen zusammen (z. B. „Anna, Ben"); beide gelten als gesendet. Bei Stimmen bekommt **jeder Autor 3 Punkte pro Stimme**. |
| eigene Antwort erneut senden | ersetzt die eigene (kein Fehler) |
| exakt die echte Antwort | **+2 Punkte**, Antwort wird nicht als Lüge übernommen; wer sie getippt hat, **darf sie in der Abstimmung wählen**. Die echte Antwort zählt als eigene Option – die Abstimmung startet dadurch auch dann, wenn nur eine Lüge existiert. Tippen **alle** die echte Antwort, geht es direkt zum Ergebnis (auch in der
Automatik, ohne dass jemand eine Lüge abgibt). |
| Tippfehler (≥ 85 % Ähnlichkeit) | **+2 Punkte** („Schreibweise egal") |
| Spieler nennt nur einen Teil der echten Antwort (z. B. „1969" bei „1969, in Paris") | **+1 Punkt** („Teilweise richtig") |
| Spieler nennt mehr als die echte Antwort | wie eine normale Lüge (nur bei Tippfehler-Ähnlichkeit +2) |
| SPRACHEN-Runde | nur exakte Treffer zählen |

## Antwort verbergen nach dem Senden

Sobald ein Spieler seine Antwort abgeschickt hat, wird das Eingabefeld samt
Senden-Knopf **ausgeblendet** und durch „Antwort gesendet – warte auf die
anderen …" ersetzt. So kann niemand am Nachbar-Handy mitlesen. Mit der nächsten
Frage erscheint das Feld automatisch wieder.

## Spielleitung: neue Aktionen

- **Spiel beenden (Endstand)** fragt kurz nach und zeigt dann Podium + beste
  Lüge (Screen und Spieler). **Danach werden alle Punkte auf 0 gesetzt** und die
  Rundenhistorie geleert – die nächste Frage startet ein neues Spiel.
- **Umbenennen:** Spielerzeile **lange drücken** → „Umbenennen …" → neuen Namen
  eingeben (max. 10 Zeichen). Punkte, Stimmen und Antworten bleiben erhalten,
  der Spieler bekommt den neuen Namen sofort angezeigt.
- **Neuen Namen erzwingen:** im Spieler-Menü (✨-Menü der Spielerzeile). Der
  Spieler bekommt `renameRequired`, sein Gerät löscht den gemerkten Namen und
  zeigt wieder die Namenseingabe.
- **Runde abbrechen** (mit Rückfrage) – verwirft Antworten/Stimmen der Runde,
  Punkte und Spieler bleiben.
- **Spiel beenden (Endstand)** – zeigt Podium + beste Lüge am Screen und bei den
  Spielern.
- **Nächste Frage** fragt nach, wenn schon Antworten/Stimmen vorliegen.
- **Hinweis bei Stocken:** „Seit 60 s keine Antwort/Stimme von …" im Status.
- **Musik-Lautstärke** für die Sieger-Melodien (Regler in der Leitung).
- **„Bots & Offline aufräumen"** entfernt übrig gebliebene Bot-/Offline-Spieler
  (z. B. aus früheren Testrunden).

## Endstand & Historie

- **Immer ohne Scrollen:** Der Screen passt den Inhalt automatisch an. Erst
  kompaktere Zeilen, dann wird die **Punkte-Animation ausgeblendet**, zuletzt
  die Tabelle proportional verkleinert — die Ergebnistabelle ist immer komplett
  sichtbar (getestet mit 10 Spielern / 11 Antworten).
- **Podium am Screen**: Plätze 2–1–3 mit Medaillen, darunter die **vollständige
  Rangliste aller Spieler** (1., 2., 3., 4. …), Konfetti und „Beste Lüge".
  Die Spielleitung zählt als Mitspieler (`*Name`) ganz normal mit — in der
  Punkte-Animation und im Endstand.
- **Host & Spieler** zeigen den Endstand als Overlay (Medaillen + Punkte, dazu
  „Beste Lüge"). Host bekommt „Neues Spiel starten", Spieler „Verstanden".
  Die angezeigten Punkte sind der **Endstand** – erst danach wird auf 0
  zurückgesetzt.
- **Rundenhistorie** (letzte 3) am Screen unten links: Frage + Spieler mit dem
  größten Punktezuwachs.
- **Spieler-Feedback:** „Plop" beim Absenden, „Ding" + aufsteigendes `+N` bei
  Punkten, Endstand-Overlay nach Spielende.

## Punkte-Animation (Screen)

Sobald die Ergebnisse feststehen und Punkte vergeben sind, zeigt der Screen
**beides in einem Overlay**: oben die **Ergebnistabelle** mit den Spalten
`#` · `Antwort` · `Geschrieben` · `Getippt` (auf schmalen Geräten als zwei Zeilen
mit „Geschrieben:/Getippt:"-Labels). Die echte Antwort ist grün hinterlegt und mit
**„✔ RICHTIG"** markiert; Bots erscheinen als „#Name". Antworten stehen in
großer Schrift, die Frage wird beim Erscheinen animiert vergrößert, und die
Punkteliste schrumpft 3 s nach dem letzten Einschlag. Namen in „Getippt" haben die
Spielerfarbe. Wer die echte Antwort direkt getippt hat, erscheint unter der Tabelle
als „Richtig getippt: Name (+2 Punkte)". und darunter die
**Duolingo-artige Punkte-Animation**: dunkles Radial-Overlay mit Partikel-Canvas,
Liste **aller Spieler** (nach neuem Punktestand), jede Zeile erscheint von oben
nach unten und dann **kracht die neue Punktzahl von oben in die alte**:

- alte Zahl fällt verblasst nach unten weg, neue Zahl stürzt mit Überschwingen
  hinein, Zeile **wackelt**, leuchtet golden auf, Funken sprühen aus der Zahl
- `+delta` ploppt grün danach auf
- Sound: dumpfer Einschlag + aufsteigender Akkord (Tonhöhe/Notenzahl wachsen mit
  der Punktzahl), bei ≥25 Punkten zusätzlich Konfetti
- Finale: Konfetti-Regen, Fanfare und die **Führungszeile wächst** hervorgehoben
- Bei **jedem** Punkte-Screen wird eine von **12 kurzen Melodien** zufällig
  eingespielt (max. ~10 s) – gespielt mit **echten Klavier-Samples**
  (Salamander Grand Piano von Alexander Holm, CC-BY 3.0; 30 Samples als MP3 im
  Bundle, ~2 MB, per Web Audio gepitcht und mit Anschlag/Ausklingen abgespielt).
  Reine Synth-Töne gibt es nur noch als Notfall-Fallback: Für Elise, Ode an die Freude, Prelude C-Dur, Rondo alla
  Turca, Schicksalssinfonie, Halle des Bergkönigs, Gymnopédie, Clair de Lune,
  Tanz der Zuckerfee, Zarathustra sowie zwei eigene NiP-Jingles.
- Das Overlay **bleibt stehen**, bis weitergegangen wird (alle Spieler haben
  gedrückt oder der Admin schiebt weiter) – Hinweis „Weiter, sobald alle bereit
  sind …"; mit der nächsten Frage (oder einem Reset) verschwindet es.

## SPRACHEN-Runde

Der Satz wird **nicht angezeigt**. Spieler und Screen sehen
„🔊 Hörsatz – hör gut zu". **Vorgelesen wird nur auf Knopfdruck des Admins**
(Sprechleiste/Toolbar/Leitung) – kein automatisches Vorlesen beim Rundenstart.
Über die Sprachknöpfe lässt sich der Satz beliebig oft in jeder Sprache
wiederholen; die Audio-Dateien kommen aus dem Offline-Paket.

**Punkte nach vereinbarter Stufe:** Die Gruppe einigt sich auf eine Sprachstufe
(z. B. LT · 3). Der Admin spielt sie einmal ab – die Stufe wird in der Sprechleiste
grün markiert und gilt für die Runde. Wer den Satz richtig mittippt, bekommt die
Punkte dieser Stufe. Solange noch niemand geantwortet hat, lässt sich die Stufe
wechseln; **mit der ersten Antwort wird sie gesperrt** (spätere Wiedergaben
ändern die Punkte nicht mehr).

| Sprache | Punkte |
|---|---:|
| Deutsch | 0 |
| Englisch | 1 |
| Ungarisch | 2 |
| Litauisch | 3 |
| Griechisch | 4 |
| Japanisch | 5 |

Je später (nach einer leichteren Sprache) die Antwort kommt, desto weniger
Punkte gibt es. Die Sprechleiste zeigt die Werte direkt an und ist **nach Punkten sortiert**:
DE 0 · EN 1 · HU 2 · LT 3 · GR 4 · JA 5 (gilt auch für die Sprachknöpfe in der
Leitung).

**Abstimmung bleibt unverändert:** Autor bekommt 3 Punkte je Stimme, richtige
Wähler 2 Punkte – die Sprachpunkte gelten nur für das direkt richtige
Mitschreiben des Satzes. Die Spielleitung sieht den Satz weiterhin in der
Leitung. Wer den Satz richtig mitschreibt, bekommt +2 Punkte (exakter Treffer).
Ausgelöst wird das automatisch bei jeder SPRACHEN-Frage (Automatik, „Nächste
Frage", manuelle Frage).

## Vorlese-Steuerung

- **Sprechleiste im Spielmodus:** erscheint **nur in SPRACHEN-Runden** unten
  über der Spielansicht – sechs Sprachknöpfe (DE/EN/LT/GR/HU/JA mit Punktwert). **Ohne Fragetext**, damit die
  Spielleitung als Mitspieler nichts sieht; den Satz sieht sie nur in der
  Leitung bzw. in der Diagnose.
  Der Admin kann die aktuelle Frage jederzeit starten und beliebig oft in
  verschiedenen Sprachen wiederholen.
- **Sprachknöpfe in der Leitung** und das **Toolbar-Menü „Vorlesen"** machen
  dasselbe; der Host spricht sofort mit seiner Systemstimme.
- **Stimmen auf dem Screen installieren:** Da der Screen selbst spricht, müssen
  die Stimmen **auf dem Screen-Gerät** liegen (je Sprache Premium/Verbessert).
  Die Sprachknöpfe sind deshalb immer aktiv; fehlt eine Stimme, nutzt iOS die
  Standardstimme der Sprache, sonst die deutsche. Der Screen meldet seine
  Stimmenqualität an den Host (`/api/diagnostics` → `screenVoices`).
- **Screen liest direkt am Gerät (Standard):** „Screen liest selbst" in den
  Einstellungen ist aktiv. `/api/speak` und `/api/speak/all` schicken dann nur
  den **Text** an den Screen; der spricht ihn sofort mit seiner eigenen Stimme
  (keine Host-Synthese, kein Warten). Gemessen: Antwort in 0,02 s.
- **Screen spricht lokal:** `/api/speak` schickt den Text mit `local: true` an
  den Screen; der spricht ihn **sofort mit seiner eigenen (Premium-)Stimme** –
  kein Netzwerk, kein Audio-Streaming. Der Host spricht nur dann selbst, wenn
  kein Screen verbunden ist (sonst Doppelton). Gemessen: Event nach ~0,5 s.
- **`/api/speak`** antwortet sofort mit `{"queued":true,"screens":N}`.
- Beim langen Vorlesen gilt: **solange noch Antworten fehlen, wird nur die Frage
  gelesen**; **sobald alle Spieler geantwortet haben** (oder die Auflösung läuft),
  werden Frage **und alle Antworten** vorgelesen.

## Gemini-TTS (deutsch, gestreamt)

*Einstellungen → Sprachausgabe → Google Gemini*: nutzt
`gemini-2.5-flash-preview-tts` über Google AI Studio (API-Key nötig).
Die Antwort ist PCM 24 kHz und wird als WAV verpackt; der Host streamt sie wie
die anderen Engines an den Screen. Lange Texte werden in **~170-Zeichen-Stücke** zerlegt und **satzweise
gestreamt**: der Host erzeugt Stück für Stück und schickt jedes fertige Stück
sofort als `speakChunk` an den Screen, der es direkt abspielt und währenddessen
das nächste vorbereitet. Der erste Satz ist nach ~1–2 s hörbar. Schlägt die
Cloud-Stimme fehl, wird sie für den Rest des Lesens übersprungen (kein
wiederholtes Warten) und die Systemstimme liest weiter. Schlägt Gemini fehl, liest
für dieses Stück die Systemstimme; die Screen-Seite zeigt den Grund an
(`fallback`/`reason`), der Host loggt ihn zusätzlich. Die Sprache wird von
Gemini **aus dem Text** erkannt (deutscher Text → Deutsch); die Stimme (Kore,
Puck …) bestimmt nur Klang/Charakter. Stimme wählbar (Kore, Puck, Fenrir …). Tempo
kommt über eine Stil-Anweisung im Prompt („Sprich zügig und deutlich.").
Ohne Key oder bei Fehlern fällt die App auf die Systemstimme zurück.

## Ergebnis-Overlay

Zeile: Buchstaben-Bubble mit dem Spielernamen darunter (in Spielerfarbe) ·
Antworttext · rechts die Initialen der Wähler (2 Buchstaben, in ihrer Farbe). Die echte Antwort ist grün
umrandet. Lange Antworten umbrechen, die Karte ist auf 88 vh begrenzt und die
Liste scrollt bei vielen Einträgen (ab 6 Zeilen kompaktere Darstellung).

## Nur die aktuelle Phase

Der Client setzt `nip-phase-question|voting|results` auf `<body>`. Per CSS
werden dann die nicht passenden Abschnitte ausgeblendet:

| Phase | sichtbar |
|---|---|
| Frage | Frage, Antwortfeld, Tabelle |
| Abstimmung | Frage, Optionen, Tabelle (kein Antwortfeld) |
| Ergebnis | Frage, Tabelle, Band „Warte auf die nächste Frage" |

## Abstimmungsoptionen

Der Buchstabe steht nicht mehr im Text, sondern als Badge am linken Rand der
Zeile (`voting-letter`). Der Antworttext ist linksbündig und flexibel – bei
langen Antworten bricht er um statt abgeschnitten zu werden.

## Neue Runde startet immer mit neuer Frage

`startAutoPlay` verwirft zuerst die komplette alte Runde (Frage, Antworten,
Stimmen, Optionen, Activity, Phase) und erst danach wird die erste Frage
gezogen. Der Weiter-Knopf startet eine Abstimmung nur noch, wenn eine echte
Frage mit mindestens zwei Antworten vorliegt – nie mit Altlasten.

## Screen-Ansicht

Ein Screen, der mitten im Spiel dazukommt (oder „Neu laden" gedrückt hat),
bekommt beim `screenConnect` den **kompletten Zustand**: Spieler, abgegebene
Antworten, Punkte, aktuelle Frage, laufende Abstimmung und – falls schon
vorhanden – das Ergebnis. Vorher kamen nur die Spielerlisten, daher blieb der
Screen bei „keine Frage".

### Anzeige

- Die **echte Frage** steht am Screen (kein Platzhalter mehr).
- Jede Antwort zeigt den **Autor als 2-Buchstaben-Kürzel** in Spielerfarbe,
  rechts die **Wähler-Kürzel**.
- Ein `revealedResults`-Flag verhindert, dass spätere `updateSubmitted`-Events
  die Ergebnisanzeige wieder mit „warte auf Antworten" überschreiben.
- Vor der Auflösung zeigt der Screen **nur Buchstabe und Text** – keine
  Stimmzahlen und keine Autoren. (Der frühere „N Stimmen"-Chip erschien nur bei
  Einträgen ohne Autor, also genau bei der echten Antwort – ein Spoiler.)
- Das Warteband („Warte auf die nächste Frage") erscheint auf der Screen-Seite
  nicht mehr.
- Der „Vollbild"-Knopf ist entfernt (Markup, CSS und Logik).
- Bei jeder neuen Frage verwirft der Screen alte Antworten und Stimmen
  (`lastLettered`, `lastVotes`); beim Abstimmungsstart übernimmt er die echten
  Optionen aus dem `votingStarted`-Payload. Vorher konnten Antworten der
  vorigen Runde stehen bleiben.

## Ergebnisse: Warten auf die Spieler

Nach dem Ergebnis wartet die Automatik, bis **alle Spieler das Overlay mit
„Schließen" bestätigt** haben (`ackResults`); erst dann startet die nächste
Runde. Der Client bestätigt nicht mehr beim Empfang, sondern erst beim Klick.
Die Spielleitung kann mit **Weiter schieben** jederzeit sofort weiterschalten
(auch ohne Bestätigungen). Ohne Automatik bleibt das Ergebnis stehen, bis der
Admin weiterschiebt.

## Stimmen vollständig → Ergebnisse

Sobald alle online Spieler abgestimmt haben, zeigt der Server die Ergebnisse
automatisch – unabhängig davon, ob die Automatik läuft. Auch Bot-Stimmen lösen
die Prüfung aus (vorher blieb die Runde hängen, wenn der letzte Voter ein Bot
war). Reicht das nicht (z. B. Spieler ohne gültige Option), schiebt der Knopf
**Weiter schieben** in der Leitung manuell weiter.

## Wartezustände und Weiter-Knopf

- Das Band „Warte auf die anderen Spieler" erscheint immer, wenn die eigene
  Antwort eingegangen ist – auch nach einem Reconnect. Beim Warten auf Stimmen
  heißt es „Warte auf die anderen Stimmen".
- Die Leitung hat einen Knopf **Weiter schieben** (`/api/advance`): Frage →
  Abstimmung → Ergebnis, funktioniert auch außerhalb der Automatik.

## Spieler-Ansicht

- Nach dem Absenden scrollt die Seite zur Punkteübersicht und zeigt
  „Warte auf die anderen Spieler" mit animierten Punkten.
- Die Tabelle hat eine horizontale Kopfzeile (Spieler · Punkte · Gesendet ·
  Stimme), mehr Zeilenabstand und ruhigere Typografie.
- Beim Eintreffen einer neuen Frage wird das Antwortfeld geleert.

## Rollenauswahl beim Start

Standardmäßig fragt die App bei jedem Start die Rolle ab
(*Einstellungen → Gerät → „Rolle beim Start abfragen"*, abschaltbar). Zusätzlich
gibt es auf dem Suchbildschirm einen sichtbaren Knopf „Rolle wechseln"; in den
Einstellungen geht es weiterhin mit Rückfrage.

## Name der Spielleitung

Unter *Einstellungen → Mitspielen* wird der Name gewählt. Er erscheint immer mit
vorangestelltem `*` in der Lobby (z. B. `*Hias`), damit Host und Gäste
unterscheidbar sind. Mehrfache Sternchen werden automatisch entfernt.

Die Spielleitung gibt ihren Namen **nur einmal** ein: danach tritt der
„Spielen"-Tab automatisch mit dem gemerkten Namen (mit `*`-Präfix) bei. Erst
nach einem **Komplett-Reset** (neue Sitzungs-ID) wird der gemerkte Name
verworfen und das Feld erscheint wieder; der konfigurierte Name steht dann als
Platzhalter darin.

## Sitzungs-ID gegen alte Daten

Der Server führt eine Sitzungs-ID (`/api/session`), die nur beim
Komplett-Reset neu vergeben wird und Neustarts übersteht. Der Client vergleicht
sie beim Laden: Bei einer neuen Sitzung verwirft er `np_playerName`,
`np_lastAnswer`, die Warteschlange und die Sequenznummer und zeigt wieder das
Namensfeld. Damit tauchen alte Namen oder Fragen nach einem Reset nicht wieder
auf – auch bei Geräten, die während des Resets offline waren.

## Alles zurücksetzen

Der rote Knopf in der Leitung entfernt **alle Spieler und Punkte**, beendet die
Automatik und löscht den gespeicherten Spielstand (`room.json`). Der Server
sendet `fullReset`; jeder Client vergisst Namen und Spieler-ID und landet wieder
beim Namensfeld. Nach Bestätigung ist alles wie beim ersten Start.

## Wer ist „Spielleitung"?

Das Host-Gerät und der Spieler „Spielleitung" sind zwei Dinge. Der Spieler-Eintrag
entsteht nur, wenn die Spielleitung im Modus **Spielen** mitspielt. Ist dieser
Tab nicht aktiv, steht der Eintrag auf offline (30 Minuten Karenz, Punkte
bleiben). Die Spielerliste markiert ihn mit „(Du)".

## iPhone als Host

- Die Web-Oberfläche bekommt unten Platz für den Home-Indikator
  (`contentInset.bottom`), damit der letzte Button erreichbar bleibt.
- Die alten Web-Bedienelemente („Verbunden"-Pille, Reload, Versions-Badge)
  sind ausgeblendet – die App liefert das nativ.
- Auf kompakten Breiten zeigt die Toolbar nur Neu laden, QR und Einstellungen;
  Automatik und Diagnose liegen auf dem Leitung-Bildschirm.

## Spielername in der Leiste

Der Spieler meldet seinen Namen über `WKScriptMessageHandler` an die App
(`playerJoin` im Shim). Die Navigationsleiste zeigt dann „Spieler: (Name)";
der große Name im Web-Header (`#playerNameInHeader`) wird per Theme-CSS
ausgeblendet.

## Spielmodi

**Manuell** (Standard): Die Spielleitung lädt Begriffe, sendet Fragen, startet
die Abstimmung und löst auf.

**Automatik**: Die App übernimmt den Ablauf komplett.

- Spielarten (Bereiche aus `terms.js`) und Rundenzahl werden im Blatt
  „Automatik“ gewählt und gespeichert.
- Vor dem Start muss die Spielleitung bestätigen, dass **alle Spieler
  eingeloggt** sind (Schalter, sonst ist „Starten“ gesperrt).
- Ablauf pro Runde: Begriff ziehen → Frage senden → **sobald alle geantwortet
  haben** → Abstimmung → **sobald alle gestimmt haben** → Ergebnis →
  **nächste Runde erst, wenn alle Spieler das Ergebnis bestätigt haben**.
  Keine langen Wartezeiten.
- Wählt jemand die **eigene** Antwort, sendet der Server `voteRejected`: Die
  Abstimmung springt zurück, schüttelt sich kurz und ein Hinweis erscheint –
  statt eines Fehlerdialogs.
- Spieler bekommen die Antwortliste **nicht** vor der Abstimmung zu sehen
  (Spoiler-Schutz); der Client bestätigt das Ergebnis automatisch (`ackResults`).
- Bei `questionSent` und `adminReset` setzt der Client alle Geräte auf den
  Frage-Schritt zurück: Ergebnis-Overlay schließen, Abstimmung und Antwortliste
  ausblenden, nach oben scrollen.
- Zwei Enden: **feste Rundenzahl** (1–30) oder **freies Spiel** ohne Ende,
  das nur durch „Automatik stoppen“ endet.
- **„Weiter schieben“** geht immer: Wer fehlt, bekommt für die Runde einfach
  keine Punkte (keine Antwort = keine Stimmen, keine Punkte).
- Die richtige Antwort kommt aus der Definition des Begriffs.
- **„Automatik stoppen“** beendet den Automatikbetrieb, der manuelle Modus
  bleibt nutzbar.

Technisch: `TermPool` liest die Begriffe aus der gebündelten `terms.js`,
`HostServer` führt den Zustandsautomaten, die App steuert über
`/api/autoplay/start|advance|stop`.

## Hotspot für Gäste

Der Host kann statt des Heim-WLANs seinen **Persönlichen Hotspot** anbieten –
Gäste brauchen dann kein fremdes WLAN-Passwort.

- In den Einstellungen werden Hotspot-Name und -Passwort hinterlegt (nur lokal).
- Der QR-Knopf hat zwei Modi: **Spiel** (für Geräte mit App) und **WLAN**
  (`WIFI:T:WPA;S:…;P:…;;`). Gäste scannen mit der Kamera und sind im Netz.
- Nach 25 Sekunden ohne verbundenen Spieler erscheint ein Hinweis mit
  QR-Schnellzugriff.
- iOS erlaubt Apps **nicht**, den Hotspot einzuschalten – das bleibt ein
  manueller Schritt (Einstellungen → Persönlicher Hotspot).

## Diagnose (nur Spielleitung)

Ein eigener Bildschirm (Toolbar-Symbol, nur beim Host) mit Live-Daten aus
`GET /api/diagnostics`:

- **Server**: Status, Adresse, Bonjour-Name, Laufzeit
- **Netzwerk**: Verbindungstyp (WLAN/Mobilfunk/offline), IP, Port
- **Verbindungen**: WebSocket-Clients, Spieler online/gesamt
- **Spiel**: Phase, aktuelle Frage, Antworten, Stimmen
- **Aktionen**: Server neu starten, QR-Code, Adresse kopieren

## Reconnect & Persistenz

Geräte werden mitten in der Runde ausgeschaltet – das darf die Partie nicht
zerstören.

| Mechanismus | Umsetzung |
|---|---|
| Stabile Spieler-ID | `ws-client.js` erzeugt `nip_player_id` in `localStorage` und schickt sie bei `playerJoin` mit |
| Wiedererkennung | Server sucht per ID, sonst per Name; Punkte, Farbe und Antworten bleiben |
| Karenz | Getrennte Spieler bleiben **30 Minuten** als „(offline)" in der Liste |
| Punkte über die Karenz hinaus | `pointsByName` bleibt erhalten, auch wenn der Eintrag entfernt wurde |
| Zustands-Snapshot beim Reconnect | Frage, Abstimmung, Ergebnis und Punkte werden erneut gesendet |
| Persistenz auf Platte | `RoomStore` schreibt nach `Application Support/NiP/room.json` |
| Host-Neustart | Beim Zurückkehren in den Vordergrund startet der Server neu und lädt den Zustand |

Grenze: iOS erlaubt keinen Server im Hintergrund. Wird die Host-App beendet,
ist das Spiel offline, bis sie wieder geöffnet wird – die Spieler verbinden sich
dann automatisch neu.

## Theme für die Web-Oberfläche

`MobileTheme.swift` injiziert nach dem Laden ein CSS in Spieler- und
Admin-Ansicht (die Screen-Seite bleibt unverändert). Es behebt echte Fehler des
Web-CSS:

| Problem im Web-CSS | Korrektur |
|---|---|
| `button.admin` ohne `color` → blauer Systemtext auf Grün | Textfarbe explizit weiß |
| Weiß auf `#4CAF50` = 2,8:1 Kontrast | dunkleres Grün `#2E7D32` = **5,1:1** (WCAG AA) |
| Sprach-Chips in `flex-wrap: nowrap`, 6 × 116 px → abgeschnitten | 3-Spalten-Grid, 44 pt hoch, 13 px |
| Sekundäraktionen sahen wie Hauptaktionen aus | „Setze Bots“, Sprach-Chips, „Antwort einblenden“ grau (`#2C2C2E`) |
| Eingabefelder mit hellem Grau und schwarzem Text | `#1C1C1E`, weiße Schrift, 17 px, 48 pt hoch |
| Sprite kennt `#volume`, Markup fragt `#volume-2` | JS korrigiert die Referenz → Lautsprecher-Icons sichtbar |
| Feste Arial-Schrift | `-apple-system` / SF Pro |

Die Regeln greifen bewusst nur über IDs und Klassen der bestehenden Oberfläche,
das Spiel-Layout und die Logik bleiben unangetastet.

## Verhalten

- **Rollenwechsel** nur bewusst über die Einstellungen, nie als sichtbarer Tab.
- **Host-Adresse** ist in den Einstellungen optional änderbar (leer = automatische
  Suche per Bonjour), Änderungen laden die Web-Ansichten neu.
- **Wake-Lock**: Das Display bleibt an, solange die App im Vordergrund ist
  (abschaltbar) – wichtig für den Screen-Tab am Beamer.
- **Externe Links** (anderer Host, `mailto:`, `tel:`) öffnen im System, nicht
  in der App.
- **JS-Dialoge** (`alert`, `confirm`) werden nativ dargestellt.
- **Netzwerkfehler** zeigen ein Overlay mit „Erneut versuchen“ statt einer
  weißen Seite.
- `target="_blank"`-Links werden im selben WebView geöffnet.
- Dark Mode ist fest eingestellt, damit der Übergang zur dunklen Web-App
  nicht flackert.

## App-Icon

`Assets.xcassets/AppIcon` enthält drei Varianten (hell, dunkel, getönt):
ein Würfel im NiP-Gold auf dunklem Grund.

## Grenzen

- **Apple-Review-Risiko:** Teile der Spieler- und Screen-Oberfläche laufen über
  WebViews (`WKWebView`). Für TestFlight/Ad-hoc ist das unkritisch; für den App
  Store bietet die App zwar einen eigenen lokalen Server, native Spielleitung,
  Bonjour, TTS und Persistenz, sollte aber im Review-Hinweis klar beschrieben werden.
- **iOS-Hintergrundlimit:** Wird die Host-App beendet oder länger in den
  Hintergrund geschickt, pausiert iOS den lokalen Server, bis die App wieder
  geöffnet wird – Clients verbinden sich danach automatisch neu.
- **Screen-Tab** ist für Breitbild gebaut und wirkt hochkant gedrängt –
  Querformat oder iPad liefert das bessere Bild.
## Tests

Unit-Tests liegen unter `NiPTests/` (`WebSocketFramingTests`, `AnswerMatchingTests`,
`AppCoreTests`, `GameFlowTests`) im Target `NiPTests` und lassen sich in Xcode
mit **`⌘U`** ausführen.

## Nächste sinnvolle Schritte

1. App in Xcode auf Simulator oder echtem Gerät starten (`⌘R`) und eine Runde
   (z. B. mit Bots + Automatik) durchspielen.
2. Optional: `NSCameraUsageDescription` in `Info.plist` / `project.xcproj`
   ergänzen, falls die App QR-Codes künftig auch scannen statt nur erzeugen soll.
