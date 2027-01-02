const {webkit, devices}=require('playwright');
const fs=require('fs');
const site=require('../App/Sites.json').find(x=>x.id==='ytmusic');
const settings=Object.fromEntries(site.groups.flatMap(g=>g.items.map(r=>[r.id,r.on])));
const adRules=require('../App/AdRules.json').map(r=>new RegExp(r.trigger['url-filter'],'i'));
(async()=>{
 const b=await webkit.launch();
 try{
  await Promise.all(['normal','missing','direct'].map(async mode=>{
   const p=await b.newPage({...devices['iPhone 13'],userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148',locale:'en-US',serviceWorkers:'block'});
   p.on('console',e=>{if(e.text().startsWith('MUSIC')) console.log(mode,e.text())});
   p.on('pageerror',e=>console.log(mode,'page error',e.message.slice(0,120)));
   await p.route('**/*',r=>{
    const req=r.request();
    if(req.resourceType()==='media'||req.url().includes('googlevideo.com')||adRules.some(rule=>rule.test(req.url())))return r.abort();
    if(/youtubei\/v1\/(player|next|browse|search)/.test(req.url()))console.log(mode,"MUSIC UI",new URL(req.url()).pathname);
    return r.continue();
   });
   await p.addInitScript({path:'App/Awake.js'});
   await p.addInitScript({content:'void '+fs.readFileSync('App/Filters.js','utf8')+'('+JSON.stringify(site)+','+JSON.stringify(settings)+');'});
   await p.addInitScript(mode=>{
    for(const type of ['touchstart','touchend','pointerdown','pointerup','mousedown','mouseup','click','tap','focusin']){
     window.addEventListener(type,e=>{
       console.log("MUSIC",type,e.target.nodeName,e.target.id,e.isTrusted);
       if(type==='touchend') setTimeout(()=>console.log('MUSIC touchend cancelled',e.defaultPrevented),0);
     },{passive:true,capture:true});
    }
    if(mode==='missing')window.addEventListener('touchend',e=>e.preventDefault(),{passive:false,capture:true});
    if(mode==='direct')window.addEventListener('touchend',e=>{e.preventDefault();e.stopImmediatePropagation();e.target.dispatchEvent(new MouseEvent('click',{bubbles:true,composed:true,cancelable:true,view:window,detail:1,clientX:e.changedTouches[0].clientX,clientY:e.changedTouches[0].clientY}))},{passive:false,capture:true});
   },mode);
   await p.goto('https://music.youtube.com/',{waitUntil:'domcontentloaded',timeout:40000});
   await p.waitForTimeout(8500);
   const report = async ()=>console.log(mode,"MUSIC check",await p.evaluate(()=>[location.pathname,document.activeElement.nodeName,document.querySelectorAll('input:focus').length,document.querySelectorAll('ytmusic-two-row-item-renderer').length,document.querySelectorAll('ytmusic-player-bar .title:not(:empty)').length]));
   await report();
   for(const name of ['chip','play','menu','search']){
    const pos=await p.evaluate(name=>{
     const sel={chip:'ytmusic-chip-cloud-chip-renderer,yt-chip-cloud-chip-renderer,ytmusic-chip-cloud-renderer a',play:'ytmusic-two-row-item-renderer ytmusic-play-button-renderer,ytmusic-responsive-list-item-renderer ytmusic-play-button-renderer',menu:'ytmusic-two-row-item-renderer ytmusic-menu-renderer,ytmusic-responsive-list-item-renderer ytmusic-menu-renderer',search:'#search-button,[aria-label="Search"],ytmusic-search-box'}[name];
     const btn=[...document.querySelectorAll(sel)].find(e=>{const r=e.getBoundingClientRect();return r.width&&r.height&&r.x>=0&&r.right<=innerWidth&&r.y>0&&r.bottom<innerHeight});
     const r=btn?.getBoundingClientRect();
     const xy=r?[r.x+r.width/2,r.y+r.height/2]:name==='search'?[innerWidth*.57,32]:name==='chip'?[55,123]:null;
     if(xy)console.log('MUSIC hit',name,document.elementsFromPoint(...xy).map(e=>e.tagName+'#'+e.id).slice(0,14).join('>'));
     return xy
    },name);
    if(!pos){console.log(mode,'MUSIC absent',name);continue}
    await p.touchscreen.tap(...pos);await p.waitForTimeout(1900); await report();
    if(name==='menu')await p.keyboard.press('Escape');
   }
   await p.close();
  }))
 }finally{await b.close()}
})()
