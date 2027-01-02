const {webkit, devices}=require('playwright');
const fs=require('fs');
const site=require('../App/Sites.json').find(x=>x.id==='ytmusic');
const settings=Object.fromEntries(site.groups.flatMap(g=>g.items.map(r=>[r.id,r.on])));
const adRules=require('../App/AdRules.json').map(r=>new RegExp(r.trigger['url-filter'],'i'));
(async()=>{
 const b=await webkit.launch();
 try{
  await Promise.all(['normal','plain'].map(async mode=>{
   const p=await b.newPage({...devices['iPhone 13'],userAgent:'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148',locale:'en-US'});
   p.on('console',e=>{if(e.text().startsWith('MUSIC')) console.log(mode,e.text())});
   p.on('pageerror',e=>console.log(mode,'page error',e.message.slice(0,120)));
   await p.route('**/*',r=>{
    const req=r.request();
    if(req.resourceType()==='media'||req.url().includes('googlevideo.com')||(mode==='normal'&&adRules.some(rule=>rule.test(req.url()))))return r.abort();
    return r.continue();
   });
   if(mode==='normal'){
    await p.addInitScript({path:'App/Awake.js'});
    await p.addInitScript({content:'void '+fs.readFileSync('App/Filters.js','utf8')+'('+JSON.stringify(site)+','+JSON.stringify(settings)+');'});
   }
   await p.addInitScript(()=>{
    for(const type of ['touchstart','touchend','pointerdown','pointerup','mousedown','mouseup','click','tap','focusin']){
     window.addEventListener(type,e=>console.log("MUSIC",type,e.target.nodeName,e.target.id,e.isTrusted),{passive:true,capture:true});
    }
   });
   await p.goto('https://music.youtube.com/',{waitUntil:'domcontentloaded',timeout:35000});
   await p.waitForTimeout(9000);
   const pos=await p.evaluate(()=>{
    console.log("MUSIC",document.title,innerWidth,innerHeight,document.elementsFromPoint(innerWidth*.57,32).map(el=>el.nodeName+'#'+el.id).join(','));
    const btn=[...document.querySelectorAll('[aria-label*="Search" i],ytmusic-search-box,#search-button')].find(e=>e.getClientRects().length&&e.getBoundingClientRect().height);
    const r=btn?.getBoundingClientRect();
    return r?[r.left+r.width/2,r.top+r.height/2]:[innerWidth*.57,32];
   });
   console.log(mode,pos);
   for(let i=0;i<2;i++){
    await p.touchscreen.tap(...pos); await p.waitForTimeout(1100);
    console.log(mode,await p.evaluate(()=>[document.activeElement.nodeName,document.activeElement.id,document.querySelectorAll('input:focus').length]))
   }
   await p.close();
  }))
 }finally{await b.close()}
})()
