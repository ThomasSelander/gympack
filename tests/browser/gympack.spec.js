import { expect, test } from '@playwright/test';

const user = { id: '11111111-1111-4111-8111-111111111111', email: 'runner@example.test' };

test.beforeEach(async ({ baseURL, context, page }) => {
  // Exercise the bundled Supabase client and backend.js with an isolated local API.
  const docs = [
    { path: 'config/season', data: { start: '2027-01-01', end: '2027-06-30' } },
    { path: `players/${user.id}`, data: { name: 'Ada', color: 'rod' } },
  ];
  await page.clock.setFixedTime(new Date('2027-01-05T14:00:00Z'));
  await context.routeWebSocket('**/*', () => {}); // No connection to Realtime.
  await context.route('**/*', async route => {
    const request = route.request();
    const { origin, pathname } = new URL(request.url());
    if (origin !== new URL(baseURL).origin) return route.abort();
    switch (pathname) {
      case '/config.js':
        return route.fulfill({
          contentType: 'application/javascript',
          body: 'window.BR = { url: location.origin, key: "local-test" };',
        });
      case '/functions/v1/join':
        return route.fulfill({ status: 403, json: { error: 'Feil gruppekode, eller gruppa er full.' } });
      case '/auth/v1/token':
        return route.fulfill({ json: {
          access_token: 'test-access', refresh_token: 'test-refresh', expires_in: 3600, token_type: 'bearer', user,
        } });
      case '/rest/v1/members':
        return route.fulfill({ json: [{ user_id: user.id }] });
      case '/rest/v1/rpc/invite_code':
        return route.fulfill({ json: null });
      case '/rest/v1/rpc/health_status':
        return route.fulfill({ json: { on: false } });
      case '/rest/v1/docs':
        if (request.method() === 'GET') return route.fulfill({ json: docs });
        if (request.method() === 'DELETE') {
          const path = new URL(request.url()).searchParams.get('path');
          const index = docs.findIndex(row => 'eq.' + row.path === path);
          expect(index).toBeGreaterThan(-1);
          docs.splice(index, 1);
          return route.fulfill({ status: 204 });
        }
        expect(request.method()).toBe('POST');
        expect(request.headers().authorization).toBe('Bearer test-access');
        docs.push(request.postDataJSON());
        return route.fulfill({ status: 201 });
      default:
        return route.continue();
    }
  });
});

test.afterEach(async ({ page }) => {
  expect(await page.pageErrors()).toEqual([]);
});

async function openApp(page, path) {
  await page.goto(path);
  if (test.info().project.name === 'iphone') {
    await page.getByRole('button', { name: 'Fortsett i nettleseren' }).click();
  }
}

async function fillCredentials(page) {
  await page.getByLabel('E-post', { exact: true }).fill(user.email);
  await page.getByLabel('Passord', { exact: true }).fill('example-only');
}

test('Raketten opens the race, weekly progress, rules and meal sharing', async ({ page }) => {
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await expect(page.locator('nav [data-tab]')).toHaveCount(5);
  await expect(page.locator('#score')).toHaveText('0');
  await page.locator('#mission').click();
  await expect(page.locator('#race')).toBeVisible();
  await page.locator('#zoom').click();
  await expect(page.locator('#zoom')).toHaveText('Zoom inn');
  await page.locator('#race [data-act=close]').click();
  await page.getByText('Se utvikling').click();
  await expect(page.locator('#week')).toContainText('3 økter igjen');
  await expect(page.locator('#season-total')).toContainText('0 økter');
  await page.getByText('Sammenlign alle').click();
  await expect(page.locator('#compare')).toContainText('Ada');
  await page.locator('#stats [data-act=close]').click();
  await page.getByText('Slik får du poeng').click();
  await expect(page.locator('#rules')).toContainText('125 poeng');
  await page.locator('#rulebook [data-act=close]').click();
  await page.locator('#tdy [data-act=tomat]').click();
  await expect(page.locator('#meal-count')).toContainText('0 av 1');
  await page.locator('#meal-count').click();
  await expect(page.locator('#dweek')).toContainText('Ada');
});

test('quick log can be undone, with no workout left after reload', async ({ page }) => {
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=okter]').click();
  await page.locator('#qk button').first().click();
  await expect(page.locator('#feed article')).toHaveCount(1);
  await expect(page.locator('#score')).toHaveText('1');
  await page.locator('#qstatus button').click();
  await expect(page.locator('#feed article')).toHaveCount(0);
  await page.reload();
  await expect(page.locator('#score')).toHaveText('0');
});

test('chat opens at the newest message after changing tabs', async ({ page }) => {
  await page.route('**/rest/v1/docs*', route => route.fulfill({ json: [
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    ...Array.from({ length: 65 }, (_, i) => ({
      path: 'chat/' + user.id + '/2027-01/' + i,
      data: { text: 'Testmelding ' + i, t: Date.UTC(2027, 0, 4, 12, i) },
    })),
  ] }));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=chat]').click();
  const last = page.getByText('Testmelding 64', { exact: true });
  await expect(last).toBeInViewport();
  await page.locator('#msgs').evaluate(el => el.scrollTop = 0);
  await page.locator('nav [data-tab=rakett]').click();
  await page.locator('nav [data-tab=chat]').click();
  await expect(last).toBeInViewport();
});

