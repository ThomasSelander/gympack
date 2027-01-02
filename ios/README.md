# GymPack for iPhone

[Åpne Xcode-prosjektet](GymPack.xcodeproj) på en Mac. Appen er skrevet i SwiftUI for iOS 17 og nyere. Den bruker Apples rammeverk og har ingen eksterne Swift-pakker. Prosjektet trenger også [config.js](../config.js) i mappen over `ios`. Åpne derfor prosjektet fra en full utsjekk av GymPack.

## Kjør på en fysisk iPhone

1. Start Xcode, les lisensavtalen og fullfør førstegangsoppsettet med iOS-støtte. Legg til Apple-kontoen din under **Xcode → Settings → Accounts**.
2. Sett `DEVELOPMENT_TEAM = <din team-ID>` i den lokale, Git-ignorerte filen `ios/Signing.local.xcconfig` for å bruke samme team på alle mål. Åpne `ios/GymPack.xcodeproj`. Velg prosjektet, deretter **Targets → GymPack → Signing & Capabilities**. Behold automatisk signering, sjekk at riktig **Team** er valgt og sett en unik **Bundle Identifier** om eksempelverdien er opptatt.
3. Koble iPhone til Mac-en, lås den opp og bekreft tillit. Velg iPhone som kjøremål for skjemaet **GymPack**. Følg Apples [veiledning om utviklermodus](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/) hvis du blir bedt om å aktivere den. Innstillingen finnes under **Innstillinger → Personvern og sikkerhet → Utviklermodus** på telefonen.
4. Trykk **⌘R** i Xcode. Behold nettappen på telefonen mens du prøver ut iOS-appen. Begge klientene bruker samme prosjekt. Endringer med en vanlig innlogging er reelle og vises også på nett.

**Prøv uten å endre gruppa.** Velg **Product → Scheme → Edit Scheme → Run → Arguments**. Legg til `-gympack-fixture` i *Arguments Passed On Launch* i Debug. Da brukes fiktive medlemmer og målinger i minnet. Legg eventuelt til `-empty`, `-profile`, `-join`, `-login`, `-training`, `-meals`, `-garmin`, `-health` eller `-chat` for en bestemt startvisning. Bruk `-gympack-fixture` sammen med `-launch-screen` for å holde oppstartsskjermen åpen. Fjern argumentene før vanlig bruk. Testdataene finnes bare i Debug.

## Min rakett på hjemskjermen

Bygget inkluderer utvidelsen `GymPackWidget`. Velg samme Team for appen og utvidelsen ved signering. Ved bytte av appens Bundle Identifier må utvidelsen bruke samme verdi med `.widget` til slutt. Behold appens private nøkkelringgruppe først, og bruk samme dedikerte gruppe i begge `Score.entitlements` og begge `ScoreAccessGroup` i Info.plist.

Åpne appen med nett og legg til «Min rakett» fra widgetgalleriet på iPhone. Den viser siste plassering, antall medlemmer, poeng og mål fra appen. Den henter ingen data fra serveren selv. Prøv også utlogging og kontobytte med fiktive medlemmer på testprosjektet før distribusjon.

## Sjekk endringer

Kjør fra prosjektroten på macOS med Node, npm og Swift. Bruk `npm ci` før første kontroll. Se [nettappens oppsett](../README.md) for Playwright.

| Kommando | Omfang |
| --- | --- |
| `ios/verify.sh` | Sjekker plist og prosjektfil, Deno og SQL for kontosletting, streng samtidighetskontroll av delt Swift-kode og lokale integrasjonstester. Sammenligner resultatene med `scoring.js` og måler kjøretid. |
| `ios/verify.sh --render` | Lager også [et lokalt bildegalleri](.build/Previews/index.html) med SwiftUI på macOS. Bildene viser to bredder og fargetemaer. |
| `ios/simulator.sh` | Bygger Release for generisk iPhone uten signering og kjører UI-testene i en tilgjengelig iPhone-simulator. Krever ferdig konfigurert Xcode og en støttet simulator. |
| `ios/simulator.sh <UDID>` | Velger en bestemt simulator fra `xcrun simctl list devices available`. Automatisk valg prioriterer en startet simulator fra iPhone 14 Pro Max og nyere. Test iPhone 14 Pro Max og en nyere modell med siste tilgjengelige iOS. |
| `ios/archive.sh` | Lager et usignert Release-arkiv under `ios/.build`. Sjekker iPhone-plattform, ikon, personvernmanifest, konfigurasjon, feilsøkingssymboler og at testmodusen er fjernet. Arkivet kan ikke lastes opp. |
| `ios/verify.sh --ios` | Kjører lokale tester og deretter iOS-kontrollen. |
| `npm run verify` | Kontrollerer nettappen og eksisterende databasefunksjoner. |

