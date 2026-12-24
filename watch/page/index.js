import { BasePage } from '@zeppos/zml/base-page'
import { createWidget,deleteWidget,widget,align,text_style } from '@zos/ui'
import { LocalStorage } from '@zos/storage'
import {
  createState,loadState,bindPairing,enqueueHealth,enqueueOperation,
  normalizeHealth,buildRequest,applyReply,effectiveTasks,pendingHistory
} from '../shared/protocol.js'
import { centerBounds,pageWindow,shortLabel } from '../shared/layout.js'
import { captureDeviceHealth } from '../shared/device-health.js'

const STORE_KEY='vellum-watch-state-v1'
const COLORS={primary:0x735cb7,card:0x292333,pressed:0x8e78cf,muted:0xb6adc7,text:0xf7f3ff,
  danger:0x8e3947,success:0x236b52,disabled:0x17141c}
const rowY=[110,188,266]
function newDeviceId(){
  return 'w-'+Date.now().toString(36)+'-'+Math.random().toString(36).slice(2,12)
}
function requestId(){
  return 'r-'+Date.now().toString(36)+'-'+Math.random().toString(36).slice(2,10)
}
function timeNow(){return new Date().toISOString()}
function countPending(s){return s ? s.operations.length+s.health.length : 0}
function showMetric(value,suffix){
  return value===undefined||value===null?'—':String(value)+(suffix||'')
}