test('invitation prefills the code, removes it from the URL and allows retry after rejection', async ({ page }) => {
  await openApp(page, '/#bli-abc123');
  const code = page.getByLabel('Gruppekode');
  await expect(code).toHaveValue('abc123');
  await expect(page).toHaveURL('/');
  await fillCredentials(page);
  const submit = page.getByRole('button', { name: 'Lag bruker' });
  await submit.click();
  await expect(page.locator('#gate [role=status]')).toContainText('Feil gruppekode');
  await expect(submit).toBeEnabled();
  await expect(code).toBeEditable();
});

test('member can retry a rejected workout and see the saved run after reload', async ({ page }) => {
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  const points = page.locator('#board .r .num');
  await expect(points).toHaveText('0');

  await page.getByRole('button', { name: 'Logg økt' }).click();
  await page.getByRole('radio', { name: 'Løpetur' }).check();
  await page.getByRole('button', { name: '30 min', exact: true }).click();
  await page.getByLabel('Distanse (km)').fill('5,2');
  await page.getByLabel('Tittel', { exact: true }).fill('Tur <i>parken</i>');

  // A failed write must roll back optimistic points and preserve the form.
  await page.route('**/rest/v1/docs*', route => route.fulfill({
    status: 403, json: { code: '42501', message: 'permission denied' },
  }), { times: 1 });
  const save = page.getByRole('button', { name: 'Lagre økt' });
  await save.click();
  await expect(page.locator('#w-msg')).toContainText('ikke tilgang');
  await expect(points).toHaveText('0');
  const saved = page.waitForResponse(response =>
    response.url().includes('/rest/v1/docs') && response.status() === 201);
  await save.click();
  await saved;
  await expect(points).toHaveText('1');

  await page.reload();
  await expect(points).toHaveText('1');
  await page.getByRole('navigation').getByRole('button', { name: 'Økter' }).click();
  const run = page.locator('#feed article');
  await expect(run).toHaveCount(1);
  await expect(run.getByRole('heading')).toHaveText('Tur <i>parken</i>');
  await expect(run).toContainText('5,2 km');
  await expect(run).toContainText('30 min');
  await run.getByRole('button', { name: 'Gjenta økt' }).click();
  await expect(page.locator('#w-km')).toHaveValue(/5[,.]2/);
  await expect(page.locator('#w-title')).toHaveValue('');
  await expect(page.locator('#w-del')).toBeHidden();
});

test('profile editing keeps season settings separate, and account deletion requires explicit consent', async ({ page }) => {
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.getByRole('button', { name: 'Innstillinger', exact: true }).click();
  const settings = page.locator('#sd');
  await settings.getByRole('button', { name: /Navn og rakettfarge/ }).click();
  await page.locator('#s-name').fill('Sofie');
  await page.locator('#sf .go').click();
  await expect(settings.getByRole('button', { name: /Sofie/ })).toBeVisible();
  await settings.getByText('Personvern').click();
  await expect(settings.getByText(/Private målinger/)).toBeVisible();
  await settings.getByRole('button', { name: 'Slett konto' }).click();
  const submit = page.getByRole('button', { name: 'Slett kontoen min' });
  await expect(submit).toBeDisabled();
  await page.getByLabel('Bekreft passord').fill('example-only');
  await expect(submit).toBeDisabled();
  await page.locator('#s-confirm').check();
  await page.route('**/functions/v1/delete-account', route => {
    expect(route.request().headers().authorization).toBe('Bearer test-access');
    expect(route.request().postDataJSON()).toEqual({ password: 'example-only' });
    return route.fulfill({ status: 404, body: 'Unavailable' });
  });
  await submit.click();
  await expect(page.locator('#s-delete-msg')).toContainText('Kunne ikke bekrefte sletting');
  await expect(submit).toBeDisabled();
  await expect(page.getByLabel('Bekreft passord')).toHaveValue('');
});

test('account settings remain available without group membership and an invitation link can be pasted', async ({ page }) => {
  await page.route('**/rest/v1/members*', route => route.fulfill({ json: [] }));
  await page.route('**/rest/v1/rpc/join_group', route => {
    expect(route.request().postDataJSON()).toEqual({ code: 'abc123' });
    return route.fulfill({ json: false });
  });
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.getByLabel('Gruppekode').fill('https://example.test/#bli-ABC123');
  await page.getByRole('button', { name: 'Bli med i gruppa' }).click();
  await expect(page.locator('#gate [role=status]')).toHaveText('Feil gruppekode.');
  await page.getByRole('button', { name: 'Slett konto' }).click();
  await expect(page.getByRole('button', { name: 'Slett kontoen min' })).toBeDisabled();
});

test('selected readings and fitness tests skip the type menu, including from history', async ({ page }) => {
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=kropp]').click();
  const type = page.locator('#m-type');
  const close = page.locator('#md [data-act=close]');
  for (const [key, title, value] of [['vekt', 'Vekt', '72,5'], ['k5', '5 km', '23:16']]) {
    const row = page.locator('#mets [data-id=' + key + ']');
    await row.click();
    await expect(page.locator('#m-title')).toHaveText(title);
    await expect(type).toBeHidden();
    await expect(type).toHaveValue(key);
    await expect(page.locator('#m-val')).not.toBeFocused();
    await page.locator('#m-val').fill(value);
    await page.locator('#m-go').click();
    await expect(page.locator('#md')).toBeHidden();
    await row.click();
    await expect(page.locator('#mine li')).toHaveCount(1);
    await expect(page.locator('#m-period')).not.toBeFocused();
    await page.locator('#m-detail [data-act=madd]').click();
    await expect(page.locator('#m-val')).toHaveValue('');
    await expect(type).toBeHidden();
    await expect(type).toHaveValue(key);
    await close.click();
  }
  await page.locator('#m-add').click();
  await expect(type).toBeVisible();
  await expect(type).not.toBeFocused();
  await type.selectOption('push');
  await expect(page.locator('#mlab')).toContainText('Push-ups');
});

