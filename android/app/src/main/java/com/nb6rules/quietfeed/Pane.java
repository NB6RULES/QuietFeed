package com.nb6rules.quietfeed;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Bitmap;
import android.net.Uri;
import android.view.MotionEvent;
import android.view.View;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.webkit.ScriptHandler;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;
import java.io.ByteArrayInputStream;
import java.util.List;
import java.util.Set;
import java.util.regex.Pattern;
import org.json.JSONArray;

/** One site, filling the screen. */
@SuppressLint({"SetJavaScriptEnabled", "ViewConstructor"})
final class Pane extends WebView {
    interface Host {
        /** "watch", "browse" and "leave" requests from a YouTube view. */
        void command(Pane pane, String kind, String path);
        void external(Uri link);
        void address(Pane pane, String host);
        void failed(Pane pane, String reason);
        void loaded(Pane pane);
        void sampled(Pane pane, int top, int bottom);
        void gone(Pane pane);
        void pulling(float amount);
        void fullscreen(View view, WebChromeClient.CustomViewCallback done);
        boolean choose(ValueCallback<Uri[]> result, WebChromeClient.FileChooserParams params);
    }
    private static final Set<String> SIGN_IN = Set.of("accounts.google.com", "consent.google.com", "www.google.com",
        "accountscenter.instagram.com", "www.facebook.com", "m.facebook.com", "twitter.com", "www.twitter.com", "youtu.be");
    private static Pattern ads;

    final Site site;
    private final Store store;
    private final Host host;
    private final String filters, model, awake;
    /** The YouTube view that keeps playing while you browse in the other one. */
    final boolean player;
    private ScriptHandler handler;
    private String applied = "";
    private volatile boolean blockAds, blockApps;
    private static volatile boolean blockWorkerAds;
    private float startY, pull;
    private boolean atTop;

    Pane(Context context, Site site, Store store, Host host, boolean player) {
        super(context);
        this.site = site;
        this.store = store;
        this.host = host;
        this.player = player;
        String role = !site.id.equals("youtube") ? "" : player ? "\"role\":\"player\"," : "\"role\":\"browse\",";
        model = "{" + role + site.json.substring(1);
        filters = Site.asset(context, "Filters.js");
        awake = site.root().equals("youtube.com") ? Site.asset(context, "Awake.js") + "\n" : "";
        if (ads == null) {
            ads = adPattern(context);
            // Requests from a site's background worker skip shouldInterceptRequest below.
            android.webkit.ServiceWorkerController.getInstance().setServiceWorkerClient(new android.webkit.ServiceWorkerClient() {
                @Override public WebResourceResponse shouldInterceptRequest(WebResourceRequest request) {
                    return blockWorkerAds ? blocked(request) : null;
                }
            });
        }
        WebSettings settings = getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        // The tap that opened the video happened in the other view.
        if (player) settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        setWebViewClient(new Client());
        setWebChromeClient(new Chrome());
        configure();
    }

    private static Pattern adPattern(Context context) {
        try {
            JSONArray rules = new JSONArray(Site.asset(context, "AdRules.json"));
            StringBuilder all = new StringBuilder();
            for (int i = 0; i < rules.length(); i++)
                all.append(i == 0 ? "" : "|").append("(?:").append(rules.getJSONObject(i).getJSONObject("trigger").getString("url-filter")).append(')');
            return Pattern.compile(all.toString(), Pattern.CASE_INSENSITIVE);
        } catch (Exception error) { throw new IllegalStateException("AdRules.json", error); }
    }

    private String script() { return awake + "void " + filters + "(" + model + "," + applied + ");"; }

