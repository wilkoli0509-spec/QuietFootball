const APISPORTS = 'https://v3.football.api-sports.io/';
const SPEC = { csl: { name: 'Super League', type: 'League' }, 'fa-cup': { name: 'FA Cup', type: 'Cup' } };
const DAY = 86_400;
const LIVE = new Set(['1H', 'HT', '2H', 'ET', 'BT', 'P', 'LIVE']);
const FINAL = new Set(['FT', 'AET', 'PEN', 'AWD', 'WO', 'CANC', 'ABD']);
const now = () => Math.floor(Date.now() / 1000);
const beijingDay = stamp => new Date((stamp + 8 * 3600) * 1000).toISOString().slice(0, 10);
const json = (body, status = 200, extra = {}) => Response.json(body, {
  status, headers: { 'Cache-Control': 'no-store', ...extra },
});

function parseDay(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value ?? '')) return undefined;
  const d = new Date(value + 'T00:00:00Z');
  if (isNaN(d.valueOf()) || d.toISOString().slice(0, 10) !== value) return undefined;
  return d.valueOf() / 1000;
}

function normalize(request, stamp = now()) {
  if (request.method !== 'GET') return { error: 405 };
  const url = new URL(request.url), q = url.searchParams;
  const exact = (...keys) => [...q.keys()].length === keys.length && keys.every(k => q.has(k));
  if (url.pathname === '/v1/china/standings' && exact()) return { kind: 'standings' };
  if (url.pathname === '/v1/china/detail' && exact('id') && /^[1-9]\d{0,7}$/.test(q.get('id'))) {
    return { kind: 'detail', id: Number(q.get('id')) };
  }
  if (url.pathname === '/v1/china/fixtures' && exact('from', 'to')) {
    const from = q.get('from'), to = q.get('to');
    const a = parseDay(from), b = parseDay(to), today = parseDay(beijingDay(stamp));
    if (a !== undefined && b !== undefined && a <= b && b - a <= 15 * DAY &&
        a >= today - 110 * DAY && b <= today + 110 * DAY) return { kind: 'fixtures', from, to };
    return { error: 400 };
  }
  return { error: 404 };
}

function catalogRows(payload) {
  const allowed = Object.entries(SPEC).map(([key, spec]) => {
    const matches = payload.filter(row => row.country?.name === 'China' && row.league?.name === spec.name &&
      row.league?.type === spec.type && Number.isSafeInteger(row.league?.id) && row.league.id > 0);
    if (matches.length !== 1) throw new RelayError(502);
    const { league, seasons = [] } = matches[0];
    return [key, { id: league.id, seasons: seasons.filter(s => Number.isInteger(s.year))
      .map(s => ({ year: s.year, standings: s.coverage?.standings })) }];
  });
  return Object.fromEntries(allowed);
}

function yearsFor(from, to) {
  const a = Number(from.slice(0, 4)), b = Number(to.slice(0, 4));
  return a === b ? [a] : [a, b];
}

class RelayError extends Error {
  constructor(code, retry = 0) { super('Feed unavailable'); this.code = code; this.retry = retry; }
}

export default {
  async fetch(request, env) {
    const route = normalize(request);
    if (route.error) return json({ error: 'Unsupported request' }, route.error);
    return env.CHINA_CACHE.get(env.CHINA_CACHE.idFromName('quietfootball-china-feed-v1')).fetch(request);
  },
};

export class ChinaCache {
  constructor(ctx, env) {
    this.storage = ctx.storage;
    this.env = env;
    this.inflight = new Map();
  }

  async fetch(request) {
    const route = normalize(request);
    if (route.error) return json({ error: 'Unsupported request' }, route.error);
    try {
      const result = await this.resolve(route);
      return json(result);
    } catch (error) {
      const status = error instanceof RelayError ? error.code : 502;
      const response = error.retry ? { 'Retry-After': String(error.retry) } : {};
      return json({ error: status === 404 ? 'Unknown China fixture' : 'China feed temporarily unavailable' }, status, response);
    }
  }

  async reserve() {
    const stamp = now(), utcDay = Math.floor(stamp / DAY);
    const budget = Number(this.env.API_FOOTBALL_DAILY_BUDGET || 90);
    const minute = Number(this.env.API_FOOTBALL_MINUTE_BUDGET || 8);
    const dailyLimit = Number.isSafeInteger(budget) && budget > 0 ? Math.min(budget, 7500) : 90;
    const minuteLimit = Number.isSafeInteger(minute) && minute > 0 ? Math.min(minute, 60) : 8;
    await this.storage.transaction(async tx => {
      const previous = await tx.get('budget'), day = previous?.utcDay === utcDay ? previous.used : 0;
      const recent = (previous?.recent ?? []).filter(t => stamp - t < 60);
      if (day >= dailyLimit) throw new RelayError(429, DAY - stamp % DAY);
      if (recent.length >= minuteLimit) throw new RelayError(429, Math.max(1, 60 - (stamp - recent[0])));
      await tx.put('budget', { utcDay, used: day + 1, recent: [...recent, stamp] });
    });
  }

