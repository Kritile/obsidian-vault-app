import { readPairing, savePairing, SETTINGS_KEY } from '../shared/bridge.js'
const DRAFT='vellum-watch-draft-'
function newPairingId(){return 'pair-'+Date.now().toString(36)+'-'+Math.random().toString(36).slice(2,12)}
function draftValue(storage,key,otherwise){
  const value=storage.getItem(DRAFT+key)
  return value===undefined || value===null ? otherwise : value
}
AppSettingsPage({
  build(props){
    const s=props.settingsStorage
    const saved=readPairing(s)
    const origin=draftValue(s,'origin',saved?saved.origin:'https://')
    const token=draftValue(s,'token','')
    const healthEnabled=draftValue(s,'healthEnabled',saved && saved.healthEnabled?'true':'false')==='true'
    const allowLoopback=draftValue(s,'allowLoopback',saved && saved.allowLoopback?'true':'false')==='true'
    const status=s.getItem('vellum-watch-status') || (saved?'Привязка сохранена':'Не настроено')
    return Section({},[
      Text({style:{fontSize:'18px',fontWeight:'bold'}},'Vellum Watch'),
      Text({},'В Vellum на телефоне откройте экран подключения часов. Введите адрес моста и отдельный код привязки. Не используйте пароль WebDAV.'),
      TextInput({label:'Адрес моста',value:origin,placeholder:'https://bridge.example',onChange:v=>s.setItem(DRAFT+'origin',v)}),
      TextInput({label:'Код привязки'+(saved?' (оставьте пустым, чтобы сохранить)':''),value:token,
        placeholder:'Вставьте код из Vellum',onChange:v=>s.setItem(DRAFT+'token',v)}),
      Toggle({label:'Импорт шагов, сна, калорий, пульса, тренировок',value:healthEnabled,
        onChange:v=>s.setItem(DRAFT+'healthEnabled',v?'true':'false')}),
      Toggle({label:'Экспериментальный локальный мост 127.0.0.1:8765',value:allowLoopback,
        onChange:v=>s.setItem(DRAFT+'allowLoopback',v?'true':'false')}),
      Text({},'Локальный режим работает только если Zepp может обратиться к приложению на том же телефоне. Для внешнего моста нужен HTTPS. Код хранится в настройках Zepp; ограничьте его срок/доступ возможностями Vellum.'),
      Button({label:'Сохранить привязку',style:{background:'#6452a0',color:'white',borderRadius:'8px'},
        onClick:()=>{
          try{
            const next=savePairing(saved,{origin,token,healthEnabled,allowLoopback},newPairingId)
            s.setItem(SETTINGS_KEY,JSON.stringify(next))
            s.setItem(DRAFT+'token','')
            s.setItem('vellum-watch-status',saved && saved.pairingId!==next.pairingId?
              'Новая привязка. На часах нужен явный сброс старого хранилища.':
              'Сохранено. Откройте приложение на часах и нажмите «Синхр.»')
          }catch(e){s.setItem('vellum-watch-status',String(e.message || 'Ошибка настроек'))}
        }}),
      Text({style:{fontWeight:'bold'}},status),
      Button({label:'Отвязать в Zepp',onClick:()=>{
        s.setItem(SETTINGS_KEY,'')
        s.setItem(DRAFT+'token','')
        s.setItem('vellum-watch-status','Отвязано. Локальные данные часов сохранены; для их удаления используйте сброс на часах.')
      }})
    ])
  }
})
