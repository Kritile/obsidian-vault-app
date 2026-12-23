import test from 'node:test'
import assert from 'node:assert/strict'
import { pageWindow, shortLabel, centerBounds } from '../shared/layout.js'
test('paged lists show only three items and clamp stale page indices',()=>{
  const values=Array.from({length:8},(_,i)=>i)
  assert.deepEqual(pageWindow(values,9),{page:2,pages:3,items:[6,7]})
  assert.deepEqual(pageWindow(values,-1),{page:0,pages:3,items:[0,1,2]})
  assert.deepEqual(pageWindow([],1),{page:0,pages:1,items:[]})
})
test('clip label avoids splitting a Unicode surrogate pair',()=>{
  assert.equal(shortLabel('abc🚀def',5),'abc🚀…')
})
test('round-centered boxes fit inside 466 px watch mask',()=>{
  for(const [y,h,desired] of [[43,42,320],[108,64,350],[187,70,380],[269,70,370],[360,52,300],[382,42,250]]){
    const b=centerBounds(y,h,desired)
    assert.ok(b.x>=0 && b.w>0 && b.x+b.w<=466)
    for(const x of [b.x,b.x+b.w]){
      for(const yy of [b.y,b.y+b.h]) assert.ok(Math.hypot(x-233,yy-233)<=231)
    }
  }
})
