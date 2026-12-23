export const DIAMETER=466
export function shortLabel(value,max=22){
  const chars=Array.from(String(value))
  return chars.length<=max?chars.join(''):chars.slice(0,max-1).join('')+'…'
}
export function pageWindow(array,requested,size=3){
  const pages=Math.max(1,Math.ceil(array.length/size))
  const page=Math.min(pages-1,Math.max(0,Number.isFinite(requested)?Math.floor(requested):0))
  return {page,pages,items:array.slice(page*size,(page+1)*size)}
}
export function centerBounds(y,h,desired){
  const r=230, middle=DIAMETER/2
  const dy=Math.max(Math.abs(y-middle),Math.abs(y+h-middle))
  const half=Math.floor(Math.sqrt(Math.max(0,r*r-dy*dy)))
  const w=Math.min(desired,half*2)
  return {x:Math.floor((DIAMETER-w)/2),y,w,h}
}
