import { expect, test } from '@playwright/test';

// Start inclusive, end exclusive, in Philippine time.
const windows = [
  ['new-year', '2026-12-31', '2027-01-07'],
  ['lunar-new-year', '2027-02-06', '2027-02-08'],
  ['lunar-new-year', '2030-02-03', '2030-02-05'],
  ['valentines', '2027-02-14', '2027-02-15'],
  ['holi', '2027-03-21', '2027-03-23'],
  ['holi', '2029-02-28', '2029-03-02'],
  ['holy-week', '2027-03-21', '2027-03-29'],
  ['holy-week', '2038-04-18', '2038-04-26'],
  ['ramadan', '2026-02-19', '2026-03-20'],
  ['ramadan', '2027-02-08', '2027-03-09'],
  ['eid-al-fitr', '2026-03-20', '2026-03-23'],
  ['eid-al-fitr', '2027-03-09', '2027-03-12'],
  ['eid-al-adha', '2027-05-16', '2027-05-20'],
  ['mid-autumn', '2027-09-15', '2027-09-16'],
  ['diwali', '2027-10-27', '2027-11-01'],
  ['halloween-undas', '2027-10-31', '2027-11-03'],
  ['thanksgiving', '2027-10-11', '2027-10-12'],
  ['thanksgiving', '2027-11-25', '2027-11-26'],
  ['hanukkah', '2027-12-24', '2028-01-01'],
  ['hanukkah', '2029-12-01', '2029-12-09'],
  ['christmas', '2027-12-01', '2027-12-31'],
];

test.use({ timezoneId: 'America/Los_Angeles' });
test.beforeEach(async ({ page }) => {
  // Exercise the first-party decorations independently of the page's font CDNs.
  await page.route(/^https:\/\//, (route) => route.abort());
});

test('every holiday starts and ends on its Manila calendar boundary', async ({ page }) => {
  await page.goto('/home.html');
  const failures = await page.evaluate(async (fixtures) => {
    const { holidaysAt } = await import(new URL('seasonal/calendar.js', location.href).href);
    const errors: string[] = [];
    for (const [id, first, after] of fixtures) {
      const time = id === 'hanukkah' ? 'T18:00:00+08:00' : 'T00:00:00+08:00';
      const start = Date.parse(first + time);
      const end = Date.parse(after + time);
      const check = (stamp: number, expected: boolean) => {
        if (holidaysAt(new Date(stamp)).includes(id) !== expected) {
          errors.push(id + ' ' + new Date(stamp).toISOString());
        }
      };
      check(start - 1, false);
      for (let stamp = start; stamp < end; stamp += 86_400_000) check(stamp, true);
      check(end - 1, true);
      check(end, false);
    }
    return errors;
  }, windows);
  expect(failures).toEqual([]);
});

test('an open page changes seasons and returns to the ordinary hero', async ({ page }) => {
  await page.clock.install({ time: new Date('2026-12-30T23:59:55+08:00') });
  await page.goto('/home.html');
  const hero = page.locator('.hero-section');
  await expect(hero).toHaveAttribute('data-holidays', 'christmas');
  await page.clock.fastForward(10_000);
  await expect(hero).toHaveAttribute('data-holidays', 'new-year');
  await page.clock.fastForward(7 * 86_400_000);
  await expect(hero).not.toHaveAttribute('data-holidays');
  await expect(hero.locator('.season-scene, .season-caption')).toHaveCount(0);
});

test('all fourteen previews load their own artwork through the landing page', async ({ page }) => {
  for (const id of new Set(windows.map(([key]) => key))) {
    await page.goto('/home.html?holiday=' + id);
    const hero = page.locator('.hero-section');
    await expect(hero).toHaveAttribute('data-holidays', id);
    const image = hero.locator('.season-illustrations img');
    await expect(image).toHaveCount(1);
    await expect(image).toHaveAttribute('src', new RegExp('/art/' + id + '\\.webp$'));
    expect(await image.evaluate(async (element) => {
      const img = element as HTMLImageElement;
      await img.decode();
      return img.naturalWidth;
    })).toBeGreaterThan(0);
  }
});

test('overlapping holidays share the mobile hero and respect reduced motion', async ({ page }) => {
  await page.setViewportSize({ width: 360, height: 640 });
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.clock.setFixedTime(new Date('2024-03-24T12:00:00+08:00'));
  await page.goto('/home.html?holiday=unknown');
  const hero = page.locator('.hero-section');
  await expect(hero.locator('.season-caption')).toHaveText('Holi · Holy Week & Easter · Ramadan');
  const art = hero.locator('.season-illustrations img');
  await expect(art).toHaveCount(3);
  const clearOfButton = await art.evaluateAll(async (images) => {
    await Promise.all(images.map((image) => (image as HTMLImageElement).decode()));
    const button = document.querySelector('.hero-container .button-cta')!.getBoundingClientRect();
    return images.every((image) => {
      const box = image.getBoundingClientRect();
      return box.right <= button.left || box.left >= button.right ||
        box.bottom <= button.top || box.top >= button.bottom;
    });
  });
  expect(clearOfButton).toBe(true);
  await expect(hero.locator('.season-scene')).toHaveCSS('pointer-events', 'none');
  expect(await hero.locator('.season-scene').evaluate((scene) => scene.getAnimations({ subtree: true }).length)).toBe(0);
  await hero.getByRole('button', { name: 'Download now' }).click({ trial: true });
  await page.locator('.support-fab').click();
  await expect(page.getByText('Need assistance?')).toBeVisible();
});
