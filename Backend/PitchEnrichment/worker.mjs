// Internal, allowlisted supplement. Existing score and fixture feeds remain authoritative.
const HOST = "https://api.pitchapi.dev";
const ID = /^[1-9][0-9]{0,12}$/;
const PITCH_ID = /^m_[A-Za-z0-9]{6}$/;
const TEAM_ID = /^t_[A-Za-z0-9]{6}$/;
const LEAGUE_ID = /^l_[A-Za-z0-9]{6}$/;
const softTTL = 6 * 3600_000;
const missingTTL = 30 * 60_000;
const pauseAfterFailure = 60_000;
const ceilingPerMinute = 24;

const response = (status, data) => new Response(data ? JSON.stringify(data) : null, {
  status, headers: { "Content-Type": "application/json", "Cache-Control": "private, no-store" },
});

export function reviewedMapping(env, id) {
  if (!ID.test(id) || env.PITCH_ENABLED !== "true" || !env.PITCHAPI_API_KEY) return null;
  let book;
  try { book = JSON.parse(env.PITCH_REVIEWED_MATCHES ?? "{}"); } catch { return null; }
  const m = Object.hasOwn(book ?? {}, id) ? book[id] : null;
  if (!m || !PITCH_ID.test(m.match) || !TEAM_ID.test(m.home) || !TEAM_ID.test(m.away) ||
      m.home === m.away || !LEAGUE_ID.test(m.league) || typeof m.kickoff !== "string" ||
      !Number.isFinite(Date.parse(m.kickoff))) return null;
  return m;
}

export function verify(match, m) {
  return match?.id === m.match && match.home_team?.id === m.home && match.away_team?.id === m.away &&
    match.league?.id === m.league && Date.parse(match.time_utc) === Date.parse(m.kickoff) &&
    match.status === "finished" && Number.isSafeInteger(match.score_home) && match.score_home >= 0 &&
    Number.isSafeInteger(match.score_away) && match.score_away >= 0;
}

export function project(payload, m, matchID) {
  if (payload?.match_id !== m.match || !Array.isArray(payload.periods) ||
      payload.periods.some(p => !Array.isArray(p.shots))) return null;
  const all = payload.periods.flatMap(p => p.shots);
  if (all.length === 0 || all.length > 250) return null;
  const selected = [];
  const ids = new Set();
  for (const s of all) {
    if (!s || typeof s !== "object") return null;
    const side = s.team_id === m.home ? "home" : s.team_id === m.away ? "away" : null;
    if (!side || typeof s.id !== "string" || ids.has(s.id) ||
        !Number.isFinite(s.x) || s.x < 0 || s.x > 105 || !Number.isFinite(s.y) || s.y < 0 || s.y > 68 ||
        !Number.isFinite(s.expected_goals) || s.expected_goals < 0 || s.expected_goals > 1) return null;
    ids.add(s.id);
    selected.push({ side, x: s.x, y: s.y, xg: s.expected_goals, goal: s.event_type === "Goal" && s.is_own_goal !== true,
      ownGoal: s.is_own_goal === true });
  }
  // No aggregate is derived when any attempt is malformed or ambiguous.
  const total = side => selected.filter(s => s.side === side && !s.ownGoal).reduce((n, s) => n + s.xg, 0);
  return { matchID: Number(matchID), kickoffEpoch: Date.parse(m.kickoff) / 1000,
    homeXG: total("home"), awayXG: total("away"), shots: selected };
}

async function fetchEnvelope(path, env, request) {
  const raw = await request(HOST + path, {
    headers: { "X-API-KEY": env.PITCHAPI_API_KEY, Accept: "application/json" },
    redirect: "error", signal: AbortSignal.timeout(3000),
  });
  if (raw.status === 404) return null;
  if (!raw.ok) throw new Error("upstream unavailable");
  const payload = await raw.json();
  if (payload.error || !Object.hasOwn(payload, "data")) throw new Error("invalid envelope");
  return payload.data;
}

export async function enrich(env, id, m, request = fetch) {
  const original = await fetchEnvelope("/v1/matches/" + m.match, env, request);
  if (!verify(original, m)) return null;
  const payload = await fetchEnvelope("/v1/matches/" + m.match + "/shots", env, request);
  const result = project(payload, m, id);
  // A mismatch can indicate an incomplete or differently defined feed (e.g. shootout).
  const goals = result?.shots.filter(s => s.goal || s.ownGoal).length;
  if (!result || goals !== original.score_home + original.score_away) return null;
  return { ...result, homeScore: original.score_home, awayScore: original.score_away };
}

function route(request) {
  const url = new URL(request.url);
  return !url.search ? url.pathname.match(/^\/v1\/match-shots\/([1-9][0-9]{0,12})$/)?.[1] : null;
}

export class PitchCache {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.pending = new Map();
  }
  async fetch(request) {
    const id = route(request);
    const m = id && reviewedMapping(this.env, id);
    if (request.method !== "GET" || !m) return response(404);
    const cacheKey = "shot:" + id;
    const fingerprint = JSON.stringify([m.match, m.home, m.away, m.league, m.kickoff]);
    if (!this.pending.has(cacheKey)) {
      const work = this.read(cacheKey, fingerprint, id, m).finally(() => this.pending.delete(cacheKey));
      this.pending.set(cacheKey, work);
    }
    const result = await this.pending.get(cacheKey);
    return result.failed ? response(503) : result.payload ? response(200, result.payload) : response(404);
  }
  async read(key, fingerprint, id, m) {
    const now = Date.now();
    const storage = this.state.storage;
    const cache = await storage.get(key);
    if (cache?.fingerprint === fingerprint && cache.expires > now) return cache;
    const available = await storage.transaction(async txn => {
      if ((await txn.get("paused") ?? 0) > now) return false;
      const recent = ((await txn.get("budget")) ?? []).filter(t => t > now - 60_000);
      if (recent.length + 2 > ceilingPerMinute) return false;
      await txn.put("budget", [...recent, now, now]);
      return true;
    });
    if (!available) return { failed: true };
    try {
      const payload = await enrich(this.env, id, m);
      const result = { payload, fingerprint, expires: now + (payload ? softTTL : missingTTL) };
      await storage.put(key, result);
      return result;
    } catch {
      await storage.put("paused", Date.now() + pauseAfterFailure);
      return { failed: true };
    }
  }
}

export default {
  fetch(request, env) {
    const id = route(request);
    if (request.method !== "GET" || !id || !reviewedMapping(env,id) || !env.PITCH_CACHE) return response(404);
    return env.PITCH_CACHE.get(env.PITCH_CACHE.idFromName("only")).fetch(request);
  },
};
