// iPhone only, installed before Music registers its own touch handlers.
// A short stationary touch on a Music control gets one click, without waiting
// for WebKit to convert the touch or letting Music also turn it into a tap.
(() => {
  if (self !== top || location.origin !== 'https://music.youtube.com') return;

  const targets = [
    'a[href]', 'button', '[role="button"]', '[role="link"]', '[role="tab"]',
    '[role="menuitem"]', 'yt-icon-button', 'tp-yt-paper-icon-button',
    'ytmusic-chip-cloud-chip-renderer', 'ytmusic-play-button-renderer',
    'ytmusic-responsive-list-item-renderer', 'ytmusic-two-row-item-renderer',
    'ytmusic-player-queue-item', 'ytmusic-guide-entry-renderer',
    'ytmusic-menu-service-item-renderer', 'ytmusic-menu-navigation-item-renderer'
  ].join(',');
  const excluded = 'input,textarea,select,label,[contenteditable],[role="slider"],[disabled],[aria-disabled="true"],[inert],video';
  let finger;
  const cancel = () => { finger = null; };
  const listen = (name, fn, passive = true) =>
    window.addEventListener(name, fn, {capture:true, passive});
  listen('touchstart', e => {
    cancel();
    if (globalThis.quietFeedDirectTaps === false || !e.isTrusted || e.touches.length !== 1 || e.defaultPrevented) return;
    const element = e.target;
    if (!element.closest?.('ytmusic-app') || element.closest(excluded)) return;
    const control = element.closest(targets);
    if (!control) return;
    const link = element.closest('a[href]');
    if (link && link.origin !== location.origin) return;
    const t = e.touches[0];
    finger = {element,control,id:t.identifier,x:t.clientX,y:t.clientY,time:e.timeStamp};
  });
  const moved = t => !t || t.identifier !== finger.id ||
    Math.hypot(t.clientX - finger.x, t.clientY - finger.y) > 10;
  listen('touchmove', e => {
    if (finger && (e.touches.length !== 1 || moved(e.touches[0]))) cancel();
  });
  for (const name of ['touchcancel','scroll','contextmenu','pagehide','click','tap']) listen(name,cancel);
  listen('touchend', e => {
    if (!finger) return;
    const t = e.changedTouches[0];
    const {element,control,time} = finger;
    const shortTap = e.isTrusted && e.cancelable && !e.defaultPrevented &&
      e.touches.length === 0 && !moved(t) && e.timeStamp - time < 450;
    cancel();
    if (!shortTap || !element.isConnected || element.closest(excluded)) return;
    const hit = document.elementFromPoint(t.clientX,t.clientY);
    if (!hit || hit.closest(targets) !== control) return;
    e.preventDefault();
    e.stopImmediatePropagation();
    element.dispatchEvent(new MouseEvent('click', {
      bubbles:true, cancelable:true, composed:true, view:window, detail:1,
      clientX:t.clientX, clientY:t.clientY, screenX:t.screenX, screenY:t.screenY
    }));
  },false);
})();
