# CONSTRUCTION_SYSTEM – Phase 7: Property & Construction

**Status: umgesetzt (technisch 0.14.0), Abnahme durch den Projektinhaber offen.**

Inhalt dieser Phase:
- Grundstücke, Wohnraum, Gewerbe, Straßen,
- Bauplanung und Genehmigungen,
- Urbanisierung, also das Wachstum der Siedlung von selbst.

Die Code-Grundlage ist `scripts/sim/property_core.gd` (`PropertyCore`), der Katalog liegt in `data/construction/catalog.json`.

## 1. Datenmodell (`record.property`)
| Feld | Inhalt |
|---|---|
| `parcels{}` | Grundstück je Gebäude: Zellen, Eigentümer (`community` oder `player:<id>`), Kaufpreis, Tag |
| `buildings[]` | fertig gebaute Gebäude, im selben Format wie Vorlagengebäude. `SettlementData.apply_record` hängt sie an `data.buildings` an. |
| `projects{}` | Bauvorhaben: Art, Variante, Zelle, Bauherr, Stufe, Stunden, Material, Zahlungen |
| `roads[]` | gebaute Straßenzellen (ändern die Bodenkacheln) |
| `player_home{}` | eigenes Haus des Spielers nach dem Einzug |
| `template_decor[]` | Dekoration der Gründungsgebäude (einmalig, siehe SETTLEMENT_IDENTITY.md) |
| `log[]`, `rev`, `next_id` | Protokoll; Revision für Szene und Navigation; fortlaufende IDs |

Weil gebaute Gebäude in `data.buildings` landen, sehen **alle bestehenden Systeme** sie ohne Sonderfall:
- Wohnraum (`housing`),
- Betriebe und Arbeitsplätze (`EconomyCore._new_business`),
- Innenräume (`InteriorGenerator.type_for_building`),
- Navigation und Freizeitorte (`NavGrid`),
- Verkehr, Kollision und Tiefensortierung (`Building`).

Alte Spielstände bekommen beim Laden ein leeres `property` (`PropertyCore.ensure`). Dabei werden auch die Vorlagengebäude als Gemeindegrundstücke erfasst.

`ensure` läuft in `SettlementSim.create`, **bevor** das Wegenetz entsteht. Dadurch ist das Wegenetz vor und nach Speichern und Laden gleich, und das exakte Nachholen der Abwesenheit bleibt erhalten. Neu aufgebaut wird es nur, wenn sich `property.rev` ändert, also wenn ein Gebäude fertig wird oder eine Straße entsteht.

Jede Siedlung braucht ihre **eigenen** Kartendaten (`SettlementData`), weil gebaute Gebäude dort eingetragen werden. Im Spiel sorgen `WorldAuthority.data_for` und die Szene dafür. Die Tests verwenden seit 0.14.0 ebenfalls eigene Daten je Siedlung.

## 2. Baukatalog – 37 Bauarten, 139 Penzilla-Varianten, 3 Baustellen
`tools/construction/build_catalog.py` erzeugt den Katalog aus den lizenzierten Penzilla-Gebäuden.

**Grundfläche** nach Penzilla-Leinwandbreite:

| Breite | Grundfläche |
|---|---|
| 512 | 1 × 1 |
| 768 | 2 × 1 |
| 1024 | 2 × 2 |

Der Anker ist der Bodenpunkt der Rautenecke. Ein Test prüft alle Varianten.

| Kategorie | Bauarten (ab Einwohnerzahl) |
|---|---|
| Wohnen | Wohnhaus (60 Varianten: 20 Typen × 3 Farben, 4 Bewohner), Stadthaus ab 30, Mehrfamilienhaus ab 40, Wohnblock ab 60 (je 3 Stockwerksstufen, 6–28 Bewohner) |
| Läden | Straßenstand (4), 10 Fachgeschäfte ab 32 (Metzgerei, Mode, Fisch, Blumen, Kiosk, Musik, Tierbedarf, Apotheke, Eisenwaren, Gemüse), Waschsalon ab 36, Lebensmittelmarkt ab 40, Sparkasse ab 60 |
| Gastronomie | Café ab 32 (3), Kneipe ab 34, Restaurant ab 40 (12), Pension ab 50 (2) |
| Gewerbe | Werkstatt/Praxis ab 36, Tankstelle ab 45 |
| Öffentlich | Postamt ab 38, Schule ab 40, Bibliothek ab 45, Polizeiwache ab 50, Krankenhaus ab 120 |
| Kultur | Kino ab 70, Museum ab 70, Theater ab 90 |
| Grün | Garten, Park mit Teich, Freibad ab 50 |
| Verkehr | Straße (je Zelle), Parkplatz, großer Parkplatz |