    /** Applies the saved filters to this page and every page after it. */
    void configure() {
        String next = store.json(site);
        if (next.equals(applied)) return;
        applied = next;
        blockAds = blockWorkerAds = store.on(site, "ads");
        blockApps = store.on(site, "app");
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            if (handler != null) handler.remove();
            handler = WebViewCompat.addDocumentStartJavaScript(this, script(),
                Set.of("https://" + site.root(), "https://*." + site.root()));
        }
        if (getUrl() != null) evaluateJavascript("globalThis.quietFeedApply?.(" + applied + ")", null);
    }

    private static WebResourceResponse blocked(WebResourceRequest request) {
        return !ads.matcher(request.getUrl().toString()).find() ? null
            : new WebResourceResponse("text/plain", "utf-8", 403, "Blocked", null, new ByteArrayInputStream(new byte[0]));
    }

    /** Reads the colours at the top and bottom edges of the page. */
    void sample() {
        evaluateJavascript("(()=>{const at=y=>{for(let e=document.elementFromPoint(innerWidth/2,y);e;e=e.parentElement){"
            + "const c=getComputedStyle(e).backgroundColor.match(/[\\d.]+/g);if(c&&(c.length<4||+c[3]>.5))return c.slice(0,3).map(Math.round).join()}return ''};"
            + "return at(2)+'|'+at(innerHeight-2)})()", result -> {
            String[] sides = result == null ? new String[0] : result.replace("\"", "").split("\\|", -1);
            if (sides.length != 2 || getUrl() == null) return;
            int plain = new Ui(getContext()).backdrop;
            host.sampled(this, color(sides[0], plain), color(sides[1], plain));
        });
    }
    private static int color(String text, int plain) {
        try {
            String[] rgb = text.split(",");
            return android.graphics.Color.rgb(Integer.parseInt(rgb[0]), Integer.parseInt(rgb[1]), Integer.parseInt(rgb[2]));
        } catch (RuntimeException error) { return plain; }
    }
    private void sampleSoon() { for (int wait : new int[]{150, 900, 2500}) postDelayed(this::sample, wait); }

    @Override public android.view.WindowInsets onApplyWindowInsets(android.view.WindowInsets insets) {
        return super.onApplyWindowInsets(android.os.Build.VERSION.SDK_INT >= 30 ? android.view.WindowInsets.CONSUMED : insets.consumeSystemWindowInsets());
    }

    // Pull down at the top of the page to refresh. Chromium reports overscroll
    // only when nothing inside the page can scroll any further.
    @Override protected void onOverScrolled(int x, int y, boolean clampedX, boolean clampedY) {
        super.onOverScrolled(x, y, clampedX, clampedY);
        if (clampedY && y == 0) atTop = true;
    }
    @SuppressLint("ClickableViewAccessibility")
    @Override public boolean onTouchEvent(MotionEvent event) {
        boolean handled = super.onTouchEvent(event);
        if (player) return handled;
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN -> { atTop = false; pull = 0; startY = event.getY(); }
            case MotionEvent.ACTION_POINTER_DOWN -> { atTop = false; pull = 0; host.pulling(0); }
            case MotionEvent.ACTION_MOVE -> {
                if (!atTop || getScrollY() > 0) { startY = event.getY(); if (pull > 0) { pull = 0; host.pulling(0); } }
                else { pull = (event.getY() - startY) / getResources().getDisplayMetrics().density / 130; host.pulling(Math.max(0, pull)); }
            }
            case MotionEvent.ACTION_UP -> { if (pull >= 1) reload(); else host.pulling(0); pull = 0; }
            case MotionEvent.ACTION_CANCEL -> { pull = 0; host.pulling(0); }
            default -> { }
        }
        return handled;
    }

    private final java.util.Map<String, String> segments = new java.util.concurrent.ConcurrentHashMap<>();
    private final Set<String> asking = java.util.concurrent.ConcurrentHashMap.newKeySet();

    /** Fetches the open video's sponsor segments, then hands them to the page script. */
    private void lookUpSponsors(String url) {
        Uri to = Uri.parse(url);
        if (!site.id.equals("youtube") || !store.on(site, "sponsor") || !"/watch".equals(to.getPath()) || to.isOpaque()) return;
        String id = to.getQueryParameter("v");
        if (id == null || !id.matches("[A-Za-z0-9_-]{11}")) return;
        String known = segments.get(id);
        if (known != null) { give(id, known); return; }
        if (!asking.add(id)) return;
        new Thread(() -> {
            String found = Sponsors.find(id);
            asking.remove(id);
            if (found == null) return;
            segments.put(id, found);
            post(() -> give(id, found));
        }, "sponsors").start();
    }
    private void give(String id, String list) {
        evaluateJavascript("(globalThis.qfSeg ||= {})['" + id + "'] = " + list, null);
    }

    private static String path(Uri url) {
        return url.getEncodedPath() + (url.getEncodedQuery() == null ? "" : "?" + url.getEncodedQuery());
    }

    private static boolean pushesApp(String host) {
        return Set.of("apps.apple.com", "itunes.apple.com", "play.google.com", "app.adjust.com").contains(host)
            || host.endsWith(".app.link") || host.endsWith(".onelink.me") || host.endsWith(".app.goo.gl") || host.endsWith(".page.link");
    }

    private final class Client extends WebViewClient {
        @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            if (!request.isForMainFrame()) return false;
            Uri url = request.getUrl();
            String name = url.getHost() == null ? "" : url.getHost().toLowerCase(java.util.Locale.ROOT);
            // intent: and vnd.youtube: links would leave for the installed app.
            if ("quietfeed".equals(url.getScheme())) {
                if (url.getHost() != null && url.getEncodedPath() != null) host.command(Pane.this, url.getHost(), path(url));
                return true;
            }
            if (!"https".equals(url.getScheme())) {
                // Films that only play in the YouTube app link to it in the player.
                boolean youtube = "vnd.youtube".equals(url.getScheme()) || "intent".equals(url.getScheme()) && url.toString().contains("package=com.google.android.youtube");
                if (youtube && request.hasGesture() && getUrl() != null) host.external(Uri.parse(getUrl()));
                return true;
            }
            if (site.owns(name) || SIGN_IN.contains(name)) return false;
            if (!(blockApps && pushesApp(name)) && request.hasGesture()) host.external(url);
            return true;
        }
        @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
            return blockAds && !request.isForMainFrame() ? blocked(request) : null;
        }
        @Override public void onPageStarted(WebView view, String url, Bitmap icon) {
            String name = Uri.parse(url).getHost();
            host.address(Pane.this, name == null || site.owns(name) ? null : name);
            // Older WebView versions cannot add a script before the page starts.
            if (handler == null && name != null && site.owns(name)) evaluateJavascript(script(), null);
        }
        @Override public void onPageFinished(WebView view, String url) { host.loaded(Pane.this); sampleSoon(); lookUpSponsors(url); }
        @Override public void doUpdateVisitedHistory(WebView view, String url, boolean reload) {
            sampleSoon();
            // Search, for example, belongs in the feed view.
            Uri to = Uri.parse(url);
            if (!site.domain.equals(to.getHost()) || !site.id.equals("youtube")) return;
            lookUpSponsors(url);
            boolean watch = "/watch".equals(to.getPath());
            if (player && !watch) post(() -> host.command(Pane.this, "leave", path(to)));
            // A video YouTube opened by itself, such as autoplay or a link in a
            // description, still goes to the player.
            if (!player && watch) post(() -> {
                evaluateJavascript("document.querySelectorAll('video').forEach(v=>v.pause())", null);
                if (canGoBack()) goBack(); else loadUrl(site.url(null));
                host.command(Pane.this, "watch", path(to));
            });
        }
        @Override public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
            if (request.isForMainFrame()) host.failed(Pane.this, error.getDescription().toString());
        }
        @Override public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
            host.gone(Pane.this);
            return true;
        }
    }

    private final class Chrome extends WebChromeClient {
        @Override public void onShowCustomView(View view, CustomViewCallback done) { host.fullscreen(view, done); }
        @Override public void onHideCustomView() { host.fullscreen(null, null); }
        // Standard copy protection, which some videos need to play at all.
        @Override public void onPermissionRequest(android.webkit.PermissionRequest request) {
            String name = request.getOrigin().getHost();
            if (name != null && site.owns(name) && List.of(request.getResources()).contains(android.webkit.PermissionRequest.RESOURCE_PROTECTED_MEDIA_ID))
                request.grant(new String[]{android.webkit.PermissionRequest.RESOURCE_PROTECTED_MEDIA_ID});
            else request.deny();
        }
        @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> result, FileChooserParams params) {
            return host.choose(result, params);
        }
    }
}