test('body readings default to private and sharing applies to one reading only', async ({ page }) => {
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.getByRole('navigation').getByRole('button', { name: 'Helse', exact: true }).click();
  const add = page.getByRole('button', { name: 'Ny måling' });
  const share = page.locator('#m-share');
  const writes = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/rest/v1/docs')) writes.push(r.postDataJSON());
  });
  await add.click();
  await expect(share).not.toBeChecked();
  await page.locator('#m-val').fill('72,5');
  await page.locator('#m-go').click();
  await expect(page.locator('#md')).not.toBeVisible();
  expect(writes[0].path).toMatch(new RegExp('^data/users/' + user.id + '/'));
  expect(writes[0].data.v).toBe(72.5);
  await page.locator('#mets [data-id=vekt]').click();
  await expect(page.locator('#mine')).toContainText('bare synlig for deg');
  await expect(page.locator('#chart circle')).toHaveCount(1);
  await page.locator('#md [data-act=close]').click();
  await add.click();
  await page.locator('#m-type').selectOption('k5');
  await page.locator('#m-val').fill('25:60');
  await page.locator('#m-go').click();
  await expect(page.locator('#m-val')).toHaveAttribute('aria-invalid', 'true');
  await expect(page.locator('#m-hint')).toContainText('25:30');
  expect(writes).toHaveLength(1);
  await page.locator('#m-val').fill('24:30');
  await page.locator('#mform .chk').click();
  await expect(share).toBeChecked();
  await page.locator('#m-go').click();
  await expect(page.locator('#md')).not.toBeVisible();
  expect(writes[1].path).toMatch(new RegExp('^measures/' + user.id + '/items/'));
  expect(writes[1].data.v).toBe(1470);
  await add.click();
  await expect(share).not.toBeChecked();
});

test('sleep chart supports manual sleep without Garmin scores and zero steps', async ({ page }) => {
  await page.route('**/rest/v1/docs*', route => route.fulfill({ json: [
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    { path: 'health/' + user.id + '/items/2027-01-05', data: { day: '2027-01-05', steps: 0, sleep: 27000 } },
  ] }));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.getByRole('navigation').getByRole('button', { name: 'Helse', exact: true }).click();
  await expect(page.locator('.hday strong')).toHaveText('0');
  await page.getByRole('button', { name: 'Søvn', exact: true }).click();
  await expect(page.locator('.hday strong')).toHaveText('7 t 30 min');
  await expect(page.locator('.gd button[aria-pressed=true] i')).toHaveAttribute('style', /height:100%/);
});

test('beregnet søvnscore merkes med ca., og score fra klokka gjør det ikke', async ({ page }) => {
  const day = { day: '2027-01-05', steps: 4000, sleep: 27000, rem: 5000, awake: 900, src: 'garmin' };
  await page.route('**/rest/v1/docs*', route => route.fulfill({ json: [
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    { path: 'players/other', data: { name: 'Mika', color: 'bla' } },
    { path: 'health/' + user.id + '/items/2027-01-05', data: { ...day, score: 72, est: true } },
    { path: 'health/other/items/2027-01-05', data: { ...day, score: 85 } },
  ] }));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.getByRole('navigation').getByRole('button', { name: 'Helse', exact: true }).click();
  await page.getByRole('button', { name: 'Søvn', exact: true }).click();
  await expect(page.locator('.hday', { hasText: 'Ada' }).locator('dl')).toContainText('ca. 72 · Middels');
  await expect(page.locator('.hday', { hasText: 'Mika' }).locator('dl')).toContainText('85 · Bra');
  await expect(page.locator('.hday', { hasText: 'Mika' }).locator('dl')).not.toContainText('ca.');
  await expect(page.locator('#hcard')).toContainText('GymPack har beregnet scoren');
});

