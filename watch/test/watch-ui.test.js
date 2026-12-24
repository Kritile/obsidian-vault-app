import test from 'node:test'
import assert from 'node:assert/strict'
import { registerHooks } from 'node:module'
import { widgets,storage } from './stubs/sdk.js'
import { createState,bindPairing,buildRequest,applyReply } from '../shared/protocol.js'

const stubUrl = new URL('./stubs/sdk.js',import.meta.url).href
registerHooks({
  resolve(specifier, context, nextResolve) {
    if(specifier.startsWith('@zos/') || specifier.startsWith('@zeppos/zml/')) return {url:stubUrl,shortCircuit:true}
    return nextResolve(specifier,context)
  }
})
let definition
globalThis.Page=page=>{definition=page}
await import('../page/index.js')
const KEY='vellum-watch-state-v1'
const fixture={
  tasks:[{id:'one',title:'Собрать отчёт',completed:false}],
  collections:[{id:'p1',title:'Орхидея',kind:'plants',actions:[{id:'water',title:'Полил'}]}],
  events:[{id:'old',title:'Архив',type:'manual',at:'2026-12-21',hasTime:false}],
  generatedAt:'2026-12-23T21:00:00Z'
}
function mount(){
  widgets.length=0
  const p={...definition}
  p.onInit()
  p.build()
  return p
}
function seed(){
  storage.clear()
  const paired=bindPairing(createState('test-watch'),'pair-a',true)
  const state=applyReply(paired,buildRequest(paired,'init'),{version:1,cursor:'init',acknowledged:[],errors:[],snapshot:fixture})
  storage.set(KEY,JSON.stringify(state))
}
function click(label){
  const el=widgets.find(w=>w.kind==='BUTTON' && w.props.text===label)
  assert.ok(el,'Expected button '+label+'; found '+widgets.filter(w=>w.kind==='BUTTON').map(w=>w.props.text))
  el.props.click_func()
}
function visible(fragment){
  return widgets.some(w=>w.props.text && w.props.text.includes(fragment))
}
function assertRound(){
  for(const w of widgets){
    const {x,y,w:width,h}=w.props
    for(const xx of [x,x+width]) for(const yy of [y,y+h])
      assert.ok(Math.hypot(xx-233,yy-233)<=231,'Clipped '+w.props.text)
  }
}

test('device entrypoint confirms task/collection changes and stores durable offline queue',()=>{
  seed()
  let p=mount()
  assertRound()
  click('Задачи  1')
  assertRound()
  click('○ Собрать отчёт')
  assertRound()
  click('Подтвердить')
  assert.equal(p.s.operations[0].kind,'task.set_completed')
  assert.equal(p.s.operations[0].payload.completed,true)
  assert.ok(visible('✓ Собрать отчёт'))
  p.go('home')
  click('Коллекции  1')
  click('Орхидея')
  click('Полил')
  click('Подтвердить')
  assert.equal(p.s.operations[1].kind,'collection.action')
  assert.equal(p.s.operations[1].payload.collectionId,'p1')
  const ids=p.s.operations.map(x=>x.id)
  p.onDestroy()
  p=mount()
  assert.deepEqual(p.s.operations.map(x=>x.id),ids)
  p.go('life');click('История')
  assert.ok(visible('2026-12-21'))
  assert.equal(visible('2026-12-21 UTC'),false)
  assertRound()
  p.onDestroy()
})

test('device entrypoint captures granted sensor data and removes queued operations only on real ACK-shaped reply',async()=>{
  seed()
  const p=mount()
  p.go('quick');click('Идея');click('Подтвердить')
  let sent
  p.request=async({method,params})=>{
    if(method==='config') return {ok:true,pairingId:'pair-a',healthEnabled:true}
    sent=params.request
    return {ok:true,reply:{version:1,cursor:'final',errors:[],snapshot:fixture,
      acknowledged:sent.operations.concat(sent.health).map(x=>x.id)}}
  }
  await p.sync()
  assert.equal(sent.health[0].steps,1234)
  assert.equal(sent.health[0].sleepMinutes,420)
  assert.equal(sent.health[0].calories,876)
  assert.equal(sent.health[0].heartRate,74)
  assert.equal(sent.health[0].workouts[0].durationSeconds,900)
  assert.equal(p.s.operations.length,0)
  assert.equal(p.s.health.length,0)
  assert.equal(p.s.cursor,'final')
  assertRound()
  p.onDestroy()
})

test('device entrypoint preserves pending writes on connection failure and rejects different pairing',async()=>{
  seed()
  const p=mount()
  p.go('quick');click('Идея');click('Подтвердить')
  const before=JSON.parse(storage.get(KEY))
  p.request=async()=>{throw new Error('test disconnected')}
  await p.sync()
  assert.deepEqual(JSON.parse(storage.get(KEY)),before)
  assert.ok(visible('Нет ответа'))
  p.request=async()=>({ok:true,pairingId:'pair-other',healthEnabled:true})
  await p.sync()
  assert.equal(p.s.pairingId,'pair-a')
  assert.equal(p.s.operations.length,1)
  assert.ok(visible('Привязка изменена'))
  p.onDestroy()
})

test('pending outbox can be inspected offline without changing immutable operations',()=>{
  seed()
  const p=mount()
  p.go('collections');click('Орхидея');click('Полил');click('Подтвердить')
  p.go('quick');click('Идея');click('Подтвердить')
  p.captureHealth()
  const before=JSON.parse(storage.get(KEY))
  let requests=0
  p.request=async()=>{requests++;throw new Error('must stay offline')}
  p.go('life');click('Очередь  3')
  assert.ok(visible('Орхидея'))
  assert.ok(visible('Полил'))
  assert.ok(visible('Идея'))
  assert.ok(visible('Здоровье'))
  assert.equal(requests,0)
  assert.deepEqual(JSON.parse(storage.get(KEY)),before)
  assertRound()
  click('⌂')
  assert.equal(p.mode,'life')
  p.onDestroy()
})

test('diagnostic button defers a single bounded configuration request and does not change stored data',async()=>{
  seed()
  const p=mount()
  const before=storage.get(KEY)
  const requests=[]
  p.request=async(request,options)=>{requests.push({request,options});return {ok:true,pairingId:'pair-a',healthEnabled:true}}
  click('Проверка связи')
  assert.equal(requests.length,0,'BLE must not start within native button callback')
  click('Проверка связи')
  await new Promise(resolve=>setTimeout(resolve,250))
  assert.deepEqual(requests,[{request:{method:'config',params:{}},options:{timeout:8000}}])
  assert.equal(storage.get(KEY),before,'diagnostic must not persist pairing, health, or vault data')
  assert.ok(visible('Связь подтверждена'))
  assert.equal(p.busy,false)
  p.onDestroy()
})

test('diagnostic reports failed config without retry or persistence',async()=>{
  seed()
  const p=mount()
  const before=storage.get(KEY)
  let calls=0
  p.request=async()=>{calls++;throw new Error('test disconnected')}
  click('Проверка связи')
  await new Promise(resolve=>setTimeout(resolve,250))
  assert.equal(calls,1)
  assert.equal(storage.get(KEY),before)
  assert.ok(visible('Нет ответа'))
  assert.equal(p.busy,false)
  p.onDestroy()
})
