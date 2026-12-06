import test from 'node:test';
import assert from 'node:assert/strict';
import worker, { ChinaCache, normalize, catalogRows, fixtureTTL, yearsFor } from './worker.mjs';

const end2026 = Date.parse('2026-12-31T16:01:00Z') / 1000;
const request = (path, init) => new Request('https://quietfootball.example' + path, init);

test('only validated and bounded China endpoints are routed', () => {
  assert.deepEqual(normalize(request('/v1/china/fixtures?from=2026-12-28&to=2027-01-04'), end2026),
                   { kind: 'fixtures', from: '2026-12-28', to: '2027-01-04' });
  assert.equal(normalize(request('/v1/china/fixtures?from=2027-02-30&to=2027-02-30'), end2026).error, 400);
  assert.equal(normalize(request('/v1/china/fixtures?from=2026-12-01&to=2027-01-04'), end2026).error, 400);
  assert.equal(normalize(request('/v1/china/detail?id=23&id=24'), end2026).error, 404);
  assert.equal(normalize(request('/v1/china/detail?id=2&league=39'), end2026).error, 404);
  assert.equal(normalize(request('/v1/china/detail?id=2', { method: 'POST' }), end2026).error, 405);
  assert.equal(normalize(request('/v1/china/standings?league=39'), end2026).error, 404);
  assert.deepEqual(yearsFor('2026-12-28', '2027-01-04'), [2026, 2027]);
});

const leagues = [
  { country: { name: 'England' }, league: { id: 39, name: 'FA Cup', type: 'Cup' }, seasons: [] },
  { country: { name: 'China' }, league: { id: 900, name: 'Super League', type: 'League' },
    seasons: [{ year: 2026, coverage: { standings: true } }] },
  { country: { name: 'China' }, league: { id: 901, name: 'FA Cup', type: 'Cup' },
    seasons: [{ year: 2026, coverage: { standings: false } }] },
];

test('catalog resolves exact country/name/type without accepting the English cup', () => {
  const result = catalogRows(leagues);
  assert.equal(result['fa-cup'].id, 901);
  assert.equal(result.csl.id, 900);
  assert.throws(() => catalogRows(leagues.slice(0, 2)));
  assert.throws(() => catalogRows([...leagues, { ...leagues[2], league: { ...leagues[2].league, id: 902 } }]));
});

test('live game snapshots use the short cache while off days do not', () => {
  const stamp = Date.parse('2026-12-05T17:00:00Z') / 1000;
  assert.equal(fixtureTTL([{ fixture: { status: { short: '2H' } } }], '2026-12-06', '2026-12-06', stamp), 45);
  assert.equal(fixtureTTL([], '2026-12-06', '2026-12-06', stamp), 300);
  assert.equal(fixtureTTL([], '2026-12-07', '2026-12-07', stamp), 3600);
});

test('origin is shared, quota constrained, and fixture detail allowlisted', async () => {
  const kv = new Map();
  let tail = Promise.resolve();
  const storage = {
    async get(k) { return kv.get(k); },
    async put(k, v) { kv.set(k, v); },
    transaction(fn) {
      const task = tail.then(() => fn(this));
      tail = task.catch(() => {});
      return task;
    },
  };
  const cache = new ChinaCache({ storage }, { API_FOOTBALL_KEY: 'server-test-only', API_FOOTBALL_DAILY_BUDGET: '4' });
  const original = globalThis.fetch;
  const hits = [];
  const current = new Date(Date.now() + 8 * 3600 * 1000).toISOString().slice(0, 10);
  const currentYear = Number(current.slice(0, 4));
  const sourceLeagues = leagues.map(l => ({ ...l, seasons: l.seasons.map(s => ({ ...s, year: currentYear })) }));
  const timestamp = (Date.parse(current + 'T11:30:00+08:00') / 1000);
  const fixture = (id, league) => ({ fixture: { id, timestamp, status: { short: 'FT', elapsed: 90 } },
    league: { id: league, season: currentYear }, teams: {}, goals: {}, events: [{ type: 'Goal' }] });
  globalThis.fetch = async (url, init) => {
    assert.equal(url.hostname, 'v3.football.api-sports.io');
    assert.equal(init.headers['x-apisports-key'], 'server-test-only');
    hits.push(url);
    const q = url.searchParams;
    if (url.pathname === '/leagues') return Response.json({ errors: [], response: sourceLeagues });
    if (url.pathname === '/fixtures' && q.get('league') === '900') {
      return Response.json({ errors: [], response: [fixture(11, 900), fixture(33, 39)] });
    }
    if (url.pathname === '/fixtures' && q.get('league') === '901') {
      return Response.json({ errors: [], response: [fixture(12, 901)] });
    }
    if (url.pathname === '/fixtures' && q.get('id') === '12') {
      return Response.json({ errors: [], response: [fixture(12, 901)] });
    }
    throw new Error('unexpected upstream URL');
  };
  try {
    assert.equal((await cache.fetch(request('/v1/china/detail?id=33'))).status, 404);
    const path = '/v1/china/fixtures?from=' + current + '&to=' + current;
    const first = await cache.fetch(request(path));
    assert.equal(first.status, 200);
    const body = await first.json();
    assert.deepEqual(body.response.map(row => row.competition).sort(), ['csl', 'fa-cup']);
    assert.equal(body.response[0].events, undefined);
    assert.equal(hits.length, 3);
    await cache.fetch(request(path));
    assert.equal(hits.length, 3);
    assert.equal((await cache.fetch(request('/v1/china/detail?id=33'))).status, 404);
    const detail = await (await cache.fetch(request('/v1/china/detail?id=12'))).json();
    assert.equal(detail.response[0].competition, 'fa-cup');
    assert.equal(detail.response[0].events[0].type, 'Goal');
    assert.equal(hits.length, 4);
    assert.equal((await cache.fetch(request('/v1/china/standings'))).status, 429);
    assert.equal(hits.length, 4);
  } finally {
    globalThis.fetch = original;
  }
});

test('public entrypoint rejects invalid requests before allocating a Durable Object', async () => {
  assert.equal((await worker.fetch(request('/v1/china/detail?id=0'), {})).status, 404);
});
