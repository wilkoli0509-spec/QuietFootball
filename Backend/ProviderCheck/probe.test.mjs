import { test } from 'node:test';
import assert from 'node:assert/strict';
import { beijingDay, probe } from './probe.mjs';

test('Beijing window straddles UTC and excludes next local midnight', () => {
  const d = beijingDay('2026-12-09');
  assert.deepEqual(d.utcDates, ['2026-12-08', '2026-12-09']);
  assert.equal(new Date(d.start).toISOString(), '2026-12-08T16:00:00.000Z');
  assert.equal(new Date(d.end).toISOString(), '2026-12-09T16:00:00.000Z');
  assert.throws(() => beijingDay('2026-02-31'), /Invalid/);
});

test('filters and dedupes PitchAPI day rows; keys are never printed or passed in the URL', async () => {
  const seen = [];
  const normal = { id:'m_Demo', time_utc:'2026-12-08T20:00:00Z', home_team:{name:'A'},
    away_team:{name:'B'}, status:'started', score_home:0, score_away:0 };
  const next = { ...normal, id:'m_Next', time_utc:'2026-12-09T16:00:00Z' };
  const request = async (url, options) => {
    seen.push(url.toString());
    assert.equal(options.headers['X-API-KEY'], 'synthetic-secret');
    assert.equal(options.redirect,'error');
    return Response.json({data:{matches:[normal,next]}});
  };
  const r = await probe('2026-12-09', { env:{PITCHAPI_API_KEY:'synthetic-secret'}, request });
  assert.equal(seen.length, 2);
  assert.ok(seen.every(x => x.startsWith('https://api.pitchapi.dev/v1/date/')));
  assert.deepEqual(r.fixtures.pitch.matches.map(m=>m.id), ['m_Demo']);
  assert.equal(JSON.stringify(r).includes('synthetic-secret'), false);
});

test('rate limits and 2xx provider errors are classified and prevent further calls', async () => {
  const seen = [];
  const request = async url => {
    seen.push(url.hostname);
    if (url.hostname === 'api.pitchapi.dev')
      return new Response('', {status:429, headers:{'Retry-After':'30'}});
    return Response.json({errors:{plan:'secret forbidden'},response:[]});
  };
  const r = await probe('2026-12-09', {env:{PITCHAPI_API_KEY:'a',APISPORTS_KEY:'b'},request,
    pitchID:'m_Test',apiFixtureID:'12'});
  assert.deepEqual(seen.sort(), ['api.pitchapi.dev','v3.football.api-sports.io']);
  assert.equal(r.fixtures.pitch.requests[0].retryAfter,'30');
  assert.equal(r.detail.pitch.shots.error,'skipped_after_provider_error');
  assert.equal(r.fixtures.apiFootball.requests[0].error,'provider_error');
  assert.equal(JSON.stringify(r).includes('secret forbidden'), false);
});

test('never performs unauthenticated calls or accepts a route in a sample ID', async () => {
  const request = () => assert.fail('No outbound request is expected');
  assert.deepEqual((await probe('2026-12-09',{env:{},request})).fixtures,{});
  await assert.rejects(probe('2026-12-09',{env:{},request,pitchID:'../matches'}),/Invalid/);
});

test('unexpected match schemas are reported, not mistaken for no fixtures', async () => {
  const r = await probe('2026-12-09',{env:{PITCHAPI_API_KEY:'t'},
    request:async () => Response.json({data:{matches:{unexpected:true}}})});
  assert.equal(r.fixtures.pitch.requests[0].error,'unexpected_document');
});
