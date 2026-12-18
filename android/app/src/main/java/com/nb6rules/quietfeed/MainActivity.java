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
    // The last few apps stay loaded, so switching returns to where you were.
    private final LinkedHashMap<String, Pane> panes = new LinkedHashMap<>(8, .75f, true);

    private FrameLayout root, home, reader, page;
    private TextView address;
    private Mascot peek, puller;
    private View failure, movie;
    private Pane pane;
    private Dialog sheet;
    private WebChromeClient.CustomViewCallback movieDone;
    private ValueCallback<Uri[]> picked;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        ui = new Ui(this);
        store = new Store(this);
        sites = Site.load(this);
        updater = new Updater(this, this::updateChanged);
        root = new FrameLayout(this);
        root.setBackgroundColor(ui.backdrop);
        home = new FrameLayout(this);
        root.addView(home);
        buildReader();
        setContentView(root);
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
            return insets;
        });
        drawHome();
        // Lets the build check photograph a screen.
        String first = getIntent().getStringExtra("open");
        for (Site site : sites) if (site.id.equals(first)) {
            open(site, null);
            if (getIntent().hasExtra("menu")) root.post(() -> controls(site, true));
        }
    }

    // Home

    private void drawHome() {
        home.removeAllViews();
        ScrollView scroll = new ScrollView(this);
        LinearLayout list = ui.box(true);
        list.setPadding(ui.dp(18), ui.dp(14), ui.dp(18), ui.dp(24));
        scroll.addView(list);
        home.addView(scroll);

        LinearLayout top = ui.box(false);
        FrameLayout badge = new FrameLayout(this);
        badge.setBackground(ui.shape(19, 0xFFFF8A3D, 0xFFFF4B2E));
        badge.addView(new Mascot(this), new FrameLayout.LayoutParams(ui.dp(48), ui.dp(48), Gravity.CENTER));
        top.addView(badge, ui.size(60, 60));
        TextView title = ui.label("Quiet Feed", 30, true, ui.text);
        top.addView(title, Ui.margins(ui.share(WRAP), ui.dp(12), 0, 0, 0));
        ImageView gear = ui.icon(R.drawable.settings, ui.text, 12);
        gear.setBackground(ui.shape(24, ui.card));
        top.addView(Ui.tap(gear, "Settings", this::settings), ui.size(48, 48));
        list.addView(top);

        if (updater.version != null) list.addView(updateBar(), gap(16));
        Site favourite = store.favourite(sites);
        if (favourite != null) list.addView(banner(favourite), gap(16));
        else {
            TextView hint = ui.label("Pick an app to get going. The one you use most will land up here.", 19, false, ui.quiet);
            hint.setLineSpacing(0, 1.15f);
            list.addView(hint, gap(22));
        }
        int columns = getResources().getConfiguration().screenWidthDp >= 600 ? 3 : 2;
        LinearLayout row = null;
        for (int i = 0; i < sites.size(); i++) {
            if (i % columns == 0) { row = ui.box(false); list.addView(row, gap(i == 0 ? 16 : 12)); }
            row.addView(tile(sites.get(i)), Ui.margins(ui.share(MATCH), i % columns == 0 ? 0 : ui.dp(12), 0, 0, 0));
        }
    }

    private LinearLayout.LayoutParams gap(int top) { return Ui.margins(ui.size(MATCH, WRAP), 0, ui.dp(top), 0, 0); }

    private View updateBar() {
        LinearLayout bar = ui.box(false);
        bar.setBackground(ui.shape(26, Ui.SUN));
        bar.setPadding(ui.dp(18), ui.dp(8), ui.dp(8), ui.dp(8));
        String text = updater.message != null ? updater.message : "Version " + updater.version + " is ready";
        bar.addView(ui.label(text, 17, false, Ui.INK), ui.share(WRAP));
        TextView button = ui.label(updater.progress != null ? updater.progress : "Update", 16, true, 0xFFFFFFFF);
        button.setGravity(Gravity.CENTER);
        button.setPadding(ui.dp(20), 0, ui.dp(20), 0);
        button.setBackground(ui.shape(24, Ui.INK));
        bar.addView(Ui.tap(button, null, updater::install), ui.size(WRAP, 48));
        return bar;
    }

    private View banner(Site site) {
        FrameLayout card = new FrameLayout(this);
        card.setBackground(ui.shape(30, site.colors));
        card.setClipToOutline(true);
        ImageView art = ui.icon(site.icon, 0x30FFFFFF, 0);
        art.setRotation(-12);
        FrameLayout.LayoutParams corner = new FrameLayout.LayoutParams(ui.dp(210), ui.dp(210), Gravity.END | Gravity.CENTER_VERTICAL);
        corner.setMarginEnd(ui.dp(-44));
        card.addView(art, corner);
        LinearLayout text = ui.box(true);
        text.setPadding(ui.dp(20), ui.dp(20), ui.dp(20), ui.dp(20));
        text.addView(ui.label("Your most used", 16, false, 0xFFFFFFFF));
        text.addView(ui.label(site.name, 40, true, 0xFFFFFFFF), gap(2));
        LinearLayout links = ui.box(false);
        for (Site.Link link : site.links) {
            if (link.path().equals("/")) continue;
            TextView pill = ui.label(link.name(), 15, true, Ui.INK);
            pill.setGravity(Gravity.CENTER);
            pill.setPadding(ui.dp(17), 0, ui.dp(17), 0);
            pill.setBackground(ui.shape(24, 0xFFFFFFFF));
            links.addView(Ui.tap(pill, null, () -> open(site, link.path())), Ui.margins(ui.size(WRAP, 48), 0, 0, ui.dp(8), 0));
        }
        text.addView(links, gap(16));
        card.addView(text, new FrameLayout.LayoutParams(MATCH, WRAP));
        return Ui.tap(card, "Open " + site.name + ", your most used app", () -> open(site, null));
    }

    private View tile(Site site) {
        FrameLayout card = new FrameLayout(this);
        card.setBackground(ui.shape(26, ui.card));
        LinearLayout text = ui.box(true);
        text.setPadding(ui.dp(16), ui.dp(16), ui.dp(16), ui.dp(18));
        ImageView icon = ui.icon(site.icon, 0xFFFFFFFF, 11);
        icon.setBackground(ui.shape(16, site.colors));
        text.addView(icon, ui.size(48, 48));
        text.addView(ui.label(site.name, 20, true, ui.text), gap(20));
        int count = store.count(site);
        text.addView(ui.label(count == 0 ? "Nothing filtered" : count + (count == 1 ? " filter on" : " filters on"), 14, false, ui.quiet), gap(4));
        card.addView(text);
        ImageView tune = ui.icon(R.drawable.tune, ui.quiet, 13);
        card.addView(Ui.tap(tune, site.name + " filters", () -> controls(site, false)),
            new FrameLayout.LayoutParams(ui.dp(48), ui.dp(48), Gravity.END | Gravity.TOP));
        return Ui.tap(card, "Open " + site.name, () -> open(site, null));
    }

    // Reader

    private void buildReader() {
        reader = new FrameLayout(this);
        reader.setBackgroundColor(ui.backdrop);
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
        Pane next = panes.get(site.id);
        boolean fresh = next == null;
        if (fresh) { next = new Pane(this, site, store, this); panes.put(site.id, next); }
        if (pane != next) {
            if (pane != null) { pane.onPause(); page.removeView(pane); }
            pane = next;
            page.addView(pane, new FrameLayout.LayoutParams(MATCH, MATCH));
        }
        clearFailure();
        address.setVisibility(View.GONE);
        pane.onResume();
        pane.configure();
        if (fresh || path != null) pane.loadUrl(site.url(path));
        if (panes.size() > 3) {
            String oldest = panes.keySet().iterator().next();
            panes.remove(oldest).destroy();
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

    private void goHome() {
        if (pane != null) { pane.onPause(); page.removeView(pane); pane = null; }
        clearFailure();
        drawHome();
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
    @Override public void loaded(Pane from) { if (from == pane) pulling(0); }
    @Override public void gone(Pane from) {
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
        if (from != pane) return;
        pulling(0);
        clearFailure();
        LinearLayout box = ui.box(true);
        box.setGravity(Gravity.CENTER);
        box.setBackgroundColor(ui.backdrop);
        box.setClickable(true);
        box.setPadding(ui.dp(32), 0, ui.dp(32), 0);
        box.addView(new Mascot(this), ui.size(110, 110));
        box.addView(ui.label("Couldn’t open this page", 24, true, ui.text), Ui.margins(ui.size(WRAP, WRAP), 0, ui.dp(12), 0, ui.dp(8)));
        TextView why = ui.label(reason, 15, false, ui.quiet);
        why.setGravity(Gravity.CENTER);
        box.addView(why);
        TextView again = ui.label("Try again", 17, true, Ui.INK);
        again.setGravity(Gravity.CENTER);
        again.setPadding(ui.dp(26), 0, ui.dp(26), 0);
        again.setBackground(ui.shape(26, Ui.SUN));
        box.addView(Ui.tap(again, null, () -> { clearFailure(); from.reload(); }), Ui.margins(ui.size(WRAP, 52), 0, ui.dp(20), 0, 0));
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

    // One sheet for everything

    private LinearLayout sheet() {
        if (sheet != null) sheet.dismiss();
        Dialog next = new Dialog(this, android.R.style.Theme_Material_NoActionBar);
        sheet = next;
        LinearLayout body = ui.box(true);
        body.setPadding(ui.dp(18), ui.dp(10), ui.dp(18), ui.dp(22));
        View grip = new View(this);
        grip.setBackground(ui.shape(3, ui.quiet));
        grip.setAlpha(.5f);
        LinearLayout.LayoutParams middle = Ui.margins(ui.size(42, 5), 0, 0, 0, ui.dp(16));
        middle.gravity = Gravity.CENTER_HORIZONTAL;
        body.addView(grip, middle);
        ScrollView scroll = new ScrollView(this);
        android.graphics.drawable.GradientDrawable back = ui.shape(0, ui.backdrop);
        float r = ui.dp(30);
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
            ImageView house = ui.icon(R.drawable.home, Ui.INK, 10);
            house.setBackground(ui.shape(15, Ui.SUN));
            apps.addView(spot(house, "Home", false, () -> { mine.dismiss(); goHome(); }), ui.share(WRAP));
            for (Site other : sites) {
                ImageView icon = ui.icon(other.icon, 0xFFFFFFFF, 10);
                icon.setBackground(ui.shape(15, other.colors));
                apps.addView(spot(icon, other.name, other == site, () -> {
                    mine.dismiss();
                    open(other, other == site ? "/" : null);
                }), ui.share(WRAP));
            }
            body.addView(apps, Ui.margins(ui.size(MATCH, WRAP), 0, 0, 0, ui.dp(18)));
        }
        LinearLayout head = ui.box(false);
        head.addView(ui.label(site.name + " filters", 24, true, ui.text), ui.share(WRAP));
        LinearLayout tiles = ui.box(true);
        TextView reset = ui.label("Reset", 16, false, ui.quiet);
        reset.setGravity(Gravity.CENTER);
        reset.setPadding(ui.dp(8), 0, ui.dp(8), 0);
        head.addView(Ui.tap(reset, "Reset " + site.name + " filters", () -> {
            store.reset(site);
            drawTiles(tiles, site);
            if (pane != null) pane.configure();
        }), ui.size(WRAP, 48));
        body.addView(head);
        body.addView(tiles);
        drawTiles(tiles, site);
        mine.setOnDismissListener(d -> {
            if (home.getVisibility() == View.VISIBLE) drawHome();
            // Network rules only take effect on a fresh load.
            else if (pane != null && pane.site == site && adsBefore != store.on(site, "ads")) pane.reload();
        });
    }

    private View spot(ImageView icon, String name, boolean selected, Runnable action) {
        FrameLayout spot = new FrameLayout(this);
        if (selected) {
            android.graphics.drawable.GradientDrawable ring = ui.shape(18, 0);
            ring.setStroke(ui.dp(3), Ui.CORAL);
            View outline = new View(this);
            outline.setBackground(ring);
            spot.addView(outline, new FrameLayout.LayoutParams(ui.dp(50), ui.dp(50), Gravity.CENTER));
            spot.setSelected(true);
        }
        spot.addView(icon, new FrameLayout.LayoutParams(ui.dp(40), ui.dp(40), Gravity.CENTER));
        spot.setMinimumHeight(ui.dp(52));
        return Ui.tap(spot, name, action);
    }

    private void drawTiles(LinearLayout list, Site site) {
        list.removeAllViews();
        LinearLayout row = null;
        for (int i = 0; i < site.rules.size(); i++) {
            if (i % 2 == 0) { row = ui.box(false); list.addView(row, gap(i == 0 ? 8 : 10)); }
            Site.Rule rule = site.rules.get(i);
            TextView tile = ui.label(rule.label(), 15, false, ui.text);
            tile.setGravity(Gravity.CENTER_VERTICAL);
            tile.setMinHeight(ui.dp(58));
            tile.setPadding(ui.dp(15), ui.dp(8), ui.dp(12), ui.dp(8));
            paint(tile, site, rule);
            row.addView(Ui.tap(tile, null, () -> {
                store.toggle(site, rule);
                tile.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
                paint(tile, site, rule);
                if (pane != null) pane.configure();
            }), Ui.margins(ui.share(MATCH), i % 2 == 0 ? 0 : ui.dp(10), 0, 0, 0));
        }
        if (site.rules.size() % 2 == 1) row.addView(new View(this), Ui.margins(ui.share(1), ui.dp(10), 0, 0, 0));
    }

    private void paint(TextView tile, Site site, Site.Rule rule) {
        boolean on = store.on(site, rule);
        tile.setBackground(ui.shape(19, on ? Ui.SUN : ui.card));
        tile.setTextColor(on ? Ui.INK : ui.text);
        tile.setCompoundDrawablesRelativeWithIntrinsicBounds(0, 0, on ? R.drawable.on : R.drawable.off, 0);
        tile.setCompoundDrawablePadding(ui.dp(6));
        tile.setContentDescription(rule.label() + (on ? ", on" : ", off") + (rule.note().isEmpty() ? "" : ". " + rule.note()));
    }

    private void settings() {
        LinearLayout body = sheet();
        Dialog mine = sheet;
        body.addView(ui.label("Settings", 24, true, ui.text), Ui.margins(ui.size(MATCH, WRAP), 0, 0, 0, ui.dp(6)));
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
        TextView note = ui.label("Version " + BuildConfig.VERSION_NAME + "\nIn an app, tap or pull the sleepy face at the edge for filters and your other apps. Drag it up or down to move it. Pull the page down to refresh.", 14, false, ui.quiet);
        note.setLineSpacing(0, 1.25f);
        body.addView(note, gap(16));
        mine.setOnDismissListener(d -> settingsLabel = null);
    }
    private Runnable settingsLabel;

    private TextView line(LinearLayout body, String text, Runnable action) {
        TextView view = ui.label(text, 17, false, ui.text);
        view.setGravity(Gravity.CENTER_VERTICAL);
        view.setMinHeight(ui.dp(56));
        view.setPadding(ui.dp(18), ui.dp(8), ui.dp(18), ui.dp(8));
        view.setBackground(ui.shape(19, ui.card));
        if (action != null) Ui.tap(view, null, action);
        body.addView(view, gap(10));
        return view;
    }

    private void updateChanged() {
        if (isDestroyed()) return;
        if (settingsLabel != null) settingsLabel.run();
        if (home.getVisibility() == View.VISIBLE) drawHome();
    }

    private void clearData() {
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
        else if (pane == null) super.onBackPressed();
        else if (failure == null && pane.canGoBack()) pane.goBack();
        else goHome();
    }

    @Override protected void onResume() { super.onResume(); if (pane != null) pane.onResume(); updater.resumed(); }
    @Override protected void onPause() { if (pane != null) pane.onPause(); super.onPause(); }
    @Override protected void onStop() { CookieManager.getInstance().flush(); super.onStop(); }
    @Override protected void onDestroy() {
        updater.close();
        if (sheet != null) sheet.dismiss();
        for (Pane old : panes.values()) old.destroy();
        super.onDestroy();
    }
    @Override public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        ui = new Ui(this);
        root.setBackgroundColor(ui.backdrop);
        reader.setBackgroundColor(ui.backdrop);
        address.setTextColor(ui.text);
        drawHome();
    }
}
