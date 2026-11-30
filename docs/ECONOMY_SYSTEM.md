# ECONOMY_SYSTEM – Phase 6: Wirtschaft

**Status: umgesetzt (0.12.0), freigegeben durch den Projektinhaber am 30.11.2026. Die Abnahme steht aus.**

Code: `scripts/sim/economy_core.gd`. Daten und Regeln: `data/economy/economy.json`. Kalibrierung: `tools/sim/economy_analysis.tscn`.

## 1. Grundidee
Die physische Versorgung aus Phase 4 bleibt das Mengenmodell: Rationen, Wasser und Energie werden aus Arbeitsstunden erzeugt und verbraucht. Die Wirtschaft legt darauf eine **Geld-, Preis- und Unternehmensschicht**. Sie bucht, wer produziert, wer verbraucht, wer gearbeitet hat und wer zahlt. Es gibt kein zweites, konkurrierendes Mengenmodell.

Neu sind zwei Güter mit echter Kette:
- **Baumaterial:** Rohstoffe (Import) → Werkstatt → Baumaterial → Reparaturen durch den Bauhof. Ohne Material gibt es nur Notreparaturen (35 %).
- **Werkzeug:** Metall (Import) → Schmiede → Werkzeug → Produktivität von Hof, Werkstatt und Bau. Werkzeug nutzt sich mit jeder Arbeitsstunde ab; ohne Werkzeug wird 15 % langsamer gearbeitet.

## 2. Geld und Buchführung
- **Währung:** Kredit (Kr), gespeichert in **ganzzahligen Cent**.
- **Doppelte Buchführung:** Jede Zahlung ist eine Überweisung zwischen zwei Konten. Die Summe aller Konten einschließlich „Welt“ (alles außerhalb der Siedlung) bleibt **exakt gleich**. Das prüfen die Tests über 120 Tage und das Analysewerkzeug über ein Jahr.
- **Konten:**
  - `settlement` – Gemeindekasse,
  - `market` – Gemeindelager,
  - `world` – außerhalb,
  - `hh:<wohnung>` – Haushalte,
  - `player:<id>` – Spieler,
  - `biz:<gebäude>` – Betriebe.
- **Protokoll:** Größere Zahlungen und alle Spielerzahlungen stehen in `record.economy.ledger` (die letzten 200).
- **Deterministisch:** Es gibt keinen Zufall; Iteration ist sortiert. Damit ist das System serverfähig: Die Wirtschaft ist Teil des gehashten Siedlungszustands.

## 3. Ablauf eines Tages (`EconomyCore.day_step`, nach der Versorgung)
1. **Löhne aus den echten Schichten** (inklusive Vertretungen und Aushilfen):
   - Lohn = Grundlohn × Funktion × (1 + 0,45 × Fähigkeit) × Lohnniveau des Betriebs.
   - Davon geht die **Gemeinschaftsabgabe** (Statut der Gründungsgemeinschaft, Standard 25 %, von der Verwaltung einstellbar 0–40 %) an die Gemeindekasse. Sie ist die Vorstufe der Steuern aus Phase 9.
   - Kranke und Verletzte bekommen bis zu 10 Tage **Lohnfortzahlung** (70 %).
2. **Spielerstunden** des Vortags zählen für Produktion und Betrieb.
3. **Produktion:** Betriebe verkaufen an das Gemeindelager zum Großhandelspreis.
   - Lebensmittel: Gemüsehof, Bäckerei, Gemischtwaren, Spieler-Backstube.
   - Baumaterial: Werkstatt; Werkzeug: Schmiede.
   - Werkstatt und Schmiede bezahlen ihre Rohstoffe nach außen.
4. **Import:**
   - Der Handelsposten kauft Lebensmittel zu, solange die Vorräte unter 30 Tagen liegen.
   - Das Lager zahlt den Preis außerhalb + 18 %; der Handelsposten erhält 20 % des Importwerts als Abwicklung.
5. **Haushalte** zahlen, was sie verbraucht haben: Lebensmittel zum Marktpreis, Wasser und Energie zum Tarif.
   - **Alltagsbedarf:** Aus Ersparnissen über einem Puffer von 14 Tagen Grundbedarf geben sie täglich 10 % in den Läden aus, verteilt nach deren Öffnungsstunden.
   - **Grundsicherung:** Niemand bleibt wegen Geld ohne Essen. Fehlt das Geld, zahlt die Gemeinde; der Haushalt hat dann **Geldsorgen**.
   - Die Läden erhalten 18 % des Lebensmittelpreises als Marge.