test.describe('Frakoblet lesing', () => {
  test.use({ serviceWorkers: 'allow' });
  test('bare egne økter er tilgjengelige uten nett, og tilkobling henter nye data', async ({ page, context }) => {
    test.skip(test.info().project.name !== 'desktop', 'Tjenestearbeider kjøres i Chromium.');
    const workout = { day: '2027-01-04', sec: 1800, sport: 'tur', time: '10:00' };
    const docs = [
      { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
      { path: 'players/other', data: { name: 'Mika', color: 'bla' } },
      { path: 'workouts/' + user.id + '/items/test', data: { ...workout, title: 'Min gåtur', note: 'Skjult notat' } },
      { path: 'workouts/other/items/test2', data: { ...workout, title: 'Andres gåtur' } },
    ];
    await page.route('**/rest/v1/docs*', route => route.fulfill({ json: docs }));
    await openApp(page, '/');
    await fillCredentials(page);
    await page.getByRole('button', { name: 'Logg inn' }).click();
    await expect(page.locator('#mission')).toBeVisible();
    await page.evaluate(async () => { await navigator.serviceWorker.ready });
    await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
    await context.setOffline(true);
    await expect(page.locator('#offline')).toBeVisible();
    await page.reload();
    await expect(page.locator('#gate')).toContainText('Mine økter · frakoblet');
    await expect(page.locator('#gate li')).toHaveCount(1);
    await expect(page.locator('#gate li')).toContainText('Min gåtur');
    await expect(page.locator('#gate')).not.toContainText('Skjult notat');
    await expect(page.locator('#gate')).not.toContainText('Andres gåtur');
    docs[0].data.name = 'Sofie';
    await context.setOffline(false);
    await expect(page.locator('#board')).toContainText('Sofie');
  });
});

test('chat replies, reactions, unread divider, muted workouts and dinner gallery', async ({ page }) => {
  const key = 'chat/other/2027-01/one';
  const docs = [
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    { path: 'players/other', data: { name: 'Liv', color: 'bla' } },
    { path: 'workouts/other/items/run', data: { title: 'Tur', day: '2027-01-04', sport: 'tur', sec: 1200 } },
    { path: key, data: { text: 'Bli med?', t: Date.UTC(2027, 0, 4, 16) } },
    { path: 'meals/other/items/taco', data: { day: '2027-01-05', photo: 'other_photo.jpg', title: 'Taco' } },
    { path: 'meals/other/items/soup', data: { day: '2027-01-02', photo: 'other_soup.jpg', title: 'Suppe' } },
  ];
  await page.route('**/storage/v1/object/sign/**', route => route.fulfill({ json: { signedURL: '/image' } }));
  await page.route('**/rest/v1/docs*', route => {
    if (route.request().method() === 'GET') return route.fulfill({ json: docs });
    const row = route.request().postDataJSON();
    docs.push(row);
    return route.fulfill({ status: 201 });
  });
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=chat]').click();
  await expect(page.locator('.new-msg')).toHaveCount(1);
  await expect(page.locator('#ml .ev')).toHaveCount(1);
  await page.getByRole('button', { name: 'Skjul økter' }).click();
  await expect(page.locator('#ml .ev')).toHaveCount(0);
  await page.getByText('Bli med?', { exact: true }).click();
  await page.locator('#ml [data-icon="🔥"]').click();
  await expect.poll(() => docs.at(-1).data['emoji:' + key]).toBe('🔥');
  await page.locator('#ml [data-act=reply]').click();
  await page.locator('#c-text').fill('Ja!');
  await page.locator('#say .go').click();
  await expect(page.locator('#ml q')).toContainText('Liv · Bli med?');
  await expect.poll(() => docs.at(-1).data.reply).toBe(key);
  await page.locator('#c-text').blur();
  await page.locator('nav [data-tab=middag]').click();
  await expect(page.locator('#dfeed article')).toHaveCount(2);
  await page.locator('#gallery .strip button').click();
  await expect(page.locator('#dfeed article')).toHaveCount(1);
  await expect(page.locator('#dfeed')).toContainText('Taco');
  await page.locator('#gallery [aria-label="Forrige uke"]').click();
  await expect(page.locator('#dfeed')).toContainText('Suppe');
  await page.locator('#dfeed [data-icon="😋"]').click();
  await expect.poll(() => docs.at(-1).data['emoji:soup']).toBe('😋');
  await page.locator('nav [data-tab=chat]').click();
  await expect(page.locator('.new-msg')).toHaveCount(0);
  await expect(page.locator('#ml .ev')).toHaveCount(0);
});

test('workout filters combine sport and period, then reset from no matches', async ({ page }) => {
  const docs = [
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    { path: 'workouts/' + user.id + '/items/a', data: { sport: 'lop', day: '2027-01-05', title: 'Runde', src: 'garmin', sec: 1800 } },
    { path: 'workouts/' + user.id + '/items/b', data: { sport: 'tur', day: '2026-12-27', title: 'Søndagstur', sec: 600 } },
  ];
  await page.route('**/rest/v1/docs*', route => route.fulfill({ json: docs }));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=okter]').click();
  await expect(page.locator('#feed .source')).toHaveText('Garmin');
  await expect(page.locator('#feed .counted')).toHaveText('+1 poeng');
  await page.locator('#log-sport').selectOption('tur');
  await expect(page.locator('#feed h3')).toHaveText(['Søndagstur']);
  await page.locator('#log-range').selectOption('7');
  await page.getByRole('button', { name: 'Vis alle økter' }).click();
  await expect(page.locator('#feed article')).toHaveCount(2);
});

