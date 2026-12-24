// Device-neutral protocol and durable state. ES2015-compatible module; no browser APIs.
export const VERSION = 1
export const MAX_TASKS = 24
export const MAX_COLLECTIONS = 24
export const MAX_EVENTS = 20
export const MAX_ACTIONS = 12
export const MAX_OPERATIONS = 100
export const MAX_HEALTH = 48
export const MAX_BATCH = 12
export const MAX_HEALTH_BATCH = 4
export const MAX_WORKOUTS = 12

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
}
function tupleId(value) {
  if(typeof value !== 'string' || value.length === 0 || value.length > 300 || /[\x00-\x1f\x7f]/.test(value)) {
    throw new Error('Invalid ID')
  }
  return value
}
function asText(value, max) {
  if(typeof value !== 'string') throw new Error('Invalid text')
  const s=value.replace(/[\x00-\x1f\x7f]/g,' ').trim()
  if(!s) throw new Error('Empty text')
  return Array.from(s).slice(0,max).join('')
}
function iso(value) {
  if(typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?Z$/.test(value)) throw new Error('Invalid UTC timestamp')
  const ms=Date.parse(value)
  if(!Number.isFinite(ms)) throw new Error('Invalid UTC timestamp')
  const normalized=new Date(ms).toISOString()
  if(normalized.slice(0,19)!==value.slice(0,19)) throw new Error('Invalid UTC timestamp')
  return normalized
}
function localDate(value) {
  if(typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) throw new Error('Invalid local date')
  const ms=Date.parse(value+'T00:00:00Z')
  if(!Number.isFinite(ms) || new Date(ms).toISOString().slice(0,10)!==value) throw new Error('Invalid local date')
  return value
}
function numberIn(value,min,max) {
  return typeof value==='number' && Number.isFinite(value) && value>=min && value<=max
}
function rows(value,max,convert) {
  if(!Array.isArray(value)) throw new Error('Invalid snapshot list')
  const result=[], seen={}
  // Never iterate over unbounded lists: the server is expected to obey the limit.
  const scan=Math.min(value.length,max*4)
  for(let i=0;i<scan && result.length<max;i++){
    try {
      const row=convert(value[i])
      const key='$'+row.id
      if(!Object.prototype.hasOwnProperty.call(seen,key)){
        seen[key]=true
        result.push(row)
      }
    } catch (_) { /* Bad incoming record is skipped; never persisted. */ }
  }
  return result
}
function rowBase(row) {
  if(!isObject(row)) throw new Error('Invalid snapshot row')
  return {id:tupleId(row.id),title:asText(row.title,120)}
}
export function normalizeSnapshot(snapshot) {
  if(!isObject(snapshot)) throw new Error('Invalid snapshot')
  return {
    tasks: rows(snapshot.tasks,MAX_TASKS,row=>{
      if(typeof row.completed!=='boolean') throw new Error('Invalid task status')
      return Object.assign(rowBase(row),{completed:row.completed})
    }),
    collections:rows(snapshot.collections,MAX_COLLECTIONS,row=>Object.assign(rowBase(row),{
      kind:asText(row.kind,32),
      actions:rows(row.actions,MAX_ACTIONS,rowBase)
    })),
    events:rows(snapshot.events,MAX_EVENTS,row=>{
      const hasTime=row.hasTime!==false && !(typeof row.at==='string' && row.at.length===10)
      return Object.assign(rowBase(row),{type:asText(row.type,32),at:hasTime?iso(row.at):localDate(row.at),hasTime})
    }),
    generatedAt:iso(snapshot.generatedAt)
  }
}
function emptySnapshot(){
  return {tasks:[],collections:[],events:[],generatedAt:null}
}
export function createState(deviceId){
  return {
    version:VERSION,deviceId:tupleId(deviceId),sequence:0,pairingId:null,
    healthEnabled:false,cursor:null,operations:[],health:[],lastHealthSignature:null,
    snapshot:emptySnapshot(),lastSync:null
  }
}
export function loadState(serialized, fallbackDeviceId) {
  if(serialized===undefined || serialized===null || serialized==='') return createState(fallbackDeviceId)
  if(typeof serialized!=='string' || serialized.length>120000) throw new Error('Повреждено локальное хранилище')
  let s
  try { s=JSON.parse(serialized) } catch (_) { throw new Error('Повреждено локальное хранилище') }
  if(!isObject(s) || s.version!==VERSION || !Number.isSafeInteger(s.sequence) || s.sequence<0 ||
    !Array.isArray(s.operations) || s.operations.length>MAX_OPERATIONS ||
    !Array.isArray(s.health) || s.health.length>MAX_HEALTH ||
    typeof s.healthEnabled!=='boolean' || (s.cursor!==null && (typeof s.cursor!=='string' || s.cursor.length===0 || s.cursor.length>256))) {
    throw new Error('Повреждено локальное хранилище')
  }
  tupleId(s.deviceId)
  if(s.pairingId!==null) tupleId(s.pairingId)
  const ids={}
  for(const entry of s.operations.concat(s.health)){
    const id=tupleId(entry.id)
    if(ids['$'+id]) throw new Error('Duplicate local ID')
    ids['$'+id]=true
  }
  for(const op of s.operations){
    iso(op.at)
    validatePayload(op.kind,op.payload)
  }
  for(const h of s.health) {
    const normalized=normalizeHealth(h)
    const keys=['steps','sleepMinutes','calories','heartRate','workouts']
    if(!keys.some(k=>normalized[k]!==undefined)) throw new Error('Invalid health entry')
  }
  if(s.snapshot.generatedAt!==null) s.snapshot=normalizeSnapshot(s.snapshot)
  else s.snapshot=emptySnapshot()
  return s
}
export function bindPairing(s,pairingId,healthEnabled){
  tupleId(pairingId)
  if(s.pairingId!==null && s.pairingId!==pairingId) throw new Error('Привязка изменена. Нужен сброс на часах')
  // Revoking health ingestion must also stop queued measurements being transferred.
  // Keep their bytes and IDs locally until user explicitly re-enables or resets.
  return Object.assign({},s,{pairingId,healthEnabled:healthEnabled===true})
}
function requirePairing(s){
  if(!s.pairingId) throw new Error('Сначала привяжите Vellum в Zepp')
}
function nextId(s,kind) {
  if(!Number.isSafeInteger(s.sequence+1)) throw new Error('Sequence exhausted')
  return s.deviceId+'-'+kind+'-'+(s.sequence+1)
}
function validatePayload(kind,payload){
  if(!isObject(payload)) throw new Error('Invalid operation')
  if(kind==='task.set_completed'){
    if(typeof payload.completed!=='boolean') throw new Error('Invalid completion')
    return {taskId:tupleId(payload.taskId),completed:payload.completed}
  }
  if(kind==='collection.action') return {collectionId:tupleId(payload.collectionId),actionId:tupleId(payload.actionId)}
  if(kind==='event.add') return {title:asText(payload.title,120)}
  throw new Error('Unknown operation kind')
}
export function enqueueOperation(s,kind,payload,at){
  requirePairing(s)
  if(s.operations.length>=MAX_OPERATIONS) throw new Error('Очередь действий полна')
  const op={id:nextId(s,'op'),kind,at:iso(at),payload:validatePayload(kind,payload)}
  return Object.assign({},s,{sequence:s.sequence+1,operations:s.operations.concat([op])})
}
function workoutTime(value, observed){
  let timestamp
  if(typeof value==='string') timestamp=Date.parse(iso(value))
  else if(numberIn(value, 946684800, 4102444800000)){
    timestamp=value<4102444800 ? value*1000 : value
  } else return null
  if(!Number.isFinite(timestamp) || timestamp<946684800000 || timestamp>observed) return null
  return new Date(timestamp).toISOString()
}
export function normalizeHealth(data){
  if(!isObject(data)) throw new Error('Invalid health data')
  const date=localDate(data.date), observedAt=iso(data.observedAt)
  const result={date,observedAt}
  if(numberIn(data.steps,0,500000)) result.steps=Math.round(data.steps)
  if(numberIn(data.sleepMinutes,1,1440)) result.sleepMinutes=Math.round(data.sleepMinutes)
  if(numberIn(data.calories,0,50000)) result.calories=Math.round(data.calories)
  if(numberIn(data.heartRate,20,255)) result.heartRate=Math.round(data.heartRate)
  if(Array.isArray(data.workouts)){
    const entries=[], seen={}
    // getHistory returns limited records; set a fixed upper scan bound for safety.
    for(let i=0;i<Math.min(data.workouts.length,200);i++){
      try{
        const w=data.workouts[i]
        const startTime=workoutTime(w.startTime,Date.parse(observedAt))
        if(!startTime || !numberIn(w.durationSeconds,1,172800)) continue
        const durationSeconds=Math.round(w.durationSeconds)
        const key=startTime+'-'+durationSeconds
        if(seen[key]) continue
        seen[key]=true
        entries.push({startTime,durationSeconds})
      }catch(_){}
    }
    entries.sort((a,b)=>a.startTime===b.startTime ? b.durationSeconds-a.durationSeconds : a.startTime>b.startTime?-1:1)
    if(entries.length) result.workouts=entries.slice(0,MAX_WORKOUTS)
  }
  return result
}
export function enqueueHealth(s,data){
  requirePairing(s)
  if(!s.healthEnabled) throw new Error('Импорт здоровья выключен')
  const clean=normalizeHealth(data)
  if(Object.keys(clean).length===2) return s
  const signature=JSON.stringify(Object.assign({},clean,{observedAt:undefined}))
  if(s.lastHealthSignature===signature) return s
  if(s.health.length>=MAX_HEALTH) throw new Error('Очередь измерений полна')
  const item=Object.assign({id:nextId(s,'health')},clean)
  return Object.assign({},s,{sequence:s.sequence+1,health:s.health.concat([item]),lastHealthSignature:signature})
}
export function buildRequest(s,requestId){
  requirePairing(s)
  return {
    version:VERSION,deviceId:s.deviceId,requestId:tupleId(requestId),cursor:s.cursor,
    operations:s.operations.slice(0,MAX_BATCH),
    health:s.healthEnabled?s.health.slice(0,MAX_HEALTH_BATCH):[]
  }
}
export function applyReply(s,request,reply){
  if(!isObject(reply) || reply.version!==VERSION || !Array.isArray(reply.acknowledged) ||
     reply.acknowledged.length>MAX_BATCH+MAX_HEALTH_BATCH || typeof reply.cursor!=='string' || reply.cursor.length===0 || reply.cursor.length>256 ||
     !Array.isArray(reply.errors) || reply.errors.length>MAX_BATCH+MAX_HEALTH_BATCH) throw new Error('Некорректный ответ Vellum')
  if(request.version!==VERSION || request.deviceId!==s.deviceId || request.cursor!==s.cursor) throw new Error('Устаревший ответ')
  const sent={}
  for(const e of request.operations.concat(request.health)) sent['$'+e.id]=true
  const ack={}
  for(const id of reply.acknowledged){
    if(typeof id!=='string' || !sent['$'+id]) throw new Error('Invalid acknowledgment')
    ack['$'+id]=true
  }
  const next=normalizeSnapshot(reply.snapshot)
  return Object.assign({},s,{
    cursor:reply.cursor,snapshot:next,lastSync:next.generatedAt,
    operations:s.operations.filter(op=>!ack['$'+op.id]),
    health:s.health.filter(h=>!ack['$'+h.id])
  })
}
export function effectiveTasks(s){
  return s.snapshot.tasks.map(task=>{
    let completed=task.completed,pending=false
    for(const op of s.operations){
      if(op.kind==='task.set_completed' && op.payload.taskId===task.id){
        completed=op.payload.completed
        pending=true
      }
    }
    return Object.assign({},task,{completed,pending})
  })
}
export function normalizeOrigin(value,allowLoopback){
  const origin=typeof value==='string'?value.trim().replace(/\/$/,''):''
  if(allowLoopback===true && origin==='http://127.0.0.1:8765') return origin
  const m=/^https:\/\/([A-Za-z0-9.-]+)(?::([0-9]{1,5}))?$/.exec(origin)
  if(!m || !m[1].split('.').every(label=>/^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(label)) ||
      (m[2] && (+m[2]<1 || +m[2]>65535))) throw new Error('Нужен HTTPS-адрес моста')
  return origin
}
export function normalizeToken(value){
  const token=typeof value==='string'?value.trim():''
  if(!/^[A-Za-z0-9._~-]{16,256}$/.test(token)) throw new Error('Неверный код привязки')
  return token
}

/** Read-only projection. ACKs are still the only way to remove queued items. */
export function pendingHistory(s){
  const rows=[]
  for(const entry of s.operations){
    const payload=entry.payload
    if(entry.kind==='task.set_completed'){
      const task=s.snapshot.tasks.find(t=>t.id===payload.taskId)
      rows.push({title:(task?task.title:'Задача')+' · '+(payload.completed?'Выполнена':'Открыта'),at:entry.at})
    }else if(entry.kind==='collection.action'){
      const collection=s.snapshot.collections.find(c=>c.id===payload.collectionId)
      const action=collection&&collection.actions.find(a=>a.id===payload.actionId)
      rows.push({title:(collection?collection.title:'Коллекция')+' · '+(action?action.title:'Действие'),at:entry.at})
    }else if(entry.kind==='event.add'){
      rows.push({title:payload.title,at:entry.at})
    }
  }
  for(const entry of s.health){
    rows.push({title:'Здоровье '+entry.date,at:entry.observedAt})
  }
  return rows.sort((a,b)=>a.at===b.at?0:a.at>b.at?-1:1)
}
