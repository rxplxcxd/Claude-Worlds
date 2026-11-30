# DEV_TOOLS – Entwickler-Testwelt (nur für den Projektinhaber)

**Status: umgesetzt (0.13.0).** Konzept: [Masterplan](IMMERSION_AND_LIVING_WORLD_MASTERPLAN.md), Anhang B.

Code:
- `scripts/dev/dev_tools.gd` (Regeln),
- `scripts/dev/dev_panel.gd` (Oberfläche).

Daten: `data/dev/dev.json`.

## 1. Zugang
- **Freischalten:** Menü → **7-mal auf die Versionszeile tippen** → Code eingeben.
  - Danach erscheint im Menü dauerhaft **„Entwickler-Testwelt“**; die Freischaltung gilt für dieses Gerät und diesen Browser.
- **Der Code:**
  - steht **nicht** im Repository; dort liegt nur sein gesalzener SHA-256-Hash;
  - wurde dem Projektinhaber im Chat mitgeteilt.
- **Code ändern:** neuen Hash berechnen (`sha256(salt + CODE)`, Großbuchstaben) und in `data/dev/dev.json` eintragen.
- **Ehrliche Einordnung:** Das Spiel läuft vollständig im Browser. Der Code schützt davor, dass Spieler die Werkzeuge zufällig oder beiläufig finden; er ist **keine Sicherheitsgrenze**. Wer die Webseite technisch untersucht, kann eine lokale Freischaltung erzwingen. Das ist unkritisch, weil alle Werkzeuge nur in der lokalen Testwelt wirken. Im Mehrspieler (Phase 12) prüft der Server eine Rolle „developer“.

## 2. Die Testwelt
- **„Testwelt öffnen“** kopiert den aktuellen lokalen Spielstand in einen **eigenen Spielstand** (`user://dev_world.json`). Das Spiel lädt danach neu in der Testwelt.
- Die Testwelt hat eine **eigene Uhr**, verschoben um die vorgespulte Zeit. Das Menü zeigt „TESTWELT … Zeit +n Tage“.
- **„Zurück zur echten Welt“** lädt die echte Welt. Sie wurde nie verändert (geprüft: Datei byte-gleich).
- **„Testwelt neu anlegen“** kopiert die echte Welt erneut.
- Nach einem Neustart der App bleibt man in der gewählten Welt.

## 3. Werkzeuge (nur in der Testwelt)
| Bereich | Werkzeuge | Wirkung |
|---|---|---|
| Zeit | +1 h, +1 Tag, +1 Woche, +1 Jahr, +5 Jahre | Die Simulation läuft wirklich: Jeder Tagesschritt wird gerechnet (Versorgung, Wirtschaft, Sozialleben, Demografie, Abnutzung), wie bei einer Abwesenheit. 300 Tage ≈ 4,5 s im Entwicklungscontainer. |
| Gebäude | neu, verwittert, überwuchert, beschädigt, schwer beschädigt, ausgebrannt, restauriert | Setzt den Living-Assets-Zustand aller Gebäude und ihren Zustandswert; sofort sichtbar |
| Versorgung | Essen leer/voll, Material leer, Werkzeug leer | Engpässe, Preise, Reparaturen, Produktivität testen |
| Wirtschaft | +10.000 Kr, Gemeindekasse leeren | Kauf, Gründung, Gemeindekredit testen |
| Bevölkerung, Ereignisse | +3 Einwohner (wenn Wohnraum frei), alle gesund, Brand auslösen | Zuzug, Krankheit, Brand mit Löschfahrzeug |
| Tageszeit | Menü → Vorschau-Regler (bestehend) | Licht, Laternen |

- Die Vegetation altert im Spiel noch nicht. Wetter und Jahreszeiten fehlen ebenfalls (Masterplan §2–§4).
- Sobald diese Systeme kommen, bekommt die Testwelt passende Schalter, z. B. Wetter erzwingen oder Jahreszeit wählen.

## 4. Prüfung
- **Automatisiert** (`_test_dev_tools`):
  - Im Repository liegt nur der Hash.
  - Falsche Codes werden abgelehnt.
  - Außerhalb der Testwelt verändert kein Werkzeug etwas.
  - Die Testwelt hat einen eigenen Spielstand.
- **Im Spiel geprüft** (Xvfb, echte Szene):
  - falscher Code, richtiger Code, Testwelt betreten,
  - +5 Jahre: 300 Tage, Bevölkerung 30 → 35,
  - Gebäude überwuchert und ausgebrannt sichtbar,
  - Essen leer, Werkzeugfenster,
  - zurück: echte Welt unverändert.