test('Garmin refresh, personal trends and private records without Realtime', async ({ page }) => {
  const docs = [
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    { path: 'data/users/' + user.id + '/one', data: { m: 'push', v: 37, day: '2026-12-23' } },
    { path: 'measures/' + user.id + '/items/two', data: { m: 'push', v: 20, day: '2027-01-04' } },
  ];
  await page.route('**/rest/v1/docs*', route => route.fulfill({ json: docs }));
  await page.route('**/rest/v1/rpc/health_status', route => route.fulfill({
    json: { on: true, share: false, garmin: true, garmin_at: '2027-01-05T13:59:00Z' },
  }));
  await page.route('**/functions/v1/health', route => {
    expect(route.request().postDataJSON()).toEqual({ op: 'sync' });
    docs.push({ path: 'health/' + user.id + '/items/2027-01-05', data: { day: '2027-01-05', steps: 600, goal: 900, sleep: 18000 } });
    return route.fulfill({ json: { ok: true, ran: true } });
  });
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=kropp]').click();
  await expect(page.locator('#h-today')).toContainText('Synkroniser klokka');
  await page.locator('#h-today [data-act=hsync]').click();
  await expect(page.locator('#h-today')).toContainText('300 igjen til 900');
  await page.locator('#health-tabs [data-id=trends]').click();
  await expect(page.locator('#trend-bars')).toContainText('5 t 0 min');
  await expect(page.locator('#trend-bars .barchart i').first()).toBeVisible();
  await page.locator('#health-tabs [data-id=records]').click();
  await expect(page.locator('#mets [data-id=push]')).toContainText('Privat · 37');
  await page.locator('#mets [data-id=push]').click();
  await page.locator('#m-period').selectOption('7');
  await expect(page.locator('#mine li')).toHaveCount(1);
  await expect(page.locator('#mine')).not.toContainText('37');
});

test('chat photo is converted to JPEG and removed with its message', async ({ page }) => {
  let upload, removed;
  await page.route('**/storage/v1/object/**', route => {
    const request = route.request();
    if (request.method() === 'DELETE') {
      removed = request.postDataJSON().prefixes;
      return route.fulfill({ json: [] });
    }
    if (request.url().includes('/sign/')) return route.fulfill({ json: { signedURL: '/image' } });
    upload = request.url().split('/').at(-1);
    return route.fulfill({ json: { Key: upload } });
  });
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=chat]').click();
  await page.locator('#c-pic').setInputFiles('icon-192.png');
  await expect(page.locator('#attached img')).toBeVisible();
  const jpeg = await page.locator('#attached img').evaluate(async img => {
    const blob = await (await fetch(img.src)).blob();
    return [blob.type, ...new Uint8Array(await blob.slice(0, 3).arrayBuffer())];
  });
  expect(jpeg).toEqual(['image/jpeg', 0xff, 0xd8, 0xff]);
  await page.locator('#say .go').click();
  await expect(page.locator('#ml .m-photo')).toBeVisible();
  await expect(page.locator('#ml .m-photo')).toHaveAttribute('data-blob', upload);
  await page.locator('#ml .bub').click();
  await page.locator('#ml [data-act=delc]').click();
  await expect(page.locator('#ml .m-photo')).toHaveCount(0);
  await expect.poll(() => removed).toEqual([upload]);
});

test('home shows placement, milestones, health shortcuts and shareable recaps', async ({page}) => {
  const docs = [
    {path:'players/'+user.id,data:{name:'Ada',color:'rod'}},
    {path:'players/p',data:{name:'Liv',color:'bla'}},
    {path:'workouts/p/items/t',data:{day:'2027-01-05',time:'09:00',sport:'tur',sec:1800}},
    {path:'health/'+user.id+'/items/t',data:{day:'2027-01-05',sleep:25200,steps:600,goal:900}},
  ];
  await page.route('**/rest/v1/docs*',route=>route.fulfill({json:docs}));
  await page.route('**/rest/v1/rpc/health_status',route=>route.fulfill({json:{on:true,garmin:true,garmin_at:'2027-01-05T13:59:00Z'}}));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button',{name:'Logg inn'}).click();
  await expect(page.locator('#welcome')).toContainText('Ada');
  await expect(page.locator('#mission')).toContainText('Plass 2 av 2');
  await expect(page.locator('#next')).toContainText('10 poeng til skyene');
  await expect(page.locator('#gap')).toContainText('1 poeng bak Liv');
  await expect(page.locator('#daily')).toContainText('300 til målet');
  await expect(page.locator('#daily')).toContainText('Garmin · Oppdatert');
  await page.locator('#badges').click();
  await expect(page.locator('#achievements .badge')).toHaveCount(5);
  for(const name of ['Måneden','Sesongen','Uka']){
    await page.locator('#periods').getByText(name).click();
    await expect(page.locator('#postcard')).toHaveAccessibleName(new RegExp(name+'.*0 økter'));
  }
  if(test.info().project.name==='desktop'){
    const image = page.waitForEvent('download');
    await page.locator('#rewards [data-act=card]').click();
    expect((await image).suggestedFilename()).toBe('GymPack.png');
  }
  await page.locator('#rewards [data-act=close]').click();
  await page.locator('#daily [data-id=sleep]').click();
  await expect(page.locator('#hcard .hday strong')).toHaveText('7 t 0 min');
});