UI-testene bruker fiktive kontoer og dekker blant annet lagring av en økt, siste melding i en lang chat, sesongregler, helse, personvern og tilgang til kontosletting før medlemskap. De kontrollerer at sletting uten passord er sperret. Ingen konto slettes i simulatoren.

Åpne resultatpakken i `ios/.build/*.xcresult` med Xcode for å inspisere skjermbildene fra UI-testene. Gjenta med mørk modus og større tekst. For å hente ut bildene uten Xcode-vinduet kan du bruke `xcrun xcresulttool export attachments --path <resultatpakke> --output-path <ny-mappe>`. Filen `manifest.json` kobler hvert bilde til test og skjermnavn. En SwiftUI-visning rendret på Mac har andre systemkontroller og dokumenterer ikke et vellykket iOS-bygg.

## Supabase og drift

Eksisterende oppsett med migreringene 1–5 samt `join`, `remind` og `health` beholdes. Klienten leser prosjektadresse og publiserbar nøkkel fra samme konfigurasjonsfil som nettappen. For et separat testmiljø, bruk en egen utsjekk med testprosjektets konfigurasjon og tilpass URL-ene for planlagte jobber som beskrevet i rotens README. Invitasjonene i `Settings.swift` bruker gruppas GitHub Pages-adresse. Bytt adressen ved en annen publisering. Appen godtar koden eller en innlimt invitasjonslenke. `gympack://bli/<kode>` åpner registreringen.

**Kontosletting trenger et eget serversteg før distribusjon.** Test først i en separat database med fiktive medlemmer. Kjør [migrering 6](Server/6-delete-account.sql) etter 1–5. Kopier deretter [delete-account](Server/delete-account) til `supabase/functions/delete-account` i distribusjonsprosjektet og legg ut funksjonen med `verify_jwt = false`. Den kontrollerer selv innlogging og passord. Den bruker servervariablene `SUPABASE_URL`, `SUPABASE_ANON_KEY` og `SUPABASE_SERVICE_ROLE_KEY`. Ingen servernøkler skal inn i appen. Migreringen knytter opprydding og eierskifte til sletting i Auth. Bruk ikke et produksjonsmedlem til å teste den.

Planer, påmeldinger, sesongarkiv og utvidede Garmin-data krever migrering 7 og 8 og oppdatert helsefunksjon. Følg [oppsettet for begge klientene](../README.md). «Varsler» på Raketten styrer de seks meldingstypene på forsiden og lokal stilletid. De er av ved første bruk. Disse valgene er uavhengige av påminnelsene om logging.

iPhone-varsler er lokale. De neste 30 sesongdagene planlegges ved oppdatering. Åpne appen etter logging på andre enheter for å oppdatere varslene. Eventuelle nettvarsler er en egen kanal. Apple Helse bruker den eksisterende snarveien. Garmin hentes fra serveren. Direkte HealthKit-tilgang og APNs er ikke aktivert.

## Før TestFlight og App Store

- Registrer endelig app-ID og team, opprett appen i App Store Connect og kontroller versjons- og byggnummer. Bekreft at Release bruker riktig prosjektadresse og at profil og ikon vises som forventet.
- Kjør tester på en fysisk iPhone med kamera, Bilder, Filer, Keychain, avbrutt nett, varsler, VoiceOver, stor tekst og redusert bevegelse. Sjekk innlogging, opprettelse, sletting, endring av gruppemedlemskap og sanntidsoppdateringer med to testkontoer. Sjekk skjulte helsedata fra den andre kontoen.
- Test Garmin og Snarveier med tillatelse og testkontoer. Bekreft at et avslag på deling aldri skriver private målinger til fellesområdet. Test sletting med bilder og overføring av eierskap.
- Gå gjennom [personvernmanifestet](GymPack/PrivacyInfo.xcprivacy) mot den faktiske databruken. Ferdigstill personvernerklæring, støtteadresse, rutiner for moderering og rapportering av brukerinnhold, aldersmerking og vurdering av eksportkrav. Klargjør egen anmelderkonto i et isolert miljø.
- Velg **Product → Archive** for en fysisk eller generisk iPhone. Valider arkivet i Organizer. Last opp til TestFlight først etter godkjenning fra eieren. Bruk ekte iOS-skjermbilder i butikkoppføringen.
