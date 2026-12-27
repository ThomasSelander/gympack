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

  await page.getByRole('navigation').getByRole('button', { name: 'Legg til økt' }).click();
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
});