test('profile photos belong to the player, rollback failed uploads and clean up after replacement', async ({ page }) => {
  let profile = { name: 'Ada', color: 'rod' };
  let deny = false;
  const removed = [], uploaded = [];
  const other = 'other_profile_11111111-1111-4111-8111-111111111111.jpg';
  await page.route('**/rest/v1/docs*', route => {
    const request = route.request();
    if (request.method() === 'GET') return route.fulfill({ json: [
      { path: 'players/' + user.id, data: profile },
      { path: 'players/mika', data: { name: 'Mika', color: 'bla', profilePhoto: other } },
    ] });
    if (deny) return route.fulfill({ status: 403, json: { message: 'Avvist' } });
    profile = request.postDataJSON().data;
    return route.fulfill({ status: 201 });
  });
  await page.route('**/storage/v1/object/**', route => {
    const request = route.request();
    if (request.method() === 'DELETE') {
      removed.push(...request.postDataJSON().prefixes);
      return route.fulfill({ json: [] });
    }
    if (request.url().includes('/sign/')) return route.fulfill({ json: { signedURL: '/avatar.jpg' } });
    const key = request.url().split('/').at(-1);
    expect(key.startsWith(user.id + '_profile_')).toBeTruthy();
    uploaded.push(key);
    return route.fulfill({ json: { Key: key } });
  });
  await page.route('**/storage/v1/avatar.jpg', route => route.fulfill({ path: 'icon-192.png' }));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('#cog').click();
  const choose = async () => {
    await page.locator('#s-profile').click();
    await page.locator('#s-file').setInputFiles('icon-512.png');
    await expect(page.locator('#s-preview img.loaded')).toBeVisible();
    await expect.poll(() => page.locator('#s-preview img').evaluate(i => i.naturalWidth)).toBe(360);
    await page.locator('#sf .go').click();
  };
  await choose();
  await expect(page.locator('#s-editor')).toBeHidden();
  await expect(page.locator('#board img.portrait')).toHaveCount(1);
  await expect(page.locator('#s-avatar img.loaded')).toBeVisible();
  expect(profile.profilePhoto).toBe(uploaded[0]);
  await choose();
  await expect.poll(() => removed).toEqual([uploaded[0]]);
  expect(profile.profilePhoto).toBe(uploaded[1]);
  deny = true;
  await choose();
  await expect(page.locator('#s-msg')).not.toBeEmpty();
  await expect.poll(() => removed).toEqual([uploaded[0], uploaded[2]]);
  await expect(page.locator('#cog img')).toHaveAttribute('data-blob', uploaded[1]);
  deny = false;
  await page.locator('#s-clear').click();
  await page.locator('#sf .go').click();
  await expect.poll(() => removed).toEqual([uploaded[0], uploaded[2], uploaded[1]]);
  await expect(page.locator('#cog img')).toHaveCount(0);
});

test('private Garmin metrics are opt-in, scoped to own workouts and removable', async ({ page }) => {
  const other = '22222222-2222-4222-8222-222222222222';
  const run = { sport: 'lop', day: '2027-01-05', src: 'garmin', sec: 1800, time: '11:22' };
  const docs = [
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    { path: 'players/' + other, data: { name: 'Bo', color: 'bla' } },
    { path: 'workouts/' + user.id + '/items/g13', data: { ...run, title: 'Min tur', elev: 81 } },
    { path: 'workouts/' + other + '/items/g13', data: { ...run, title: 'Annen tur', elev: 100 } },
    { path: 'data/users/' + user.id + '/garmin-g13', data: { avgHR: 151, kcal: 318, zone3: 127 } },
    { path: 'data/users/' + user.id + '/garmin-2027-01-05', data: { day: run.day, restHR: 51, hrv: 68 } },
  ];
  let insights = false;
  await page.route('**/rest/v1/docs*', route => route.fulfill({ json: docs }));
  await page.route('**/rest/v1/rpc/health_status', route => route.fulfill({
    json: { on: true, share: true, auto: true, garmin: true, insights, garmin_at: '2027-01-05T13:59:00Z' },
  }));
  await page.route('**/rest/v1/rpc/health_insights', route => {
    insights = route.request().postDataJSON().show;
    return route.fulfill({ json: true });
  });
  await page.route('**/functions/v1/health', route => route.fulfill({ json: { ok: true, ran: true } }));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=kropp]').click();
  await page.locator('#health-tabs [data-id=trends]').click();
  await expect(page.locator('#g-trends')).toBeHidden();
  await page.getByRole('button', { name: 'Helseinnstillinger' }).click();
  await page.locator('#h-insights').check();
  await expect(page.locator('#h-insights')).toBeEnabled();
  await page.locator('#hd [data-act=close]').click();
  await expect(page.locator('#trend-bars')).toContainText('81 m');
  await expect(page.locator('#g-bars')).toContainText('51 slag/min');
  await page.locator('#g-metric').selectOption('hrv');
  await expect(page.locator('#g-bars')).toContainText('68 ms');
  await page.locator('#g-metric').selectOption('stress');
  await expect(page.locator('#g-bars')).toContainText('Ingen tall');
  await page.locator('nav [data-tab=okter]').click();
  const own = page.locator('#feed article').filter({ hasText: 'Min tur' });
  await own.getByText('Garmin-tall · bare deg').click();
  await expect(own).toContainText('151 slag/min');
  await expect(own).toContainText('318 kcal');
  await expect(own).toContainText('2 min 7 s');
  await expect(page.locator('#feed article').filter({ hasText: 'Annen tur' })).not.toContainText('151 slag/min');
  await page.locator('nav [data-tab=kropp]').click();
  await page.getByRole('button', { name: 'Helseinnstillinger' }).click();
  page.once('dialog', dialog => dialog.accept());
  await page.locator('#h-insights').uncheck();
  await expect(page.locator('#h-insights')).toBeEnabled();
  await page.locator('#hd [data-act=close]').click();
  await expect(page.locator('#g-trends')).toBeHidden();
});

