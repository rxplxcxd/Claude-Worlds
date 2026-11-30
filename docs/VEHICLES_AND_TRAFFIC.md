# VEHICLES_AND_TRAFFIC – Fahrzeuge und Verkehr

**Status: umgesetzt (0.13.0) auf Wunsch des Projektinhabers vom 30.11.2026.**

Einordnung laut [Masterplan](IMMERSION_AND_LIVING_WORLD_MASTERPLAN.md) §7:
- **umgesetzt:** Fahrzeuge innerhalb einer Siedlung (sichtbarer Verkehr, selbst fahren);
- **Phase 7:** Straßenbau;
- **Phase 8:** überregionaler Verkehr (Bahn, Häfen, Flughäfen, Busse zwischen Siedlungen).

Code:
- `scripts/vehicles/vehicle.gd` – ein Fahrzeug,
- `scripts/vehicles/traffic.gd` – Verkehr.

Daten: `data/vehicles/vehicles.json`.

## 1. Grafik
| Quelle | Fahrzeuge | Lizenz |
|---|---|---|
| **Penzilla City Builder** (`assets/penzilla/vehicles`, nur im Build, nie im Repository) | Kleinwagen in 8 Farben, Taxi, Streifenwagen, Kombis, Rettungswagen, Post-, Liefer- und Werkstattwagen, Ortsbus (2 Farben), Löschfahrzeug, Müllabfuhr, Lkw; Rad- und Blaulicht-Animationen | Penzilla Standard Licence (wie alle Penzilla-Grafiken) |
| **theodd1in Voxel Vehicles** (`assets/vehicles/vox`, eigene Renders) | Pick-ups, Sportwagen, Limousinen, Kleinstwagen, Kombis, Transporter, Kasten- und Pritschenwagen, Eiswagen, Tankwagen, Pritschen-Lkw | **CC BY-SA 4.0**, bearbeitet (siehe `assets/vehicles/vox/LICENSE.md`, Mitwirkende) |
| **Eigene Grafik** (`assets/vehicles`, `tools/art/vehicles.py`) | Fahrrad in 3 Farben | eigene Arbeit |

- **Richtungen:** 2 Ansichten je Fahrzeug („front“ nach rechts unten, „back“ nach links oben), gespiegelt für die anderen beiden Straßenrichtungen.
- **Maßstab:** wie die Penzilla-Autos; eine Kachel ≈ 4 m.
- **Voxel-Pipeline** (`tools/art/voxel.py`, `tools/art/voxel_vehicles.py`):
  1. `.vox` lesen (als ungeprüfte Daten mit Größen- und Pfadprüfung),
  2. gleichfarbige Voxel zu Quadern zusammenfassen,
  3. mit dem eigenen Penzilla-Renderer rendern,
  4. Farben angleichen.
- **Bewertung:** Die Voxel-Fahrzeuge treffen Größe, Kamera, Kontur und Farbwelt. Sie sind aber eckiger als die gezeichneten Penzilla-Autos, besonders an schrägen Scheiben (Treppenstufen). Sie werden deshalb vor allem für Fahrzeugarten genutzt, die Penzilla nicht hat, und für mehr Abwechslung bei Privatautos.

## 2. Verkehr als Funktion des Siedlungszustands
- `Traffic.plan()` plant jeden Tag die Fahrten **deterministisch** aus dem Zustand.
- Die Position jedes Fahrzeugs ist eine Funktion der Uhrzeit, wie bei den NPC. Es gibt keinen eigenen Verkehrszustand und kein Nachsimulieren.
- **Fahrten:**

