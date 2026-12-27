import { existsSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const folder = process.argv[2];
const screens = {
  home:'Raketten', race:'Kappløpet', stats:'Utvikling', rules:'Poengregler',
  workouts:'Treningslogg', add:'Ny økt', edit:'Rediger økt', detail:'Øktdetaljer',
  meals:'Middag', share:'Del middag', comments:'Kommentarer', chat:'Chat',
  body:'Kropp', health:'Søvn og skritt', metric:'5 km', measurement:'Ny måling', manual:'Manuell registrering',
  login:'Innlogging', signup:'Registrering', join:'Gruppekode', profile:'Profil', settings:'Innstillinger', invite:'Invitasjon',
  season:'Sesong', privacy:'Personvern', delete:'Slett konto', empty:'Tom treningslogg', newmeals:'Første middag', newchat:'Første melding', failure:'Feil ved oppstart',
};
const sections = Object.entries(screens).map(([key, title]) => {
  const previews = [390,320].map(width => {
    const src = key + '-' + width + '.png';
    if (!existsSync(join(folder, src))) throw Error(src);
    return `<a href="${src}"><img loading="lazy" src="${src}" alt="${title}, ${width} punkter"></a>`;
  });
  return `<section id="${key}"><h2>${title}</h2><div>${previews.join('')}</div></section>`;
});
writeFileSync(join(folder, 'index.html'), `<!doctype html><html lang="nb"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>GymPack · SwiftUI</title>
<style>
body{margin:0 auto;padding:24px;max-width:1440px;font:16px system-ui;background:#eef1ec;color:#143136}
header{margin:1rem 0 2rem}header img{width:72px;border-radius:18px;float:left;margin-right:18px}
h1{margin:0}p{margin:.4em 0;color:#4a6665}main{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,555px),1fr));gap:32px}
h2{font-size:19px}section div{display:grid;grid-template-columns:390fr 320fr;gap:14px}
section img{display:block;width:100%;border-radius:14px;box-shadow:0 1px 8px #183b3c17}
</style><header><img src="AppIcon.png" alt=""><h1>GymPack</h1>
<p>SwiftUI på macOS med testdata · 390 pt i lys modus og 320 pt i mørk modus</p>
<p>Velg et bilde for full størrelse. Navigasjon og systemkontroller ser annerledes ut på iPhone.</p></header>
<main>${sections.join('')}</main></html>`);
