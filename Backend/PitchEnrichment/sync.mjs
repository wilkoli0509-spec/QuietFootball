import {project} from './worker.mjs'
import {mkdirSync,writeFileSync,existsSync,readFileSync} from 'node:fs'
import {setTimeout as sleep} from 'node:timers/promises'
import assert from 'node:assert/strict'

const leagues={PL:'l_4WFCIZ',PD:'l_0ErfuF',BL1:'l_1Isor4',SA:'l_0ALvwF',FL1:'Ligue 1',CL:'l_0bfbkO'}
const aliases={deportivoacoruna:"deportivolacoruna",psv:"psveindhoven",bremen:'werderbremen',svwerderbremen:'werderbremen',santander:'racingsantander',racingdesantander:'racingsantander',celta:'celtavigo',atleti:'atleticomadrid',atleticodemadrid:'atleticomadrid',deportivo:'deportivolacoruna',deportivodelacoruna:'deportivolacoruna',angerssco:'angers',rcstrasbourgalsace:'strasbourg',staderennais:'rennes',olympiquelyon:'lyon',olympiquelyonnais:'lyon',olympiquedemarseille:'marseille',slbratislava:'slovanbratislava',shaktar:'shakhtardonetsk',slaviaprague:'slaviapraha',athletic:'athleticbilbao',mancity:'manchestercity',manunited:'manchesterunited',psg:'parissaintgermain',barca:'barcelona',bayern:'bayernmunchen',brightonhove:'brightonhovealbion',forest:'nottinghamforest',inter:'internazionale',acmilan:'milan',athleticclub:'athleticbilbao',celtadevigo:'celtavigo',gladbach:'borussiamonchengladbach',mainz:'mainz05',paeaek:'aekathens',hsv:'hamburgersv',freiburg:'scfreiburg',stuttgart:'vfbstuttgart',leverkusen:'bayerleverkusen',frankfurt:'eintrachtfrankfurt',augsburg:'augsburg',hoffenheim:'tsghoffenheim',paderborn:'scpaderborn',spurs:'tottenhamhotspur',tottenham:'tottenhamhotspur',newcastle:'newcastleunited',nottingham:'nottinghamforest'}
function norm(value){
  const n=(value||'').normalize('NFD').toLowerCase().replace(/\b(fc|afc|cf|fk|ac|as|ssc|rc|ud|us|cd|ca|calcio|1907|1899|04)\b/g,'').replace(/[^a-z0-9]/g,'')
  return Object.hasOwn(aliases,n)?aliases[n]:n
}
const same=(a,b)=>!!norm(a?.name)&&[b.name,b.shortName].some(x=>norm(x)===norm(a.name))
function join(f,day){
  const league=leagues[f.competition.code]
  const list=day.filter(m=>m.status==='finished' && /^m_[a-zA-Z0-9]{6}$/.test(m.id) &&
    (m.league.id===league || (league==='Ligue 1' && m.league.name===league)) &&
    Date.parse(m.time_utc)===Date.parse(f.utcDate) && m.score_home===f.score.fullTime.home && m.score_away===f.score.fullTime.away &&
    same(m.home_team,f.homeTeam)&&same(m.away_team,f.awayTeam)&&m.home_team.id!==m.away_team.id)
  return list.length===1?list[0]:null
}
const titles={'Ball possession':'possession','Total shots':'shots','Shots on target':'shotsOnTarget',Corners:'corners','Fouls committed':'fouls',Offsides:'offsides','Yellow cards':'yellowCards',Passes:'passes','Accurate passes':'passAccuracy'}
function statistics(d){
  const rows=new Map()
  for(const g of d?.periods?.find(p=>p.period==='All')?.groups||[])for(const i of g.items){
    if(!Object.hasOwn(titles,i.title))continue
    const kind=titles[i.title],max=['possession','passAccuracy'].includes(kind)?100:3000
    const parse=v=>Number((kind==='passAccuracy'?/\((\d+)%\)$/:/^(\d+)%?$/).exec(v)?.[1])
    const home=parse(i.home),away=parse(i.away)
    if(home<=max&&away<=max&&(kind!=='possession'||home+away===100))rows.set(kind,{kind,home,away})
  }
  return [...rows.values()]
}
const alphabet='0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ'
function playerID(id){
  if(!/^p_[a-zA-Z0-9]{6}$/.test(id))return null
  return -[...id.slice(2)].reduce((n,c)=>n*62+alphabet.indexOf(c),1)
}
const clean=s=>typeof s==='string'&&s.length<=100&&!/[\x00-\x1f<>]/.test(s)?s.trim():undefined
const image=s=>/^https:\/\/cdn\.pitchapi\.dev\/images\/players\/[a-f0-9]{64}\.webp$/.test(s)?s:undefined
function convert(f,m,[l,p,s,e,t]){
  const matches=d=>d?.match_id===m.id&&d.home_team?.id===m.home_team.id&&d.away_team?.id===m.away_team.id
  const photos=new Map(),roster=new Map(),lineups=[],events=[]
  if(Array.isArray(p))for(const a of p)photos.set(a.team_id+a.player.id,image(a.player.image_url))
  const side=new Map([[m.home_team.id,f.homeTeam.id],[m.away_team.id,f.awayTeam.id]])
  function player(x,team){
    const id=playerID(x?.player_id??x?.id),officialName=clean(x?.name)
    if(!id||!officialName)return null
    return roster.get(team+id)??{id,officialName,shirtNumber:/^[1-9]\d{0,2}$/.test(x.shirt_number)?Number(x.shirt_number):undefined,
      photoURL:photos.get(team+(x.player_id??x.id))??image(x.image_url)}
  }
  for(const key of ['home','away']){
    const a=l?.[key],team=m[key+'_team'].id
    if(!matches(l)||!a?.confirmed||a.starters?.length!==11)continue
    const starters=a.starters.map(x=>player(x,team)),substitutes=(a.subs||[]).map(x=>{
      const sub=player(x,team)
      if(sub)sub.position=['goalkeeper','defender','midfielder','forward'][x.position_id]
      return sub
    }).filter(Boolean)
    const all=[...starters,...substitutes]
    if(all.includes(null)||new Set(all.map(x=>x.id)).size!==all.length)continue
    for(const x of all)roster.set(team+x.id,x)
    const formation=clean(a.formation)||''
    const rows=[...new Set(a.starters.map(x=>x.pitch_x))].sort((x,y)=>x-y).map(n=>a.starters.filter(x=>x.pitch_x===n).sort((x,y)=>x.pitch_y-y.pitch_y).map(x=>playerID(x.player_id)))
    if(rows.at(-1)?.length===1&&a.starters[0].pitch_x>0.5)rows.reverse()
    const pitchRows=rows.map(x=>x.length).join('-')==='1-'+formation?rows:undefined
    if(pitchRows)for(const [i,row] of rows.entries()){
      const position=i===0?'goalkeeper':i===1?'defender':i===rows.length-1?'forward':'midfielder'
      for(const id of row)starters.find(x=>x.id===id).position=position
    }
    lineups.push({teamID:side.get(team),formation,starters,substitutes,coach:clean(a.coach?.name),pitchRows})
  }
  const kinds={goal:'goal',redcard:'redCard',yellowcard:'yellowCard',substitution:'substitution',yellowred:'redCard'}
  if(e?.match_id===m.id)for(const x of e.events||[]){
    if(!side.has(x.team_id)||!Object.hasOwn(kinds,x.event_type)||!Number.isInteger(x.minute)||x.minute<0||x.minute>130||x.is_own_goal)continue
    const incomingPlayer=player(x.sub_in_player,x.team_id)
    if(x.event_type==='substitution'&&!incomingPlayer)continue
    events.push({id:events.length+1,minute:x.minute,addedMinute:Number.isInteger(x.minute_added)&&x.minute_added>0?x.minute_added:undefined,
      teamID:side.get(x.team_id),kind:kinds[x.event_type],player:player(x.player,x.team_id),incomingPlayer,assist:player(x.assist,x.team_id)})
  }
  const ids={matchID:f.id,kickoffEpoch:Date.parse(m.time_utc)/1000,homeScore:m.score_home,awayScore:m.score_away}
  events.sort((a,b)=>a.minute-b.minute||(a.addedMinute||0)-(b.addedMinute||0)||a.id-b.id)
  const valid=['home','away'].every(k=>events.filter(x=>x.kind==='goal'&&x.teamID===side.get(m[k+'_team'].id)).length===m['score_'+k])
  const shots=project(t,{match:m.id,kickoff:m.time_utc,home:m.home_team.id,away:m.away_team.id},f.id)
  const shotOK=shots&&['home','away'].every(k=>shots.shots.filter(x=>x.side===k&&x.goal).length===m['score_'+k])&&!shots.shots.some(x=>x.ownGoal)
  const statisticsRows=matches(s)?statistics(s):[]
  const counts=statisticsRows.find(r=>r.kind==='shots')
  const complete=counts&&['home','away'].every(k=>shots?.shots.filter(x=>x.side===k).length===counts[k])
  return {...ids,homeID:f.homeTeam.id,awayID:f.awayTeam.id,leagueID:Object.keys(leagues).indexOf(f.competition.code)+1,
    lineups,events:valid?events:[],statistics:statisticsRows,summary:shotOK&&complete?{...shots,...ids}:undefined}
}

