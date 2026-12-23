import { normalizeOrigin, normalizeToken, normalizeSnapshot, VERSION, MAX_BATCH, MAX_HEALTH_BATCH } from './protocol.js'

export const SETTINGS_KEY='vellum-watch-pairing-v1'
export function savePairing(previous,draft,newId){
  const origin=normalizeOrigin(draft.origin,draft.allowLoopback===true)
  const entered=typeof draft.token==='string'?draft.token.trim():''
  if(!entered && (!previous || previous.origin!==origin)) throw new Error('Введи код привязки для этого адреса')
  const token=normalizeToken(entered || previous.token)
  const same=previous && previous.origin===origin && previous.token===token
  return {
    version:VERSION,origin,token,pairingId:same?previous.pairingId:newId(),
    allowLoopback:draft.allowLoopback===true,healthEnabled:draft.healthEnabled===true
  }
}
export function readPairing(store){
  try{
    const raw=store.getItem(SETTINGS_KEY)
    if(typeof raw!=='string' || raw.length>1024) return null
    const p=JSON.parse(raw)
    if(!p || p.version!==VERSION || typeof p.pairingId!=='string' || !p.pairingId || p.pairingId.length>100) return null
    normalizeOrigin(p.origin,p.allowLoopback===true)
    normalizeToken(p.token)
    return p
  }catch(_){return null}
}
export function publicConfig(pairing){
  if(!pairing) return {ok:false,error:'Настройте подключение в Zepp'}
  return {ok:true,pairingId:pairing.pairingId,healthEnabled:pairing.healthEnabled===true}
}
function failure(message){ return {ok:false,error:message} }
export async function syncBridge(pairing, params, fetchFn) {
  if(!pairing) return failure('Настройте подключение в Zepp')
  if(!params || params.pairingId!==pairing.pairingId) return failure('Изменилась привязка. Проверьте Zepp')
  const r=params.request
  if(!r || r.version!==VERSION || typeof r.deviceId!=='string' || typeof r.requestId!=='string' ||
      (r.cursor!==null && (typeof r.cursor!=='string' || r.cursor.length===0 || r.cursor.length>256)) || !Array.isArray(r.operations) || r.operations.length>MAX_BATCH ||
      !Array.isArray(r.health) || r.health.length>MAX_HEALTH_BATCH) return failure('Некорректный запрос часов')
  if(pairing.healthEnabled!==true && r.health.length) return failure('Импорт здоровья выключен')
  let origin,token,body
  try{
    origin=normalizeOrigin(pairing.origin,pairing.allowLoopback===true)
    token=normalizeToken(pairing.token)
    body=JSON.stringify({
      version:VERSION,deviceId:r.deviceId,requestId:r.requestId,cursor:r.cursor,
      operations:r.operations,health:r.health
    })
    if(body.length>32000) return failure('Запрос превышает лимит')
  }catch(_){return failure('Некорректная настройка или запрос')}
  let response
  try{
    response=await fetchFn({
      url:origin+'/v1/watch/sync',method:'POST',
      headers:{'Content-Type':'application/json','Accept':'application/json','Authorization':'Bearer '+token},
      body
    })
  }catch(_){return failure('Мост недоступен. Данные в очереди')}
  if(!response || response.status!==200) {
    if(response && (response.status===401 || response.status===403)) return failure('Код привязки не принят')
    return failure('Мост вернул ошибку. Данные в очереди')
  }
  try{
    const text=typeof response.body==='string'?response.body:JSON.stringify(response.body)
    if(!text || text.length>32000) return failure('Ответ моста слишком большой')
    const result=JSON.parse(text)
    if(!result || result.version!==VERSION || typeof result.cursor!=='string' || result.cursor.length===0 || result.cursor.length>256 ||
      !Array.isArray(result.acknowledged) || result.acknowledged.length>MAX_BATCH+MAX_HEALTH_BATCH ||
      !Array.isArray(result.errors) || result.errors.length>MAX_BATCH+MAX_HEALTH_BATCH) throw new Error()
    const ids={}
    for(const entry of r.operations.concat(r.health)) ids['$'+entry.id]=true
    if(!result.acknowledged.every(id=>typeof id==='string' && ids['$'+id])) throw new Error()
    // Never forward arbitrary server error text; bridge rejects remain pending for user inspection.
    const errors=result.errors.map(e=>{
      if(!e || typeof e.id!=='string' || !ids['$'+e.id]) throw new Error()
      return {id:e.id,message:'Запись пока не принята'}
    })
    return {ok:true,reply:{
      version:VERSION,cursor:result.cursor,acknowledged:result.acknowledged,
      snapshot:normalizeSnapshot(result.snapshot),errors
    }}
  }catch(_){return failure('Некорректный ответ моста; очередь сохранена')}
}
