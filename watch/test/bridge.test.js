import test from 'node:test'
import assert from 'node:assert/strict'
import { savePairing, publicConfig, syncBridge } from '../shared/bridge.js'
const token='0123456789abcdef0123456789abcdef'
const pairing=()=>savePairing(null,{origin:'https://bridge.example',token,allowLoopback:false,healthEnabled:true},()=> 'pair-a')
const syncRequest={version:1,deviceId:'w1',requestId:'r1',cursor:null,operations:[],health:[]}
const reply={version:1,cursor:'next',acknowledged:[],errors:[],snapshot:{tasks:[],collections:[],events:[],generatedAt:'2026-12-24T05:30:01Z'}}

test('public pairing configuration contains no token or origin',()=>{
  const p=pairing()
  assert.deepEqual(publicConfig(p),{ok:true,pairingId:'pair-a',healthEnabled:true})
  assert.equal(JSON.stringify(publicConfig(p)).includes(token),false)
})

test('same pairing can update health setting without rotating identity or copying token to a new origin',()=>{
  const p=pairing()
  const next=savePairing(p,{origin:'https://bridge.example',token:'',healthEnabled:false},()=> 'pair-b')
  assert.equal(next.pairingId,p.pairingId)
  assert.equal(next.token,p.token)
  assert.throws(()=>savePairing(p,{origin:'https://other.example',token:''},()=> 'pair-b'))
  const replaced=savePairing(p,{origin:'https://other.example',token,healthEnabled:true},()=> 'pair-b')
  assert.equal(replaced.pairingId,'pair-b')
})

test('bridge sends only to configured origin with scoped bearer and validates response',async()=>{
  let received
  const p=pairing()
  const result=await syncBridge(p,{pairingId:'pair-a',request:syncRequest},async arg=>{
    received=arg
    return {status:200,body:JSON.stringify(reply)}
  })
  assert.equal(received.url,'https://bridge.example/v1/watch/sync')
  assert.equal(received.headers.Authorization,'Bearer '+token)
  assert.deepEqual(JSON.parse(received.body),syncRequest)
  assert.equal(result.ok,true)
  assert.equal(result.reply.version,1)
  assert.equal(result.reply.snapshot.generatedAt,'2026-12-24T05:30:01.000Z')
})

test('mismatched pairing and disabled health fail before network',async()=>{
  let requests=0
  const network=async()=>{requests++;return {status:200,body:reply}}
  assert.equal((await syncBridge(pairing(),{pairingId:'wrong',request:syncRequest},network)).ok,false)
  const p=savePairing(pairing(),{origin:'https://bridge.example',token:'',healthEnabled:false},()=> 'pair-b')
  assert.equal((await syncBridge(p,{pairingId:'pair-a',request:{...syncRequest,health:[{id:'sample'}]}},network)).ok,false)
  assert.equal(requests,0)
})

test('network errors and malformed responses cannot acknowledge writes or expose token',async()=>{
  for(const network of [
    async()=>{throw new Error('Failure '+token)},
    async()=>({status:401,body:token}),
    async()=>({status:302,body:reply}),
    async()=>({status:200,body:'not JSON'}),
    async()=>({status:200,body:{...reply,version:2}})
  ]){
    const result=await syncBridge(pairing(),{pairingId:'pair-a',request:syncRequest},network)
    assert.equal(result.ok,false)
    assert.equal(JSON.stringify(result).includes(token),false)
  }
})
