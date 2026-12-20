# F3X.no – oppsettveiviser for seilfly (EdgeTX)

🇬🇧 **English version:** [README.en.md](README.en.md) – engelsk SD-pakke i *Releases*.

Lua-verktøy for **RadioMaster-radioer med fargeskjerm** og EdgeTX 2.12, for eksempel TX16S MK3 (800×480)
TX16S MK2 (480×272) og GX15 (480×320, ikke prøvd på radio ennå). Skjermbildene tilpasser seg skjermstørrelsen. Radioer med svart-hvitt-skjerm
(Boxer, Zorro, Pocket, MT12, GX12, TX12 o.l.) støttes ikke.
Setter opp et seilfly steg for steg: pilotens brytere, modellens kanaler, servoretning, senter,
endepunkter, utslag, flymoduser (Normal, Landing, Speed, Termikk, motor), butterfly/crow,
camber, kikkflapp, aileron→sideror og aileron→flaps, med norske stemmeutrop.

**Bruksanvisning:** [F3X_bruksanvisning.html](F3X_bruksanvisning.html) (last ned og åpne i nettleseren).

## Krav

- **EdgeTX 2.11 eller nyere** (anbefalt 2.12, testet på 2.12.5). Eldre versjoner finner ikke
  bryterne – F3X.no sier fra og ber om oppdatering.
- **ExpressLRS 4** på sender og mottaker. Med ELRS 3 er CH5 alltid armeringskanal og går bare
  av/på. Sett **Arm using: Switch (ON)** under MDL → Setup → Internal RF, og i ExpressLRS-menyen
  **Packet Rate 100Hz Full** og **Switch Mode 8ch**.
- Talespråk **English** på radioen: de norske utropene ligger i `SOUNDS/en/`.

## Installasjon

1. Last ned siste zip under **Releases** (til høyre på denne siden), eller hele repoet (Code → Download ZIP).
2. Koble radioen til PC/Mac med USB og velg **USB Storage (SD)**.
3. Har du en eldre versjon: slett `SCRIPTS/TOOLS/F3X.lua` / `F3X.luac` og alt i `SCRIPTS/F3X`
   unntatt `DATA` (pilotoppsett og modeller) først.
   **Fra v2026-11-18 eller eldre:** programmet lå i `SCRIPTS/RM`, nå i `SCRIPTS/F3X`. Kopier inn den
   nye versjonen og start F3X.no én gang, så flyttes dataene fra `SCRIPTS/RM/DATA` automatisk.
   **Slett deretter mappen `SCRIPTS/RM`.**
4. Kopier innholdet i zip-filen (eller mappen `SD/`) til roten på SD-kortet: `SCRIPTS` og `SOUNDS`.
   NB: `SOUNDS/en/launch.wav`, `normal.wav` og `speed.wav` erstattes med norske utrop.
5. Løs ut disken, trekk ut USB, og start **SYS → Tools → F3X.no**.

Start med en ny, tom modell. Veiviseren skriver over mikser på kanalene den bruker (CH1–9 og CH17–21).

## Kanaler (standard, kan endres per modell i steg 0)

| CH1 | CH2 | CH3 | CH4 | CH5 | CH6 | CH7 | CH8 |
|---|---|---|---|---|---|---|---|
| Ail V | Flap V | Elev / V-hale V | Rud / V-hale H | Flap H | Ail H | Motor | Ekstra av/på (valgfri) |

M-hale (Hale i steg 0): venstre høyderor på CH3, sideror på CH4 og høyre høyderor på CH8. Høyderorene følger også sideroret, hver sin vei. Ekstra av/på flyttes til CH9.

Flyvende vinge (Hale i steg 0): elevons på CH1 og CH6, ett sideror på CH4 eller to på CH3 og CH4, motor på CH7.

## Flightscreen

**F3X.no → Flightscreen** under flyging: flytid fra motor på (nedtelling 10 eller 15 min, stemme
hvert minutt, trudelutt ved 2 min, hvert 10. s fra 1 min og hvert sekund fra 25), motortid
(30 s, stemme hvert 5. s og de 7 siste, «motor» hvert 10. s hvis motoren står på etter tiden), 10 s nedtelling etter motorkutt, motorbatteri (celletall
og V per celle) og link-kvalitet. Hendelsene logges til `LOGS/F3X_<modell>_<dato>.txt`.

## Justering

S1 = grov, S2 = fin justering (begge i midten før hvert ror). PAGE>/< hopper mellom ror uten å
lagre, knapp 1–6 henter kanal 1–6. Hold SH inne i justeringene for å sette alle ror i senter.

## Kommer

**M-hale** er ny og ikke prøvd i lufta ennå. Si fra om noe ikke stemmer.

## Meld fra om feil

Finner du feil i teksten (norsk eller engelsk) eller i koden, eller noe som ikke virker på
radioen din: åpne en **Issue** her på GitHub (fanen *Issues* → *New issue*). Skriv hvilken
radio og EdgeTX-versjon du har, hvilket steg det gjelder, og legg gjerne ved et bilde av skjermen.

## Status

Brukt på TX16S MK3 med EdgeTX 2.12.5 og ER8-mottaker. MK2-versjonen er samme kode, skalert ned,
og er lite prøvd på ekte radio. Andre radioer med fargeskjerm er ikke prøvd. Tilbakemeldinger er velkomne (se over).

## Lisens

Gratis å laste ned og bruke til eget bruk. **Det er ikke tillatt å endre eller dele programmet
videre** – del heller lenken til dette repoet. Se [LICENSE](LICENSE). Ingen garanti: sjekk alltid
ror, retninger og failsafe før flyging.
