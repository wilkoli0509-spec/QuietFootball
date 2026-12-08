import { test } from "node:test";
import assert from "node:assert/strict";
import worker, { PitchCache, reviewedMapping, verify, project, enrich } from "./worker.mjs";

const map = { match:"m_Match1",home:"t_Home01",away:"t_Away01",league:"l_League",
  kickoff:"2026-12-08T20:00:00Z" };
const env = { PITCH_ENABLED:"true", PITCHAPI_API_KEY:"local-fake", PITCH_REVIEWED_MATCHES:JSON.stringify({ 42:map }) };
const detail = { id:map.match, league:{id:map.league}, home_team:{id:map.home}, away_team:{id:map.away},
  time_utc:map.kickoff, status:"finished",score_home:1,score_away:1 };
const shot = { id:"s_Shot01",team_id:map.home,x:96,y:32,expected_goals:.3,event_type:"Goal" };
const shots = { match_id:map.match,periods:[{period:1,shots:[shot,{...shot,id:"s_Shot02",team_id:map.away,
  is_own_goal:true,expected_goals:0}]}] };
const req = (p,options) => new Request("https://staging.example"+p, options);

test("default off, rejects opaque client IDs, arbitrary URL, method and query", async () => {
  assert.equal(reviewedMapping({...env,PITCH_ENABLED:"false"}, "42"),null);
  assert.equal(reviewedMapping(env, "m_Match1"),null);
  assert.equal(reviewedMapping({...env,PITCHAPI_API_KEY:undefined},"42"),null);
  const binding = { idFromName: () => assert.fail("request must not reach storage") };
  for (const path of ["/v1/match-shots/43","/v1/match-shots/42?id=bad","/v1/match-shots/m_Match1"]) {
    assert.equal((await worker.fetch(req(path), {...env,PITCH_CACHE:binding})).status,404);
  }
  assert.equal((await worker.fetch(req("/v1/match-shots/42",{method:"POST"}), {...env,PITCH_CACHE:binding})).status,404);
});
test("exact fixture verification includes venue-independent kickoff, league and sides", () => {
  assert.equal(verify(detail,map),true);
  assert.equal(verify({...detail,status:"started"},map),false);
  assert.equal(verify({...detail,away_team:{id:map.home}},map),false);
  assert.equal(verify({...detail,league:{id:"l_Other1"}},map),false);
  assert.equal(verify({...detail,time_utc:"2026-12-08T21:00:00Z"},map),false);
});
test("documented grouped shots and expected_goals; never sum unknown or duplicate xG", () => {
  const result = project(shots,map,"42");
  assert.equal(result.homeXG,.3);
  assert.equal(result.awayXG,0);
  assert.equal(result.shots[1].ownGoal,true);
  assert.equal(project({...shots,periods:[{shots:[shot,shot]}]},map,"42"),null);
  assert.equal(project({...shots,periods:[{shots:[{...shot,expected_goals:null}]}]},map,"42"),null);
  assert.equal(project({...shots,periods:[{shots:[{...shot,x:106}]}]},map,"42"),null);
  assert.equal(project({...shots,periods:[{shots:[{...shot,team_id:"t_Unknown"}]}]},map,"42"),null);
  assert.equal(project({...shots,periods:[{shots:[]}]},map,"42"),null);
});
test("uses two allowlisted HTTPS requests, does not forward credential or raw feed", async () => {
  const urls = [];
  const result = await enrich(env,"42",map,async (url,options) => {
    urls.push(url);
    assert.equal(options.headers["X-API-KEY"],"local-fake");
    assert.equal(options.redirect,"error");
    return Response.json({data: url.endsWith("/shots") ? shots : detail});
  });
  assert.equal(result.homeScore,1);
  assert.deepEqual(urls,["https://api.pitchapi.dev/v1/matches/m_Match1","https://api.pitchapi.dev/v1/matches/m_Match1/shots"]);
  assert.equal(JSON.stringify(result).includes("local-fake"),false);
  assert.equal(JSON.stringify(result).includes("t_Away01"),false);
});
test("fixture mismatch does not fetch shots; discrepant goal count suppresses output", async () => {
  let calls = 0;
  assert.equal(await enrich(env,"42",map,async () => {
    ++calls; return Response.json({data:{...detail,status:"started"}});
  }),null);
  assert.equal(calls,1);
  assert.equal(await enrich(env,"42",map,async url =>
    Response.json({data:url.endsWith("/shots") ? shots : {...detail,score_home:3}})),null);
});
test("cache uses current reviewed mapping and avoids duplicate upstream read", async () => {
  const data = new Map();
  const storage = { get: async k => data.get(k), put: async (k,v) => data.set(k,v),
    transaction: async cb => cb(storage) };
  const cache = new PitchCache({storage},env);
  const saved = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = async url => {
    ++calls; return Response.json({data:url.endsWith("/shots") ? shots : detail});
  };
  try {
    const [a,b] = await Promise.all([cache.fetch(req("/v1/match-shots/42")),cache.fetch(req("/v1/match-shots/42"))]);
    assert.equal(a.status,200);
    assert.equal(b.status,200);
    assert.equal((await cache.fetch(req("/v1/match-shots/42"))).status,200);
    assert.equal(calls,2);
  } finally { globalThis.fetch = saved; }
});
