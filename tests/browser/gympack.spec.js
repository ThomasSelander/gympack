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

test('body readings default to private and sharing applies to one reading only', async ({ page }) => {
  await openApp(page, '/');
  await fillCredentials(page);
  await page.getByRole('button', { name: 'Logg inn' }).click();
  await page.getByRole('navigation').getByRole('button', { name: 'Kropp' }).click();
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
  await expect(page.locator('#toast')).toContainText('25:30');
  expect(writes).toHaveLength(1);
  await page.locator('#m-val').fill('24:30');
  await share.check();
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
  await page.getByRole('navigation').getByRole('button', { name: 'Kropp' }).click();
  await expect(page.locator('.hday strong')).toHaveText('0');
  await page.getByRole('button', { name: 'Søvn', exact: true }).click();
  await expect(page.locator('.hday strong')).toHaveText('7 t 30 min');
  await expect(page.locator('.gd button[aria-pressed=true] i')).toHaveAttribute('style', /height:100%/);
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
