import { pathToFileURL } from 'node:url';

const sources = {
  footballData: ['https://api.football-data.org', 'X-Auth-Token', 'FOOTBALL_DATA_TOKEN'],
  pitch: ['https://api.pitchapi.dev', 'X-API-KEY', 'PITCHAPI_API_KEY'],
  apiFootball: ['https://v3.football.api-sports.io', 'x-apisports-key', 'APISPORTS_KEY']
};
const codes = 'PL,PD,BL1,SA,FL1,CL';
const DAY = 86_400_000;
const UTC = (ms) => new Date(ms).toISOString().slice(0, 10);

export function beijingDay(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) throw Error('Expected a Beijing date in YYYY-MM-DD');
  const noon = Date.parse(value + 'T00:00:00Z');
  if (!Number.isFinite(noon) || UTC(noon) !== value) throw Error('Invalid calendar date');
  const start = noon - 8 * 3_600_000;
  return { start, end: start + DAY, utcDates: [UTC(start), UTC(start + DAY - 1)] };
}

function getRows(json, provider) {
  if (provider === 'footballData') return json?.matches;
  if (provider === 'apiFootball') return json?.response;
  return json?.data?.matches;
}

function rowOf(row, provider) {
  if (provider === 'footballData')
    return { id: row.id, league: row.competition?.code, kickoff: row.utcDate,
      home: row.homeTeam?.name, away: row.awayTeam?.name, status: row.status,
      score: [row.score?.fullTime?.home, row.score?.fullTime?.away], sourceUpdatedAt: row.lastUpdated };
  if (provider === 'apiFootball')
    return { id: row.fixture?.id, league: row.league?.name, kickoff: row.fixture?.date,
      home: row.teams?.home?.name, away: row.teams?.away?.name, status: row.fixture?.status?.short,
      score: [row.goals?.home, row.goals?.away] };
  return { id: row.id, league: row.league?.name, kickoff: row.time_utc,
    home: row.home_team?.name, away: row.away_team?.name, status: row.status, score: [row.score_home, row.score_away] };
}

function hasErrors(value) {
  if (Array.isArray(value)) return value.length > 0;
  if (value && typeof value === 'object') return Object.keys(value).length > 0;
  return Boolean(value);
}

