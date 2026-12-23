// YouTube and YouTube Music pause when the page is hidden. These pages always
// look visible, so a video or song keeps playing with the screen off, in
// picture in picture, or with Quiet Feed in the background.
(() => {
  for (const [key,value] of [['hidden',false],['webkitHidden',false],['visibilityState','visible'],['webkitVisibilityState','visible']]) {
    try { Object.defineProperty(document,key,{get:() => value,configurable:true}); } catch {}
  }
  const stop = e => { if (e.target === document || e.target === window) e.stopImmediatePropagation(); };
  for (const type of ['visibilitychange','webkitvisibilitychange','pagehide','freeze','blur']) window.addEventListener(type,stop,true);
})();