6. **Werkzeugverschleiß** zahlt der Betrieb, der arbeitet (öffentliche Dienste: die Gemeinde). Baumaterial für Reparaturen zahlt die Gemeinde.
7. **Export:** Überschüsse über 40 Tage Vorrat (Lebensmittel, Baumaterial, Werkzeug) verkauft der Handelsposten nach außen, wenn er besetzt ist. Er erhält 15 % Abwicklung.
8. **Gemeindelager:** Es behält 5 Tage Umsatz als Kasse; der Rest geht an die Gemeinde. Die Gemeinde tilgt Kredite aus allem über einer Reserve von 2 Tagen öffentlicher Löhne.
9. **Preise:**
   - Zielpreis = Grundpreis × (Ziel-Vorratstage / aktuelle Vorratstage)^0,55, begrenzt auf 0,55–2,6 × Grundpreis.
   - Höchstens **±5 % am Tag**.
   - Ändert sich ein Preis binnen einer Woche um ≥ 10 %, wird das mit **Ursache** protokolliert („knapp“ / „reichlich vorhanden“, Vorratstage).
10. **Betriebe:**
    - Ein Betrieb gilt als **in Schwierigkeiten** nach 14 Tagen mit Lohnrückständen oder leerer Kasse.
    - Ein privater Betrieb **schließt** nach 28 Tagen.
    - Gemeindebetriebe stützt die Gemeinde.
    - **Unbezahlte Beschäftigte kündigen** nach 3 Tagen.
    - **Wachstum:** Gewinn über 28 Tage, Kasse über 45 Tagen Kosten plus Ausbaukosten und 6 Einheiten Baumaterial → **Stufe +1** (höchstens 3; je Stufe +10 % Produktivität).
    - Gemeindebetriebe führen große Überschüsse an die Gemeinde ab.
11. **Kennzahlen:**
    - Ersparnisse in Tagen Grundbedarf, Haushalte mit Geldsorgen, Lohnsumme.
    - Wöchentlicher Verlauf (2 Jahre): Kasse, Lebensmittelpreis, Ersparnisse, Löhne.

## 4. Öffentliche Hand und Versorgungssicherheit
- **Öffentlich** (Löhne aus der Gemeindekasse): Gemeindeverwaltung, Praxis, Notfallstation, Gemeindelager & Bauhof.
- **Versorger** (Tarife, gemeindeeigen): Wasserwerk, Energiestation. Die Tarife setzt die Verwaltung (50–200 % des Grundtarifs).
- **Gemeindekredit:** Ist die Kasse leer, leiht die Gemeinde von außen. So werden öffentliche Löhne und Wasser/Energie **nie** unbezahlt, und es gibt keine Kündigungswelle in kritischen Diensten. Getilgt wird automatisch, sobald die Einnahmen es erlauben.

## 5. Spielerinnen und Spieler (Befehle an die Weltautorität)
Startguthaben: 2.500 Kr.

| Befehl | Wirkung | Regeln |
|---|---|---|
| `buy` | Artikel kaufen: Gebäck, Blumenstrauß, Werkzeugkiste, Fahrrad, Kleinwagen | Nur beim passenden Verkäufer; nur mit genug Geld; Artikel aus Werkzeug brauchen Lagerbestand; Preis von Werkzeugartikeln folgt dem Werkzeugpreis |
| `work_shift` | 4 Stunden arbeiten, Lohn sofort | Höchstens 8 h am Tag; die Stunden zählen am nächsten Tag in Produktion und Abdeckung; ein zahlungsunfähiger Betrieb lehnt ab |
| `found_business` | Eigener Betrieb im eigenen Zuhause: Heimwerkstatt (Baumaterial), Backstube (Lebensmittel), Kleine Schmiede (Werkzeug) | Startkapital 1.500 Kr; die Gemeindeverwaltung muss besetzt sein (oder man gehört selbst zur Verwaltung); ein Betrieb je Spieler; Grundstücke für weitere Standorte: Phase 7 |
| `business_policy` | Lohnniveau, Öffnen/Schließen, **Stellen ausschreiben** (bis 2); Verwaltung: Gemeinschaftsabgabe, Tarife | Nur Inhaber bzw. Verwaltung |
| `withdraw` | Gewinn aus dem eigenen Betrieb entnehmen | Nur Inhaber |
| `give_gift` | Gekauftes Gebäck/Blumen einer Person schenken | Wärmt die Beziehung, wird erinnert; mehr als ein Geschenk in 4 Tagen wirkt kaum |

