# Arkitektur og grensesnitt

## Dataflyt

1. `index.html` laster `config.js`, den lokale Supabase-klienten og `backend.js` i den rekkefølgen. Innlogging og medlemskap åpner tilgangen til data gjennom `window.claude.use`. `window.BRapp` håndterer invitasjoner, helse og varsler.
2. `backend.js` leser dokumentene som er synlige for medlemmet, inn i et lokalt kart med dokumentsti som nøkkel. Realtime og ny innlasting når siden blir synlig holder kopien oppdatert. Skriving vises med en gang og rulles tilbake ved avvisning.
3. Abonnementene i `index.html` oppdaterer visningstilstanden. `draw()` samler oppdateringer i én animasjonsramme. `scoring.js` beregner poeng per deltaker fra sesong, friuker, økter og delte målinger. Bruk lokale kalenderdager for økter og mandagsgrenser.
4. Nummererte SQL-filer beskriver datamodell og tilgang. Edge Functions håndterer registrering, påminnelser og helsetilkoblinger. `sw.js` viser pushvarsler og åpner appen. Det finnes ingen frakoblet skrivekø.

## Grensesnitt

- Behold fanene Raketten, Økter, Middag, Helse og Chat. Hashen styrer navigasjonen. Invitasjoner bruker `#bli-…` og fjernes fra adresselinjen ved åpning.
- Prioriter små skjermer, tommelvennlige kontroller og lesbare dialoger når tastaturet er åpent. Respekter skjermutskjæringer, mørk modus og redusert bevegelse.
- Bruk eksisterende CSS-variabler og rakettfarger. Vis også plassering og poeng som tekst. Gi knapper tilgjengelige navn og vis feil ved skjemaet der brukeren kan rette dem.
- Bruk norsk tallformat og godta desimalkomma. Kontroller endringer både i Chromium og med iPhone-profilen i WebKit.
- Ved trykk på en måling eller formtest er typen allerede valgt. Vis historikken hvis den finnes, ellers registreringsskjemaet. Bare «Ny måling» viser typevelgeren. La brukeren åpne den selv.

## Oppstart

iOS og nettappen deler [rakettillustrasjonen](ios/GymPack/Assets.xcassets/LaunchRocket.imageset/launch.svg). Vis den på mørk himmel frem til innlogging, innhold eller en feilmelding er klar. Unngå ekstra ventetid. Hold prikkene i ro ved redusert bevegelse. Etter fire sekunder vises «Åpner GymPack …». På nett kan brukeren laste siden på nytt etter tolv sekunder, også hvis et skript ikke kom frem.

## Nettapp

Raketten viser neste delmål og åpner kappløpet ved trykk. Plasser snarveiene for trening og middag før ukemål og stilling. Vis utvikling i en egen dialog, og legg innstillinger bak profilknappen. Behold samme rekkefølge på mobil og stor skjerm.

Ved nettbrudd kan `sw.js` hente offentlige appfiler fra nettleseren. `backend.js` viser en skrivebeskyttet øktliste med tidspunkt for siste oppdatering og laster inn appen på nytt når nettet kommer tilbake.

Bruk turkis som handlingsfarge, oransje til rakett og merker, og tekst sammen med farger i grafer. Respekter redusert bevegelse. Raketten endrer bakgrunn ved 8, 20, 40, 60, 80 og 100 prosent av sesongmålet. Helse har visningene Oversikt, Utvikling og Rekorder. Behold `#kropp` som adresse for gamle lenker.

`highlights.js` og `App/Highlights.swift` bruker utfallet av de eksisterende poengreglene. Uke og måned beregnes frem til dagens dato eller sesongslutt. Reaksjoner ligger i medlemmets eksisterende `likes`-dokument. Et svar viser til meldingen med dokumentsti for å unngå å kopiere originalteksten.

## iPhone

SwiftUI-klienten ligger i [ios](ios/README.md). Fem faner har hver sin navigasjonsstakk. Vanlig lesing og detaljvisninger bruker navigasjonslenker. Registrering, bilder og bekreftelser bruker ark og systemdialoger. På startsiden ligger raketten, snarveier til økt og middag, ukemål og stilling. Trykk på raketten for å se gruppas løp. Søvn, skritt, formtester og målinger ligger under Helse.

- `App/Design.swift` definerer semantiske farger, kontrastfarge på knapper, avatarer, paneler og bildebehandling. `App/Rocket.swift` deler rakettillustrasjonen med widgeten. `App/Flight.swift` tegner fjell og måne med SwiftUI Canvas. Hold ikoner og diagrammer forståelige uten farge. Bruk systemtypografi, Dynamic Type og alternativ vertikal plassering ved stor tekst.
- `AppStore` eier innloggingstilstand, dokumenter, oppslag og beregnede poeng på hovedaktøren. `GymAPI` isolerer nettverk og fornyelse av økter. Ved sanntidssignaler hentes synlige data på nytt med tilgangskontroll i Supabase. En revisjon beskytter lokale lagringer mot gamle svar.
- `Core/Competition.swift` følger poengreglene i `scoring.js`. Ved endringer oppdateres begge samtidig. `ios/Verification/parity.mjs` lager sammenligningsgrunnlaget fra nettappen.

## Kalender, løp og konkurranser

- Behold de fem fanene. Kalender og gruppeaktivitet ligger under Økter. Gjør hele raden i stillingen trykkbar og vis navnet som tilgjengelig etikett. Avspilling kan pauses og styres trinnvis. Unngå automatisk avspilling ved redusert bevegelse.
- På nett håndterer `calendar.js` kalender og samlet aktivitet, `rivals.js` profiler og avspilling og `club.js` sidekonkurranser, historikk og varsler. SwiftUI bruker `CalendarView.swift`, `Rivals.swift`, `ClubView.swift` og `AlertsView.swift`.
- Bruk felles poenglogikk for stillingen og avspillingen. Registrer endring per dato bare når avspillingen trenger det. Friuker beholdes på spilleren og begrenses til to per sesong. En sidekonkurranse lagrer øktkravene ved opprettelse.
- Planer og konkurranser har egne dokumenter hos arrangøren. Svar og påmeldinger lagres hos deltakeren med referanse til arrangørens dokument. Tell hver deltaker én gang. Bruk bare delte målinger i sammenligning og historikk.