export async function probe(day, { env = process.env, request = fetch, pitchID, apiFixtureID, baseMatchID } = {}) {
  const window = beijingDay(day);
  if (pitchID && !/^m_[a-z\d]+$/i.test(pitchID)) throw Error('Invalid PitchAPI match ID');
  for (const id of [apiFixtureID, baseMatchID])
    if (id && !/^[1-9]\d{0,13}$/.test(id)) throw Error('Invalid numeric match ID');

  const active = Object.keys(sources).filter(p => Boolean(env[sources[p][2]]?.trim()));
  const stopped = new Set();
  async function get(provider, route, query = {}) {
    const [host, header, keyName] = sources[provider];
    const key = env[keyName]?.trim();
    if (!key) return { error: 'not_configured' };
    if (stopped.has(provider)) return { error: 'skipped_after_provider_error' };
    const url = new URL(route, host);
    for (const [k,v] of Object.entries(query)) url.searchParams.set(k, v);
    const start = Date.now();
    try {
      const res = await request(url, { headers: { [header]: key, Accept: 'application/json' },
        redirect: 'error', signal: AbortSignal.timeout(10_000) });
      const info = { http: res.status, observedAt: new Date().toISOString(), latencyMs: Date.now() - start,
        retryAfter: res.headers.get('retry-after'),
        remaining: res.headers.get('x-ratelimit-requests-remaining') };
      if (!res.ok) {
        stopped.add(provider);
        return { ...info, error: 'http_error' };
      }
      const json = await res.json();
      if (hasErrors(json?.errors) || hasErrors(json?.error)) {
        // Provider errors can arrive in 2xx envelopes. Never repeat failed calls or print raw errors.
        stopped.add(provider);
        return { ...info, error: 'provider_error' };
      }
      return { ...info, json };
    } catch {
      stopped.add(provider);
      return { error: 'request_or_parse_failed' };
    }
  }

  const report = { beijingDate: day, missingCredentials: Object.keys(sources).filter(p => !active.includes(p)),
    fixtures: {}, detail: {} };
  const reportDay = (provider, replies) => {
    const result = { requests: [], matches: [] };
    const seen = new Set();
    for (const { json, ...info } of replies) {
      const rows = getRows(json, provider);
      if (json && !Array.isArray(rows)) info.error = 'unexpected_document';
      result.requests.push({ ...info, sourceRows: Array.isArray(rows) ? rows.length : null });
      for (const raw of Array.isArray(rows) ? rows : []) {
        const row = rowOf(raw, provider);
        const t = Date.parse(row.kickoff);
        if (row.id == null || !row.home || !row.away || !(t >= window.start && t < window.end) || seen.has(row.id))
          continue;
        seen.add(row.id);
        result.matches.push(row);
      }
    }
    result.matches.sort((a, b) => Date.parse(a.kickoff) - Date.parse(b.kickoff));
    return result;
  };
  await Promise.all(active.map(async provider => {
    const [from, to] = window.utcDates;
    let results;
    if (provider === 'footballData')
      results = [await get(provider, '/v4/matches', { dateFrom: from,
        dateTo: UTC(window.end + DAY), competitions: codes })];
    else if (provider === 'apiFootball')
      results = [await get(provider, '/fixtures', { date: day, timezone: 'Asia/Shanghai' })];
    else
      results = [await get(provider, '/v1/date/' + from, {status:'all'}), await get(provider, '/v1/date/' + to, {status:'all'})];
    report.fixtures[provider] = reportDay(provider, results);
  }));

  async function describe(provider, route, query, describeData) {
    const {json, ...info} = await get(provider, route, query);
    return json ? { ...info, ...describeData(json) } : info;
  }
  const keys = (o) => o && typeof o === 'object' ? Object.keys(o).slice(0, 30) : [];
  if (pitchID && active.includes('pitch')) {
    report.detail.pitch = {};
    for (const resource of ['live','lineups','events','shots']) {
      report.detail.pitch[resource] = await describe('pitch', '/v1/matches/' + pitchID + '/' + resource, {}, j => {
        const data = j.data;
        const shots = Array.isArray(data?.periods) ? data.periods.flatMap(period =>
          Array.isArray(period?.shots) ? period.shots : []) : null;
        return {
          fields: keys(data), shotCount: shots?.length ?? null,
          perShotXG: shots?.filter(x => Number.isFinite(x?.expected_goals)).length ?? null,
          confirmedHome: typeof data?.home?.confirmed === 'boolean' ? data.home.confirmed : null,
          confirmedAway: typeof data?.away?.confirmed === 'boolean' ? data.away.confirmed : null,
          eventCount: Array.isArray(data?.events) ? data.events.length : null,
          namedFreshness: data?.freshness?.stale === true ? 'stale' : data?.freshness?.stale === false ? 'not_stale' : null,
          snapshotAgeSeconds: Number.isFinite(data?.freshness?.age_seconds) ? data.freshness.age_seconds : null,
        };
      });
    }
  }
  if (apiFixtureID && active.includes('apiFootball')) {
    report.detail.apiFootball = await describe('apiFootball', '/fixtures', { id: apiFixtureID }, j => {
      const row = j.response?.[0];
      if (!row) return { error: 'no_matching_fixture' };
      const counts = Object.fromEntries(['events','lineups','statistics','players'].map(k => [
        k, Array.isArray(row[k]) ? row[k].length : null
      ]));
      return { fixture: rowOf(row,'apiFootball'), ...counts };
    });
  }
  if (baseMatchID && active.includes('footballData')) {
    report.detail.footballData = await describe('footballData', '/v4/matches/' + baseMatchID, {}, j => ({
      fixture: rowOf(j,'footballData'), goals: Array.isArray(j.goals) ? j.goals.length : null,
      lineups: [j.homeTeam, j.awayTeam].map(t => Array.isArray(t?.lineup) ? t.lineup.length : null)
    }));
  }
  return report;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [day, pitchID, apiFixtureID, baseMatchID] = process.argv.slice(2).map(a => a === '-' ? undefined : a);
  try {
    const result = await probe(day ?? '', {pitchID, apiFixtureID, baseMatchID});
    console.log(JSON.stringify(result, null, 2));
    if (Object.keys(result.fixtures).length === 0) process.exitCode = 2;
  } catch (e) {
    console.error(e.message);
    process.exitCode = 2;
  }
}