  async upstream(path, query) {
    const key = this.env.API_FOOTBALL_KEY?.trim();
    if (!key) throw new RelayError(503);
    await this.reserve();
    const url = new URL(path, APISPORTS);
    url.search = new URLSearchParams(query).toString();
    const reply = await fetch(url, {
      redirect: 'error', signal: AbortSignal.timeout(8000),
      headers: { 'x-apisports-key': key, Accept: 'application/json' },
    });
    if (reply.status === 429) throw new RelayError(429, 60);
    if (!reply.ok) throw new RelayError(502);
    const payload = await reply.json();
    if (!Array.isArray(payload.response) || (payload.errors && Object.keys(payload.errors).length)) {
      const errorKeys = Object.keys(payload.errors ?? {}).join(' ').toLowerCase();
      throw new RelayError(/limit|quota|request/.test(errorKeys) ? 429 : 502,
                           /limit|quota|request/.test(errorKeys) ? 60 : 0);
    }
    return payload.response;
  }

  // Persistent single-instance upstream cache/budget shared by all app clients.
  async cached(key, ttl, loader, maxStale = 7 * DAY) {
    const old = await this.storage.get(key);
    if (old && now() - old.fetchedAt < ttl(old.response)) return old;
    if (this.inflight.has(key)) return this.inflight.get(key);
    const task = (async () => {
      try {
        const data = { fetchedAt: now(), response: await loader() };
        // SQLite Durable Objects cap a single value at 2 MB. The narrow date range
        // and public response projection keep this below the cap.
        await this.storage.put(key, data);
        return data;
      } catch (err) {
        if (old && now() - old.fetchedAt <= maxStale) return old;
        throw err;
      }
    })();
    this.inflight.set(key, task);
    try { return await task; } finally { this.inflight.delete(key); }
  }

  async catalog() {
    return (await this.cached('catalog:v1', () => DAY, async () =>
      catalogRows(await this.upstream('leagues', { country: 'China' })))).response;
  }

  async resolve(route) {
    if (route.kind === 'detail') {
      const key = 'match:' + route.id;
      const allowed = await this.storage.get(key);
      if (!allowed) throw new RelayError(404);
      return this.cached('detail:v1:' + route.id, response =>
        FINAL.has(response[0]?.fixture?.status?.short) ? 21600 : 45, async () => {
        const rows = await this.upstream('fixtures', { id: route.id, timezone: 'Asia/Shanghai' });
        // Only serve IDs first discovered from an allowlisted Chinese competition.
        const row = rows.find(r => r.fixture?.id === route.id && r.league?.id === allowed.id);
        if (!row) throw new RelayError(404);
        return [projectFixture(row, allowed.comp, true)];
      });
    }
    const catalog = await this.catalog();
    if (route.kind === 'standings') {
      const latest = Number(beijingDay(now()).slice(0, 4));
      const season = catalog.csl.seasons.filter(s => s.year <= latest && s.standings !== false)
        .sort((a, b) => b.year - a.year)[0]?.year;
      if (!season) return { fetchedAt: now(), response: [] };
      return this.cached('standings:v1:' + season, () => 3600, async () => {
        const rows = await this.upstream('standings', { league: catalog.csl.id, season });
        return rows.filter(row => row.league?.id === catalog.csl.id && row.league?.season === season);
      });
    }
    const tasks = [];
    for (const [comp, spec] of Object.entries(catalog)) {
      for (const season of yearsFor(route.from, route.to)) {
        if (!spec.seasons.some(s => s.year === season)) continue;
        const yrA = season + '-01-01', yrB = season + '-12-31';
        const from = route.from > yrA ? route.from : yrA, to = route.to < yrB ? route.to : yrB;
        const cacheKey = ['fixtures:v1', comp, season, from, to].join(':');
        tasks.push(this.cached(cacheKey, rows => fixtureTTL(rows, from, to), async () => {
          const rows = await this.upstream('fixtures', { league: spec.id, season, from, to, timezone: 'Asia/Shanghai' });
          const valid = rows.filter(row => row.league?.id === spec.id && row.league?.season === season &&
            Number.isSafeInteger(row.fixture?.id) && row.fixture.id > 0 && row.fixture.id < 100_000_000 &&
            Number.isFinite(row.fixture?.timestamp) &&
            beijingDay(row.fixture.timestamp) >= from && beijingDay(row.fixture.timestamp) <= to);
          for (const row of valid) {
            await this.storage.put('match:' + row.fixture.id, { id: spec.id, comp });
          }
          return valid.map(row => projectFixture(row, comp, false));
        }));
      }
    }
    const all = await Promise.all(tasks);
    return { fetchedAt: Math.min(now(), ...all.map(a => a.fetchedAt)), response: all.flatMap(a => a.response) };
  }
}

function fixtureTTL(rows, from, to, stamp = now()) {
  if (rows.some(r => LIVE.has(r.fixture?.status?.short))) return 45;
  if (rows.some(r => !FINAL.has(r.fixture?.status?.short) && Math.abs((r.fixture?.timestamp ?? 0) - stamp) <= 3 * 3600)) return 60;
  const day = beijingDay(stamp);
  if (day >= from && day <= to) return 300;
  return 3600;
}

function projectFixture(row, competition, includeDetail) {
  const { fixture, teams, goals, score } = row;
  return { competition, fixture, teams, goals, score, ...(includeDetail ? {
    events: row.events, lineups: row.lineups, statistics: row.statistics,
  } : {}) };
}

export { normalize, catalogRows, fixtureTTL, yearsFor };
