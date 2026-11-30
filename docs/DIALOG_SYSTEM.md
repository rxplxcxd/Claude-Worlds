# DIALOG_SYSTEM – Gespräche mit NPC (Phase 5)

**Status: umgesetzt (0.11.0).** Regelbasiert und datengetrieben. **Keine generative KI, keine externe API.** Gleicher Zustand → gleiches Gespräch (deterministisch, serverfähig).

## 1. Ablauf im Spiel
1. **Ansprechen:**
   - Zu einer Person gehen und auf ihre Karte tippen (oder Taste E).
   - Das Dialogfenster zeigt die **Eröffnung** der Person (kursiv), darunter ihre Beschreibung und **bis zu 5 Gesprächsoptionen** + „Verabschieden“.
2. **Die Person spricht dich an** (`SocialCore.wants_to_talk`): höchstens einmal am Tag, wenn du in der Nähe vorbeigehst (≈ 90 px).
   - Freund:innen, enge Freund:innen und Partner:innen grüßen dich.
   - Wer auf deine versprochene Hilfe wartet, ruft dich.
   - Sehr extravertierte Unbekannte stellen sich vor.
   - Rival:innen sprechen dich nicht an.
   - Die Person winkt (Clip `greet`), ihr Satz erscheint als Hinweis.
3. **Option wählen:**
   - Die Antwort erscheint im Fenster, die Optionen passen sich an.
   - Zuerst kommen die **Folgethemen** der Antwort (z. B. nach „Plaudern“: Befinden, Interessen, Arbeit, Neuigkeiten), das gerade beantwortete Thema nicht erneut.
4. **Verabschieden** beendet das Gespräch (Hinweis mit Abschiedssatz).

Jede Option ist ein **Befehl an die Weltautorität** (`talk`, `world_authority.gd`). Die Autorität prüft:
- Ist die Person in der Siedlung?
- Ist der Spieler Bewohner?
- Steht die Option gerade überhaupt zur Wahl? (Sonst Antwort „not now“.)

Erst dann wendet sie die Wirkung an. Clients können keine Themen erzwingen.

## 2. Architektur
| Teil | Datei | Aufgabe |
|---|---|---|
| Inhalte | `data/dialog/dialog.json` | Eröffnungen, Knoten (Optionen), Antwortgruppen, Texte, Wirkungen, Folgethemen, Abschied |
| Engine | `scripts/sim/dialog_engine.gd` | Kontext bauen, Bedingungen prüfen, Optionen wählen, Variante wählen, Platzhalter füllen |
| Regeln/Wirkung | `scripts/sim/social_core.gd` (`talk`, `topics_for`, `wants_to_talk`) | Beziehung ändern (gedämpft), Versprechen, Konflikte, Erinnerungen, Gesprächsgedächtnis |
| Autorität | `scripts/world/world_authority.gd` (`talk`) | Berechtigung, Validierung, Ausführung, Ergebnis an den Client |
| Darstellung | `scripts/npc/npc.gd` (`refresh_card`), `scripts/settlement/settlement_scene.gd` | Dialogfenster, Optionen, Folgeoptionen, Initiative der NPC |

### Datenmodell eines Knotens
```json
"help": {
  "label": "Hilfe anbieten",
  "when": ["adult", "familiarity>0.12", "not:promise:open"],
  "weight": 1,
  "mix": false,
  "answers": [
    {"when": ["trust<0.25"], "text": ["„Danke, … ich komme zurecht.“"], "effects": {"affinity": 0.02}},
    {"when": [], "text": ["„Das wäre wirklich eine Hilfe!“ …"], "effects": {"promise": 3}}
  ],
  "effects": {},
  "next": ["chat"]
}
```
- **`when`:** Bedingungen, alle müssen gelten.
- **`weight`:** Wichtigkeit. `weight ≥ 3` heißt dringend, z. B. Versprechen einlösen oder sich entschuldigen; solche Optionen stehen immer vorn.
- **`answers`:** Antwortgruppen von speziell nach allgemein. Ohne `mix` gilt die erste passende Gruppe. Mit `mix` werden alle passenden Kontextgruppen gemischt (Ort, Tageszeit, Stimmung, Erinnerung …). Die allgemeine Gruppe füllt nur einen kleinen Vorrat auf.
- **`effects`:**
  - `affinity`, `trust`, `familiarity` (je Tag gedämpft: zehnmal reden ersetzt keine Freundschaft),
  - `promise: <Tage>`, `keep_promise`, `resolve_conflict`, `join_group`.
- **`next`:** Folgethemen.

