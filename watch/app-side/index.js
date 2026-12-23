import { BaseSideService } from '@zeppos/zml/base-side'
import { readPairing, publicConfig, syncBridge } from '../shared/bridge.js'

AppSideService(BaseSideService({
  onRequest(req,res){
    // Token remains in Zepp SettingsStorage; never send it over BLE or log it.
    const pairing=readPairing(settings.settingsStorage)
    if(req && req.method==='config'){
      res(null,publicConfig(pairing))
      return
    }
    if(req && req.method==='sync'){
      syncBridge(pairing,req.params,fetch).then(result=>res(null,result))
        .catch(()=>res(null,{ok:false,error:'Ошибка моста. Очередь сохранена'}))
      return
    }
    res(null,{ok:false,error:'Неизвестный запрос'})
  }
}))
