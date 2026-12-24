import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync,existsSync } from 'node:fs'

test('manifest targets only GTR 4 API 3.5 and all module paths exist',()=>{
  const base=new URL('../',import.meta.url)
  const cfg=JSON.parse(readFileSync(new URL('app.json',base)))
  assert.deepEqual(cfg.runtime.apiVersion,{compatible:'3.5',target:'3.5',minVersion:'3.5'})
  const target=cfg.targets['gtr-4']
  assert.equal(target.designWidth,466)
  assert.deepEqual(target.platforms.map(p=>p.deviceSource).sort(),[7864577,7930112,7930113])
  for(const path of target.module.page.pages.concat([target.module['app-side'].path,target.module.setting.path]))
    assert.ok(existsSync(new URL(path+'.js',base)),path)
  assert.ok(existsSync(new URL('assets/gtr-4/'+cfg.app.icon,base)))
  for(const code of ['device:os.local_storage','data:user.hd.step','data:user.hd.sleep','data:user.hd.calorie','data:user.hd.heart_rate','data:user.hd.workout'])
    assert.ok(cfg.permissions.includes(code),code)
  assert.equal(cfg.permissions.includes('device:os.bg_service'),false)
  assert.equal(cfg.debug,false)
})
