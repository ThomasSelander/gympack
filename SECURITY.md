# Sikkerhet og personvern i GymPack

Klienten og alle filer på GitHub Pages er offentlige. En besøkende kan sende egne forespørsler, og et medlem kan endre data utenom skjermbildene. Håndhev derfor tilgang i Supabase med radregler (RLS), databasefunksjoner og kontroller i Edge Functions. Behandle også innhold fra andre medlemmer som upålitelig. Bruk `textContent` eller riktig escaping ved visning.

## Hvem ser hva?

- Etter [3-gruppe.sql](supabase/3-gruppe.sql) blir første medlem eier. En gyldig gruppekode gir adgang uten den tidligere grensen på tre. Registreringen bekrefter e-post automatisk. Del invitasjonen privat og bytt kode ved lekkasje.
- Medlemmer kan lese profiler, økter, delte målinger, måltider, kommentarer, reaksjoner, chat og bilder. De kan skrive egne oppføringer. Alle medlemmer kan endre `config/season`.
- Private målinger under `data/users/<uid>` er for brukeren selv. Søvn og skritt under `health/<uid>` deles bare etter aktivt valg. Automatisk import av Garmin-økter er et eget valg. Importerte økter blir synlige for gruppa.
- Eieren kan fjerne medlemmer. Det bytter gruppekoden og fjerner medlemskap, profil, push-abonnementer og helsetilkobling med tilhørende helsedata. Kontoen, økter, bilder og annen historikk kan fortsatt finnes. Signerte bildelenker utstedes for 24 timer. Tilgangsendringer kan ikke trekke tilbake kopier andre allerede har hentet.

## Frakoblet nettapp

- `sw.js` mellomlagrer bare navngitte offentlige appfiler. Hold API-svar og bilder utenfor dette lageret.
- IndexedDB inneholder en AES-GCM-kryptert kopi av dato, tittel og varighet for opptil 100 egne økter. Kopien kontrolleres mot innlogget bruker og avvises etter sju dager. Utlogging, kontosletting, manglende sesjon og kjent tap av medlemskap utløser sletting.
- Nøkkelen ligger i samme nettleser som kopien. Krypteringen beskytter ikke mot skript som kjører på samme opphav eller andre med tilgang til en aktiv innlogging. Logg ut på delte enheter.
- Nettleseren kan sende en OPTIONS-forespørsel til `delete-account` uten innlogging. Selve slettingen krever gyldig brukersesjon og ny passordkontroll.

## Drift og kontroll

- Legg bare prosjektadresse og publiserbar nøkkel i `config.js`. Hold tjenestenøkkelen i servermiljøet, Garmin-nøkler i Vault og cron-hemmeligheten og privat VAPID-nøkkel i `private.settings`. Apple-snarveien bruker en personlig nøkkel som lagres som hash på serveren. Unngå nøkler, invitasjoner, sesjoner, push-adresser og persondata i logger, testdata og feilrapporter.
- `join`, `remind` og `health` kontrollerer tilgang selv. Bevar kontrollene for gruppekode, bruker, personlig nøkkel og planlagte jobber ved endringer. Sjekk prosjektadressen i SQL-filene 2, 4 og 5 før installasjon. Jobbene sender en hemmelighet til den innebygde adressen.
- Kjør `node --test tests/security.test.js` for å kontrollere kjente nøkkelformater i klientfilene og adressene til de planlagte jobbene. Disse kontrollene er statiske.
- Kjør `node --test tests/database.test.js` for å prøve migreringene med fiktive brukere i PGlite. Testen dekker medlemskap, private målinger, skrivetilgang, deling av helseopplysninger og fjerning av medlemmer. Ved endringer i tilgangsreglene bør du også kontrollere dem i et isolert Supabase-prosjekt før publisering.

Meld mulige lekkasjer privat til prosjektansvarlig med minst mulig persondata. Ved bekreftet lekkasje bør den ansvarlige sperre eller bytte berørte nøkler og undersøke hvilke data som kan ha blitt lest eller endret.

## iOS-klient

- `DeviceKeychain` lagrer økten og en tilfeldig nøkkel med tilgang bare på denne enheten når den er låst opp. Frakoblet lesing bruker AES-GCM og iOS-filbeskyttelse. Kopien er begrenset til egen profil, egne treningsdokumenter og sesongregler. Den avvises etter sju dager. Utlogging og kjent tap av medlemskap fjerner kopien.
- Bruk plattformens bildevelger. Kamera krever eksplisitt tillatelse. Ved opplasting lages en ny JPEG fra bildepikslene. Rå posisjoner fra importerte filer lagres ikke. En løypetegning kan likevel kjennes igjen.
- [Migrering 6](ios/Server/6-delete-account.sql) er separat fra nettappens installasjon. Den gjelder sletting av brukere i Auth, også administrativ sletting. Serverfunksjonen bekrefter brukeridentitet og passord, fjerner bilder, deretter konto og egne dokumenter. Hvis Auth feiler etter at Storage er ryddet, kan enkelte bilder allerede være slettet. Kontoen kan da forsøkes slettet på nytt.
- Verifiser tilgang med et separat Supabase-prosjekt før publisering. Se [sjekklisten for iOS](ios/README.md). Debug-argumenter skal aldri brukes som tilgangskontroll.

- Widgeten har en separat nøkkelringgruppe for poeng, mål, plassering og antall medlemmer. Bruk bare enhetslokal lagring, slett ved utlogging eller kjent tap av medlemskap og hold innlogging i appens private gruppe. WidgetKit styrer når en ny visning erstatter forrige øyeblikksbilde.
- Delbare oppsummeringer inneholder egne treningstall og periode. Utelat navn, bilder, meldinger, ruter og helsemålinger. Profilbilder og chatbilder er synlige for gruppa og skal følge samme tilgangsregler som andre bilder.

## Planer, konkurranser og Garmin

- Medlemskap gir lesetilgang til planer, invitasjoner, svar, konkurranser og påmeldinger. Deltakeren kan bare skrive under egen bruker-ID. En invitasjon kan aldri registrere en økt eller melde en annen deltaker på en konkurranse. Resultatene bygger på egenrapporterte data.
- [Migrering 7](supabase/7-club.sql) fjerner svar og påmeldinger ved sletting av den tilknyttede planen eller konkurransen. Ved tap av medlemskap fjernes også egne gruppedokumenter og invitasjoner. Bare databasens utløser kan legge sesongregler i arkivet.
- [Migrering 8](supabase/8-garmin.sql) krever et separat samtykke for ekstra Garmin-data. Den privilegerte synkroniseringen kontrollerer samtykket på nytt før lagring. Hvilepuls, pulsvariasjon, stress, Body Battery, VO₂-maks, puls, soner og kalorier ligger i private dokumenter. De slettes ved tilbaketrekking eller frakobling. Sletting av en importert økt fjerner også de tilhørende pulstallene og kaloriene.
- Brytere og stilletid for smarte varsler lagres lokalt per bruker. Ingen varseltekst, helseverdier eller invitasjoner lagres i disse preferansene. Ingen nye bakgrunnsjobber blir aktivert.
