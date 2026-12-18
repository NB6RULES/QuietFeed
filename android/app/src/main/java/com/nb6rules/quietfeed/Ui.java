package com.nb6rules.quietfeed;

import android.annotation.SuppressLint;
import android.content.Context;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.animation.OvershootInterpolator;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Small view helpers and the palette. */
final class Ui {
    static final int INK = 0xFF1D1638, SUN = 0xFFFFD045, CORAL = 0xFFFF5633;
    final Context context;
    final boolean dark;
    final int text, quiet, card, backdrop;

    Ui(Context context) {
        this.context = context;
        dark = (context.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        text = dark ? 0xFFF7F4FF : INK;
        quiet = dark ? 0xFFB4ABCF : 0xFF645C80;
        card = dark ? 0xFF241C3F : 0xFFFFFFFF;
        backdrop = dark ? 0xFF120D22 : 0xFFF5F3FB;
    }

    int dp(float value) { return Math.round(value * context.getResources().getDisplayMetrics().density); }

    GradientDrawable shape(float radius, int... colors) {
        GradientDrawable shape = colors.length > 1
            ? new GradientDrawable(GradientDrawable.Orientation.TL_BR, colors) : new GradientDrawable();
        if (colors.length == 1) shape.setColor(colors[0]);
        shape.setCornerRadius(dp(radius));
        return shape;
    }

    TextView label(String value, float size, boolean bold, int color) {
        TextView view = new TextView(context);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setTypeface(context.getResources().getFont(bold ? R.font.fredoka_bold : R.font.fredoka_medium));
        view.setIncludeFontPadding(false);
        return view;
    }

    ImageView icon(int drawable, int color, int pad) {
        ImageView view = new ImageView(context);
        view.setImageResource(drawable);
        view.setImageTintList(ColorStateList.valueOf(color));
        view.setPadding(dp(pad), dp(pad), dp(pad), dp(pad));
        return view;
    }

    LinearLayout box(boolean vertical) {
        LinearLayout box = new LinearLayout(context);
        box.setOrientation(vertical ? LinearLayout.VERTICAL : LinearLayout.HORIZONTAL);
        if (!vertical) box.setGravity(Gravity.CENTER_VERTICAL);
        return box;
    }

    LinearLayout.LayoutParams size(float w, float h) {
        return new LinearLayout.LayoutParams(w < 0 ? (int) w : dp(w), h < 0 ? (int) h : dp(h));
    }
    LinearLayout.LayoutParams share(float h) {
        return new LinearLayout.LayoutParams(0, h < 0 ? (int) h : dp(h), 1);
    }
    static LinearLayout.LayoutParams margins(LinearLayout.LayoutParams p, int l, int t, int r, int b) {
        p.setMargins(l, t, r, b);
        return p;
    }

    /** A tap that squishes. */
    @SuppressLint("ClickableViewAccessibility")
    static <V extends View> V tap(V view, String name, Runnable action) {
        if (name != null) view.setContentDescription(name);
        view.setFocusable(true);
        view.setOnClickListener(v -> action.run());
        view.setOnTouchListener((v, event) -> {
            int kind = event.getActionMasked();
            if (kind == MotionEvent.ACTION_DOWN) v.animate().scaleX(.95f).scaleY(.95f).setDuration(90);
            else if (kind == MotionEvent.ACTION_UP || kind == MotionEvent.ACTION_CANCEL)
                v.animate().scaleX(1).scaleY(1).setDuration(260).setInterpolator(new OvershootInterpolator(3));
            return false;
        });
        return view;
    }
}
