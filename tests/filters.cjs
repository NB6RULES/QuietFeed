// In-memory site fixtures. No signed-in session or live social request is used.
const { webkit, chromium } = require('playwright');
const fs = require('node:fs');
const assert = require('node:assert/strict');
const script = fs.readFileSync('App/Filters.js','utf8');
const sites = require('../App/Sites.json');
const fixtures = {
  'm.youtube.com': '<main><ytm-pivot-bar-item-renderer id="cut"><a href="/shorts">Shorts</a></ytm-pivot-bar-item-renderer><ytm-ad-slot-renderer id="ad">Ad</ytm-ad-slot-renderer><ytm-rich-item-renderer id="short"><a href="/shorts/abcdefghijk">Funny</a></ytm-rich-item-renderer><ytm-browse id="feed">Home</ytm-browse><ytm-reel-shelf-renderer id="shelf">Shorts</ytm-reel-shelf-renderer><div id="comments">Comments</div><button class="ytp-skip-ad-button" onclick="this.textContent=\'skipped\'">Skip Ad</button><button class="ytp-autonav-toggle-button" aria-checked="true" onclick="this.setAttribute(\'aria-checked\',\'false\')">Autoplay</button></main>',
  'www.instagram.com': '<main><article id="cut"><a href="/reel/abcd/">Reel</a></article><article id="ad"><header><span>Sponsored</span></header>Salad</article><article><header><span>Friend</span></header><p>Sponsored</p></article></main>',
  'm.facebook.com': '<div role="feed"><div role="article" id="cut"><a href="/reel/123">Play</a></div><div role="article" id="ad"><a aria-label="Sponsored">Shop</a></div><div role="article" id="post"><div data-ad-preview="message"><a role="link"><span>Sponsored</span></a></div></div></div>',
  'www.tiktok.com': '<a id="cut" href="/foryou">For You</a><article id="ad"><div data-e2e="video-ad-label">Ad</div></article>',
  'x.com': '<div id="cut" data-testid="trend">Explore</div><div data-testid="cellInnerDiv" id="ad"><div data-testid="placementTracking">Ad</div></div><article data-testid="tweet" id="post"><div data-testid="tweetText"><div dir="ltr"><span>Ad</span></div></div></article>',
  'music.youtube.com': '<a id="cut" href="/samples">Samples</a><ytmusic-statement-banner-renderer id="ad">Ad</ytmusic-statement-banner-renderer>',
  'www.reddit.com': '<a id="cut" href="/r/popular">Popular</a><shreddit-ad-post id="ad">Ad</shreddit-ad-post>'
};
const blocked = ['','/samples','/reels/123/','/reel/123','/foryou','/explore','/r/popular/'];
const keys = ['shorts','samples','reels','reels','foryou','explore','popular'];
(async () => {
  const engine = process.argv[2] === 'chromium' ? chromium : webkit;
  const browser = await engine.launch({executablePath:process.env.TEST_BROWSER});
  try {
    for (const [index, site] of sites.entries()) {
      const errors = [];
      const page = await browser.newPage({viewport:{width:390,height:844},isMobile:true,hasTouch:true});
      page.setDefaultTimeout(4000);
      page.on('pageerror', e => errors.push(e.message));
      const defaults = Object.fromEntries(site.groups.flatMap(g=>g.items.map(r=>[r.id,r.on])));
      if (site.id === 'ytmusic') {
        await page.addInitScript({path:'App/Awake.js'});
        await page.addInitScript({path:'App/MusicTaps.js'});
      }
      await page.addInitScript({content:'void '+script+'('+JSON.stringify(site)+','+JSON.stringify(defaults)+');'});
      await page.route('**/*', async route => {
        if (route.request().resourceType() !== 'document') return route.abort();
        await route.fulfill({contentType:'text/html',body:'<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><body><div id="organic">A normal post</div>'+fixtures[site.domain]+'</body>'});
      });
      const host = 'https://' + site.domain;
      await page.goto(host + (site.id === 'tiktok' ? '/following' : '/'));
      await page.waitForFunction(()=>!!window.quietFeedApply);
      const visible = async (sel,show=true) => {
        const item = page.locator(sel);
        assert.equal(await item.count(),1,site.name+' '+sel);
        await item.waitFor({state:show?'visible':'hidden'});
      };
      const apply = changes => page.evaluate(data=>window.quietFeedApply(data),{...defaults,...changes});
      const go = path => page.evaluate(path=>{
        history.pushState({},'',path);
        dispatchEvent(new Event('popstate'));
      },path);
      if (['youtube','ytmusic'].includes(site.id)) {
        const item = () => page.evaluate(()=>window.quietFeedItem());
        assert.equal(await item(),null);
        await go('/watch?v=abc_-012345&list=ignored');
        assert.equal((await item()).id,'abc_-012345');
        await go('/watch?v=..%2Fbad');
        assert.equal(await item(),null);
        await go('/');
        if (site.id === 'ytmusic') {
          await page.evaluate(()=>document.body.insertAdjacentHTML('beforeend',
            '<ytmusic-player-bar><a href="/watch?v=abcdefghijk"><span class="title">My song</span></a></ytmusic-player-bar>'));
          assert.deepEqual(await item(),{id:'abcdefghijk',title:'My song'});
          await page.evaluate(()=>document.querySelector('ytmusic-player-bar').remove());
          // Send touchscreen input, including a nested target with a delegated
          // click handler. A script-driven .click() would miss hit-test bugs.
          await page.evaluate(()=>{
            document.body.insertAdjacentHTML('beforeend',`
              <ytmusic-app style="display:block;height:1500px">
                <yt-icon-button id="find" style="display:block;padding:16px">Search</yt-icon-button>
                <ytmusic-responsive-list-item-renderer id="song" style="display:block;padding:16px">
                  <span>Song title</span>
                </ytmusic-responsive-list-item-renderer>
                <ytmusic-player-bar style="position:fixed;left:24px;bottom:24px">
                  <button id="play">Play</button>
                </ytmusic-player-bar>
                <button id="library" style="margin-top:1100px">Library</button>
              </ytmusic-app>`);
            window.taps = [];
            document.querySelector('ytmusic-app').addEventListener('click',e=>{
              window.taps.push(e.target.closest('[id]').id);
            });
          });
          assert.equal(await page.locator('#quiet-feed-guard').isVisible(),false);
          assert.equal(await page.locator('#song').evaluate(el=>getComputedStyle(el).cursor),'pointer');
          await page.locator('#find').tap();
          await page.locator('#song span').tap();
          await page.locator('#play').tap();
          await page.locator('#library').tap();
          await page.locator('#play').tap();
          assert.deepEqual(await page.evaluate(()=>window.taps),['find','song','play','library','play']);
          // Simulate a page consuming touchend before WebKit generates a
          // click. Confirm the failure with the switch off, then verify one
          // activation per real touch, including the same control twice.
          await page.evaluate(()=>{
            window.taps = [];
            window.quietFeedDirectTaps = false;
            document.querySelector('ytmusic-app').addEventListener('touchend',e=>{
              if (!e.target.matches('input')) e.preventDefault();
            },{passive:false});
          });
          await page.locator('#play').tap();
          assert.deepEqual(await page.evaluate(()=>window.taps),[]);
          await page.evaluate(()=>{ window.quietFeedDirectTaps = true; });
          await page.locator('#play').tap();
          await page.locator('#play').tap();
          await page.locator('#song span').tap();
          await page.locator('#find').tap();
          await page.waitForTimeout(400);
          assert.deepEqual(await page.evaluate(()=>window.taps),['play','play','song','find']);
          if (engine === chromium) {
            // Use real browser input for gestures that Playwright's tap()
            // cannot produce. Hold and drag must never activate a song.
            const client = await page.context().newCDPSession(page);
            const song = await page.locator('#song').boundingBox();
            const touch = (type,dy=0) => client.send('Input.dispatchTouchEvent',{
              type,touchPoints:type==='touchEnd'?[]:[{x:song.x+36,y:song.y+26+dy}]
            });
            await touch('touchStart');
            await page.waitForTimeout(550);
            await touch('touchEnd');
            await touch('touchStart');
            await touch('touchMove',-18);
            await touch('touchMove',-72);
            await touch('touchEnd');
            await page.waitForTimeout(200);
            assert.deepEqual(await page.evaluate(()=>window.taps),['play','play','song','find']);
            assert.ok(await page.evaluate(()=>scrollY>0));
            await client.detach();
          }
          await page.evaluate(()=>{
            document.querySelector('#song').insertAdjacentHTML('beforeend','<input id="query">');
          });
          await page.locator('#query').tap();
          assert.equal(await page.evaluate(()=>document.activeElement.id),'query');
          await page.evaluate(()=>{ document.querySelector('ytmusic-app').remove(); scrollTo(0,0); });
        }
      } else assert.equal(await page.evaluate(()=>typeof window.quietFeedItem),'undefined');
      await visible('#organic');
      await visible('#cut',false);
      await visible('#ad',false);
      if (await page.locator('#post').count()) await visible('#post');
      await apply({ads:false,[keys[index]]:false});
      await visible('#ad');
      await visible('#cut');
      await apply({});
      await visible('#ad',false);
      await visible('#cut',false);
      for (const r of site.groups.flatMap(g=>g.items)) {
        if (r.css) assert.equal(await page.evaluate(css=>{document.querySelectorAll(css);return true},r.css),true);
      }
      // "Open app" prompts disappear without taking the header or a post with them.
      await page.evaluate(()=>{
        document.body.insertAdjacentHTML('beforeend',`<nav id="tabs"><button id="tabShorts" role="tab">Shorts</button><button id="tabReels" role="tab">Reels</button><button id="tabHome" role="tab">Home</button></nav><header id="bar"><a id="logo" href="/">Logo</a><div id="pill"><a id="openapp" href="#">Open App</a></div><button id="search">Search</button></header>
          <a id="title" href="/watch?v=1">How to open an app on your phone</a>
          <div id="sheet" role="dialog"><p>See this in the app</p><button id="useapp">Open in the app</button><button id="decline">Not now</button></div>`);
        document.getElementById('decline').onclick=()=>{document.getElementById('sheet').remove();document.body.dataset.declined=(+document.body.dataset.declined||0)+1};
      });
      await visible('#openapp',false);
      await visible('#pill',false);
      await visible('#tabShorts',index !== 0);
      await visible('#tabReels',![2,3].includes(index));
      for (const keep of ['#tabHome','#bar','#logo','#search','#title']) await visible(keep);
      await page.waitForFunction(()=>!document.getElementById('sheet'));
      assert.equal(await page.evaluate(()=>document.body.dataset.declined),'1');
      await apply({app:false});
      await visible('#openapp');
      await apply({});
      await visible('#openapp',false);
      if (!index) {
        // One Short in a feed must not take the whole feed with it.
        await page.evaluate(()=>document.body.insertAdjacentHTML('beforeend',`<ytm-tab-renderer id="tab"><ytm-rich-section-renderer id="mixed"><a id="video" href="/watch?v=2">Video</a><a id="oneShort" href="/shorts/aaaaaaaaaaa">Short</a></ytm-rich-section-renderer>
          <ytm-rich-item-renderer id="adItem"><ad-slot-renderer>Ad</ad-slot-renderer></ytm-rich-item-renderer>
          <ytm-video-with-context-renderer id="film"><a href="/watch?v=3">Film</a><badge-shape>Free with ads</badge-shape></ytm-video-with-context-renderer>
          <ytm-video-with-context-renderer id="plain"><a href="/watch?v=4">Why apps are free with ads</a><badge-shape>New</badge-shape></ytm-video-with-context-renderer></ytm-tab-renderer>
          <div id="player"><p>Watch on the <a id="inError" href="vnd.youtube://x">latest YouTube app</a></p></div>`));
        for (const keep of ['#tab','#mixed','#video','#plain','#inError']) await visible(keep);
        for (const gone of ['#oneShort','#adItem','#film']) await visible(gone,false);
        await visible('#short',false);
        await visible('#shelf',false);
        assert.equal(await page.locator('.ytp-skip-ad-button').textContent(),'skipped');
        // Video links leave for the player. Other links stay where they are.
        for (const role of ['browse','player']) {
          const tab = await browser.newPage({viewport:{width:390,height:844}});
          await tab.addInitScript({content:'void '+script+'('+JSON.stringify({...site,role})+','+JSON.stringify(defaults)+');'});
          await tab.route('**/*',route=>route.fulfill({contentType:'text/html',body:'<!doctype html><body><ytm-mobile-topbar-renderer id="head">Head</ytm-mobile-topbar-renderer><div id="player-container-id" style="height:219px"><video></video></div><a id="v" href="/watch?v=9">Video</a><a id="c" href="/@channel">Channel</a>'}));
          await tab.goto('https://m.youtube.com/watch?v=1');
          await tab.waitForFunction(()=>!!window.quietFeedMini);
          // A handled click can navigate away in WebKit. Check the player first.
          assert.match(await tab.evaluate(()=>quietFeedMini(true)),/^-?[\d.]+,[\d.]+$/);
          assert.equal(await tab.locator('#head').isVisible(),false);
          await tab.evaluate(()=>quietFeedMini(false));
          assert.equal(await tab.locator('#head').isVisible(),true);
          const stopped = await tab.evaluate(()=>['v','c'].map(id=>{
            const click = new MouseEvent('click',{bubbles:true,cancelable:true,composed:true});
            // Handled clicks never reach the page.
            let reached = false;
            const el = document.getElementById(id), see = e => { reached = true; e.preventDefault(); };
            el.addEventListener('click',see);
            el.dispatchEvent(click);
            return !reached;
          }));
          assert.deepEqual(stopped,role === 'browse' ? [true,false] : [false,true],role);
          await tab.close();
        }
        // Sponsor segments are skipped once, then left alone.
        const sb = await browser.newPage({viewport:{width:390,height:844}});
        await sb.addInitScript({content:'void '+script+'('+JSON.stringify(site)+','+JSON.stringify(defaults)+');'});
        await sb.route('**/*',route=>route.fulfill({contentType:'text/html',body:'<!doctype html><body><div id="movie_player"><video></video></div>'}));
        await sb.goto('https://m.youtube.com/watch?v=abcdefghijk');
        await sb.waitForFunction(()=>!!window.quietFeedApply);
        const times = await sb.evaluate(()=>{
          const v = document.querySelector('video');
          let t = 12;
          Object.defineProperty(v,'currentTime',{get:()=>t,set:x=>{ t = x; }});
          (globalThis.qfSeg ||= {}).abcdefghijk = [[10,40],[100,130]];
          v.dispatchEvent(new Event('timeupdate'));
          const first = t;
          t = 15;
          v.dispatchEvent(new Event('timeupdate'));
          return [first,t];
        });
        assert.deepEqual(times,[40,15]);
        assert.equal(await sb.evaluate(()=>document.getElementById('quiet-feed-guard').shadowRoot.querySelector('.note').textContent),'Skipped sponsor');
        await sb.close();
        // Hold for 2x, then back. The speed button offers 1.75.
        const hold = await browser.newPage({viewport:{width:390,height:844}});
        await hold.addInitScript({content:'void '+script+'('+JSON.stringify({...site,role:'player'})+','+JSON.stringify(defaults)+');'});
        await hold.route('**/*',route=>route.fulfill({contentType:'text/html',body:'<!doctype html><body><div id="player-container-id" style="height:219px"><div id="movie_player" style="height:219px"><video style="width:100%;height:200px"></video></div></div>'}));
        await hold.goto('https://m.youtube.com/watch?v=abcdefghijk');
        await hold.waitForFunction(()=>!!window.quietFeedApply);
        await hold.evaluate(()=>{ const v=document.querySelector('video'); Object.defineProperty(v,'paused',{get:()=>false}); window.dispatchEvent(new Event('popstate')); });
        await hold.waitForTimeout(300);
        const rates = await hold.evaluate(async ()=>{
          const v=document.querySelector('video'), at=document.getElementById('movie_player');
          const fire=(type)=>at.dispatchEvent(new PointerEvent(type,{bubbles:true,composed:true,isPrimary:true,clientX:100,clientY:100,pointerType:'touch'}));
          v.playbackRate=1.25; fire('pointerdown'); await new Promise(r=>setTimeout(r,600));
          const during=v.playbackRate; fire('pointerup');
          const shadow=document.getElementById('quiet-feed-guard').shadowRoot;
          shadow.querySelector('button.speed').click();
          const offered=[...shadow.querySelectorAll('nav button')].map(b=>b.textContent);
          [...shadow.querySelectorAll('nav button')].find(b=>b.textContent==='1.75×').click();
          return [during,offered.includes('1.75×'),v.playbackRate];
        });
        assert.deepEqual(rates,[2,true,1.75]);
        await hold.close();
        await apply({home:true,autoplay:true,comments:true});
        assert.equal(await page.locator('.ytp-autonav-toggle-button').getAttribute('aria-checked'),'false');
        await visible('#feed',false);
        await visible('#comments',false);
        await go('/feed/subscriptions');
        await visible('#feed');
        await go('/shorts/abcdefghijk?t=10');
        await page.waitForURL('**/watch?v=abcdefghijk&t=10');
        await page.goto('https://accounts.google.com/');
        assert.equal(await page.locator('#quiet-feed-guard').count(),0);
      } else {
        if (index === 2 || index === 3) {
          await page.evaluate(()=>{
            const n=document.getElementById('ad').cloneNode(true);
            n.id='newPost';
            n.removeAttribute('data-quietfeed-hide');
            document.body.append(n);
          });
          await visible('#newPost',false);
          await page.evaluate(()=>{document.getElementById('newPost').textContent='A new organic post'});
          await visible('#newPost');
          await go(index === 2 ? '/direct/inbox/' : '/messages/');
          await visible('#cut');
        }
        await go(blocked[index]);
        await visible('#quiet-feed-guard h1');
        await visible('#organic',false);
        await apply({[keys[index]]:false});
        await visible('#organic');
        await visible('#quiet-feed-guard h1',false);
      }
      assert.deepEqual(errors,[]);
      await page.close();
      console.log(site.name,'passed');
    }
  } finally { await browser.close(); }
})().catch(error=>{console.error(error);process.exitCode=1});
