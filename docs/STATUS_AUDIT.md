# STATUS_AUDIT – Bestandsaufnahme vom 30.11.2026 (Stand 0.13.0, vor Phase 7)

Grundlage:
- Repository-Stand `3254649` (main, veröffentlicht als 0.13.0),
- alle Dokumente in `docs/`,
- Code in `scripts/` (22 Module, etwa 21.000 Zeilen GDScript),
- Daten in `data/`,
- Asset-Auswahl `tools/assets/penzilla_selection.json`,
- Testsuite: 443 bestanden, 0 fehlgeschlagen.
- CI: die letzten Läufe grün.

Leitfrage: Ist ein System nur **vorhanden**, oder ist es ein **funktionierendes Gameplay-Feature**?

## A. Vollständig implementiert und im Spiel nutzbar
| System | Nachweis |
|---|---|
| Planet, Kontinente, 157 Regionen, Globus mit Zoom, Standortwahl, Territorium (20-km-Regel) | Phase 2/2.1, Tests, im Spiel |
| Figurenerstellung (Ebenen, Palette, Animationen) | Phase 1, Tests, im Spiel |
| Echtzeituhr mit Zeitzone und Sonnenstand | Phase 1, im Spiel |
| NPC: Identität, Persönlichkeit, Bedürfnisse, Tagesabläufe, Utility AI, Wege, Gesundheit, Beschäftigung | Phase 3, im Spiel |
| Siedlungskern: Versorgung, Demografie, Zuzug, Verwaltung, Prioritäten | Phase 4, im Spiel |
| Sozialleben + Dialogsystem (regelbasiert) | Phase 5 / 0.11.1, im Spiel |
| Wirtschaft (Geld, Löhne, Preise, Betriebe, Handel, Spielerbetrieb) | Phase 6 / 0.12.0, im Spiel |
| Weltautorität (Befehle, Rechte, Hash, Stufen S0–S3) – lokal | Tests; alle Spielerhandlungen laufen darüber |
| Innenraumgenerator v2 für **alle** Siedlungsgebäude (Grundriss, Flügel, Stockwerke) | 0.11.0, Tests; die alten handgemachten Siedlungs-Layouts werden nicht mehr benutzt |
| Concordium: begehbar, Türen, Ratssaal mit 1182 Plätzen (Reservierung, Vertretung) | 0.10–0.11 |
| Fahrzeuge und Verkehr, selbst fahren | 0.13.0 |
| Entwickler-Testwelt | 0.13.0 |
| Speicherstand Schema 4 mit Migration, PWA-Update ohne Cache-Leeren | Tests, CI |

## B. Implementiert, aber unvollständig integriert
| System | Lücke | Wird in diesem Abschnitt geschlossen? |
|---|---|---|
| **Penzilla-Grafiken** | Lizenziert, aber kaum genutzt: Wohnhäuser 8/160, Mehrfamilienhäuser 0/54, Gastronomie 0/32, Läden 3/68, Öffentliche Gebäude 8/82, Dekoration 18/142, Zäune 0/33, Pflanzen 17/82 | **ja** (Baukatalog, Dekorationsplanung) |
| **Siedlungsgestalt** | Jede Siedlung ist die gleiche Gründungsvorlage (`founding_basic.json`). Sie wächst nie baulich; Zuzug endet, wenn Häuser voll sind. | **ja** (Phase 7: Bauen, Urbanisierung) |
| **Living Assets** (Zustände) | Abnutzung, Schaden, Brand und Bewuchs wirken; Bauphasen (`structure`) werden noch von keinem System erzeugt | **ja** (Baustellen) |
| **Wirtschaft ↔ Bau** | Baumaterial wird nur für Reparaturen verbraucht; Grundstücke, Mieten und Bauen fehlen | **ja** |
| **Verkehr** | Das Straßennetz ist fest; neue Straßen sind nicht möglich | **ja** (Straßenbau) |
| **Inventar** | Nur Kaufartikel (Geschenke, Fahrzeuge); keine Gegenstände im Raum, kein Handel zwischen Spielern | teilweise (Spielerhandel: MMO-Grundlage) |
| **Beleuchtung** | Sonne und Laternen vorhanden; kein Fensterlicht, kein Fahrzeuglicht | nein (Masterplan §11) |
| **Mehrspieler** | Weltautorität und Befehle existieren, aber nur lokal; keine Netzschicht, keine anderen Spieler sichtbar, kein Chat | **ja** (Netzgrundlage, lokaler Server, Präsenz, Chat) |