Neue Funktionen in der Simulation:
- **Funktionen:** bildung, kultur, sicherheit.
- **Berufe:** Lehrkraft, Kurator:in, Sicherheit.
- **Betriebsmodelle:** gastro, stand, school, library, museum, theater, cinema, post_office, police_station, hospital. Jedes hat Öffnungszeiten, Personal und Lohnstufe.

## 3. Bauplätze (`check_place`)
- **Boden:** nur Gras, Erde, Sand oder Weg.
- **Abstand:** mindestens 1 Zelle zum Rand.
- **Überschneidung:** keine mit Gebäuden, Baustellen oder Dekoration.
- **Zugang:** Das Grundstück braucht Zugang über Straße, Gehweg oder Weg daneben.
- **Straßen:** Eine Straße muss an eine Straße oder einen Platz anschließen.
- **Zonen:**
  - Gewerbe nur im Umkreis von 7,5 Zellen um den Marktplatz,
  - Wohnen außerhalb,
  - Grün und Verkehr überall.
- Jeder Ablehnungsgrund wird im Baumodus als Satz angezeigt.

## 4. Kosten, Eigentum, Genehmigung
**Preis** = Bau + Grundstück + Material:
- **Bau** geht an den Bauhof, also an die Arbeitgeber der Bauleute.
- **Grundstück** geht an die Gemeinde: 800 Kr je Zelle × Lagefaktor (0,9 am Rand bis 1,6 im Zentrum).
- **Material** wird zum Marktpreis aus dem Lager bezogen.

**Bauherren und Zahlung:**
- Spieler bauen auf eigene Rechnung.
- Die Verwaltung kann „für die Gemeinde“ bauen: Die Gemeindekasse zahlt, ein Grundstückskauf entfällt.
- Alle Zahlungen laufen über `EconomyCore._pay`. Die Geldmenge bleibt erhalten (Wachstumsanalyse: `money conserved: true`).

**Genehmigung:**
- Pläne der Verwaltung gelten sofort.
- Pläne anderer Bewohner stehen als „beantragt“, bis die Verwaltung genehmigt (Befehl `approve_construction`).

**Stornieren und Abreißen:**
- Wer storniert, bekommt die gespeicherten Zahlungen zurück.
- Abreißen geht nur bei leeren Gebäuden (ohne Bewohner und ohne Belegschaft). Es kostet ein Viertel der Bauzeit.

## 5. Bauablauf
1. **Baustelle → Rohbau (ab 35 %) → fertig.**
   - Sichtbar in der Welt: Penzilla-Baustelle, dann ein blasses Gebäude mit Gerüst, dann das fertige Gebäude.
2. **Arbeitsstunden** kommen von den Bauleuten des Bauhofs.
   - Solange Projekte laufen, gehen mindestens **40 %** der Bau-Stunden in Neubauten, der Rest in Reparaturen (`supply.construction_min_share`).
3. **Material** wird im Takt der Arbeit verbraucht. Fehlt Material, ruht die Baustelle.
4. **Fertigstellung** (Ereignis `building_completed`):
   - Das Gebäude kommt mit Name, Bewohnerplätzen und Betrieb hinzu.
   - Navigation und Verkehr werden neu aufgebaut.
   - Die Dekoration wird gesetzt.
5. **Einzug:** Spieler können in ein eigenes fertiges Haus einziehen („Hier einziehen“).

## 6. Baumodus (UI, `scripts/construction/build_mode.gd`)
Öffnen mit **„Bauen“** im HUD. Ablauf:
1. Kategorie wählen. Gesperrte Bauarten zeigen „ab N Einw.“.
2. Bauart wählen.
3. Auf die Karte tippen. Die Vorschau ist grün oder rot, mit Begründung.
4. Variante mit ‹ › wählen.
5. Die Preisaufstellung prüfen und mit **„Bauen“** bestätigen.

Weitere Bedienung:
- Die Karte lässt sich frei ziehen.
- Die Kamera rahmt den Bauplatz über dem Panel ein.
- Antippen einer Baustelle zeigt Fortschritt, Material und Bauherr, mit „Stornieren“ und „Genehmigen“.

Der Plan ist ein **Befehl an die Weltautorität** (`plan_construction`). Er läuft genauso über den Server (MULTIPLAYER_FOUNDATION.md).