Für ausgeschriebene Stellen stellt die Verwaltung Arbeitsuchende ein. Der Betrieb bekommt eine Schicht (werktags 8–15 Uhr) und zahlt die Löhne. Wer zu viel ist, wird freigestellt und sucht neu.

## 6. Kopplungen mit anderen Systemen
| System | Wirkung |
|---|---|
| Versorgung (Phase 4) | Werkzeugmangel senkt Ernte und Reparaturen; ohne Baumaterial nur Notreparaturen; Import nur bei Bedarf |
| Arbeit (Phase 3/4) | Löhne aus echten Schichten; unbezahlte Kündigung; Stellen in Spielerbetrieben über die Verwaltung |
| Zuzug (Phase 4) | Geldsorgen senken, Ersparnisse erhöhen die Attraktivität der Siedlung |
| Innenräume | Der Wohlstand für die Einrichtung kommt aus den Ersparnissen der Haushalte (`EconomyCore.wealth`) |
| Gespräche (Phase 5) | Themen „Über Preise reden“ (bei Preisänderung) und „Wie kommst du zurecht?“ (bei Geldsorgen); Geschenke |
| Fahrzeuge | Fahrrad und Kleinwagen werden gekauft (Signal `vehicle_owned`) |
| Weltautorität | Alle Spielerhandlungen sind Befehle; die Wirtschaft ist Teil des Zustands-Hashs |

## 7. Bedienung im Spiel
- **Gebäudekarte eines Betriebs:**
  - Betrieb, Inhaber, Zustand, Stufe,
  - was er herstellt, mit Marktpreis,
  - Umsatz, Kosten und Ergebnis der letzten 7 Tage,
  - Kasse, Lohnniveau, Beschäftigte, Angebot mit Preisen.
  - Aktionen: Schicht arbeiten, Kaufen; als Inhaber: Gewinn entnehmen, Lohnniveau, Stellen, Schließen/Öffnen.
- **Zuhause:** „Gründen: …“.
- **Gemeindehaus:** Wirtschaftsübersicht (Kasse, Abgabe, Preise, Lager, Tarife, Ersparnisse, Geldsorgen). Für die Verwaltung: Abgabe senken oder erhöhen.
- **Anzeige oben links:** Guthaben und mitgeführte Artikel.
- **Personenkarte:** „Schenken: …“, wenn man ein Geschenk dabeihat.

## 8. Mehrspieler und Anti-Exploit
- Clients senden nur Absichten. Zahlungen bucht die Autorität; ein Doppelversand desselben Befehls wird erkannt.
- Begrenzungen: 8 Arbeitsstunden am Tag, ein Betrieb je Spieler, gedämpfte Geschenke, Preisänderungen höchstens 5 % am Tag.
- Ein eigener Simulationsdienst (Phase 12) übernimmt dieselben Funktionen serverseitig. Firestore ist dabei nur Speicher, nicht die Autorität.

## 9. Kalibrierung (`tools/sim/economy_analysis.tscn`)
Gründungsbevölkerung, 3 Seeds, 364 Tage, gemessen im Entwicklungscontainer:
- Geldmenge in allen drei Läufen exakt erhalten.
- Ersparnisse stabil bei etwa 20 Tagen Grundbedarf; keine Haushalte mit Geldsorgen.
- Lebensmittelpreis 19,72–27,52 Kr (Grundpreis 24 Kr): eher reichlich, Überschüsse gehen in den Export.
- Gemeindekasse wächst von 60.000 auf etwa 170.000 Kr im Jahr (Abgabe 25 %). Die Verwaltung kann die Abgabe senken.
- 11–12 Betriebsausbauten im Jahr.
- Laufzeit Phase 4–6 zusammen: etwa 13–15 ms je simuliertem Tag. Auf dem iPhone nicht gemessen.

## 10. Bewusst noch nicht enthalten (spätere Phasen)
- Grundstücke, Mieten, Immobilien, Möbelkauf, weitere Standorte (Filialen): **Phase 7**.
- Handel zwischen Siedlungen, Transportkosten über Verkehrswege: **Phase 8**.
- Gesetzliche Steuern, Haushaltsplan, Subventionen: **Phase 9**.
- Unternehmensanteile, Investoren, Dividenden, Bewertung: im Masterplan als Konzept (§8).
- Regionale Währungen: offen; zunächst eine Währung.
- Spieler haben keine eigenen Bedürfnisse; sie zahlen daher keine Lebensmittel.
