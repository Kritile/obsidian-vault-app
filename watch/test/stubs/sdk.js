export const widgets=[]
export const storage=new Map()
export const widget={TEXT:'TEXT',BUTTON:'BUTTON'}
export const align={CENTER_H:0,CENTER_V:0}
export const text_style={ELLIPSIS:1,WRAP:2}
export function createWidget(kind,props){
  const element={kind,props}
  widgets.push(element)
  return element
}
export function deleteWidget(element){
  const i=widgets.indexOf(element)
  if(i>=0) widgets.splice(i,1)
}
export class LocalStorage {
  getItem(key,fallback){return storage.has(key)?storage.get(key):fallback}
  setItem(key,value){storage.set(key,value)}
}
export const BasePage=value=>value
export const BaseApp=value=>value
export const BaseSideService=value=>value
export const setTimeout=globalThis.setTimeout
export const clearTimeout=globalThis.clearTimeout
export function queryPermission({permissions}){return permissions.map(()=>2)}
export class Step{getCurrent(){return 1234}}
export class Sleep{getInfo(){return {totalTime:420}}}
export class Calorie{getCurrent(){return 876}}
export class HeartRate{getToday(){return [0,72,74,0]}}
export class Workout{getHistory(){return [{startTime:1767225600,duration:900}]}}
export class Time {
  getTime(){return Date.parse('2026-12-24T05:30:01Z')}
  getFullYear(){return 2026}
  getMonth(){return 12}
  getDate(){return 24}
}
