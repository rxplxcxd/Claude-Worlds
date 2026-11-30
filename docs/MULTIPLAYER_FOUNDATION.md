# MULTIPLAYER_FOUNDATION

**Status: Grundlage umgesetzt (technisch 0.14.0). Nichts ist veröffentlicht oder gehostet.** Der Server läuft nur lokal. Hosting, Identitätsanbieter und Kosten sind Entscheidungen des Projektinhabers (§9).

Ziel dieser Stufe:
- eine gemeinsame, dauerhafte Welt mit **Serverautorität**,
- Spieler sehen sich gegenseitig und können miteinander schreiben,
- Schutz gegen Missbrauch,
- ein realistischer erster Ausbau für **etwa 50 gleichzeitige Spieler**, belegt durch einen Lasttest.

## 1. Architektur

```
Spiel-Client (Godot, Web/iOS)            WORLDS-Simulationsserver (Godot headless)
 ├ LocalWorldClient ── lokale Welt         ├ WorldAuthority  ← dieselbe Klasse wie lokal
 └ NetSession ──── WebSocket (JSON) ────►  ├ Anmeldung, Rollen, Ratenbegrenzung
     NetPresence: Figuren anderer          ├ Präsenz (Plausibilitätsprüfung)
     ChatPanel: Siedlungs-Chat             ├ Chat (Bereinigung, Moderation)
                                           └ Speicherung user://server_world.json
```

**Der Server ist die einzige Autorität.**
- Clients senden nur Absichten: Befehle, Position, Chatzeilen.
- Der Server prüft jeden Befehl mit derselben `WorldAuthority`, die das Spiel heute lokal nutzt. Dazu gehören Rechte, Kosten, Bauplätze und Wiederholungsschutz.
- Er verteilt danach nur den neuen Zustands-Hash der Siedlung (`state`). Clients holen sich bei Bedarf einen Snapshot (`fetch`).

**Rolle von Firebase:** Firebase ist hier **kein** Simulationsserver.
- Es bleibt Kandidat für die Anmeldung (Firebase Auth) und für Stammdaten/Archiv (Firestore), siehe [FIREBASE_SCHEMA.md](FIREBASE_SCHEMA.md).
- Die Simulation, also Bewohner, Wirtschaft und Bau, braucht einen dauerhaft laufenden Prozess. Das ist dieser Server.

## 2. Protokoll (`scripts/net/net_protocol.gd`, Version 1)
JSON-Textnachrichten über WebSocket, jede mit Feld `t`. Nachrichten über `max_message_bytes` (8192 Bytes, UTF-8) und unbekannte Typen werden verworfen.

| Richtung | Nachricht | Inhalt |
|---|---|---|
| C→S | `hello` | `protocol`, `player_id`, `name`, `appearance`, `token` |
| C→S | `cmd` | `command` {command_id, kind, settlement_id, payload}. Der **issuer setzt der Server** aus der Verbindung. |
| C→S | `presence` | `settlement_id`, `pos`, `facing`, `anim`, `vehicle` |
| C→S | `chat` / `mod` / `fetch` / `ping` | Text / Moderationsaktion / Snapshot-Anfrage / Latenz |
| S→C | `welcome` | eigene Rollen, Siedlung, letzte 20 Chatzeilen, **profiles** der Anwesenden |
| S→C | `profiles` | Name und Aussehen eines neu Beigetretenen, **einmalig** |
| S→C | `presence` | nur Bewegung: `{id, pos, f, a, v}`, 5 Hz |
| S→C | `left`, `chat`, `result`, `state`, `snapshot`, `notice`, `error` | – |

## 3. Anmeldung und Rollen
- **`dev`** (Voreinstellung in `data/net/server.json`):
  - Anmeldung nur von diesem Rechner (127.0.0.1/::1).
  - Wer keiner Siedlung angehört, wird Bewohner der Testsiedlung `stl_server_test`.
  - Gedacht nur für Entwicklung und Lasttests.
