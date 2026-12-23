import test from 'node:test'
import assert from 'node:assert/strict'
import {
  createState, loadState, bindPairing, enqueueOperation, enqueueHealth,
  buildRequest, applyReply, effectiveTasks, normalizeSnapshot,
  normalizeHealth, normalizeOrigin, normalizeToken, MAX_OPERATIONS,
  MAX_HEALTH, MAX_BATCH, MAX_TASKS, MAX_COLLECTIONS, MAX_EVENTS
} from '../shared/protocol.js'

const now = '2026-12-24T05:30:01.000Z'
const state = () => bindPairing(createState('watch-test'), 'pair-a', true)
const reply = (acknowledged, snapshot) => ({
  version: 1, cursor: 'next', acknowledged, snapshot, errors: []
})
const snapshot = () => ({
  tasks:[{id:'one',title:'Задача',completed:false}],
  collections:[{id:'p1',title:'Орхидея',kind:'plants',actions:[{id:'water',title:'Полил'}]}],
  events:[{id:'one',title:'Событие',type:'manual',at:now}],
  generatedAt:now
})

test('queued actions survive serialization, keep IDs and only clear on explicit acknowledgment', () => {
  let s = enqueueOperation(state(), 'task.set_completed', {taskId:'one',completed:true}, now)
  s = enqueueOperation(s, 'collection.action', {collectionId:'p1',actionId:'water'}, now)
  s = loadState(JSON.stringify(s), 'ignored')
  const req = buildRequest(s, 'req-one')
  const ack = req.operations[0].id
  assert.notEqual(ack, req.operations[1].id)
  const pending = applyReply(s, req, reply([ack],snapshot()))
  assert.equal(pending.operations.length,1)
  assert.equal(pending.operations[0].id, req.operations[1].id)
  assert.equal(buildRequest(pending,'req-two').operations[0].id, req.operations[1].id)
  assert.equal(pending.cursor,'next')
})

test('new pending entries are never removed by replies acknowledging only sent entries', () => {
  const s = enqueueOperation(state(),'event.add',{title:'Идея'},now)
  const req = buildRequest(s,'req-a')
  const newer = enqueueOperation(s,'event.add',{title:'Наблюдение'},now)
  assert.throws(() => applyReply(newer,req,reply(newer.operations.map(o=>o.id),snapshot())), /ack/i)
  assert.equal(newer.operations.length,2)
  assert.equal(applyReply(newer,req,reply([req.operations[0].id],snapshot())).operations.length,1)
})

test('invalid reply cannot advance cursor or remove queue', () => {
  const s = enqueueOperation(state(),'event.add',{title:'Идея'},now)
  assert.throws(() => applyReply(s,buildRequest(s,'req-a'),{version:9,cursor:'evil'}))
  assert.equal(s.operations.length,1)
  assert.equal(s.cursor,null)
})

test('queue capacity refuses operations instead of silently evicting', () => {
  let s = state()
  for(let i=0;i<MAX_OPERATIONS;i++) s=enqueueOperation(s,'event.add',{title:'Идея'},now)
  assert.throws(() => enqueueOperation(s,'event.add',{title:'Идея'},now), /полна|full/i)
  assert.equal(s.operations.length,MAX_OPERATIONS)
  assert.equal(buildRequest(s,'req-a').operations.length,MAX_BATCH)
})

test('known tasks display pending completion without changing snapshot', () => {
  let s=state()
  s = applyReply(s,buildRequest(s,'r'),reply([],snapshot()))
  s = enqueueOperation(s,'task.set_completed',{taskId:'one',completed:true},now)
  assert.equal(effectiveTasks(s)[0].completed,true)
  assert.equal(effectiveTasks(s)[0].pending,true)
  assert.equal(s.snapshot.tasks[0].completed,false)
})

test('strict snapshot bounds and duplicate IDs remove untrusted/unsupported fields', () => {
  const ss = snapshot()
  ss.tasks = [{id:'dup',title:'Длинная'.repeat(100),completed:false,path:'/secret'}]
    .concat(Array.from({length:MAX_TASKS+4},(_,i)=>({id:i===0?'dup':String(i),title:'x',completed:false})))
  ss.collections=Array.from({length:MAX_COLLECTIONS+5},(_,i)=>({id:String(i),title:'t',kind:'plants',actions:[]}))
  ss.events=Array.from({length:MAX_EVENTS+4},(_,i)=>({id:String(i),title:'t',type:'x',at:now}))
  const result=normalizeSnapshot(ss)
  assert.equal(result.tasks.length,MAX_TASKS)
  assert.equal(result.collections.length,MAX_COLLECTIONS)
  assert.equal(result.events.length,MAX_EVENTS)
  assert.equal(result.tasks[0].path,undefined)
  assert.ok(result.tasks[0].title.length<=120)
  assert.equal(result.tasks.filter(t=>t.id==='dup').length,1)
})

