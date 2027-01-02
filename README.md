# GymPack

Treningskonkurranse for en gjeng. Logg økter, del middagsbilder og se rakettene stige mot månen.

[Produkt og poeng](PRODUCT.md) · [Arkitektur og grensesnitt](DESIGN.md) · [Sikkerhet](SECURITY.md) · [Utviklerveiledning](AGENTS.md)

## iPhone

[Åpne Xcode-prosjektet](ios/GymPack.xcodeproj) eller les [oppsett, verifisering og distribusjon](ios/README.md). iOS-appen ligger ved siden av nettappen og bruker samme Supabase-prosjekt.

## Nettapp

Trykk på raketten for å åpne kappløpet, eller velg Se utvikling for å sammenligne resultater. Profilknappen åpner innstillinger og personvern. Under Utfordringer kan du se ukas merker og dele dine egne høydepunkter som bilde. Helse viser Garmin-status, utvikling og rekorder. Trykk på en chatmelding for å svare eller reagere. Etter et besøk med nett kan du lese egne økter uten nett hvis nettleseren har lagret appen og du fortsatt er innlogget. Lagring av endringer krever nett.

Kontosletting på begge plattformer krever [migrering 6](ios/Server/6-delete-account.sql) og den oppdaterte funksjonen [delete-account](ios/Server/delete-account) med støtte for nettlesere. Følg [driftsveiledningen](ios/README.md) før publisering.

Under Økter finner du kalenderen, planlagte fellesøkter og aktiviteten i gruppa. Velg en deltaker i stillingen for å sammenligne sesonger og velge utseende på egen rakett. «Spill av løpet» viser utviklingen dag for dag. «Min sesong» åpner GymPack Wrapped. Konkurranser og sesonghistorikk ligger på forsiden.

## Lokal kontroll av nettappen

Bruk Node.js 22.13 eller nyere med npm. Kjør fra prosjektroten.

```sh
npm ci
npx playwright install --only-shell chromium webkit
npm run verify
```

Deno følger med utviklerpakkene. På Linux kan Playwright trenge systembiblioteker som installeres med `npx playwright install --with-deps --only-shell chromium webkit`. Første installasjon, henting av Deno-avhengigheter og sikkerhetssjekkene av pakkene krever nett.

| Kommando | Hva den sjekker |
| --- | --- |
| `npm run lint` | ESLint for egen JavaScript, også i HTML, og Deno lint for Edge Functions |
| `npm run typecheck` | Deno sjekker TypeScript i alle tre Edge Functions med låste avhengigheter |
| `npm test` | Poeng, avspilling, kalender, varsler, Garmin-data, datoer, klientnøkler, adresser for planlagte jobber og tilgangsregler i PostgreSQL i minnet |
| `npm run benchmark` | Median og 95-persentil for poengberegning av 1 000 økter med og uten avspilling. Sammenlign på samme maskin |
| `npm run build` | Sjekker manifest, ikoner og lokale ressurser, og lager en statisk kopi i `dist/`. HTML, CSS, SVG, JS og manifest har en samlet grense på 160 KiB med gzip |
| `npm run test:browser` | Bygger på nytt og kjører Playwright på port 4173 med Chromium på stor og liten skjerm og WebKit med iPhone-profil |
| `npm run audit` | Sjekker npm- og Deno-avhengigheter. Funn med høy eller kritisk alvorlighetsgrad stopper kontrollen |

`npm run verify` kjører hele rekken. Nettlesertestene bruker den medfølgende Supabase-klienten mot simulerte endepunkter. Databasetesten bruker PGlite med lokale erstatninger for Supabase-roller, innlogging og jobbplanlegging. Ingen konto eller produksjonsnøkkel trengs. Testene dekker ikke drift av Vault, Realtime, pushvarsler eller eksterne helsetjenester.

## Oppsett i et nytt Supabase-prosjekt

1. Sett prosjektadresse og publiserbar nøkkel i `config.js`. Oppdater adressene i SQL-filene 2, 4 og 5 til samme prosjekt **før** du kjører dem. Jobbene sender en hemmelighet til disse adressene. Kjør `node --test tests/security.test.js`.
2. Kjør `supabase/1-oppsett.sql` i et tomt prosjekt. Legg ut funksjonene `join` og `remind` med `verify_jwt = false`. Funksjonene kontrollerer tilgang selv.
3. Kjør `2-paminnelse.sql` og `3-gruppe.sql` i rekkefølge. Første medlem med riktig gruppekode blir eier. Hent den første koden fra `private.settings` i en betrodd administrasjonsøkt.
4. Legg ut `health` med samme JWT-innstilling. Kjør `4-helse.sql` og `5-okter.sql` i rekkefølge. Garmin-nøklene ligger kryptert i Supabase Vault. Apple Helse sender data via en snarvei på iPhone.
5. Følg veiledningen for kontosletting og migrering 6 over. Kjør deretter [7-club.sql](supabase/7-club.sql) og [8-garmin.sql](supabase/8-garmin.sql). Legg ut oppdatert [health](supabase/functions/health/index.ts) med nabofilene [garmin.ts](supabase/functions/health/garmin.ts) og [score.js](supabase/functions/health/score.js). Bekreft tilgang, sletting og samtykke med fiktive brukere i et eget testprosjekt før utrulling. Kontroller [Garmins vilkår for personlig bruk](https://developer.garmin.com/gc-developer-program/personal/personal-faq/) før distribusjon til andre.
6. Publiser prosjektroten fra `main` med GitHub Pages. Appen er statisk og trenger ingen npm-kommando ved publisering. Behold stien til den delte raketten i `ios/GymPack/Assets.xcassets/LaunchRocket.imageset/launch.svg`. Server den over HTTPS eller lokalt på localhost slik at nettleseren kan laste JavaScript-moduler.

SQL-filene er engangsmigreringer. Kjør bare nye migreringer i et eksisterende prosjekt.