Page(BasePage({
  state:{},
  onInit(){
    this.alive=true
    this.widgets=[]
    this.mode='home'
    this.pageIndex=0
    this.collectionId=null
    this.confirm=null
    this.busy=false
    this.probeTimer=null
    this.message='Готово'
    this.healthPreview=null
    this.s=null
    try{
      this.storage=new LocalStorage()
      const raw=this.storage.getItem(STORE_KEY,'')
      this.s=loadState(raw,newDeviceId())
      if(!raw) this.persist(this.s)
      this.healthPreview=this.s.health.length?this.s.health[this.s.health.length-1]:
        this.s.lastHealthSignature?JSON.parse(this.s.lastHealthSignature):null
      this.message=this.s.pairingId?'Офлайн-копия':'Настройте Zepp'
    }catch(_){
      this.message='Ошибка хранилища'
      this.s=null
    }
  },
  build(){this.render()},
  onDestroy(){
    this.alive=false
    if(this.probeTimer!==null){clearTimeout(this.probeTimer);this.probeTimer=null}
    this.widgets=[]
  },
  persist(next){
    if(!this.storage) throw new Error('Хранилище недоступно')
    const raw=JSON.stringify(next)
    if(raw.length>120000) throw new Error('Хранилище заполнено')
    this.storage.setItem(STORE_KEY,raw)
    this.s=next
  },
  go(mode){
    this.mode=mode
    this.pageIndex=0
    this.confirm=null
    this.render()
  },
  setMessage(message){
    this.message=message
    this.render()
  },
  clear(){
    for(const object of this.widgets){
      try{deleteWidget(object)}catch(_){}
    }
    this.widgets=[]
  },
  add(kind,params){
    const object=createWidget(kind,params)
    this.widgets.push(object)
    return object
  },
  text(text,y,h,size=23,color=COLORS.text,wide=370,wrap=false){
    return this.add(widget.TEXT,Object.assign(centerBounds(y,h,wide),{
      text:String(text),text_size:size,color,align_h:align.CENTER_H,align_v:align.CENTER_V,
      text_style:wrap?text_style.WRAP:text_style.ELLIPSIS
    }))
  },
  rawButton(text,bounds,click,color=COLORS.card,size=23){
    return this.add(widget.BUTTON,Object.assign(bounds,{
      text:String(text),text_size:size,color:COLORS.text,radius:14,normal_color:color,
      press_color:click?COLORS.pressed:COLORS.disabled,
      click_func:()=>{
        if(this.alive && click) click()
      }
    }))
  },
  button(text,y,h,click,color=COLORS.card,wide=350,size=23){
    return this.rawButton(text,centerBounds(y,h,wide),click,color,size)
  },
  header(title,sub){
    this.text(title,38,43,32)
    this.text(sub||'',79,27,19,COLORS.muted)
  },
  back(mode='home'){
    this.button('Назад',364,48,()=>this.go(mode),COLORS.card,200,22)
  },
  pagination(data,renderRow,back='home'){
    const p=pageWindow(data,this.pageIndex)
    this.pageIndex=p.page
    p.items.forEach((value,i)=>renderRow(value,rowY[i],i))
    if(p.items.length===0) this.text(this.s && this.s.snapshot.generatedAt?
      'Нет записей':'Синхронизируйте',164,100,26,COLORS.muted,310,true)
    const area=centerBounds(364,48,260),gap=8,w=Math.floor((area.w-gap*2)/3)
    const rect=n=>({x:area.x+n*(w+gap),y:area.y,w,h:area.h})
    this.rawButton('‹',rect(0),p.page>0?()=>{this.pageIndex--;this.render()}:null,
      p.page>0?COLORS.card:COLORS.disabled,25)
    this.rawButton('⌂',rect(1),()=>this.go(back),COLORS.card,25)
    this.rawButton('›',rect(2),p.page+1<p.pages?()=>{this.pageIndex++;this.render()}:null,
      p.page+1<p.pages?COLORS.card:COLORS.disabled,25)
  },
  confirmAction(title,detail,kind,payload,back){
    this.confirm={title,detail,kind,payload,back,pageIndex:this.pageIndex}
    this.mode='confirm'
    this.render()
  },
  recordConfirmed(){
    if(this.mode!=='confirm' || !this.confirm) return
    const action=this.confirm
    this.confirm=null
    try{
      if(!this.s) throw new Error('Хранилище недоступно')
      this.persist(enqueueOperation(this.s,action.kind,action.payload,timeNow()))
      this.message='Запись в очереди'
    }catch(e){this.message=String(e.message||'Запись не сохранена')}
    this.mode=action.back
    this.pageIndex=action.pageIndex
    this.render()
  },
  captureHealth(){
    if(!this.s || !this.s.healthEnabled) throw new Error('Импорт выключен в Zepp')
    const sample=normalizeHealth(captureDeviceHealth())
    const hasValue=Object.keys(sample).length>2
    if(!hasValue) throw new Error('Нет данных или разрешений')
    const next=enqueueHealth(this.s,sample)
    const queued=next!==this.s
    if(queued) this.persist(next)
    this.healthPreview=sample
    return queued
  },
  startProbe(){
    if(!this.alive || this.busy || !this.s) return
    this.busy=true
    // Do not delete the active native button or start a BLE request inside its callback.
    this.probeTimer=setTimeout(()=>{
      this.probeTimer=null
      if(!this.alive){this.busy=false;return}
      this.mode='probe'
      this.message='Проверка...'
      this.render()
      void this.probeConnection()
    },100)
  },
  async probeConnection(){
    try{
      // One config-only request, no vault/sensor reads, no state writes, no retry.
      const config=await this.request({method:'config',params:{}},{timeout:8000})
      if(!this.alive) return
      this.message=config&&config.ok===true?'Связь подтверждена':'Связь есть. Проверьте Zepp'
    }catch(_){this.message='Нет ответа'}
    finally{
      this.busy=false
      if(this.alive) this.render()
    }
  },
  async sync(){
    if(this.busy || !this.s) return
    this.mode='sync'
    this.busy=true
    this.message='Подключение...'
    this.render()
    try{
      // Watch initiates every exchange, only a one-shot transfer when requested.
      const config=await this.request({method:'config',params:{}},{timeout:20000})
      if(!this.alive) return
      if(!config || config.ok!==true){
        this.message=config&&config.error?config.error:'Настройте Zepp'
        return
      }
      try{this.persist(bindPairing(this.s,config.pairingId,config.healthEnabled))}
      catch(e){this.message=String(e.message||'Ошибка привязки');return}
      if(!this.s.healthEnabled) this.healthPreview=null
      else {
        try{this.captureHealth()}catch(_){/* No fabricated value or forced measurement. */}
      }
      let finalMessage='Связь установлена'
      // Bounded 3 batches/manual sync; no timer, retry is safe via immutable IDs.
      for(let i=0;i<3 && this.alive;i++){
        const request=buildRequest(this.s,requestId())
        this.message='Обмен '+(i+1)+' / 3'
        this.render()
        const result=await this.request({method:'sync',params:{pairingId:this.s.pairingId,request}},{timeout:30000})
        if(!this.alive) return
        if(!result || result.ok!==true){
          this.message=result&&result.error?result.error:'Мост недоступен'
          return
        }
        // Persist snapshot and retained queue as one state before indicating success.
        const newState=applyReply(this.s,request,result.reply)
        this.persist(newState)
        const rejected=result.reply.errors.length
        if(rejected>0){finalMessage='Не принято: '+rejected;break}
        if(newState.operations.length===0 && (!newState.healthEnabled || newState.health.length===0)) break
        if(result.reply.acknowledged.length===0){finalMessage='Остались записи в очереди';break}
      }
      this.message=finalMessage
    }catch(_){this.message='Нет ответа. Записи остались в очереди'}
    finally{
      this.busy=false
      if(this.alive) this.render()
    }
  },
  render(){
    if(!this.alive || !this.widgets) return
    this.clear()
    const s=this.s
    if(this.mode==='home'){
      this.header('Vellum',s?shortLabel(this.message,26):'Локальное хранилище')
      if(!s){
        this.text('Не удалось открыть хранилище',140,95,25,COLORS.muted,310,true)
        this.button('Сбросить',265,65,()=>this.go('reset'),COLORS.danger)
        return
      }
      this.button('Задачи  '+effectiveTasks(s).filter(t=>!t.completed).length,111,55,()=>this.go('tasks'),COLORS.card,340,24)
      this.button('Коллекции  '+s.snapshot.collections.length,176,55,()=>this.go('collections'),COLORS.card,360,24)
      this.button('Лог жизни',241,55,()=>this.go('life'),COLORS.card,360,24)
      this.button('Здоровье',306,55,()=>this.go('health'),COLORS.card,310,24)
      this.button('Проверка связи',374,48,()=>this.startProbe(),COLORS.primary,250,22)
      return
    }
    if(this.mode==='probe'){
      this.header('Тест связи','Без Vault и здоровья')
      this.text(this.message,141,100,25,COLORS.text,310,true)
      this.text('Один запрос. Без записи данных.',251,64,20,COLORS.muted,310,true)
      if(!this.busy) this.back('home')
      return
    }
    if(this.mode==='sync'){
      this.header('Связь',this.busy?'Синхронизация':'Vellum Watch')
      this.text(this.message,119,108,25,COLORS.text,310,true)
      this.text('В очереди: '+countPending(s),230,43,24,COLORS.muted)
      if(s && s.lastSync) this.text(s.lastSync.slice(0,16).replace('T',' ')+' UTC',273,29,18,COLORS.muted)
      if(!this.busy){
        const row=centerBounds(312,46,300),half=Math.floor((row.w-8)/2)
        this.rawButton('Повторить',{x:row.x,y:row.y,w:half,h:row.h},()=>this.sync(),COLORS.primary,20)
        this.rawButton('Очередь',{x:row.x+half+8,y:row.y,w:half,h:row.h},()=>{this.queueBack='sync';this.go('outbox')},COLORS.card,20)
        const b=centerBounds(365,47,260)
        const w=Math.floor((b.w-10)/2)
        this.rawButton('Сброс',{x:b.x,y:b.y,w,h:b.h},()=>this.go('reset'),COLORS.danger,21)
        this.rawButton('Назад',{x:b.x+w+10,y:b.y,w,h:b.h},()=>this.go('home'),COLORS.card,21)
      }
      return
    }
    if(this.mode==='reset'){
      this.header('Сброс?','Локальные данные')
      this.text('Удалить копию и '+countPending(s)+' неподтверждённых записей?',133,110,24,COLORS.text,320,true)
      this.text('Vault не удаляется. Нужен новый код привязки.',249,62,20,COLORS.muted,310,true)
      this.button('Удалить',309,47,()=>{
        if(this.busy || this.mode!=='reset') return
        try{
          this.persist(createState(newDeviceId()))
          this.healthPreview=null
          this.message='Настройте Zepp'
          this.go('home')
        }catch(_){this.setMessage('Сброс не выполнен')}
      },COLORS.danger,245,22)
      this.back('home')
      return
    }
    if(!s){this.go('home');return}
    if(this.mode==='tasks'){
      const tasks=effectiveTasks(s)
      this.header('Задачи',tasks.length+' · '+countPending(s)+' в очереди')
      this.pagination(tasks,(t,y)=>this.button((t.completed?'✓ ':'○ ')+shortLabel(t.title,20)+(t.pending?' *':''),y,68,()=>{
        this.confirmAction(t.title,t.completed?'Открыть задачу':'Отметить выполненной',
          'task.set_completed',{taskId:t.id,completed:!t.completed},'tasks')
      },t.completed?COLORS.success:COLORS.card,360,22))
      return
    }
    if(this.mode==='collections'){
      this.header('Коллекции',s.snapshot.collections.length+' · офлайн')
      this.pagination(s.snapshot.collections,(c,y)=>this.button(shortLabel(c.title,24),y,68,()=>{
        this.collectionId=c.id
        this.go('actions')
      },COLORS.card,360,22))
      return
    }
    if(this.mode==='actions'){
      const c=s.snapshot.collections.find(row=>row.id===this.collectionId)
      if(!c){this.go('collections');return}
      this.header(shortLabel(c.title,19),'Выберите действие')
      this.pagination(c.actions,(a,y)=>this.button(shortLabel(a.title,25),y,68,()=>{
        this.confirmAction(c.title,a.title,'collection.action',{collectionId:c.id,actionId:a.id},'actions')
      },COLORS.card,360,22),'collections')
      return
    }
    if(this.mode==='life'){
      this.header('Лог жизни',countPending(s)+' в очереди')
      this.button('История',126,60,()=>this.go('history'),COLORS.card)
      this.button('+ Событие',204,60,()=>this.go('quick'),COLORS.primary)
      this.button('Очередь  '+countPending(s),282,60,()=>{this.queueBack='life';this.go('outbox')},COLORS.card,310,23)
      this.back()
      return
    }
    if(this.mode==='outbox'){
      const rows=pendingHistory(s)
      this.header('Очередь',rows.length+' без подтверждения')
      this.pagination(rows,(e,y)=>{
        this.text(shortLabel(e.title,26),y,39,23,COLORS.text,340)
        this.text(e.at.slice(0,16).replace('T',' ')+' UTC',y+39,27,18,COLORS.muted,310)
      },this.queueBack||'life')
      return
    }
    if(this.mode==='history'){
      this.header('История',s.snapshot.events.length+' последних')
      const events=s.snapshot.events.slice().reverse()
      // Bridge emits most recent items first; sort explicitly using UTC timestamps.
      events.sort((a,b)=>a.at===b.at?0:a.at>b.at?-1:1)
      this.pagination(events,(e,y)=>{
        this.text(shortLabel(e.title,26),y,39,23,COLORS.text,340)
        this.text(e.hasTime?e.at.slice(0,16).replace('T',' ')+' UTC':e.at,y+39,27,18,COLORS.muted,310)
      },'life')
      return
    }
    if(this.mode==='quick'){
      this.header('Событие','Быстрая запись')
      const choices=['Идея','Наблюдение','Заметка с часов']
      this.pagination(choices,(title,y)=>this.button(title,y,68,()=>{
        this.confirmAction(title,'Добавить в Лог жизни','event.add',{title},'quick')
      },COLORS.card,350,24),'life')
      return
    }
    if(this.mode==='confirm'){
      const c=this.confirm
      if(!c){this.go('home');return}
      this.header('Записать?','Сначала в очередь')
      this.text(c.title,121,94,26,COLORS.text,330,true)
      this.text(c.detail,222,72,23,COLORS.muted,320,true)
      this.button('Подтвердить',309,53,()=>this.recordConfirmed(),COLORS.primary,280,23)
      this.button('Отмена',373,44,()=>{
        this.confirm=null
        this.mode=c.back
        this.pageIndex=c.pageIndex
        this.render()
      },COLORS.card,190,20)
      return
    }
    if(this.mode==='health'){
      this.header('Здоровье',s.healthEnabled?shortLabel(this.message,26):'Выключено в Zepp')
      if(!s.healthEnabled){
        this.text('Разрешите импорт в настройках Zepp и синхронизируйте.',129,140,24,COLORS.muted,320,true)
        this.back()
        return
      }
      const h=this.healthPreview || {}
      this.text('Шаги   '+showMetric(h.steps),111,40,25)
      this.text('Сон   '+(h.sleepMinutes===undefined?'—':Math.floor(h.sleepMinutes/60)+'ч '+(h.sleepMinutes%60)+'м'),154,40,25)
      this.text('Расход   '+showMetric(h.calories,' ккал'),197,40,25)
      this.text('Пульс   '+showMetric(h.heartRate,' bpm'),240,40,25)
      this.text('Тренировки   '+showMetric(h.workouts?h.workouts.length:undefined),283,38,23)
      this.button('Считать',324,43,()=>{
        try{this.message=this.captureHealth()?'Измерения в очереди':'Без изменений'}
        catch(e){this.message=String(e.message||'Нет данных')}
        this.render()
      },COLORS.primary,240,22)
      this.button('Назад',377,40,()=>this.go('home'),COLORS.card,175,20)
      return
    }
    this.go('home')
  }
}))