test('wrong pairing never uploads old queue; explicit reset needed', () => {
  const s=enqueueOperation(state(),'event.add',{title:'Идея'},now)
  assert.throws(()=>bindPairing(s,'pair-b',true),/pair|привяз/i)
  assert.equal(s.pairingId,'pair-a')
  assert.equal(s.operations.length,1)
})

test('capture validates real numeric metrics, omits unavailable, normalizes workout timestamps', () => {
  const d=normalizeHealth({date:'2026-12-24',observedAt:now,steps:0,sleepMinutes:0,
    calories:421,heartRate:-1,workouts:[{startTime:1767225600,durationSeconds:1200},{startTime:1767225600000,durationSeconds:1200},{startTime:0,durationSeconds:1}]})
  assert.equal(d.steps,0)
  assert.equal(d.sleepMinutes,undefined)
  assert.equal(d.calories,421)
  assert.equal(d.heartRate,undefined)
  assert.deepEqual(d.workouts,[{startTime:'2026-01-01T00:00:00.000Z',durationSeconds:1200}])
  assert.equal(normalizeHealth({date:'2026-12-24',observedAt:now}).steps,undefined)
  assert.throws(()=>normalizeHealth({date:'2026-02-31',observedAt:now}))
})

test('same-day duplicate sample is not queued again, including after ack; later changed measurements are retained', () => {
  let s=enqueueHealth(state(),{date:'2026-12-24',observedAt:now,steps:320})
  const req=buildRequest(s,'r')
  s=applyReply(s,req,reply([req.health[0].id],snapshot()))
  s=enqueueHealth(s,{date:'2026-12-24',observedAt:'2026-12-24T06:30:00Z',steps:320})
  assert.equal(s.health.length,0)
  s=enqueueHealth(s,{date:'2026-12-24',observedAt:'2026-12-24T07:30:00Z',steps:321})
  assert.equal(s.health.length,1)
  assert.notEqual(s.health[0].id,req.health[0].id)
})

test('health queue never exceeds capacity; import-disabled state cannot queue health', () => {
  let s=state()
  for(let i=0;i<MAX_HEALTH;i++) s=enqueueHealth(s,{date:'2026-12-24',observedAt:now,steps:i})
  assert.throws(()=>enqueueHealth(s,{date:'2026-12-24',observedAt:now,steps:MAX_HEALTH+1}),/полна|full/i)
  const disabled=bindPairing(state(),'pair-a',false)
  assert.throws(()=>enqueueHealth(disabled,{date:'2026-12-24',observedAt:now,steps:1}),/health|здоров/i)
})

test('origin is HTTPS only except explicit loopback development mode', () => {
  assert.equal(normalizeOrigin(' https://bridge.example:8243/ ',false),'https://bridge.example:8243')
  for(const origin of ['http://example.com','https://user:pass@example.com','https://example.com/path','https://example.com?token=x','https://example.com\\evil','https://example.com:99999']) {
    assert.throws(()=>normalizeOrigin(origin,false))
  }
  assert.throws(()=>normalizeOrigin('http://127.0.0.1:8765',false))
  assert.equal(normalizeOrigin('http://127.0.0.1:8765',true),'http://127.0.0.1:8765')
  assert.throws(()=>normalizeOrigin('http://192.168.1.1:8765',true))
  assert.equal(normalizeToken('0123456789abcdef0123456789abcdef'),'0123456789abcdef0123456789abcdef')
  assert.throws(()=>normalizeToken('abc\r\nAuthorization: other'))
})

test('date-only historical events retain no invented time',()=>{
  const data=snapshot()
  data.events.push({id:'day-only',title:'Прочитал книгу',type:'collection',at:'2026-12-22',hasTime:false})
  const result=normalizeSnapshot(data)
  assert.equal(result.events[0].hasTime,true)
  assert.equal(result.events[1].at,'2026-12-22')
  assert.equal(result.events[1].hasTime,false)
})
