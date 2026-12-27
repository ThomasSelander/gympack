# GymPack
Treningskonkurranse for en gjeng: logg økter, del middagsbilder og se rakettene stige mot månen.

`index.html` er appen, `backend.js` kobler den til Supabase, og `config.js` har adressen og den offentlige nøkkelen.

Oppsett: kjør `supabase/1-oppsett.sql`, legg ut funksjonene `join` og `remind` (uten JWT-krav), kjør `2-paminnelse.sql` og `3-gruppe.sql`, og slå på GitHub Pages for `main`.

Søvn og skritt hentes av `supabase/functions/health` (Garmin Personal API og en snarvei på iPhone). Garmin-nøklene ligger kryptert i Supabase Vault, aldri i dette prosjektet.
