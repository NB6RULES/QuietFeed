const pw=require('playwright');
(async()=>{
 for (const [name,engine,ua] of [['android',pw.chromium,'Mozilla/5.0 (Linux; Android 14; Pixel 7 Build/UQ1A; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/141.0.0.0 Mobile Safari/537.36'],['iphone',pw.webkit,'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148']]) {
  const b=await engine.launch(); const c=await b.newContext({viewport:{width:390,height:844},isMobile:name==='android',hasTouch:true,userAgent:ua,locale:'en-GB'});
  const p=await c.newPage();
  try{await p.goto('https://music.youtube.com/',{waitUntil:'domcontentloaded'});await p.waitForTimeout(9000);}catch(e){console.log('PROBE ERR',e.message)}
  const info=await p.evaluate(()=>{const tags={};for(const e of document.querySelectorAll('*'))if(e.tagName.includes('-'))tags[e.tagName.toLowerCase()]=(tags[e.tagName.toLowerCase()]||0)+1;
    return {url:location.href,title:document.title,text:document.body.innerText.slice(0,500),tags:Object.keys(tags).slice(0,60),links:[...document.querySelectorAll('a[href]')].slice(0,15).map(a=>a.getAttribute('href'))}});
  console.log('PROBE',name,JSON.stringify(info));
  const shot=await p.screenshot({type:'jpeg',quality:55}); console.log('SHOT',name,shot.toString('base64'));
  await b.close();
 }
})();