## C. Technisch vorhanden, aber nicht fertiggestellt
- **Territorium:** Erweiterung und Verfall sind geplant (TERRITORY_SYSTEM §5).
- **Firebase:** nur Schema-Konzept (`FIREBASE_SCHEMA.md`); kein Code, keine Zugangsdaten – richtig so bis zur Entscheidung.
- **Spieler↔Spieler-Beziehungen:** Die Kanten unterstützen `player:`-IDs; es fehlt ein zweiter Mensch.
- **Business-Texte für Spielerbetriebe:** Das Feld `record.business_texts` ist vorbereitet, aber nicht bedienbar.

## D. Geplant, nicht implementiert
- Wetter, Jahreszeiten, Ökosysteme, Audio, Musik (Masterplan §1–§4).
- Chronik, Nachrichten, NPC-Wissen/Gerüchte (§5, §10).
- Veranstaltungen (§14), Katastrophenmanagement (§12).
- **Phase 8:** mehrere Siedlungen, Migration, Handel zwischen Siedlungen.
- **Phase 9–11:** Regierung, Gesetze, Steuern; Weltgremien; Konflikte.
- **Phase 12–13:** Mehrspieler-Betrieb mit Server, persistentes Universum.

## E. Technische Probleme und notwendige Überarbeitungen
| Problem | Wirkung | Maßnahme |
|---|---|---|
| Gebäude kommen nur aus der Vorlage (`data.buildings`) | Neue Gebäude hätten keinen Platz im Datenmodell | Gebaute Gebäude in `record.property` speichern; `SettlementData.apply_record` fügt sie hinzu, sodass alle Systeme (Wohnraum, Betriebe, Innenräume, Verkehr) sie automatisch sehen |
| Straßen sind Bodenkacheln der Vorlage | Navigation, Verkehr und Boden würden bei neuen Straßen auseinanderlaufen | Straßenbau als Kachel-Änderung im Spielstand, die Navigation, Verkehrsgraph und Bodenschicht gemeinsam neu aufbauen |
| `WorldClient` ist nur lokal | Mehrspieler müsste später nachgerüstet werden | Netz-Client mit derselben Schnittstelle; Server hostet dieselbe `WorldAuthority` |
| Siedlungsrecord wächst (Ereignisse, Ledger, Kanten) | Speichergröße bei großen Siedlungen | Begrenzungen vorhanden (Ereignisse 300, Ledger 200, 30 Kanten je Person); beobachten |
| Leistung auf dem iPhone nie gemessen | Unbekannte Bildrate | Nur der Projektinhaber kann das prüfen; Grenzen je Grafikprofil vorhanden |

## Folgerung für diesen Abschnitt
Die nächste Roadmap-Phase ist **Phase 7 – Property & Construction** (Grundstücke, Wohnraum, Gewerbe, Industrie, Straßen, Infrastruktur, Bauplanung, Genehmigungen, Urbanisierung). Sie schließt die größten B-Lücken:
- Die lizenzierten Penzilla-Gebäude werden über einen **Baukatalog** tatsächlich gebaut.
- Siedlungen **wachsen** und bekommen eine eigene Gestalt.
- Bauen braucht Baumaterial, Arbeitsstunden und Geld; damit wird die Wirtschaft spürbar.
- Neue Gebäude bekommen automatisch Innenräume, Wohnraum, Betriebe und Verkehr.

Parallel entsteht die **Netzgrundlage** für den Mehrspielerbetrieb, ohne Entscheidungen über Hosting zu treffen (siehe `docs/MULTIPLAYER_FOUNDATION.md`).

## Ergebnis dieses Abschnitts (technisch 0.14.0)
| Lücke aus B/C/E | Stand |
|---|---|
| Nur 8 von 160 Penzilla-Häusern genutzt | **142 Gebäude-Sprites** im Baukatalog (37 Bauarten) und 61 Dekorations-Sprites; alle sind über Baumodus, Urbanisierung oder DecorPlanner erreichbar |
| Feste Vorlage, kein Wachstum | Siedlungen wachsen von selbst: in 720 Tagen von 30 auf 61/62 Einwohner mit 13 neuen Gebäuden |
| Wirtschaft ↔ Bau | Bau kostet Geld (Bauhof, Gemeinde, Markt), Baumaterial und Arbeitsstunden. Neue Gebäude werden Betriebe mit Arbeitsplätzen. |
| Festes Straßennetz | Straßenbau ändert Boden, Navigation und Verkehr gemeinsam |
| `WorldClient` nur lokal | Server mit derselben `WorldAuthority`, Präsenz und Chat im Spiel; der gemeinsame Welt-Client ist Phase 8/12 |
| Living-Assets-Zustand `structure` | Baustelle → Rohbau mit Gerüst → fertig |
| Weiter offen | Inventar, Beleuchtung im Innenraum, Industrie, Versorgungsnetze, iPhone-Messung (nur durch den Projektinhaber) |