### Bedingungen
| Bedingung | Bedeutung |
|---|---|
| `adult`, `child` | Lebensphase |
| `first_meeting` | noch nie gesprochen |
| `rel:<stufe>`, `rel_min:<stufe>` | Beziehung (`rival`, `stranger`, `acquaintance`, `friend`, `close`, `partner`) |
| `familiarity>x`, `trust<x`, `mood>x` … | Werte mit `<`/`>` |
| `trait:<name>>x` | Persönlichkeit (Big Five + Zusatzmerkmale) |
| `need:<bedürfnis>` | dringendes Bedürfnis (Hunger, Energie …) |
| `place:<ort>` | Aufenthaltsort (`work`, `home`, `park`, `plaza` …) |
| `time:<tageszeit>` | `morning`, `day`, `evening`, `night` |
| `has:<x>` | `memory`, `partner`, `child`, `friend`, `goal`, `group`, `interest2`, `job`, `news` |
| `promise:open`, `promise:due`, `promise:late` | Versprechen des Spielers |
| `conflict` | offener Konflikt mit dem Spieler |
| `player_in_group` | Spieler ist im Verein der Person |
| `talked_today>n`, `used:<knoten>` | Gesprächsverlauf heute |
| `not:<bedingung>` | Verneinung |

### Platzhalter
`{first} {player} {you} {your} {greet} {daytime} {job} {workplace} {place} {partner} {child} {friend} {goal} {progress} {stage} {interest} {group} {group_day} {group_hour} {memory} {news} {need_phrase}`

## 3. Faktoren, die ein Gespräch bestimmen
| Faktor | Wirkung |
|---|---|
| Identität | Name, Vorname, Anrede (`{first}`) |
| Persönlichkeit | Wortwahl, z. B. Impulsive entschuldigen sich anders; Extravertierte stellen sich selbst vor |
| Beziehung zum Spieler | Eröffnung, verfügbare Themen (Familie, Ziele, Hilfe, Kompliment erst ab Vertrautheit) |
| Gemeinsame Erinnerungen | „{memory} – das geht mir nicht aus dem Kopf“ (ab Vertrauen 0,3) |
| Stimmung, Bedürfnisse | müde, hungrig, gut gelaunt, bedrückt |
| Ziele | Gespräch über Ziel und Fortschritt (`{goal}`, `{progress}`) |
| Beruf, Arbeitsplatz | Thema „Arbeit“, Antworten am Arbeitsplatz |
| Aktuelle Ereignisse | „Neuigkeiten“ aus dem Siedlungsprotokoll (Geburten, Zuzüge, Krankheit …) |
| Ort, Tageszeit | Platz, Park, Arbeit; morgens/abends |
| Gesprächsverlauf | zuletzt besprochene Themen treten zurück; die letzten 4 Sätze je Thema werden nicht wiederholt |
| Konflikte, Verpflichtungen | Konflikt → Eröffnung + „Entschuldigen“ zuerst, keine Komplimente; Versprechen → Erinnerung, „Hilfe leisten“ zuerst; verpasste Frist (+7 Tage) → Konflikt |

## 4. Wiederholung und Konsistenz
- **Varianten:** gesetzt nach Person, Tag und Gesprächszahl. Die letzten 4 Sätze je Thema (Hash) werden gemieden; sind alle gesagt, kommt der am längsten zurückliegende.
- **Optionen:**
  - Dringende Optionen stehen fest vorne.
  - Normale Optionen rotieren je Gespräch, damit alle Themen vorkommen.
  - Das eben beantwortete Thema und die letzten zwei Themen treten zurück.
- **Konsistenz:** Antworten zum Befinden folgen dem Zustand: Wer müde ist, sagt das (keine Mischung). Plaudern mischt nur Ort-, Zeit-, Stimmungs- und Erinnerungsgruppen.

## 5. Wirkung auf Beziehungen
- Sympathie, Vertrauen und Vertrautheit steigen mit Gesprächen, gedämpft pro Tag.
- Daraus werden Bekanntschaft → Freundschaft → enge Freundschaft. Bei Sympathie ≤ −0,35 wird es eine Rivalität.
- Ein Versprechen („Hilfe anbieten“, Frist 3 Tage) wirkt so:
  - Eingelöst: +Vertrauen, Erinnerung `promise_kept`.
  - Versäumt (über 7 Tage nach Frist): Konflikt, −Vertrauen.
- Eine Entschuldigung löst einen Konflikt.
- Wer einem Verein beitritt (`join_group`), steht als Mitglied in dessen Liste.

## 6. Prüfung
- **Automatisiert** (`tests/run_tests.gd`, `_test_social_life`, `_test_dialog`):
  - Fremde nur Smalltalk,
  - Erinnerung an das erste Treffen,
  - gedämpfte Wirkung,
  - Versprechen → Einlösen,
  - Kontext (Ort/Zeit) ändert Antworten,
  - keine Wiederholung,
  - Folgeoptionen,
  - Konflikt → Entschuldigung,
  - Autorität lehnt nicht angebotene Themen ab,
  - Initiative (Freund ja, einmal täglich; Rivale nein).
- **Im Spiel geprüft** (Linux, Xvfb, 932×430, echte Siedlungsszene mit HUD; kein iPhone):
  - Eröffnung,
  - Optionen,
  - Antworten mit Folgeoptionen,
  - Versprechen über mehrere Tage,
  - Dialogfenster.

## 7. Erweiterung
Neue Themen sind reine Daten: Knoten in `dialog.json` mit Bedingungen, Antworten, Wirkungen und `next`. Neue Bedingungsarten kommen in `DialogEngine.check`, neue Platzhalter in `DialogEngine.context`/`fill`. Offene Gesprächskategorien stehen in [ROADMAP.md](ROADMAP.md#offene-funktionen-übersicht).
