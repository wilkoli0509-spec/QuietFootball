import {join, get, leagues, playerID} from './sync.mjs'
import {existsSync,readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {setTimeout as pause} from 'node:timers/promises'
// Explicitly reviewed kick-off differences for the seasonal card ledger only.
// Neither the original score feed nor the match detail join uses these substitutions.
const reviewed=new Map([
 ['PD|2026-08-19T19:00:00Z|Club Atlético de Madrid|Málaga CF|2-0','2026-08-19T19:05:00Z'],
 ['SA|2026-10-25T17:00:00Z|US Lecce|Juventus FC|0-2','2026-10-25T17:05:00Z'],
 ['FL1|2026-08-28T18:45:00Z|Lille OSC|Paris Saint-Germain FC|2-2','2026-08-28T19:00:00Z']
])
const dates=new Map()
const root='out/season'
mkdirSync(root,{recursive:true})
mkdirSync('out/performance',{recursive:true})
const fields=['minutes_played','goals','assists','accurate_passes','total_shots','saves','chances_created','tackles_won','touches','recoveries','rating','expected_goals']
function cards(d,m){
  if(d?.match_id!==m.id||d.home_team?.id!==m.home_team.id||d.away_team?.id!==m.away_team.id)return
  const rows=d.periods?.find(x=>x.period==='All')?.groups.flatMap(x=>x.items)||[]
  const values=[]
  for(const side of ['home','away'])for(const title of ['Yellow cards','Red cards']){
    const set=new Set(rows.filter(x=>x.title===title).map(x=>x[side]))
    if(set.size!==1||!/^\d{1,2}$/.test([...set][0]))return
    values.push(Number([...set][0]))
  }
  return values
}
async function performance(m,f) {
  const path='out/performance/'+f.id+'.json'
  if(!existsSync('cache/v1/'+f.id+'.json')||existsSync(path))return
  const players=await get('matches/'+m.id+'/players')
  if(!Array.isArray(players))return
  const result={}
  for(const p of players){
    const id=playerID(p.player?.id)
    if(!id||![m.home_team.id,m.away_team.id].includes(p.team_id))continue
    const values={}
    for(const g of p.stats||[])for(const s of Object.values(g.stats||{})){
      const n=s.stat?.value
      if(fields.includes(s.key)&&Number.isFinite(n)&&n>=0&&n<10000)values[s.key]=n
    }
    if(Object.keys(values).length)result[id]=values
  }
  if(Object.keys(result).length)writeFileSync(path,JSON.stringify({matchID:f.id,kickoff:Date.parse(m.time_utc)/1000,players:result}))
  if(f.id===560708)console.log('REPORT sample',JSON.stringify(Object.values(result)[0]))
}
for(const [i,code] of Object.keys(leagues).entries()){
 const data=await get('competitions/'+code+'/matches?status=FINISHED',true)
 if(!data?.matches?.length)continue
 const season=data.matches[0].season.startDate.slice(0,4)
 const path=root+'/'+(i+1)+'.json'
 const prior=existsSync(path)?JSON.parse(readFileSync(path)):{}
 const games={}
 const rows={}
 const missing=new Set()
 for(const f of data.matches){
  if(f.competition.code!==code||f.status!=='FINISHED'||!f.season.startDate.startsWith(season))continue
  const home=f.homeTeam.id,away=f.awayTeam.id
  const fingerprint=[home,away,f.utcDate,f.score.fullTime.home,f.score.fullTime.away].join('|')
  let game=prior.games?.[f.id]
  if(!game||game.fingerprint!==fingerprint){
    const date=f.utcDate.slice(0,10)
    if(!dates.has(date))dates.set(date,(await get('date/'+date+'?status=all'))?.matches||[])
    const key=[code,f.utcDate,f.homeTeam.name,f.awayTeam.name,f.score.fullTime.home+'-'+f.score.fullTime.away].join('|')
    const kickoff=reviewed.get(key)
    const m=join(f,dates.get(date))??(kickoff?join({...f,utcDate:kickoff},dates.get(date)):null)
    if(!m){
      const peers=dates.get(date).filter(x=>x.league.id===leagues[code]||x.league.name===leagues[code])
      console.log('REPORT missing',code,f.utcDate,f.homeTeam.name,f.awayTeam.name,f.score.fullTime,JSON.stringify(peers.map(x=>[x.home_team.name,x.away_team.name,x.time_utc,x.score_home,x.score_away])))
      missing.add(f.homeTeam.shortName+'-'+f.awayTeam.shortName);continue
    }
    const counts=cards(await get('matches/'+m.id+'/stats'),m)
    if(!counts){console.log("REPORT no stats",f.id);continue}
    game={fingerprint,counts,pitch:m.id}
    await performance(m,f)
    await pause(175)
  }
  if(game.pitch&&!existsSync('out/performance/'+f.id+'.json')&&existsSync('cache/v1/'+f.id+'.json')){
    const detail=await get('matches/'+game.pitch)
    if(detail && join(f,[detail]))await performance(detail,f)
  }
  games[f.id]=game
  for(const [j,id] of [home,away].entries()){
    const row=rows[id]??={played:0,yellow:0,red:0}
    row.played++
    row.yellow+=game.counts[j*2];row.red+=game.counts[j*2+1]
  }
 }
 console.log('REPORT',code,season,data.matches.length,Object.keys(games).length,JSON.stringify([...missing].slice(0,5)))
 if(Object.keys(games).length)writeFileSync(path,JSON.stringify({league:i+1,season:Number(season),rows,games}))
 await pause(6500)
}