## 7. Urbanisierung (alle 3 Tage)
**Wohnraum:**
- Bedingung: höchstens 1 Platz frei und Attraktivität ≥ 0,3.
- Dann baut die Gemeinde Wohnraum nach Größe des Ortes:

| Einwohner | Wohnbau |
|---|---|
| unter 40 | Haus |
| unter 60 | Stadthaus |
| unter 100 | Mehrfamilienhaus |
| ab 100 | Wohnblock |

**Ausstattung** nach Einwohnerzahl (jeweils einmal, Restaurant ab 100 ein zweites):

| ab Einwohnern | Gebäude |
|---|---|
| 32 | Café |
| 36 | Park |
| 40 | Schule |
| 44 | Markt |
| 46 | Post |
| 50 | Restaurant |
| 55 | Bibliothek |
| 60 | Kneipe |
| 65 | Polizei |
| 75 | Pension |
| 80 | Kino |
| 90 | Museum |
| 110 | Theater |
| 130 | Krankenhaus |

**Regeln dafür:**
- Gebaut wird nur, was die Gemeindekasse bezahlen kann.
- Solange die Gemeinde einen Kredit hat, beginnt sie keinen Neubau. Erst wird getilgt.
- Eine gewachsene Siedlung braucht länger zum Tilgen. Im Test wird ein künstlich geleertes Gemeindekonto nach etwa 150 Tagen wieder schuldenfrei, danach steigt die Kasse.
- Platz: `best_spot` (richtige Zone, an der Straße, nah am Zentrum).
- Fertige Ausstattung erhöht die Attraktivität um bis zu +0,3. Das zieht weitere Zuzügler an.

## 8. Wachstumsanalyse (`tools/sim/growth_analysis.tscn`)
720 Simulationstage ohne Eingriff des Spielers. Das sind Echtzeit-Tage; im Altersmodell entspricht das 12 Jahren, weil `days_per_year` = 60.

| Seed | Einwohner Tag 0 → 720 | gebaut | Geld erhalten | Rechenzeit |
|---|---|---|---|---|
| 0 | 30 → 61 | 13: Café (Tag 39), Haus, Park, Haus, Schule, Stadthaus, Markt, Post, Stadthaus, Restaurant, Bibliothek, Stadthaus, Kneipe (Tag 699) | ja | 20,7 ms/Tag |
| 1 | 30 → 62 | 13, mit Mehrfamilienhaus (Tag 681) | ja | 21,1 ms/Tag |

Ergebnis:
- Der Ort wächst langsam und bleibt im Gleichgewicht: Die Gemeindekasse schwankt, Material wird nachproduziert.
- Die Reihenfolge der Ausstattung folgt der Einwohnerzahl.

## 9. Tests
`tests/run_tests.gd` → `_test_property`, 14 Prüfungen:
- Katalog: Grundfläche und Anker aller Varianten.
- Platzregeln: nicht auf Straße, Wasser oder Gebäuden; neue Straßen müssen anschließen.
- Geldfluss beim Planen: Die Geldmenge bleibt gleich.
- Material: Ohne Baumaterial wartet die Baustelle.
- Bauablauf: Baustelle → Rohbau → fertig. Das Haus gehört dem Spieler und bringt Wohnraum.
- Das neue Haus ist Teil der Siedlungsdaten und hat einen generierten Innenraum.
- Einzug: nur der Eigentümer.
- Speichern und Laden.
- Ein Stand eröffnet als Betrieb; eine neue Straße wird Teil des Verkehrsnetzes.
- Genehmigung: nur durch die Verwaltung.
- Stornieren mit Rückzahlung.
- Urbanisierung.

Zusätzlich gibt es QA-Szenen im echten Spiel (Xvfb, Desktop-Renderer): Baumodus → Haus → Baustelle → Rohbau → fertig → Einzug.

## 10. Grenzen und Nächstes
- Industrie (Fabriken, Lagerhallen) fehlt, weil es keine passenden Penzilla-Gebäude im lizenzierten Paket gibt. Das Gewerbe ist auf Werkstätten beschränkt.
- Versorgungsnetze (Strom, Wasser) als eigene Leitungen fehlen. Heute ist Versorgung ein Siedlungsbestand.
- Gebäude erweitern oder umbauen fehlt. Heute heißt das: abreißen und neu bauen.
- Mieten und Verkauf von Grundstücken zwischen Spielern kommen mit Verträgen (CONTRACT_SYSTEM.md, Phase 8).
- Die Wachstumsgeschwindigkeit (alle 3 Tage, Schwellen) ist ein Vorschlag. Die Abstimmung übernimmt der Projektinhaber.
