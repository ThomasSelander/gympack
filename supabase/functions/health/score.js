// Beregnet søvnscore for klokker som måler søvnfaser, men ikke gir score selv (som Forerunner 55).
// Garmins formel er ikke offentlig. Vektene er tilpasset netter der Garmin ga både score og søvnfaser,
// og traff i snitt innen 6 poeng på netter som var holdt utenfor.
export const EST_FROM = '2027-01-01';

/** @param {{sleep?: unknown, rem?: unknown, awake?: unknown}} night Sekunder */
export function estimate({ sleep, rem, awake }) {
  if (typeof sleep !== 'number' || typeof rem !== 'number' || typeof awake !== 'number' || sleep < 3 * 3600) return null;
  const length = Math.min((sleep / 3600 - 4) / 4, 1);
  const dream = Math.min(rem / sleep / 0.21, 1);
  const wake = Math.min(awake / 5400, 1);
  return Math.round(Math.max(20, Math.min(98, 50 + 20 * length + 20 * dream - 19 * wake)));
}

/** Fyller inn score bare når klokka ikke har gitt noen i perioden. @param {Record<string, unknown>[]} rows */
export function fillScores(rows) {
  if (rows.some((r) => r.score)) return rows;
  for (const r of rows) {
    const score = String(r.day) >= EST_FROM ? estimate(r) : null;
    if (score) Object.assign(r, { score, est: true });
  }
  return rows;
}
