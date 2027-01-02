package com.nb6rules.quietfeed;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.res.Configuration;
import android.graphics.Rect;
import android.graphics.drawable.ColorDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.view.animation.DecelerateInterpolator;
import android.webkit.CookieManager;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebStorage;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.LinkedHashMap;
import java.util.List;

public final class MainActivity extends Activity implements Pane.Host {
    private static final int MATCH = ViewGroup.LayoutParams.MATCH_PARENT, WRAP = ViewGroup.LayoutParams.WRAP_CONTENT;
    private static final int PICK_FILE = 1;

    private Ui ui;
    private Store store;
    private List<Site> sites;
    private Updater updater;
    private Logos logos;
    // The last few apps stay loaded, so switching returns to where you were.
    private final LinkedHashMap<String, Pane> panes = new LinkedHashMap<>(8, .75f, true);

    private FrameLayout root, home, reader, page;
    private TextView address;
    private Mascot peek, puller;
    private View failure, movie;
    private Pane pane, player;
    private FrameLayout stage;
    private View playerControls, shrinkButton;
    private ImageView playButton;
    private boolean small;
    // The view whose video or song is playing, checked every couple of seconds.
    private Pane audible;
    private String audibleTitle = "";
    private boolean inPip, pipWasSmall, pipJustEnded;
    private final android.os.Handler ticks = new android.os.Handler(android.os.Looper.getMainLooper());
    private static final String PLAYING = "(()=>{const m=[...document.querySelectorAll('video,audio')].find(m=>!m.paused&&!m.ended&&m.readyState>2);"
        + "if(!m)return '';const t=navigator.mediaSession&&navigator.mediaSession.metadata;"
        + "return (t&&t.title?t.title+(t.artist?' · '+t.artist:''):document.title.replace(/ - YouTube( Music)?$/,''))||'Playing'})()";
    private Dialog sheet;
    private WebChromeClient.CustomViewCallback movieDone;
    private ValueCallback<Uri[]> picked;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        ui = new Ui(this);
        store = new Store(this);
        sites = Site.load(this);
        updater = new Updater(this, this::updateChanged);
        logos = new Logos(this, sites, this::updateChanged);
        root = new FrameLayout(this);
        home = new FrameLayout(this);
        root.addView(home);
        buildReader();
        buildPlayer();
        setContentView(root);
        PlayService.remote = new PlayService.Remote() {
            @Override public void toggle() { if (audible != null) audible.evaluateJavascript("globalThis.quietFeedToggle?.()", null); }
            @Override public void stop() {
                if (audible != null) audible.evaluateJavascript("document.querySelectorAll('video,audio').forEach(m=>m.pause())", null);
                audible = null;
            }
        };
        ticks.post(this::listen);
        edges(ui.backdrop, ui.backdrop);
        root.setOnApplyWindowInsetsListener((view, insets) -> {
            int l, t, r, b;
            if (Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets in = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                l = in.left; t = in.top; r = in.right; b = in.bottom;
            } else {
                l = insets.getSystemWindowInsetLeft(); t = insets.getSystemWindowInsetTop();
                r = insets.getSystemWindowInsetRight(); b = insets.getSystemWindowInsetBottom();
            }
            if (movie != null) l = t = r = b = 0;
            view.setPadding(l, t, r, b);
            // Already applied here. Passed on, sites would add the same gap again.
            return Build.VERSION.SDK_INT >= 30 ? WindowInsets.CONSUMED : insets.consumeSystemWindowInsets();
        });
        drawHome();
        // Lets the build check photograph a screen.
        String first = getIntent().getStringExtra("open");
        for (Site site : sites) if (site.id.equals(first)) {
            open(site, null);
            if (getIntent().hasExtra("menu")) root.post(() -> controls(site, true));
            String watch = getIntent().getStringExtra("watch");
            if (watch != null) play("/watch?v=" + watch);
            if (getIntent().hasExtra("mini")) root.postDelayed(this::shrink, 26_000);
        }
    }

    // Home

    private void drawHome() {
        home.removeAllViews();
        ScrollView scroll = new ScrollView(this);
        LinearLayout list = ui.box(true);
        list.setPadding(ui.dp(20), ui.dp(8), ui.dp(20), ui.dp(28));
        scroll.addView(list);
        home.addView(scroll);

        LinearLayout top = ui.box(false);
        ImageView mark = new ImageView(this);
        mark.setImageResource(R.mipmap.mark);
        top.addView(mark, ui.size(30, 30));
        top.addView(ui.label("Quiet Feed", 17, true, ui.text), Ui.margins(ui.share(WRAP), ui.dp(10), 0, 0, 0));
        top.addView(Ui.tap(ui.link("Offline"), null, () -> offline(null)), ui.size(76, 48));
        top.addView(Ui.tap(ui.link("Settings"), null, this::settings), ui.size(WRAP, 48));
        list.addView(top);

        if (updater.version != null) list.addView(updateBar(), gap(14));
        Site favourite = store.favourite(sites);
        if (favourite != null) list.addView(mostUsed(favourite), gap(38));
        else {
            list.addView(ui.loud("Pick an app.", 42), gap(38));
            list.addView(ui.label("The one you open most goes up here.", 18, false, ui.quiet), gap(12));
        }
        View space = new View(this);
        list.addView(space, ui.size(MATCH, 38));
        for (Site site : sites) { list.addView(ui.line()); list.addView(row(site), ui.size(MATCH, WRAP)); }
        list.addView(ui.line());
    }

    /** The site's own icon, or a plain symbol until it has loaded. */
    private ImageView logo(Site site, float size, int pad) {
        android.graphics.Bitmap image = logos.get(site);
        if (image == null) {
            ImageView icon = ui.icon(site.icon, 0xFFFFFFFF, pad);
            icon.setBackground(ui.shape(size * .23f, site.colors[0]));
            return icon;
        }
        ImageView icon = new ImageView(this);
        icon.setImageBitmap(image);
        icon.setBackground(ui.shape(size * .23f, 0));
        icon.setClipToOutline(true);
        return icon;
    }

    private LinearLayout.LayoutParams gap(int top) { return Ui.margins(ui.size(MATCH, WRAP), 0, ui.dp(top), 0, 0); }

    private View updateBar() {
        LinearLayout bar = ui.box(false);
        bar.setBackground(ui.shape(8, ui.text));
        bar.setPadding(ui.dp(16), 0, ui.dp(16), 0);
        String text = updater.message != null ? updater.message : "Version " + updater.version + " is ready";
        bar.addView(ui.label(text, 17, false, ui.backdrop), ui.share(WRAP));
        TextView button = ui.link(updater.progress != null ? updater.progress : "Update");
        button.setTextColor(ui.backdrop);
        button.setPadding(ui.dp(18), 0, 0, 0);
        bar.addView(Ui.tap(button, null, updater::install), ui.size(WRAP, 54));
        return bar;
    }

    private View mostUsed(Site site) {
        LinearLayout box = ui.box(true);
        LinearLayout name = ui.box(true);
        name.addView(ui.label("Most used", 17, false, ui.quiet));
        TextView big = ui.loud(site.name, 58);
        big.setAutoSizeTextTypeUniformWithConfiguration(28, 58, 2, android.util.TypedValue.COMPLEX_UNIT_SP);
        name.addView(big, Ui.margins(ui.size(MATCH, 72), 0, ui.dp(4), 0, 0));
        big.setGravity(Gravity.CENTER_VERTICAL);
        box.addView(Ui.tap(name, "Open " + site.name + ", your most used app", () -> open(site, null)));
        LinearLayout links = ui.box(false);
        for (Site.Link link : site.links) {
            if (link.path().equals("/")) continue;
            links.addView(Ui.tap(ui.button(link.name(), false), null, () -> open(site, link.path())), Ui.margins(ui.size(WRAP, 48), 0, 0, ui.dp(10), 0));
        }
        box.addView(links, gap(16));
        return box;
    }

    private View row(Site site) {
        LinearLayout row = ui.box(false);
        LinearLayout main = ui.box(false);
        main.setMinimumHeight(ui.dp(68));
        main.addView(logo(site, 34, 7), ui.size(34, 34));
        main.addView(ui.label(site.name, 21, true, ui.text), Ui.margins(ui.size(WRAP, WRAP), ui.dp(16), 0, 0, 0));
        row.addView(Ui.tap(main, "Open " + site.name, () -> open(site, null)), ui.share(WRAP));
        int count = store.count(site);
        TextView filters = ui.link(count == 1 ? "1 filter" : count + " filters");
        filters.setTextSize(16);
        filters.setTextColor(ui.quiet);
        filters.setPadding(ui.dp(16), 0, 0, 0);
        row.addView(Ui.tap(filters, site.name + ", " + count + " filters on. Change filters", () -> controls(site, false)), ui.size(WRAP, 68));
        return row;
    }

    // Reader

    private void buildReader() {
        reader = new FrameLayout(this);
        reader.setVisibility(View.GONE);
        LinearLayout column = ui.box(true);
        address = ui.label("", 13, false, ui.text);
        address.setGravity(Gravity.CENTER);
        address.setPadding(0, ui.dp(7), 0, ui.dp(7));
        address.setVisibility(View.GONE);
        column.addView(address, ui.size(MATCH, WRAP));
        page = new FrameLayout(this);
        column.addView(page, new LinearLayout.LayoutParams(MATCH, 0, 1));
        reader.addView(column, new FrameLayout.LayoutParams(MATCH, MATCH));

        puller = new Mascot(this);
        puller.setBackground(ui.shape(17, Ui.CORAL));
        puller.setAlpha(0);
        reader.addView(puller, new FrameLayout.LayoutParams(ui.dp(50), ui.dp(50), Gravity.TOP | Gravity.CENTER_HORIZONTAL));

        peek = new Mascot(this);
        peek.setBackground(ui.shape(17, Ui.CORAL));
        peek.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
        reader.addView(peek, new FrameLayout.LayoutParams(ui.dp(50), ui.dp(50), Gravity.END | Gravity.TOP));
        peek.setTranslationX(ui.dp(21));
        peek.setContentDescription("Quiet Feed menu");
        peek.setOnClickListener(v -> { if (pane != null) controls(pane.site, true); });
        dragPeek();
        reader.addOnLayoutChangeListener((v, l, t, r, b, a, c, d, e) -> placePeek());
        root.addView(reader);
    }

    private void placePeek() {
        float room = reader.getHeight() - peek.getHeight();
        peek.setTranslationY(Math.max(0, room * store.prefs.getFloat("peek", .62f)));
        if (Build.VERSION.SDK_INT >= 29)
            peek.setSystemGestureExclusionRects(List.of(new Rect(0, 0, peek.getWidth(), peek.getHeight())));
    }

    /** Tap or pull it inwards to open the menu. Slide it up or down to move it. */
    @SuppressLint("ClickableViewAccessibility")
    private void dragPeek() {
        int slop = ViewConfiguration.get(this).getScaledTouchSlop();
        float[] from = new float[3];
        boolean[] moving = new boolean[1];
        peek.setOnTouchListener((view, event) -> {
            float dx = event.getRawX() - from[0], dy = event.getRawY() - from[1];
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN -> {
                    from[0] = event.getRawX(); from[1] = event.getRawY(); from[2] = view.getTranslationY();
                    moving[0] = false;
                }
                case MotionEvent.ACTION_MOVE -> {
                    if (Math.abs(dy) > slop && Math.abs(dy) > Math.abs(dx)) moving[0] = true;
                    if (moving[0]) view.setTranslationY(Math.max(0, Math.min(reader.getHeight() - view.getHeight(), from[2] + dy)));
                    else view.setTranslationX(ui.dp(21) + Math.max(-ui.dp(21), Math.min(0, dx)));
                }
                case MotionEvent.ACTION_UP -> {
                    view.animate().translationX(ui.dp(21)).setDuration(180);
                    if (moving[0]) store.prefs.edit().putFloat("peek", view.getTranslationY() / Math.max(1, reader.getHeight() - view.getHeight())).apply();
                    else view.performClick();
                }
                case MotionEvent.ACTION_CANCEL -> view.animate().translationX(ui.dp(21)).setDuration(180);
                default -> { }
            }
            return true;
        });
    }

    private void open(Site site, String path) {
        store.opened(site);
        askForNotifications(site);
        Pane next = panes.get(site.id);
        boolean fresh = next == null;
        if (fresh) { next = new Pane(this, site, store, this, false); panes.put(site.id, next); }
        if (pane != next) {
            if (pane != null) { if (pane != audible) pane.onPause(); page.removeView(pane); }
            pane = next;
            page.addView(pane, new FrameLayout.LayoutParams(MATCH, MATCH));
        }
        clearFailure();
        address.setVisibility(View.GONE);
        pane.onResume();
        pane.configure();
        pane.sample();
        if (fresh || path != null) pane.loadUrl(site.url(path));
        if (panes.size() > 3) {
            // YouTube Music and whatever is playing stay loaded.
            for (String id : panes.keySet()) {
                Pane old = panes.get(id);
                if (old == pane || old == audible || id.equals("ytmusic")) continue;
                panes.remove(id).destroy();
                break;
            }
        }
        if (reader.getVisibility() != View.VISIBLE) {
            reader.setVisibility(View.VISIBLE);
            reader.setAlpha(0);
            reader.setScaleX(.94f);
            reader.setScaleY(.94f);
            reader.animate().alpha(1).scaleX(1).scaleY(1).setDuration(220).setInterpolator(new DecelerateInterpolator());
            home.setVisibility(View.INVISIBLE);
        }
    }

    // Playing in the background, in picture in picture and with the screen off

    private void listen() {
        java.util.List<Pane> all = new java.util.ArrayList<>(panes.values());
        if (player != null) all.add(0, player);
        String[] found = new String[all.size()];
        int[] left = {all.size()};
        if (all.isEmpty()) heard(null, "");
        for (int i = 0; i < all.size(); i++) {
            int index = i;
            all.get(i).evaluateJavascript(PLAYING, value -> {
                found[index] = value == null || value.equals("null") ? "" : value.replaceAll("^\"|\"$", "").replace("\\\"", "\"");
                if (--left[0] > 0) return;
                for (int j = 0; j < found.length; j++) if (!found[j].isEmpty()) { heard(all.get(j), found[j]); return; }
                heard(null, "");
            });
        }
        ticks.postDelayed(this::listen, 2000);
    }

    private void heard(Pane now, String title) {
        if (now == null && audible != null && !isChangingConfigurations() && !hasWindowFocus() && !inPip) {
            // Paused from the lock screen or the song ended: keep the controls up.
            return;
        }
        boolean changed = now != audible;
        audible = now;
        audibleTitle = title;
        if (changed) pipSettings();
    }

    private android.app.PictureInPictureParams pipParams() {
        android.app.PictureInPictureParams.Builder params = new android.app.PictureInPictureParams.Builder().setAspectRatio(new android.util.Rational(16, 9));
        if (Build.VERSION.SDK_INT >= 31) params.setAutoEnterEnabled(player != null && audible == player);
        return params.build();
    }
    private void pipSettings() { try { setPictureInPictureParams(pipParams()); } catch (RuntimeException ignored) { } }

    @Override protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        if (Build.VERSION.SDK_INT < 31 && player != null && audible == player && !inPip) {
            try { enterPictureInPictureMode(pipParams()); } catch (RuntimeException ignored) { }
        }
    }

    @Override public void onPictureInPictureModeChanged(boolean on, Configuration config) {
        super.onPictureInPictureModeChanged(on, config);
        inPip = on;
        if (on) {
            pipWasSmall = small;
            if (sheet != null) sheet.dismiss();
            home.setVisibility(View.INVISIBLE);
            reader.setVisibility(View.INVISIBLE);
            if (player == null) return;
            player.setScaleX(1);
            player.setScaleY(1);
            player.setTranslationY(0);
            player.setLayoutParams(new FrameLayout.LayoutParams(MATCH, MATCH));
            stage.setLayoutParams(new FrameLayout.LayoutParams(MATCH, MATCH));
            stage.setElevation(0);
            playerControls.setVisibility(View.GONE);
            shrinkButton.setVisibility(View.GONE);
            stage.setVisibility(View.VISIBLE);
            // Only the video shows in the small window.
            player.evaluateJavascript("globalThis.quietFeedMini?.(true)", null);
        } else {
            pipJustEnded = true;
            if (pane != null) reader.setVisibility(View.VISIBLE); else home.setVisibility(View.VISIBLE);
            if (pipWasSmall) shrink(); else expand();
        }
    }

    private void askForNotifications(Site site) {
        if (Build.VERSION.SDK_INT < 33 || !site.root().equals("youtube.com") || store.prefs.getBoolean("askedNotes", false)
            || checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED) return;
        store.prefs.edit().putBoolean("askedNotes", true).apply();
        requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS}, 2);
    }

    // The video that carries on in a corner while you browse

    private void buildPlayer() {
        stage = new FrameLayout(this);
        stage.setVisibility(View.GONE);
        stage.setClickable(true);
        FrameLayout controls = new FrameLayout(this);
        playerControls = Ui.tap(controls, "Open the video", this::expand);
        playButton = ui.icon(R.drawable.pause, 0xFFFFFFFF, 10);
        controls.addView(Ui.tap(playButton, "Pause", () -> player.evaluateJavascript("globalThis.quietFeedToggle?.()",
            state -> playing(!"\"paused\"".equals(state)))), new FrameLayout.LayoutParams(ui.dp(46), ui.dp(46), Gravity.TOP | Gravity.START));
        controls.addView(Ui.tap(ui.icon(R.drawable.close, 0xFFFFFFFF, 10), "Close the video", this::closePlayer),
            new FrameLayout.LayoutParams(ui.dp(46), ui.dp(46), Gravity.TOP | Gravity.END));
        root.addView(stage, new FrameLayout.LayoutParams(MATCH, MATCH));
        ImageView chevron = ui.icon(R.drawable.expand_more, 0xFFFFFFFF, 6);
        chevron.setBackground(ui.shape(17, 0x8C000000));
        FrameLayout hit = new FrameLayout(this);
        hit.addView(chevron, new FrameLayout.LayoutParams(ui.dp(34), ui.dp(34), Gravity.CENTER));
        LinearLayout tools = ui.box(false);
        tools.addView(Ui.tap(hit, "Make the video small", this::shrink), ui.size(52, 48));
        TextView save = ui.label("↓", 24, true, 0xFFFFFFFF);
        save.setGravity(Gravity.CENTER);
        save.setBackground(ui.shape(17, 0x8C000000));
        tools.addView(Ui.tap(save, "Offline downloads", () -> offline(player)), ui.size(34, 34));
        shrinkButton = tools;
    }
    private void playing(boolean on) {
        playButton.setImageResource(on ? R.drawable.pause : R.drawable.play);
        playButton.setContentDescription(on ? "Pause" : "Play");
    }

    private void play(String path) {
        Site youtube = null;
        for (Site site : sites) if (site.id.equals("youtube")) youtube = site;
        if (youtube == null) return;
        if (player == null) {
            player = new Pane(this, youtube, store, this, true);
            stage.addView(player, new FrameLayout.LayoutParams(MATCH, MATCH));
            stage.addView(playerControls, new FrameLayout.LayoutParams(MATCH, MATCH));
            stage.addView(shrinkButton, new FrameLayout.LayoutParams(ui.dp(94), ui.dp(48), Gravity.TOP | Gravity.START));
        }
        player.loadUrl(youtube.url(path));
        playing(true);
        expand();
    }

    private void expand() {
        if (player == null) return;
        small = false;
        player.evaluateJavascript("globalThis.quietFeedMini?.(false)", null);
        player.setScaleX(1);
        player.setScaleY(1);
        player.setTranslationY(0);
        player.setLayoutParams(new FrameLayout.LayoutParams(MATCH, MATCH));
        stage.setLayoutParams(new FrameLayout.LayoutParams(MATCH, MATCH));
        stage.setClipToOutline(false);
        stage.setElevation(0);
        stage.setBackgroundColor(ui.backdrop);
        playerControls.setVisibility(View.GONE);
        shrinkButton.setVisibility(View.VISIBLE);
        stage.setVisibility(View.VISIBLE);
        player.sample();
    }

    private void shrink() {
        measure();
        // The page can still be loading, so measure again after.
        for (int wait : new int[]{500, 1500, 4000}) root.postDelayed(() -> { if (small) measure(); }, wait);
    }

    private void measure() {
        if (player == null) return;
        player.evaluateJavascript("globalThis.quietFeedMini?.(true)", place -> {
            if (player == null) return;
            float density = getResources().getDisplayMetrics().density;
            int width = root.getWidth() - root.getPaddingLeft() - root.getPaddingRight(), height = root.getHeight() - root.getPaddingTop() - root.getPaddingBottom();
            float top = 0, tall = width * 9 / 16f;
            try {
                String[] parts = place.replace("\"", "").split(",");
                top = Float.parseFloat(parts[0]) * density;
                tall = Float.parseFloat(parts[1]) * density;
            } catch (RuntimeException error) { /* Keep the usual shape. */ }
            small = true;
            float scale = Math.min(ui.dp(230), width * .56f) / width;
            player.setLayoutParams(new FrameLayout.LayoutParams(width, height));
            player.setPivotX(0);
            player.setPivotY(0);
            player.setScaleX(scale);
            player.setScaleY(scale);
            player.setTranslationY(-top * scale);
            FrameLayout.LayoutParams corner = new FrameLayout.LayoutParams(Math.round(width * scale), Math.round(tall * scale), Gravity.BOTTOM | Gravity.END);
            corner.setMargins(0, 0, ui.dp(12), ui.dp(66));
            stage.setLayoutParams(corner);
            stage.setBackground(ui.shape(8, 0xFF000000));
            stage.setClipToOutline(true);
            stage.setElevation(ui.dp(8));
            playerControls.setVisibility(View.VISIBLE);
            shrinkButton.setVisibility(View.GONE);
            if (pane != null) pane.sample(); else edges(ui.backdrop, ui.backdrop);
        });
    }

    private void closePlayer() {
        if (player == null) return;
        Pane old = player;
        player = null;
        small = false;
        stage.removeAllViews();
        stage.setVisibility(View.GONE);
        old.destroy();
        if (pane != null) pane.sample(); else edges(ui.backdrop, ui.backdrop);
    }

    @Override public void command(Pane from, String kind, String path) {
        if (!path.startsWith("/") || from != pane && from != player) return;
        switch (kind) {
            case "watch" -> play(path);
            case "browse" -> { if (from == player) shrink(); open(from.site, path); }
            case "leave" -> { if (from == player) { closePlayer(); open(from.site, path); } }
            default -> { }
        }
    }

    private void configureAll() {
        if (pane != null) pane.configure();
        if (player != null) player.configure();
    }

    private void goHome() {
        if (pane != null) { if (pane != audible) pane.onPause(); page.removeView(pane); pane = null; }
        clearFailure();
        drawHome();
        edges(ui.backdrop, ui.backdrop);
        home.setVisibility(View.VISIBLE);
        reader.setVisibility(View.GONE);
    }

    private void clearFailure() { if (failure != null) { page.removeView(failure); failure = null; } }

    @Override public void address(Pane from, String host) {
        if (from != pane) return;
        clearFailure();
        // Name a separate sign-in provider so you can see whose page it is.
        address.setText(host == null ? "" : "Signing in at " + host);
        address.setVisibility(host == null ? View.GONE : View.VISIBLE);
    }
    @Override public void loaded(Pane from) {
        if (from == pane) pulling(0);
        if (from == player && small) shrink();
    }
    @Override public void sampled(Pane from, int top, int bottom) {
        if (from == (player != null && !small ? player : pane)) edges(top, bottom);
    }

    /** Colours the strips behind the status and navigation bars like the page beside them. */
    private void edges(int top, int bottom) {
        root.setBackground(new android.graphics.drawable.LayerDrawable(new android.graphics.drawable.Drawable[]{new ColorDrawable(bottom), new ColorDrawable(top)}) {
            @Override protected void onBoundsChange(Rect bounds) {
                setLayerInset(1, 0, 0, 0, bounds.height() / 2);
                super.onBoundsChange(bounds);
            }
        });
        Window window = getWindow();
        window.setStatusBarColor(top);
        window.setNavigationBarColor(bottom);
        boolean lightTop = android.graphics.Color.luminance(top) > .4, lightBottom = android.graphics.Color.luminance(bottom) > .4;
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController bars = window.getInsetsController();
            int a = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS, b = WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            if (bars != null) bars.setSystemBarsAppearance((lightTop ? a : 0) | (lightBottom ? b : 0), a | b);
        } else if (movie == null) window.getDecorView().setSystemUiVisibility(
            (lightTop ? View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR : 0) | (lightBottom ? View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR : 0));
    }
    @Override public void gone(Pane from) {
        if (from == player) { closePlayer(); return; }
        panes.remove(from.site.id);
        if (from == pane) goHome();
        from.destroy();
    }
    @Override public void pulling(float amount) {
        float shown = Math.min(1, amount);
        puller.animate().cancel();
        if (shown == 0) { puller.animate().alpha(0).translationY(0).setDuration(180); return; }
        puller.setAlpha(shown);
        puller.setTranslationY(ui.dp(24) * shown);
        puller.setScaleX(.7f + .3f * shown);
        puller.setScaleY(.7f + .3f * shown);
    }
    @Override public void failed(Pane from, String reason) {
        if (from == player) {
            closePlayer();
            android.widget.Toast.makeText(this, "The video didn’t open. " + reason, android.widget.Toast.LENGTH_LONG).show();
        }
        if (from != pane) return;
        pulling(0);
        clearFailure();
        LinearLayout box = ui.box(true);
        box.setGravity(Gravity.CENTER_VERTICAL);
        box.setBackgroundColor(ui.backdrop);
        box.setClickable(true);
        box.setPadding(ui.dp(20), 0, ui.dp(20), 0);
        TextView title = ui.loud("This page didn’t open.", 34);
        title.setMaxLines(3);
        box.addView(title);
        box.addView(ui.label(reason, 17, false, ui.quiet), gap(12));
        LinearLayout choices = ui.box(false);
        choices.addView(Ui.tap(ui.button("Try again", true), null, () -> { clearFailure(); from.reload(); }), ui.size(WRAP, 52));
        choices.addView(Ui.tap(ui.link("Go home"), null, this::goHome), Ui.margins(ui.size(WRAP, 52), ui.dp(22), 0, 0, 0));
        box.addView(choices, gap(22));
        failure = box;
        page.addView(box, new FrameLayout.LayoutParams(MATCH, MATCH));
    }
    @Override public void external(Uri link) {
        new AlertDialog.Builder(this).setTitle("Open outside Quiet Feed?").setMessage(link.getHost())
            .setPositiveButton("Open link", (d, w) -> browse(link)).setNegativeButton("Cancel", null).show();
    }
    private void browse(Uri link) {
        try { startActivity(new Intent(Intent.ACTION_VIEW, link)); }
        catch (ActivityNotFoundException error) { /* No browser is installed. */ }
    }

    private void offline(Pane source) {
        LinearLayout body = sheet();
        Dialog mine = sheet;
        body.addView(ui.loud("Offline", 36));
        Offline job = Offline.active;
        if (job != null) {
            TextView progress = ui.label("", 17, false, ui.text);
            body.addView(progress, gap(16));
            Runnable refresh = new Runnable() {
                @Override public void run() {
                    if (!mine.isShowing()) return;
                    if (job != Offline.active) { offline(source); return; }
                    progress.setText(job.title + " · " + job.status);
                    ticks.postDelayed(this, 500);
                }
            };
            refresh.run();
            body.addView(Ui.tap(ui.link("Cancel download"), null, job::cancel), ui.size(WRAP, 48));
        } else if (source != null && (source == pane || source == player)) {
            boolean music = source.site.id.equals("ytmusic");
            TextView action = ui.button(music ? "Download audio" : "Download video", true);
            body.addView(action, gap(14));
            action.setMinHeight(ui.dp(48));
            action.setEnabled(false);
            TextView item = ui.label("Checking player…", 16, false, ui.quiet);
            body.addView(item, gap(10));
            source.evaluateJavascript("globalThis.quietFeedItem?.()", raw -> {
                try {
                    org.json.JSONObject result = new org.json.JSONObject(raw == null ? "" : raw);
                    String id = result.getString("id"), title = result.getString("title");
                    if (!id.matches("[a-zA-Z0-9_-]{11}")) throw new IllegalArgumentException();
                    item.setText(title + "\nOnly save media you have permission to download.");
                    action.setEnabled(true);
                    Ui.tap(action, null, () -> {
                        Offline.start(this, id, title, music);
                        offline(source);
                    });
                } catch (Exception missing) {
                    action.setVisibility(View.GONE);
                    item.setText("Open a video or song to download it.");
                }
            });
        }
        java.io.File[] files = Offline.saved(this);
        body.addView(ui.label(files.length == 0 ? "No downloads yet" : "On this phone", 16, true, ui.quiet), gap(22));
        for (java.io.File file : files) {
            String name = file.getName(), title = store.prefs.getString("offline." + name, name);
            String type = name.endsWith(".m4a") ? "Audio" : "Video";
            LinearLayout row = ui.box(false);
            TextView play = ui.label(title + "\n" + type + " · " + android.text.format.Formatter.formatFileSize(this, file.length()), 17, false, ui.text);
            play.setPadding(0, ui.dp(12), ui.dp(10), ui.dp(12));
            row.addView(Ui.tap(play, "Play " + title, () -> playOffline(file, title)), ui.share(WRAP));
            row.addView(Ui.tap(ui.link("Remove"), "Remove " + title, () ->
                new AlertDialog.Builder(this).setTitle("Remove download?").setMessage(title)
                    .setPositiveButton("Remove", (d, w) -> {
                        if (file.delete()) store.prefs.edit().remove("offline." + name).apply();
                        offline(source);
                    }).setNegativeButton("Cancel", null).show()), ui.size(WRAP, 48));
            body.addView(row);
            body.addView(ui.line());
        }
    }

    private void playOffline(java.io.File file, String title) {
        for (Pane page : panes.values()) page.evaluateJavascript("document.querySelectorAll('video,audio').forEach(m=>m.pause())", null);
        if (player != null) player.evaluateJavascript("document.querySelectorAll('video,audio').forEach(m=>m.pause())", null);
        audible = null;
        pipSettings();
        Dialog dialog = new Dialog(this, android.R.style.Theme_Material_NoActionBar);
        LinearLayout body = ui.box(true);
        body.setGravity(Gravity.CENTER);
        body.setPadding(ui.dp(16), ui.dp(32), ui.dp(16), ui.dp(32));
        body.addView(ui.label(title, 17, true, 0xFFFFFFFF));
        android.widget.VideoView video = new android.widget.VideoView(this);
        android.widget.MediaController controller = new android.widget.MediaController(this);
        video.setMediaController(controller);
        body.addView(video, new LinearLayout.LayoutParams(MATCH, 0, 1));
        body.addView(Ui.tap(ui.label("Done", 18, true, 0xFFFFFFFF), null, dialog::dismiss), ui.size(WRAP, 48));
        dialog.setContentView(body);
        dialog.setOnDismissListener(d -> video.stopPlayback());
        dialog.show();
        video.setVideoPath(file.getAbsolutePath());
        video.setOnPreparedListener(mp -> { video.start(); controller.show(0); });
        video.setOnCompletionListener(mp -> controller.show(0));
    }

    // One sheet for everything

    private LinearLayout sheet() {
        if (sheet != null) sheet.dismiss();
        Dialog next = new Dialog(this, android.R.style.Theme_Material_NoActionBar);
        sheet = next;
        LinearLayout body = ui.box(true);
        body.setPadding(ui.dp(20), ui.dp(10), ui.dp(20), ui.dp(24));
        View grip = new View(this);
        grip.setBackground(ui.shape(3, ui.quiet));
        grip.setAlpha(.5f);
        LinearLayout.LayoutParams middle = Ui.margins(ui.size(42, 5), 0, 0, 0, ui.dp(16));
        middle.gravity = Gravity.CENTER_HORIZONTAL;
        body.addView(grip, middle);
        ScrollView scroll = new ScrollView(this);
        android.graphics.drawable.GradientDrawable back = ui.shape(0, ui.backdrop);
        float r = ui.dp(16);
        back.setCornerRadii(new float[]{r, r, r, r, 0, 0, 0, 0});
        scroll.setBackground(back);
        scroll.addView(body);
        scroll.setOnApplyWindowInsetsListener((v, insets) -> {
            v.setPadding(0, 0, 0, insets.getSystemWindowInsetBottom());
            return insets;
        });
        next.setContentView(scroll);
        Window window = next.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(0));
        window.setGravity(Gravity.BOTTOM);
        window.setLayout(Math.min(getResources().getDisplayMetrics().widthPixels, ui.dp(560)), WRAP);
        window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        window.setDimAmount(.45f);
        next.setCanceledOnTouchOutside(true);
        next.show();
        scroll.setTranslationY(ui.dp(300));
        scroll.animate().translationY(0).setDuration(240).setInterpolator(new DecelerateInterpolator(2));
        return body;
    }

    /** Jump to another app, and filter this one, without leaving the page. */
    private void controls(Site site, boolean inside) {
        LinearLayout body = sheet();
        boolean adsBefore = store.on(site, "ads");
        Dialog mine = sheet;
        if (inside) {
            LinearLayout apps = ui.box(false);
            apps.setGravity(Gravity.TOP);
            apps.addView(spot(ui.icon(R.drawable.home, ui.text, 4), "Home", false, () -> { mine.dismiss(); goHome(); }), ui.share(WRAP));
            for (Site other : sites) {
                apps.addView(spot(logo(other, 34, 7), other.label, other == site, () -> {
                    mine.dismiss();
                    open(other, other == site ? "/" : null);
                }), ui.share(WRAP));
            }
            body.addView(apps, Ui.margins(ui.size(MATCH, WRAP), 0, 0, 0, ui.dp(26)));
        }
        // The name gets quieter as you switch things off, like the website.
        TextView name = ui.label(site.name, 54, true, ui.text);
        name.setTypeface(getResources().getFont(R.font.archivo_variable));
        name.setLetterSpacing(-.025f);
        name.setMaxLines(1);
        name.setGravity(Gravity.CENTER_VERTICAL);
        name.setAutoSizeTextTypeUniformWithConfiguration(28, 54, 2, android.util.TypedValue.COMPLEX_UNIT_SP);
        body.addView(name, ui.size(MATCH, 68));
        LinearLayout count = ui.box(false);
        TextView left = ui.label("", 17, false, ui.quiet);
        TextView all = ui.link("");
        count.addView(left, ui.share(WRAP));
        LinearLayout tiles = ui.box(true);
        Runnable changed = () -> {
            int off = store.count(site), total = site.rules.size();
            float quiet = off / (float) Math.max(total, 1);
            name.setFontVariationSettings(String.format(java.util.Locale.ROOT, "'wght' %d, 'wdth' %d", Math.round(860 - 460 * quiet), Math.round(114 - 14 * quiet)));
            left.setText(off == total ? "All quiet" : (total - off) + " still showing");
            all.setText(off == total ? "Reset" : "Switch all off");
        };
        count.addView(Ui.tap(all, null, () -> {
            if (store.count(site) == site.rules.size()) store.reset(site); else store.setAll(site, true);
            drawTiles(tiles, site, changed);
            changed.run();
            configureAll();
        }), ui.size(WRAP, 48));
        body.addView(count);
        if (inside && site.root().equals("youtube.com"))
            body.addView(Ui.tap(ui.link("Offline downloads"), null, () -> offline(pane)), ui.size(MATCH, 48));
        body.addView(tiles);
        drawTiles(tiles, site, changed);
        changed.run();
        mine.setOnDismissListener(d -> {
            if (home.getVisibility() == View.VISIBLE) drawHome();
            // Network rules only take effect on a fresh load.
            else if (pane != null && pane.site == site && adsBefore != store.on(site, "ads")) pane.reload();
        });
    }

    private View spot(ImageView icon, String name, boolean selected, Runnable action) {
        LinearLayout spot = ui.box(true);
        spot.setGravity(Gravity.CENTER_HORIZONTAL);
        spot.addView(icon, ui.size(34, 34));
        TextView label = ui.label(name, 11, selected, selected ? ui.text : ui.quiet);
        label.setMaxLines(1);
        label.setAutoSizeTextTypeUniformWithConfiguration(8, 11, 1, android.util.TypedValue.COMPLEX_UNIT_SP);
        label.setGravity(Gravity.CENTER);
        spot.addView(label, Ui.margins(ui.size(MATCH, 16), 0, ui.dp(6), 0, ui.dp(5)));
        View bar = new View(this);
        bar.setBackgroundColor(selected ? ui.text : 0);
        spot.addView(bar, ui.size(MATCH, 3));
        spot.setSelected(selected);
        spot.setPadding(ui.dp(1), 0, ui.dp(1), 0);
        return Ui.tap(spot, name, action);
    }

    private void drawTiles(LinearLayout list, Site site, Runnable changed) {
        list.removeAllViews();
        String group = null;
        for (Site.Rule rule : site.rules) {
            if (!rule.group().equals(group)) {
                if (group != null) list.addView(ui.line());
                group = rule.group();
                TextView head = ui.label(group, 15, true, ui.quiet);
                head.setPadding(0, ui.dp(22), 0, ui.dp(6));
                list.addView(head);
            }
            list.addView(ui.line());
            android.widget.Switch row = new android.widget.Switch(this);
            row.setText(rule.label());
            row.setTextSize(18);
            row.setTextColor(ui.text);
            row.setTypeface(getResources().getFont(R.font.archivo_regular));
            row.setMinHeight(ui.dp(56));
            row.setChecked(store.on(site, rule));
            android.graphics.drawable.StateListDrawable track = new android.graphics.drawable.StateListDrawable();
            track.addState(new int[]{android.R.attr.state_checked}, ui.shape(14, 0xFF2F7D4F));
            track.addState(new int[0], ui.shape(14, ui.dark ? 0xFF5A5664 : 0xFFBDBAC4));
            android.graphics.drawable.StateListDrawable knob = new android.graphics.drawable.StateListDrawable();
            for (boolean on : new boolean[]{true, false}) {
                android.graphics.drawable.GradientDrawable face = ui.shape(14, 0xFFFFFFFF);
                face.setSize(ui.dp(28), ui.dp(28));
                face.setStroke(ui.dp(3), on ? 0xFF2F7D4F : ui.dark ? 0xFF5A5664 : 0xFFBDBAC4);
                knob.addState(on ? new int[]{android.R.attr.state_checked} : new int[0], face);
            }
            row.setTrackDrawable(track);
            row.setThumbDrawable(knob);
            row.setSwitchMinWidth(ui.dp(48));
            row.setShowText(false);
            row.setOnCheckedChangeListener((view, on) -> {
                if (on != store.on(site, rule)) store.toggle(site, rule);
                view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
                changed.run();
                configureAll();
            });
            if (!rule.note().isEmpty()) row.setTooltipText(rule.note());
            list.addView(row, ui.size(MATCH, WRAP));
        }
        list.addView(ui.line());
    }

    private void settings() {
        LinearLayout body = sheet();
        Dialog mine = sheet;
        body.addView(ui.loud("Settings", 34), Ui.margins(ui.size(MATCH, WRAP), 0, 0, 0, ui.dp(16)));
        TextView update = line(body, "", null);
        Runnable label = () -> update.setText(updater.progress != null ? "Updating, " + updater.progress
            : updater.message != null ? updater.message
            : updater.version != null ? "Update to " + updater.version : "Check for updates");
        label.run();
        settingsLabel = label;
        Ui.tap(update, null, () -> { if (updater.version != null) updater.install(); else updater.check(true); });
        line(body, "Star Quiet Feed on GitHub", () -> browse(Uri.parse("https://github.com/NB6RULES/QuietFeed")));
        line(body, "Clear website data", () -> new AlertDialog.Builder(this).setTitle("Clear website data?")
            .setMessage("This signs you out of every app in Quiet Feed. Your filters stay as they are.")
            .setPositiveButton("Clear and sign out", (d, w) -> { clearData(); mine.dismiss(); })
            .setNegativeButton("Cancel", null).show()).setTextColor(ui.dark ? 0xFFFF8F78 : 0xFFC22A0C);
        body.addView(ui.line());
        TextView note = ui.label("In an app, tap or pull the sleepy face at the edge for filters and your other apps. Drag it up or down to move it. Pull the page down to refresh.\n\nVersion " + BuildConfig.VERSION_NAME + ". Quiet Feed checks GitHub for updates once a day. The daily total shows how many people use it, with nothing about you.", 15, false, ui.quiet);
        note.setLineSpacing(0, 1.25f);
        body.addView(note, gap(16));
        mine.setOnDismissListener(d -> settingsLabel = null);
    }
    private Runnable settingsLabel;

    private TextView line(LinearLayout body, String text, Runnable action) {
        TextView view = ui.label(text, 18, false, ui.text);
        view.setGravity(Gravity.CENTER_VERTICAL);
        view.setMinHeight(ui.dp(58));
        if (action != null) Ui.tap(view, null, action);
        body.addView(ui.line());
        body.addView(view, ui.size(MATCH, WRAP));
        return view;
    }

    private void updateChanged() {
        if (isDestroyed()) return;
        if (settingsLabel != null) settingsLabel.run();
        if (home.getVisibility() == View.VISIBLE) drawHome();
    }

    private void clearData() {
        closePlayer();
        for (Pane old : panes.values()) { old.clearCache(true); old.destroy(); }
        panes.clear();
        CookieManager.getInstance().removeAllCookies(null);
        CookieManager.getInstance().flush();
        WebStorage.getInstance().deleteAllData();
    }

    // Full-screen video, file uploads and the system back gesture

    @Override public void fullscreen(View view, WebChromeClient.CustomViewCallback done) {
        if (movie != null) {
            root.removeView(movie);
            movie = null;
            WebChromeClient.CustomViewCallback finish = movieDone;
            movieDone = null;
            if (finish != null) finish.onCustomViewHidden();
        }
        if (view != null) {
            movie = view;
            movieDone = done;
            view.setBackgroundColor(0xFF000000);
            root.addView(view, new FrameLayout.LayoutParams(MATCH, MATCH));
        }
        boolean on = movie != null;
        setRequestedOrientation(on ? ActivityInfo.SCREEN_ORIENTATION_SENSOR : ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
        if (on) getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController bars = getWindow().getInsetsController();
            if (bars != null) {
                bars.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                if (on) bars.hide(WindowInsets.Type.systemBars()); else bars.show(WindowInsets.Type.systemBars());
            }
        } else getWindow().getDecorView().setSystemUiVisibility(on ? View.SYSTEM_UI_FLAG_FULLSCREEN
            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            : ui.dark ? 0 : View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR);
        root.requestApplyInsets();
    }

    @Override public boolean choose(ValueCallback<Uri[]> result, WebChromeClient.FileChooserParams params) {
        if (picked != null) picked.onReceiveValue(null);
        picked = result;
        try { startActivityForResult(params.createIntent(), PICK_FILE); return true; }
        catch (ActivityNotFoundException error) { picked = null; return false; }
    }
    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request != PICK_FILE || picked == null) return;
        picked.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(result, data));
        picked = null;
    }

    @Override @SuppressWarnings("deprecation") @SuppressLint("GestureBackNavigation") public void onBackPressed() {
        if (movie != null) fullscreen(null, null);
        else if (player != null && !small) shrink();
        else if (pane == null) super.onBackPressed();
        else if (failure == null && pane.canGoBack()) pane.goBack();
        else goHome();
    }

    @Override protected void onResume() { super.onResume(); pipJustEnded = false;
        PlayService.hide(this);
        for (Pane each : panes.values()) if (each == pane || each == audible) each.onResume();
        if (player != null) player.onResume();
        updater.resumed();
    }
    @Override protected void onPause() {
        // Whatever is playing carries on. Everything else rests.
        if (audible != null && !isChangingConfigurations()) PlayService.show(this, audibleTitle, true);
        if (!inPip) {
            for (Pane each : panes.values()) if (each != audible) each.onPause();
            if (player != null && player != audible) player.onPause();
        }
        super.onPause();
    }
    @Override protected void onStop() {
        CookieManager.getInstance().flush();
        // Closing the small window stops the video, as in other apps.
        if (pipJustEnded) {
            pipJustEnded = false;
            if (PlayService.remote != null) PlayService.remote.stop();
            PlayService.hide(this);
        }
        super.onStop();
    }
    @Override protected void onDestroy() {
        updater.close();
        ticks.removeCallbacksAndMessages(null);
        PlayService.remote = null;
        PlayService.hide(this);
        if (player != null) player.destroy();
        if (sheet != null) sheet.dismiss();
        for (Pane old : panes.values()) old.destroy();
        super.onDestroy();
    }
    @Override public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        ui = new Ui(this);
        address.setTextColor(ui.text);
        drawHome();
        if (small) root.post(this::shrink);
        if (pane == null) edges(ui.backdrop, ui.backdrop); else pane.sample();
    }
}
