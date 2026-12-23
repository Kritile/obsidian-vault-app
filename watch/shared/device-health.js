import { Step, Sleep, Calorie, HeartRate, Workout, Time } from '@zos/sensor'
import { queryPermission } from '@zos/app'

const permissions=[
  'data:user.hd.step','data:user.hd.sleep','data:user.hd.calorie','data:user.hd.heart_rate','data:user.hd.workout'
]
function safe(read) {
  try {return read()} catch (_) {return undefined}
}
function pad(n){return ('0'+n).slice(-2)}
export function captureDeviceHealth(){
  const time=new Time()
  // The documented sensor gives date in device-local timezone and UTC epoch ms.
  const observedAt=new Date(time.getTime()).toISOString()
  const date=time.getFullYear()+'-'+pad(time.getMonth())+'-'+pad(time.getDate())
  const authorized=safe(()=>queryPermission({permissions})) || []
  const read=(index,fn)=>authorized[index]===2 ? safe(fn) : undefined
  return {
    date,observedAt,
    steps:read(0,()=>new Step().getCurrent()),
    sleepMinutes:read(1,()=>{
      const info=new Sleep().getInfo()
      return info && info.totalTime
    }),
    calories:read(2,()=>new Calorie().getCurrent()),
    heartRate:read(3,()=>{
      // Last valid minute today. getLast alone can be yesterday's reading.
      // No new measurement or continuously-running sensor is requested.
      const values=new HeartRate().getToday()
      if(!Array.isArray(values)) return undefined
      for(let i=values.length-1;i>=Math.max(0,values.length-1440);i--){
        if(typeof values[i]==='number' && values[i]>=20 && values[i]<=255) return values[i]
      }
      return undefined
    }),
    workouts:read(4,()=>{
      const history=new Workout().getHistory()
      if(!Array.isArray(history)) return undefined
      return history.slice(0,200).map(w=>({startTime:w.startTime,durationSeconds:w.duration}))
    })
  }
}