async function get(path,fd=false){
  const url=fd?'https://api.football-data.org/v4/':'https://api.pitchapi.dev/v1/'
  const headers=fd?{'X-Auth-Token':process.env.FD.trim()}:{'X-API-KEY':process.env.PITCH_KEY.trim()}
  for(let i=0;i<2;i++){
    const r=await fetch(url+path,{headers,redirect:'error',signal:AbortSignal.timeout(20000)}).catch(()=>null)
    if(r?.ok){const j=await r.json();return fd?j:j.data}
    if([401,403,429].includes(r?.status))throw Error('Access or quota '+r.status)
    if(r?.status===404)return null
    await sleep(1200)
  }
  return null
}
export {join, get, leagues, playerID}
if (process.argv[1]?.endsWith('/sync.mjs')) {
const dir='output/v1'
mkdirSync(dir,{recursive:true})
const date=n=>new Date(n).toISOString().slice(0,10)
const day=86400000
const end=Date.parse(process.env.END_DAY||date(Date.now()))
const days=Number(process.env.DAYS||3)
const queue=[]
for(let n=0;n<days;n+=7){
  const from=date(end-Math.min(n+6,days-1)*day),to=date(end+(1-n)*day)
  const list=await get('matches?dateFrom='+from+'&dateTo='+to+'&competitions='+Object.keys(leagues).join(','),true)
  if(!list?.matches)throw Error('Primary unavailable')
  for(const f of list.matches)if(f.status==='FINISHED'&&Number.isSafeInteger(f.id)&&leagues[f.competition.code]&&f.utcDate.slice(0,10)<to)queue.push(f)
}
const totals={fixtures:queue.length,joined:0,twoXI:0,rows:0,photos:0,starters:0,stats:0,events:0,shots:0}
const misses=new Set(),byLeague={}
let sample
for(const dt of new Set(queue.map(x=>x.utcDate.slice(0,10)))){
  const list=await get('date/'+dt+'?status=all')
  if(!list?.matches){console.log('REPORT missing date',dt);continue}
  for(const f of queue.filter(x=>x.utcDate.startsWith(dt))){
    const m=join(f,list.matches)
    if(!m){
      const peers=list.matches.filter(x=>Date.parse(x.time_utc)===Date.parse(f.utcDate)&&x.score_home===f.score.fullTime.home&&x.score_away===f.score.fullTime.away)
      misses.add(f.homeTeam.shortName+'-'+f.awayTeam.shortName+'='+peers.slice(0,3).map(x=>x.home_team.name+'-'+x.away_team.name).join('/'));continue
    }
    const file=dir+'/'+f.id+'.json'
    const old=existsSync(file)?JSON.parse(readFileSync(file)):null
    if(old?.kickoffEpoch===Date.parse(m.time_utc)/1000&&old.homeID===f.homeTeam.id&&old.awayID===f.awayTeam.id&&old.lineups.length===2&&old.statistics.length>=8&&old.summary&&old.events.length&&old.homeScore===m.score_home&&old.awayScore===m.score_away)continue
    const parts=await Promise.all(['lineups','players','stats','events','shots'].map(k=>get('matches/'+m.id+'/'+k)))
    const out=convert(f,m,parts)
    assert.equal(join(f,[m,m]),null)
    assert.equal(join(f,[{...m,score_home:m.score_home+1}]),null)
    assert.equal(join(f,[{...m,home_team:m.away_team,away_team:m.home_team}]),null)
    const xi=out.lineups.flatMap(x=>x.starters)
    totals.joined++
    byLeague[f.competition.code]=(byLeague[f.competition.code]||0)+1
    totals.twoXI+=Number(xi.length===22)
    totals.rows+=out.lineups.filter(x=>x.pitchRows).length
    totals.starters+=xi.length
    totals.photos+=xi.filter(x=>x.photoURL).length
    totals.events+=Number(out.events.length>0)
    totals.stats+=Number(out.statistics.length===9)
    totals.shots+=Number(!!out.summary)
    if(!sample&&out.summary&&xi.length===22&&xi[0].photoURL){
      sample=xi[0].photoURL
      const r=await fetch(sample,{redirect:'error',signal:AbortSignal.timeout(10000)}).catch(()=>null)
      console.log('REPORT sample',f.id,m.home_team.name,m.away_team.name,r?.status,r?.headers.get('content-type'),out.lineups.map(x=>x.substitutes.length))
    }
    if(old&&parts.some(x=>!x)&&old.homeScore===m.score_home&&old.awayScore===m.score_away)continue
    if(xi.length||out.statistics.length||out.events.length||out.summary)writeFileSync(file,JSON.stringify(out))
    await sleep(550)
  }
  console.log('REPORT',dt,JSON.stringify(totals),JSON.stringify(byLeague))
}
console.log('REPORT unmatched',JSON.stringify([...misses]).slice(0,900))
if(process.env.MIN_SAMPLE)assert(totals.joined>=Number(process.env.MIN_SAMPLE)&&sample)
}
