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
import java.util.Set;
import java.util.regex.Pattern;
import org.json.JSONArray;

/** One site, filling the screen. */
@SuppressLint({"SetJavaScriptEnabled", "ViewConstructor"})
final class Pane extends WebView {
    interface Host {
        void external(Uri link);
        void address(Pane pane, String host);
        void failed(Pane pane, String reason);
        void loaded(Pane pane);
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
    private final String filters;
    private ScriptHandler handler;
    private String applied = "";
    private volatile boolean blockAds, blockApps;
    private float startY, pull;
    private boolean atTop;

    Pane(Context context, Site site, Store store, Host host) {
        super(context);
        this.site = site;
        this.store = store;
        this.host = host;
        filters = Site.asset(context, "Filters.js");
        if (ads == null) ads = adPattern(context);
        WebSettings settings = getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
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

    private String script() { return "void " + filters + "(" + site.json + "," + applied + ");"; }

    /** Applies the saved filters to this page and every page after it. */
    void configure() {
        String next = store.json(site);
        if (next.equals(applied)) return;
        applied = next;
        blockAds = store.on(site, "ads");
        blockApps = store.on(site, "app");
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            if (handler != null) handler.remove();
            handler = WebViewCompat.addDocumentStartJavaScript(this, script(),
                Set.of("https://" + site.root(), "https://*." + site.root()));
        }
        if (getUrl() != null) evaluateJavascript("globalThis.quietFeedApply?.(" + applied + ")", null);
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
            if (!"https".equals(url.getScheme())) return true;
            if (site.owns(name) || SIGN_IN.contains(name)) return false;
            if (!(blockApps && pushesApp(name)) && request.hasGesture()) host.external(url);
            return true;
        }
        @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
            if (blockAds && !request.isForMainFrame() && ads.matcher(request.getUrl().toString()).find())
                return new WebResourceResponse("text/plain", "utf-8", 403, "Blocked", null, new ByteArrayInputStream(new byte[0]));
            return null;
        }
        @Override public void onPageStarted(WebView view, String url, Bitmap icon) {
            String name = Uri.parse(url).getHost();
            host.address(Pane.this, name == null || site.owns(name) ? null : name);
            // Older WebView versions cannot add a script before the page starts.
            if (handler == null && name != null && site.owns(name)) evaluateJavascript(script(), null);
        }
        @Override public void onPageFinished(WebView view, String url) { host.loaded(Pane.this); }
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
        @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> result, FileChooserParams params) {
            return host.choose(result, params);
        }
    }
}