test('kalenderen samler økter, planer og svar uten å endre poengene', async ({ page }) => {
  const friend = '22222222-2222-4222-8222-222222222222';
  const day = '2027-01-05';
  const plan = { day, time: '12:00', title: 'Felles løping', sport: 'lop', invited: [user.id] };
  const run = { day, time: '12:00', title: 'Min løpetur', sport: 'lop', sec: 2400, km: 6 };
  const docs = [
    { path: 'config/season', data: { start: '2027-01-01', end: '2027-06-30', need: 2 } },
    { path: 'players/' + user.id, data: { name: 'Ada', color: 'rod' } },
    { path: 'players/' + friend, data: { name: 'Bea', color: 'bla' } },
    { path: 'plans/' + friend + '/items/group', data: plan },
    { path: 'meals/' + friend + '/items/dinner', data: { day, title: 'Kveldsmat', photo: 'meal.png' } },
    { path: 'workouts/' + user.id + '/items/baseline', data: { ...run, day: '2027-01-04', km: 5 } },
    { path: 'workouts/' + user.id + '/items/run', data: run },
  ];
  await page.route('**/rest/v1/docs*', route => {
    if (route.request().method() === 'GET') return route.fulfill({ json: docs });
    const row = route.request().postDataJSON();
    docs.push(row);
    return route.fulfill({ status: 201 });
  });
  await page.route('**/storage/v1/object/sign/photos/meal.png', route =>
    route.fulfill({ json: { signedURL: '/icon-180.png' } }));
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.locator('nav [data-tab=okter]').click();
  await page.locator('[data-act=calendar]').click();
  const calendar = page.locator('.training-calendar');
  await expect(calendar.locator('.cal-heat i')).toHaveCount(182);
  await expect(calendar.locator('.cal-grid button')).toHaveCount(31);
  await expect(calendar).toContainText('Ny rekord · lengste distanse');
  await calendar.locator('[data-action=next]').click();
  await expect(calendar.locator('.cal-grid button')).toHaveCount(28);
  await calendar.locator('[data-action=today]').click();
  await calendar.locator('[data-action=yes]').click();
  await calendar.locator('[data-link]').selectOption('run');
  await expect(calendar).toContainText('Ada · Gjennomført');
  expect(docs.at(-1)).toMatchObject({
    path: 'plans/' + user.id + '/items/r-' + friend + '-group',
    data: { status: 'yes', workout: 'run', plan: 'plans/' + friend + '/items/group' },
  });
  await calendar.locator('[data-action=create]').click();
  await calendar.getByLabel('Navn på økta').fill('Kveldstur');
  await calendar.getByLabel('Bea').check();
  await calendar.getByRole('button', { name: 'Lagre plan' }).click();
  await expect(calendar).toContainText('Kveldstur');
  await expect(calendar).toContainText('Bea · Invitert');
  await calendar.getByRole('button', { name: 'Lukk' }).click();
  await page.locator('[data-act=feed3]').click();
  await expect(calendar).toContainText('Ukas mest aktive');
  await expect(calendar).toContainText('Ny rekord · lengste distanse');
  await expect(calendar.getByText('Ukebonus opptjent')).toHaveCount(1);
  await expect(calendar).toContainText('Kveldsmat');
  await expect(page.locator('#score')).toHaveText('3');
});

test('påmelding, avmelding, varsler og sesongvisning på forsiden', async ({page})=>{
  await openApp(page,'/');
  await fillCredentials(page);
  await page.getByRole('button',{name:'Logg inn'}).click();
  await page.locator('[data-act=club]').click();
  const dialog=page.locator('dialog.club');
  await dialog.locator('summary').click();
  await dialog.locator('#club-kind').selectOption('team');
  await dialog.getByText('Opprett konkurranse').click();
  await dialog.getByText('Bli med på lag B').click();
  await expect(dialog.getByText('Lag B · Ada')).toBeVisible();
  await dialog.getByText('Meld meg av').click();
  await expect(dialog.getByText('Ingen påmeldte ennå.')).toBeVisible();
  await dialog.getByText('Ferdig').click();
  await expect(page.locator('#score')).toHaveText('0');
  await page.locator('[data-act=alerts]').click();
  const toggle=dialog.getByLabel('Søndagsrapport');
  await expect(toggle).not.toBeChecked();
  await toggle.check();
  await dialog.getByText('Ferdig').click();
  await page.locator('[data-act=alerts]').click();
  await expect(toggle).toBeChecked();
  await dialog.getByText('Ferdig').click();
  await page.locator('#board [data-act=rival]').first().click();
  const profile=page.locator('#rivals');
  await expect(profile.locator('#rv-title')).toHaveText('Profil');
  await profile.locator('[data-rv=race]').click();
  await expect(profile.locator('[data-rv=play]')).toBeVisible();
  await profile.locator('[data-rv=wrapped]').click();
  await expect(profile.locator('.rv-story')).toBeVisible();
  await profile.locator('[data-rv=close]').click();
  await expect(page.locator('nav [data-tab]')).toHaveCount(5);
});