| Fahrt | Wann | Woraus |
|---|---|---|
| Ortsbus | 6–22 Uhr alle 10 Minuten, hält an der Haltestelle | Haltestelle (StreetPlanner) |
| Lkw des Handelspostens | 2× täglich, wenn der Handelsposten besetzt ist | Abdeckung „Handel“ |
| Pritschen-Lkw | Werktags zum Gemeindelager/Bauhof | Baumaterial-Kette (Phase 6) |
| Tankwagen | Montags zur Energiestation | Versorgung |
| Postwagen | Mo–Sa über die Wohnhäuser | Wohnhäuser |
| Müllabfuhr | Di und Fr | – |
| Eiswagen | Sa und So nachmittags über die Wohnhäuser | – |
| Streifenwagen | 2× täglich, wenn jemand im Sicherheitsdienst arbeitet | Berufe |
| Löschfahrzeug / Rettungswagen (Blaulicht) | nach Bränden bzw. Arbeitsunfällen des Tages | Ereignisprotokoll |
| Privatautos | 8–12 Erledigungen am Tag zu Läden, Arbeit, Plätzen und Ortsausgang; dort am Rand geparkt, sonst vor dem Haus | Haushalte mit Ersparnissen ≥ 15 Tage Grundbedarf (Phase 6), davon etwa die Hälfte |

- **Straßennetz:**
  - Straßenkacheln plus der **Dorfplatz** auf der Kreuzung (gemeinsam genutzter Raum).
  - Nur das größte zusammenhängende Netz wird befahren.
  - Fahrzeuge fahren auf der rechten Spur.
- **Rücksicht:** Fahrzeuge warten, wenn die Spielfigur zu Fuß vor ihnen auf der Fahrbahn steht.
- **Wachstum:** Mehr Bevölkerung und mehr Wohlstand bedeuten mehr Haushalte mit Auto und damit mehr Verkehr.
- **Ehrliche Einschränkung:** Eine Gründungssiedlung ist 24 Kacheln groß; eine Fahrt durch den Ort dauert nur Sekunden. Bewegte Fahrzeuge sieht man daher immer wieder, aber nicht ständig; geparkte Autos und der Bus prägen das Bild.
- **Leistung:**
  - Höchstens 10 bewegte Fahrzeuge gleichzeitig.
  - Keine Physik, Bewegung entlang der Route.
  - Die Planung läuft einmal am Tag.

## 3. Selbst fahren
- **Kaufen** (Phase 6): **Fahrrad** in der Schmiede oder am Handelsposten, **Kleinwagen** am Handelsposten.
- Das Fahrzeug steht danach vor dem eigenen Haus am Straßenrand.
- **Einsteigen:** Fahrzeugkarte → „Einsteigen und fahren“ / „Aufsteigen und fahren“.
- **Steuerung** wie zu Fuß (Joystick, Tasten); die Kamera folgt.
  - **Auto:** nur auf Straßen, Plätzen und Parkflächen; am Rand gleitet es entlang. Geschwindigkeit etwa das 1,6-Fache des Gehens.
  - **Fahrrad:** auf Wegen, Wiesen, Straßen und Plätzen, nicht im Wasser und nicht auf Feldern.
- **Aussteigen** mit der Aktionstaste. Der Parkplatz wird gespeichert und bleibt nach dem Neustart erhalten.
- In Gebäude geht man erst nach dem Aussteigen.

## 4. Prüfung
- **Automatisiert** (`_test_vehicles`):
  - deterministischer Plan,
  - Fahrten nur auf Straßen,
  - Bus und Post,
  - Autos nur bei Ersparnissen,
  - Löschfahrzeug mit Blaulicht nach einem Brand,
  - Bewegung, Warten und Ende einer Fahrt,
  - 4 Richtungen aus 2 Grafiken.
- **Im Spiel geprüft** (Linux, Xvfb, 932×430, echte Szene; kein iPhone):
  - Kauf von Auto und Fahrrad,
  - Einsteigen, Fahren (bleibt auf der Fahrbahn), Aussteigen, gespeicherter Parkplatz,
  - Fahrrad mit sitzender Figur,
  - geparkte und fahrende Fahrzeuge.

## 5. Offen
- Schienen, Bahnhöfe, Häfen und Flughäfen (Phase 8).
- Fahrzeugkollision mit NPC zu Fuß: Sie laufen nicht auf der Fahrbahn; Querungen sind kurz.
- Fahrzeugbeleuchtung bei Nacht und Lichtkegel (Masterplan §11).
- Motorgeräusche (Masterplan §1).
