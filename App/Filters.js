// Shared by the iPhone and Android apps. Runs in the main frame only. On iPhone
// it has its own content world. Android runs it alongside the page's scripts.
// Configuration is supplied by the native app, never read from the website.
(async function start(site, prefsForSite) {
  'use strict';
  const current = site.id;
  const domain = site.domain.split('.').slice(-2).join('.');
  if (self !== top || location.protocol !== 'https:' ||
      !(location.hostname === domain || location.hostname.endsWith('.' + domain))) return;
  if (!document.documentElement) await new Promise(done => document.addEventListener('DOMContentLoaded',done,{once:true}));
  const prefs = {[current]:prefsForSite};
  const allRules = site.groups.flatMap(group => group.items);
  for (const rule of allRules) if (rule.path) rule.path = new RegExp(rule.path, 'i');
  const commonAds = 'iframe[src*=".doubleclick.net/"],iframe[src*=".googlesyndication.com/"],ins.adsbygoogle,[id^="div-gpt-ad-"]';
  const host = document.createElement('div');
  const style = document.createElement('style');
  // A constructed sheet remains usable on sites with a strict inline style policy.
  let sheet;
  try {
    sheet = new CSSStyleSheet();
    document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
  } catch { sheet = null; }
  const shadow = host.attachShadow({mode:'open'});
  const guard = document.createElement('div');
  const title = document.createElement('h1');
  const message = document.createElement('p');
  const skin = document.createElement('style');
  skin.textContent = `
    :host{all:initial}
    div{position:fixed;inset:0;z-index:2147483647;background:#f5f3fb;color:#1d1638;
      padding:24px;display:flex;flex-direction:column;align-items:center;justify-content:center;
      text-align:center;font:16px/1.4 -apple-system,system-ui,sans-serif}
    div[hidden],span[hidden],button[hidden]{display:none!important}
    button.pip{position:fixed;right:8px;z-index:2147483646;width:44px;height:44px;padding:10px;border:0;border-radius:22px;background:rgba(0,0,0,.55)}
    button.pip svg{display:block;width:24px;height:24px}
    button.speed{position:fixed;z-index:2147483646;height:44px;min-width:52px;padding:0 12px;border:0;border-radius:22px;
      background:rgba(0,0,0,.55);color:#fff;font:600 15px/1 -apple-system,system-ui,sans-serif}
    nav{position:fixed;z-index:2147483647;display:grid;grid-template-columns:repeat(3,64px);gap:2px;padding:4px;
      border-radius:10px;background:#17151c}
    nav[hidden]{display:none!important}
    nav button{height:44px;border:0;border-radius:7px;background:none;color:#fff;font:500 16px/1 -apple-system,system-ui,sans-serif}
    nav button[aria-pressed="true"]{background:#fff;color:#17151c;font-weight:700}
    span{position:fixed;left:50%;bottom:96px;transform:translateX(-50%);z-index:2147483647;pointer-events:none;
      background:#17151c;color:#fff;padding:10px 16px;border-radius:8px;font:600 15px/1.2 -apple-system,system-ui,sans-serif}
    h1{font-size:26px;letter-spacing:-.8px;margin:0}
    p{max-width:300px;margin:10px 0 24px}
    a{display:block;text-decoration:none;background:white;color:#1d1638;
      width:min(100%,320px);border-radius:16px;padding:14px 0;font-weight:600;margin-top:8px}
    a:first-of-type{background:#ff5633;color:#1d1638}
    @media(prefers-color-scheme:dark){div{background:#151025;color:#f5f3fb}}
  `;
  guard.hidden = true;
  guard.append(title,message);
  for (const [label,href] of site.links) {
    const link = document.createElement('a');
    link.textContent = label;
    link.href = location.origin + href;
    guard.append(link);
  }
  if (sheet) {
    const guardStyles = new CSSStyleSheet();
    guardStyles.replaceSync(skin.textContent);
    shadow.adoptedStyleSheets = [guardStyles];
  } else { shadow.append(skin); }
  // iPhone only: a picture in picture button over the full player. It has to be
  // in the page, because iOS only starts it after a tap there.
  const pip = document.createElement('button');
  pip.className = 'pip';
  pip.hidden = true;
  pip.setAttribute('aria-label','Picture in picture');
  {
    const svg = document.createElementNS('http://www.w3.org/2000/svg','svg');
    svg.setAttribute('viewBox','0 0 24 24');
    for (const [x,y,w,h,fill] of [[3,5,18,14,'none'],[12,11,7,6,'#fff']]) {
      const r = document.createElementNS('http://www.w3.org/2000/svg','rect');
      for (const [k,v] of Object.entries({x,y,width:w,height:h,rx:1.5,fill,stroke:'#fff','stroke-width':2})) r.setAttribute(k,v);
      svg.append(r);
    }
    pip.append(svg);
  }
  const canPip = typeof HTMLVideoElement !== 'undefined' && typeof HTMLVideoElement.prototype.webkitSetPresentationMode === 'function';
  pip.addEventListener('click',() => {
    const v = document.querySelector('#movie_player video,video');
    if (!v?.webkitSupportsPresentationMode?.('picture-in-picture')) return;
    v.webkitSetPresentationMode(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture');
  });
  // Every playback speed, 1.75 included, from a button on the player.
  const speeds = [0.25,0.5,0.75,1,1.25,1.5,1.75,2,2.5];
  const speed = document.createElement('button');
  speed.className = 'speed';
  speed.hidden = true;
  const speedMenu = document.createElement('nav');
  speedMenu.hidden = true;
  speedMenu.setAttribute('aria-label','Playback speed');
  let chosen = 1;
  const mainVideo = () => document.querySelector('#movie_player video,.html5-main-video,video');
  const showRate = () => {
    const rate = mainVideo()?.playbackRate || chosen;
    speed.textContent = rate + '×';
    speed.setAttribute('aria-label','Playback speed ' + rate);
    for (const b of speedMenu.children) b.setAttribute('aria-pressed',String(+b.dataset.rate === rate));
  };
  for (const rate of speeds) {
    const b = document.createElement('button');
    b.dataset.rate = rate;
    b.textContent = rate + '×';
    b.addEventListener('click',() => {
      chosen = rate;
      const v = mainVideo();
      if (v) v.playbackRate = rate;
      speedMenu.hidden = true;
      showRate();
    });
    speedMenu.append(b);
  }
  speed.addEventListener('click',() => { speedMenu.hidden = !speedMenu.hidden; showRate(); });
  // YouTube resets the speed for each new video. Keep the one chosen here.
  document.addEventListener('loadedmetadata',e => {
    if (e.target === mainVideo() && chosen !== 1 && !document.querySelector('.ad-showing,.ad-interrupting')) e.target.playbackRate = chosen;
  },true);
  document.addEventListener('ratechange',e => { if (e.target === mainVideo()) showRate(); },true);

  // Press and hold the video for 2× speed, as in the YouTube app.
  const playerArea = '#player-container-id,.player-container,#movie_player';
  if (current === 'youtube') {
    let holdTimer = 0, holding = false, held = 1, holdX = 0, holdY = 0;
    document.addEventListener('pointerdown',e => {
      if (mini || !e.isPrimary || !e.target.closest?.(playerArea) || !mainVideo() || mainVideo().paused) return;
      holdX = e.clientX; holdY = e.clientY;
      holdTimer = setTimeout(() => {
        const v = mainVideo();
        if (!v) return;
        holding = true;
        held = v.playbackRate;
        v.playbackRate = 2;
        clearTimeout(noteTimer);
        note.textContent = '2× speed';
        note.hidden = false;
      },450);
    },true);
    document.addEventListener('pointermove',e => {
      if (!holding && holdTimer && Math.hypot(e.clientX - holdX,e.clientY - holdY) > 12) { clearTimeout(holdTimer); holdTimer = 0; }
    },true);
    const release = e => {
      clearTimeout(holdTimer);
      holdTimer = 0;
      if (!holding) return;
      holding = false;
      const v = mainVideo();
      if (v) v.playbackRate = held;
      note.hidden = true;
      // The finger lifting shouldn't also pause the video or show its controls.
      const swallow = ev => { ev.preventDefault(); ev.stopImmediatePropagation(); };
      for (const type of ['click','touchend','mouseup']) document.addEventListener(type,swallow,{capture:true,once:true});
      setTimeout(() => { for (const type of ['click','touchend','mouseup']) document.removeEventListener(type,swallow,true); },400);
      e?.preventDefault?.();
    };
    document.addEventListener('pointerup',release,true);
    document.addEventListener('pointercancel',release,true);
    document.addEventListener('contextmenu',e => { if (holding || holdTimer) e.preventDefault(); },true);
  }

  function placePip() {
    const box = canPip && current === 'youtube' && site.role === 'player' && !mini && !parked &&
      document.querySelector('#player-container-id,.player-container,#movie_player')?.getBoundingClientRect();
    pip.hidden = !(box && box.height > 80 && document.querySelector('video'));
    if (!pip.hidden) pip.style.top = Math.max(0,box.top) + 8 + 'px';
    const area = current === 'youtube' && site.role === 'player' && !mini && !parked &&
      document.querySelector(playerArea)?.getBoundingClientRect();
    speed.hidden = !(area && area.height > 80 && mainVideo());
    if (speed.hidden) speedMenu.hidden = true;
    else {
      const top = Math.max(0,area.top) + 8;
      speed.style.top = top + 'px';
      speed.style.right = (pip.hidden ? 8 : 60) + 'px';
      speedMenu.style.top = top + 50 + 'px';
      speedMenu.style.right = '8px';
      if (!speedMenu.hidden || !speed.textContent) showRate();
    }
  }
  const note = document.createElement('span');
  note.className = 'note';
  note.hidden = true;
  note.setAttribute('role','status');
  if (current === 'youtube') shadow.append(guard,note,pip,speed,speedMenu);
  else shadow.append(guard);
  document.documentElement.append(style,host);
  host.id = 'quiet-feed-guard';
  const marker = 'data-quietfeed-hide';
  const nagMarker = 'data-quietfeed-app';
  const marked = new Set();
  const feedScopes = {
    youtube: 'ytm-rich-item-renderer,ytm-video-with-context-renderer,ytm-compact-video-renderer,ytm-compact-movie-renderer',
    instagram: 'article,[role="article"]',
    facebook: '[role="article"],article,[data-pagelet^="FeedUnit"],[data-sigil~="m-feed-story"],[data-ft*="top_level_post_id"],[data-type="vscroller"] > div[data-action-id]',
    tiktok: 'article,[data-e2e="recommend-list-item-container"],[data-e2e="search-card-item"]',
    x: '[data-testid="cellInnerDiv"],article[data-testid="tweet"]'
  };
  // Only inspect disclosure labels inside a post. Ordinary post text that
  // mentions ads should not cause an entire thread or feed to disappear.
  const badgeSelectors = {
    youtube: 'badge-shape,ytm-badge,yt-metadata-badge-renderer',
    instagram: 'header span,header a,header [aria-label],a[href*="/ads/"],span[role="link"],[aria-label="Sponsored" i]',
    facebook: 'a[href*="/ads/"],a[href*="ads/about"],[aria-label="Sponsored" i],header span,h3 span,h4 span,span[role="link"],a[role="link"] span,[data-sigil*="sponsored"]',
    tiktok: '[data-e2e="video-ad-label"],[data-e2e="ad-label"],[aria-label="Sponsored" i]',
    x: '[data-testid="promotedIndicator"],[data-testid="User-Name"] span,div[dir="ltr"] > span,[aria-label="Promoted" i]'
  };
  function sponsored(post) {
    const labels = current === 'youtube' ? /^(sponsored|free with ads)$/i : current === 'x' ? /^(ad|promoted|sponsored)$/i : /^(sponsored|paid partnership|promoted|advertisement|ad)$/i;
    for (const el of post.querySelectorAll(badgeSelectors[current])) {
      if (el.closest('[data-testid="tweetText"],[data-ad-preview="message"],blockquote,[data-e2e="video-desc"],[role="comment"]')) continue;
      if (el.matches('[data-testid="promotedIndicator"],[data-e2e="video-ad-label"],[data-e2e="ad-label"],[data-sigil*="sponsored"]')) return true;
      if (labels.test(el.getAttribute('aria-label') || '') || labels.test(el.textContent.trim())) return true;
    }
    return false;
  }
  function inspectPost(post) {
    const p = prefs[current];
    const hide = (p.ads && sponsored(post)) ||
      (p.reels && post.querySelector('a:is([href^="/reel/"],[href^="/reels/"],[href*=".facebook.com/reel/"],[href*=".instagram.com/reel/"])'));
    if (hide) {
      if (!post.hasAttribute(marker)) post.setAttribute(marker,'');
      marked.add(post);
    } else if (marked.delete(post)) post.removeAttribute(marker);
  }
  // Sites push their own apps with buttons and pop-ups whose class names change
  // often, so match the visible label. Every word must come from this list: a
  // post or video title that merely mentions an app does not match.
  const appLabel = /^(?:open|use|get|try|install|download|view|watch|see|continue|switch|go)(?: (?:in|on|to|with|the|our|this|youtube|instagram|facebook|messenger|tiktok|x|twitter|reddit|mobile|free))* app$|^open (?:youtube|instagram|facebook|tiktok|twitter|reddit)$/i;
  const declineLabel = /^(?:not now|no,? thanks|maybe later|stay (?:in|on) (?:the )?(?:browser|web)|(?:continue|keep|stay|view)(?: \w+)? (?:in|on|with|to) (?:the |your )?(?:\w+ )?(?:browser|web|website|safari|chrome))$/i;
  // These also appear in ordinary menus and posts, so they only count in a dialog.
  const closeLabel = /^(?:close|dismiss|cancel|continue)$/i;
  const controls = 'a,button,[role="button"],[role="link"],ytm-button-renderer,yt-button-shape,faceplate-tracker';
  const nags = new Set();
  const declined = new WeakSet();
  const label = el => {
    const text = (el.textContent || '').trim().replace(/\s+/g,' ');
    return text.length > 48 ? '' : text || (el.getAttribute('aria-label') || '').trim();
  };
  function setHidden(el, hide) {
    if (hide) { el.setAttribute(nagMarker,''); nags.add(el); }
    else { el.removeAttribute(nagMarker); nags.delete(el); }
  }
  // Menus often carry no link to match, so find the Shorts or Reels tab by name.
  const feedTab = {youtube:['shorts',/^shorts$/i],ytmusic:['samples',/^samples$/i],instagram:['reels',/^reels$/i],facebook:['reels',/^reels$/i]}[current];
  function inspectTabs() {
    if (!feedTab || !prefs[current][feedTab[0]] || parked) return;
    for (const el of document.querySelectorAll('ytm-pivot-bar-item-renderer,[role="tab"],nav a,nav button,[role="navigation"] a,[class*="pivot-bar-item"]')) {
      if (!el.hasAttribute(nagMarker) && feedTab[1].test(label(el))) setHidden(el,true);
    }
  }
  function inspectAppNags() {
    for (const el of nags) if (!el.isConnected) nags.delete(el);
    inspectTabs();
    if (!prefs[current].app || parked) return;
    for (const el of document.querySelectorAll(controls)) {
      if (el.hasAttribute(nagMarker) || !appLabel.test(label(el))) continue;
      // Leave post text, captions and comments alone.
      if (el.closest('[data-testid="tweetText"],[data-ad-preview="message"],[data-e2e="video-desc"],shreddit-post [slot="text-body"],shreddit-comment,ytm-comment-renderer,#player,#player-container-id,.player-container')) continue;
      // A pop-up can lock scrolling. Use its own decline button where there is one.
      let box = el.parentElement;
      for (let depth = 0; box && box !== document.body && depth < 8; depth++, box = box.parentElement) {
        if (box.textContent.length > 500) break;
        const no = [...box.querySelectorAll(controls)].find(b => b !== el && !b.contains(el) && !el.contains(b) &&
          (declineLabel.test(label(b)) || box.matches('[role="dialog"],[aria-modal="true"]') && !box.querySelector('article,video') && closeLabel.test(label(b))));
        if (!no) continue;
        if (!declined.has(no)) { declined.add(no); no.click(); }
        break;
      }
      // Include wrappers that hold nothing else, so no empty outline is left behind.
      let outer = el;
      const text = el.textContent.trim();
      while (text && outer.parentElement && outer.parentElement !== document.body &&
             outer.parentElement.textContent.trim() === text && outer.parentElement.querySelectorAll('a,button,input,img,video').length <= 1) outer = outer.parentElement;
      setHidden(outer,true);
    }
  }
  let mini = false;
  const pending = new Set();
  let lastRoute = '';
  let parked = false;
  const skipped = new WeakMap();
  const autoButtons = new WeakSet();
  // The app looks up sponsor segments for the open video and leaves them in
  // globalThis.qfSeg. Each one is skipped once. Going back into it is allowed.
  const sponsorDone = new Set();
  let sponsorVideo = '', noteTimer = 0;
  function skipSponsors() {
    if (current !== 'youtube' || parked || !prefs[current].sponsor) return;
    const id = new URLSearchParams(location.search).get('v');
    const list = id && globalThis.qfSeg?.[id];
    if (!list?.length) return;
    if (id !== sponsorVideo) { sponsorVideo = id; sponsorDone.clear(); }
    if (document.querySelector('.ad-showing,.ad-interrupting')) return;
    const v = document.querySelector('#movie_player video,.html5-main-video,video');
    if (!v) return;
    for (const [start,end] of list) {
      const key = start + '-' + end;
      if (sponsorDone.has(key) || v.currentTime < start || v.currentTime >= end - .5) continue;
      sponsorDone.add(key);
      v.currentTime = end;
      note.textContent = 'Skipped sponsor';
      note.hidden = false;
      clearTimeout(noteTimer);
      noteTimer = setTimeout(() => { note.hidden = true; },2200);
    }
  }
  function inspectPlayback() {
    skipSponsors();
    const p = prefs[current];
    if (parked || marked.size || p.reels || p.ads) {
      for (const v of document.querySelectorAll('video')) {
        if (!v.paused && (parked || v.closest('['+marker+']') || (p.ads && v.closest('ytd-ad-slot-renderer,ytm-ad-slot-renderer,shreddit-ad-post,[data-testid="placementTracking"]')))) v.pause();
      }
    }
    if (current === 'youtube') placePip();
    if (!['youtube','ytmusic'].includes(current) || parked) return;
    if (p.skip) {
      // Some ads have no Skip button. Move those to their end.
      for (const v of document.querySelectorAll('.ad-showing video,.ad-interrupting video')) {
        if (Number.isFinite(v.duration) && v.duration > 0 && v.duration - v.currentTime > .3) v.currentTime = v.duration - .1;
      }
      const selector = '.ytp-skip-ad-button,.ytp-ad-skip-button,.ytp-ad-skip-button-modern,.ytp-ad-skip-button-slot button,ytm-skip-ad-button-renderer button,.ad-showing button[aria-label^="Skip Ad" i]';
      for (const b of document.querySelectorAll(selector)) {
        if (!b.getClientRects().length || b.matches(':disabled,[aria-disabled="true"]') || getComputedStyle(b).visibility === 'hidden') {
          skipped.delete(b);
          continue;
        }
        if (Date.now() - (skipped.get(b) || 0) > 3000) {
          skipped.set(b,Date.now());
          b.click();
          break;
        }
      }
    }
    if (p.autoplay) {
      for (const control of document.querySelectorAll('.ytp-autonav-toggle-button,[aria-label*="Autoplay" i][aria-checked],ytm-autonav-toggle-button-renderer [aria-pressed]')) {
        if (!control.matches('[aria-checked="true"],[aria-pressed="true"]')) autoButtons.delete(control);
        else if (!autoButtons.has(control)) {
          autoButtons.add(control);
          control.click();
        }
      }
    }
  }
  function apply() {
    lastRoute = location.pathname + location.search;
    const path = location.pathname;
    const p = prefs[current];
    const active = allRules.filter(r => p[r.id]);
    const css = ['['+marker+'],['+nagMarker+']{display:none!important}'];
    // Music delegates taps from custom elements. Tell WebKit these controls
    // are clickable without consuming touch events or blocking scroll/zoom.
    if (current === 'ytmusic') {
      css.push('ytmusic-responsive-list-item-renderer,ytmusic-two-row-item-renderer,ytmusic-play-button-renderer,ytmusic-player-bar button,tp-yt-paper-icon-button,yt-icon-button,[role="button"],[role="tab"],a[href]{cursor:pointer;touch-action:manipulation}');
    }
    if (p.ads) css.push(commonAds+'{display:none!important}');
    const homePage = current === 'youtube' ? path === '/' && !location.search.includes('search_query=') : true;
    const messaging = /^\/(?:direct|messag(?:es|ing)|inbox|chat)(?:\/|$)/.test(path);
    for (const r of active) {
      if (!r.css || (r.id === 'home' && (!homePage || !r.path.test(path)))) continue;
      if (messaging && ['reels','stories'].includes(r.id)) continue;
      if (r.id === 'limit' && !/^\/(feed\/|results|$)/.test(path)) continue;
      if (r.id === 'suggest' && !/^\/(home\/?)?$/.test(path)) continue;
      if (r.id === 'related' && path !== '/watch') continue;
      // Keep ordinary selectors working in browsers without :has().
      const selector = CSS.supports('selector(:has(a))') ? r.css : r.css.split(/,(?![^()]*\))/).filter(s=>!s.includes(':has(')).join(',');
      if (selector) css.push(selector+'{display:none!important}');
    }
    let blocked = active.find(r => r.path?.test(path) && r.id !== 'home');
    if (current === 'facebook' && blocked?.id === 'watch' && new URLSearchParams(location.search).has('v')) blocked = null;
    if (current === 'youtube' && blocked?.id === 'shorts') {
      const id = path.split('/')[2];
      if (/^[a-z0-9_-]{11}$/i.test(id || '')) {
        const target = new URL('/watch',location.origin);
        target.searchParams.set('v',id);
        const time = new URLSearchParams(location.search).get('t');
        if (time) target.searchParams.set('t',time);
        location.replace(target.href);
      }
    }
    parked = !!blocked;
    guard.hidden = !parked;
    if (current === 'ytmusic') host.hidden = !parked;

    if (parked) {
      title.textContent = blocked.label.replace(/^Hide /,'') + ' paused';
      message.textContent = 'You turned this off. Open the Quiet Feed menu if you want it back.';
      css.push('html,body{overflow:hidden!important}body{visibility:hidden!important}');
    }
    if (site.role === 'player' && !mini) css.push('ytm-home-logo{visibility:hidden!important}');
    if (mini) css.push('ytm-mobile-topbar-renderer,ytm-pivot-bar-renderer{display:none!important}html,body{overflow:hidden!important}ytm-app,#app{padding-top:0!important}#player-container-id,.player-container{position:fixed!important;top:0!important;left:0!important;width:100vw!important;height:56.25vw!important;z-index:2147483000!important;transform:none!important}');
    if (sheet) sheet.replaceSync(css.join('\n'));
    else style.textContent = css.join('\n');
    for (const el of marked) el.removeAttribute(marker);
    marked.clear();
    for (const el of [...nags]) setHidden(el,false);
    pending.clear();
    if (feedScopes[current] && !messaging && !parked && (p.ads || p.reels)) {
      document.querySelectorAll(feedScopes[current]).forEach(inspectPost);
    }
    inspectAppNags();
    inspectPlayback();
  }

  // Check new and recycled feed cards only, including in-page navigation.
  let queued = false;
  function refresh() {
    queued = false;
    if (!host.isConnected) document.documentElement.append(host);
    if (!style.isConnected) document.documentElement.append(style);
    if (lastRoute !== location.pathname + location.search) return apply();
    for (const post of marked) if (!post.isConnected) marked.delete(post);
    for (const post of pending) if (post.isConnected) inspectPost(post);
    pending.clear();
    inspectAppNags();
    inspectPlayback();
  }
  function schedule() {
    if (!queued) { queued = true; setTimeout(refresh,100); }
  }
  const observer = new MutationObserver(changes => {
    const scope = feedScopes[current];
    const p = prefs[current];
    if (scope && !parked && (p.ads || p.reels) && !/^\/(direct|messages|messaging|inbox|chat)(\/|$)/.test(location.pathname)) {
      for (const change of changes) {
        const parent = change.target.nodeType === 1 ? change.target : change.target.parentElement;
        const post = parent?.closest(scope);
        if (post) pending.add(post);
        for (const node of change.addedNodes) {
          if (node.nodeType !== 1) continue;
          if (node.matches(scope)) pending.add(node);
          node.querySelectorAll(scope).forEach(card => pending.add(card));
        }
      }
    }
    schedule();
  });
  // YouTube runs in two views, so a video can keep playing in a corner while
  // you browse. The app opens these addresses itself. They never load.
  if (current === 'youtube' && site.role) window.addEventListener('click',e => {
    const a = e.composedPath().find(n => n.tagName === 'A' && n.href);
    if (!a || e.defaultPrevented) return;
    const to = new URL(a.href);
    if (to.protocol !== 'https:' || !(to.hostname === domain || to.hostname.endsWith('.'+domain))) return;
    const watch = to.pathname === '/watch';
    if (watch === (site.role === 'player')) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    location.href = 'quietfeed://' + (watch ? 'watch' : 'browse') + to.pathname + to.search;
  },true);
  /** Leaves only the video showing, and says where it is. */
  globalThis.quietFeedMini = on => {
    mini = on;
    apply();
    placePip();
    if (on) scrollTo(0,0);
    const box = [...document.querySelectorAll('#player-container-id,.player-container,#movie_player,video')].map(e => e.getBoundingClientRect()).find(r => r.width > innerWidth * .9 && r.height > 80);
    return box ? box.top + ',' + Math.min(box.height,box.width * 9 / 16) : '0,' + innerWidth * 9 / 16;
  };
  // Return an ID, never a page-supplied URL or downloader arguments.
  if (current === 'youtube' || current === 'ytmusic') globalThis.quietFeedItem = () => {
    const music = current === 'ytmusic';
    const watch = url => {
      if (url?.origin !== location.origin || url.pathname !== '/watch') return null;
      const id = url.searchParams.get('v');
      return /^[a-zA-Z0-9_-]{11}$/.test(id || '') ? id : null;
    };
    // The Music player can keep playing after you leave its watch page.
    const link = music && document.querySelector('ytmusic-player-bar a[href*="/watch?"]');
    const id = (link && watch(new URL(link.href))) || watch(new URL(location.href));
    if (!id) return null;
    const title = (music && document.querySelector('ytmusic-player-bar .title')?.textContent)
      || document.title.replace(/ - YouTube( Music)?$/,'');
    return {id,title:title.trim().slice(0,160) || id};
  };
  globalThis.quietFeedToggle = () => {
    const v = document.querySelector('#movie_player video,video');
    if (!v) return 'paused';
    const play = v.paused;
    if (play) v.play(); else v.pause();
    return play ? 'playing' : 'paused';
  };
  globalThis.quietFeedApply = next => {
    prefs[current] = next;
    apply();
  };
  apply();
  observer.observe(document.documentElement,{childList:true,subtree:true,attributes:true,attributeFilter:['href','aria-label','aria-checked','aria-pressed','disabled','aria-disabled'],characterData:!!feedScopes[current]});
  for (const event of ['popstate','pageshow','yt-navigate-finish']) window.addEventListener(event,schedule,true);
  document.addEventListener('timeupdate',skipSponsors,true);
  document.addEventListener('play',e => {
    if (parked && e.target instanceof HTMLMediaElement) e.target.pause();
    else schedule();
  },true);
  setInterval(() => {
    if (!document.hidden && (lastRoute !== location.pathname + location.search || current === 'youtube' && prefs.youtube.skip && document.querySelector('.ad-showing,ytm-skip-ad-button-renderer'))) schedule();
  },750);
})
