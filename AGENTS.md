# Arbeid i GymPack

- Les [PRODUCT.md](PRODUCT.md), [DESIGN.md](DESIGN.md) og [SECURITY.md](SECURITY.md) når endringen berører dem. Bevar eksisterende arbeid og avgrens endringen til oppgaven.
- Bruk bokmål i grensesnitt og prosjektdokumentasjon. Følg stilen i filen du endrer. Behold den statiske publiseringen fra roten. `supabase.js` er en ferdig tredjepartsklient.
- Legg poengregler i `scoring.js` og test grensetilfeller i `tests/scoring.test.js`. Oppdater ressurslisten i `scripts/build.js` og lintkontrollen når du legger til klientfiler.
- Legg databaseendringer i en ny nummerert SQL-fil. Test med fiktive brukere og sjekk både tillatt og avvist tilgang. Bruk aldri ekte sesjoner, helsedata eller hemmeligheter i tester.
- Se [README.md](README.md) for installasjon. Kjør målrettede tester underveis, deretter `npm run verify` og `git diff --check`. Gjennomgå endrede og nye filer. Oppgi hva som ble testet, viktige valg og eventuelle begrensninger.
- Hold tester lokale og isolerte. Avklar publisering, endringer i produksjon og aktivering av automatiseringer med brukeren.

## iOS

- Behold nettappen operativ. iOS-kildekode og delt Xcode-skjema ligger i `ios/`. Legg nye Swift-filer til i riktig mål i prosjektet. Unngå personlige signeringsinnstillinger i Git.
- Les [ios/README.md](ios/README.md). Kjør `ios/verify.sh` for delte tester og `ios/simulator.sh` når Xcode er konfigurert. Bruk `-gympack-fixture` ved lokal UI-testing. Oppgi tydelig om skjermbilder kommer fra macOS, simulator eller fysisk iPhone.