- **`hmac`**:
  - Der Client sendet `token = HMAC-SHA256(WORLDS_AUTH_SECRET, player_id)`.
  - Das Geheimnis liegt **nur als Umgebungsvariable** auf dem Server, nie im Repository.
  - Die Prüfung läuft in konstanter Zeit.
  - Das ist eine Brücke: Für echte Konten soll ein Anmeldedienst das Token ausstellen (§9).
- **Eine Identität pro Verbindung:**
  - Ein zweites `hello` auf derselben Verbindung wird abgelehnt.
  - Meldet sich dieselbe ID erneut an, wird die ältere Verbindung getrennt.
- **Rollen:**
  - `player` und `resident` (Bewohner der Siedlung),
  - `administration` (aus dem Weltzustand),
  - global `moderator` und `developer` (Listen in `server.json`, heute leer).
- **Spielrechte:** Was ein Bewohner darf, entscheidet weiterhin `WorldAuthority`. Ein Beispiel: Genehmigen darf nur die Verwaltung.

## 4. Missbrauchsschutz
| Schutz | Umsetzung |
|---|---|
| Befehle | höchstens 20 pro 10 s (Token-Bucket), Prüfung durch die Autorität, `command_id` gegen Doppelausführung |
| Chat | höchstens 12 pro Minute; Steuerzeichen entfernt; Länge höchstens 240; Wörter der Sperrliste maskiert; Verlauf 50 pro Siedlung |
| Präsenz | höchstens 12 pro Sekunde. Sprünge über `max_speed_px_s · dt + slack` (520 px/s, 120 px) werden **gekürzt, nicht übernommen**. |
| Identität | `issuer` kommt aus der Verbindung, nie aus der Nachricht. Gefälschte Admin-Befehle werden abgelehnt (Test). |
| Moderation | `mute`/`unmute`/`kick` für Moderatoren (global) und die Verwaltung (nur eigene Bewohner). Jede Aktion wird protokolliert. |

## 5. Dauerhafte Welt
- Der Server speichert alle Siedlungen alle 60 s und beim Beenden nach `--storage` (Voreinstellung `user://server_world.json`).
- Alle 10 s rechnet `authority.tick(true)` die Siedlungen ereignisgesteuert fort. Das ist dasselbe Stufenmodell S0–S3 wie lokal.
- Weil die Simulation nach Zeitstempeln rechnet, holt ein Neustart die Zeit genau wie lokal nach.

## 6. Im Spiel: Mehrspieler (Test)
Einschalten über **Menü → „Mehrspieler (Test)“**. Die Server-Adresse steht daneben, Voreinstellung `ws://127.0.0.1:8787`.

Danach gilt:
- `NetPresence` sendet die eigene Position mit 5 Hz, nur bei Änderung und mindestens alle 2 s.
- Andere Spieler erscheinen als Figuren mit ihrem gewählten Aussehen und Namen. Sie gleiten weich zur gemeldeten Position.
- Chatzeilen erscheinen zusätzlich als Sprechblase über der Figur.
- Oben in der Mitte zeigt der **Chat-Knopf** den Verbindungsstatus und ungelesene Nachrichten.
- Ausschalten entfernt Verbindung, Figuren und Chat.

![Mehrspieler-Test lokal (Xvfb, Desktop-Renderer, kein iPhone)](screenshots/multiplayer-test-local-xvfb.png)

**Grenze dieser Stufe:**
- Gebäude, Wirtschaft und Bau zeigt der Client weiterhin aus seiner **lokalen** Welt.
- Die gemeinsame Siedlungsansicht kommt mit dem asynchronen Welt-Client (§8). Dabei lädt der Client den Snapshot vom Server und sendet Befehle über `NetSession`.
- Heute haben zwei Test-Clients ihre eigenen Karten, sehen sich aber in den gleichen Koordinaten.