test('historikk, sammenligning og invitasjonsvarsel bruker riktig sesong',async ({page},info)=>{
  const run={sport:'lop',time:'10:00',sec:1800,km:7,day:'2026-12-07'};
  const docs=[
    {path:'config/season',data:{start:'2027-01-01',end:'2027-06-30'}},
    {path:'seasons/2026-11-01',data:{start:'2026-11-01',end:'2026-12-27',need:1}},
    {path:'players/'+user.id,data:{name:'Ada',color:'rod',fri:['2026-12-14']}},
    {path:'players/bo',data:{name:'Bo',color:'bla'}},
    {path:'workouts/bo/items/test',data:run},
    {path:'plans/bo/items/invite',data:{day:'2027-01-06',time:'16:00',title:'Tur',sport:'tur',invited:[user.id]}},
  ];
  await page.route('**/rest/v1/docs*', route=>route.fulfill({json:docs}));
  await openApp(page,'/');
  await fillCredentials(page);
  await page.getByRole('button',{name:'Logg inn'}).click();
  const capture=async(name)=>{
    const dialog=page.locator('dialog[open]');
    await dialog.evaluate(d=>Promise.all(d.getAnimations().map(a=>a.finished)));
    expect(await dialog.evaluate(d=>d.scrollWidth<=d.clientWidth+1)).toBe(true);
    if(info.project.name==='iphone')await page.screenshot({path:info.outputPath(name+'.png')});
  };
  await expect(page.locator('#score')).toHaveText('0');
  await page.locator('[data-act=club]').click();
  await expect(page.locator('dialog.club')).toContainText('3 poeng');
  await expect(page.locator('dialog.club')).toContainText('2 poeng');
  await capture('historikk');
  await page.getByText('Se sesongen',{exact:true}).click();
  await expect(page.locator('.rv-story')).toContainText('2026');
  await capture('sesong');
  await page.locator('[data-rv=close]').click();
  await page.locator('#board [data-id=bo]').click();
  await expect(page.locator('#rv-choose')).toBeVisible();
  await capture('profil');
  await page.locator('[data-rv=close]').click();
  await page.locator('[data-act=alerts]').click();
  await page.getByLabel('Invitasjoner til fellesøkter').check();
  await capture('varsler');
  await page.locator('dialog.club').getByText('Ferdig').click();
  await expect(page.locator('#smart-notices')).toContainText('16:00');
});

test('oppstart viser raketten før innloggingen er lastet',async ({page})=>{
  let release;
  const paused=new Promise(resolve=>{release=resolve});
  await page.route('**/backend.js',async route=>{
    await paused;
    await route.fallback();
  });
  try {
    await page.goto('/',{waitUntil:'commit'});
    await expect(page.locator('#launch')).toBeVisible();
    await expect(page.locator('#app')).toHaveAttribute('inert','');
    await expect(page.locator('#launch-status')).toHaveAccessibleName('Åpner GymPack');
    await page.locator('#launch img').evaluate(img=>img.decode());
    await expect(page.locator('#launch strong')).toHaveText('GymPack');
    await expect(page.locator('#launch .pulse i').first()).toHaveCSS('animation-name','opening');
  } finally {release()}
  await expect(page.locator('#launch')).toHaveCount(0);
  await expect(page.locator('#gate')).toBeVisible();
  await expect(page.locator('#app')).toHaveAttribute('inert','');
});

test('oppstart ved treg innlasting gir et nytt forsøk og venter på innholdet',async ({page},info)=>{
  await openApp(page,'/');
  await fillCredentials(page);
  await page.getByRole('button',{name:'Logg inn'}).click();
  await expect(page.locator('#score')).toHaveText('0');
  let release;
  const paused=new Promise(resolve=>{release=resolve});
  await page.route('**/rest/v1/docs*',async route=>{
    await paused;
    await route.fallback();
  });
  try {
    await page.clock.install({time:new Date('2027-01-05T14:00:00Z')});
    await page.reload();
    await expect(page.locator('#launch')).toBeVisible();
    await expect(page.locator('#app')).toHaveAttribute('inert','');
    await page.locator('#launch img').evaluate(img=>img.decode());
    await page.screenshot({path:info.outputPath('oppstart.png')});
    await page.emulateMedia({reducedMotion:'reduce'});
    await expect(page.locator('#launch .pulse i').first()).toHaveCSS('animation-name','none');
    if(info.project.name==='iphone'){
      await page.setViewportSize({width:932,height:430});
      await page.screenshot({path:info.outputPath('liggende.png')});
      await expect(page.locator('#launch strong')).toBeInViewport({ratio:1});
      await page.setViewportSize({width:430,height:932});
    }
    await page.clock.fastForward(4100);
    await expect(page.locator('#launch-status')).toHaveText('Åpner GymPack …');
    await page.clock.fastForward(8000);
    await expect(page.locator('#launch-retry')).toBeInViewport({ratio:1});
    await page.screenshot({path:info.outputPath('treg.png')});
  } finally {release()}
  await expect(page.locator('#gate')).toHaveCount(0);
  await expect(page.locator('#app')).not.toHaveAttribute('inert','');
  await expect(page.locator('#score')).toHaveText('0');
});

test('oppstart kan prøves på nytt når et skript ikke lastes', async ({ page }, info) => {
  await page.clock.install({ time: new Date('2027-01-05T14:00:00Z') });
  await page.route('**/backend.js', route => route.abort());
  if (info.project.name === 'iphone') await page.setViewportSize({ width: 932, height: 430 });
  await page.goto('/');
  await page.clock.fastForward(12500);
  const retry = page.getByRole('button', { name: 'Prøv igjen' });
  await expect(retry).toBeInViewport({ ratio: 1 });
  await page.unroute('**/backend.js');
  await retry.click();
  if (info.project.name === 'iphone') {
    await page.getByRole('button', { name: 'Fortsett i nettleseren' }).click();
  }
  await expect(page.getByLabel('E-post', { exact: true })).toBeVisible();
  await expect(page.locator('#launch')).toHaveCount(0);
  await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute('content', '#00796b');
});