Auf GitHub Pages (https) blockieren Browser unverschlüsselte `ws://`-Verbindungen zu fremden Rechnern. Für einen gehosteten Test braucht der Server `wss://` mit TLS.

## 7. Lasttest (lokal, ein Rechner, Container)
```
godot --headless --path . res://server/sim_server.tscn -- --port 8787 --storage user://server_world_lt.json --seed-test 50
godot --headless --path . res://tools/net/load_test.tscn -- ws://127.0.0.1:8787 50 60
```
Jeder der 50 Bots ist Bewohner der Testsiedlung. Er:
- bewegt sich ständig und sendet 5 Hz Präsenz,
- sendet etwa alle 15 s einen Befehl,
- schreibt etwa alle 25 s eine Chatzeile.

| Messung | vor Optimierung | nach Optimierung (Aussehen nur beim Beitritt) |
|---|---|---|
| angemeldet | 50/50 | 50/50 |
| Befehle ok/abgelehnt | 169/28 | 144/5 (abgelehnt: Regeln, z. B. kein Geld) |
| Befehls-Latenz p50/p95/max | 7/21/63 ms | 7/14/42 ms |
| Server-Frame Ø/max | 1,25/68 ms | 1,1/69 ms (Spitzen = Speichern und Tagesrechnung) |
| ausgehende Daten | ≈ 70 MB/60 s (≈ 1,1 MB/s) | ≈ 34 MB/52 s (≈ 0,65 MB/s, ≈ 13 KB/s je Spieler) |

**Bewertung:**
- 50 Spieler sind für eine Siedlung auf einem einzelnen Prozess gut machbar. Die CPU-Last ist gering.
- Den Engpass bildet die Datenmenge: Die Präsenz wächst mit n².
- Nächste Schritte:
  - nur Spieler im Sichtbereich übertragen (Interest Management),
  - Deltas statt voller Liste,
  - weniger Updates bei stehenden Figuren,
  - binäres Format.
- Dies ist ein **lokaler** Test ohne echtes Netz. Werte über das Internet und auf Mobilgeräten wurden **nicht** gemessen.

## 8. Weg zur vollen gemeinsamen Welt (Phase 8 / 12)
1. **Asynchroner Welt-Client:**
   - `RemoteWorldClient` nutzt `NetSession`.
   - `submit` liefert sofort „ausstehend“, das Ergebnis kommt per Signal.
   - Die Szene zeigt die Server-Siedlung aus dem Snapshot.
   - Der Code, der heute `WorldState.client.submit()` synchron auswertet, wird dafür auf Ergebnis-Signale umgestellt.
2. Beitreten fremder Siedlungen über die Startwahl (heute als „noch nicht verfügbar“ erklärt).
3. Interest Management und Deltas (§7).
4. Mehrere Siedlungen pro Prozess, später mehrere Prozesse nach Regionen.

## 9. Offene Entscheidungen des Projektinhabers
Keine davon wurde ohne Freigabe getroffen:
- **Hosting:**
  - Cloud Run und ähnliche Dienste eignen sich schlecht: Sie schlafen bei Inaktivität und haben WebSocket-Zeitlimits, die Simulation soll aber durchlaufen.
  - Ein kleiner VPS oder eine Compute-VM mit Godot headless reicht für den Start.
  - Für TLS (`wss://`) braucht es eine Domain.
- **Identitätsanbieter:**
  - Firebase Auth: anonym, später E-Mail.
  - Alternativ ein anderer OIDC-Anbieter.
  - Der Server würde dann das ID-Token prüfen statt HMAC.
- **Kosten:**
  - Bei Dauerlast mit 50 Spielern entstehen nach heutigem Stand etwa 0,65 MB/s, also bis zu ≈ 1,7 TB pro Monat Ausgangsverkehr.
  - Interest Management (§7) soll das deutlich senken, bevor gehostet wird.
- **Moderation:** wer Moderator ist; Sperrliste und Regeln für den Chat.
