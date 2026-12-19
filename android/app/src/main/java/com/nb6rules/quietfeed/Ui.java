package com.nb6rules.quietfeed;

import android.annotation.SuppressLint;
import android.content.Context;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Small view helpers and the palette: ink on white, colour only from the logos. */
final class Ui {
    static final int INK = 0xFF17151C, SUN = 0xFFFFD045, CORAL = 0xFFFF5633;
    final Context context;
    final boolean dark;
    final int text, quiet, rule, backdrop;

    Ui(Context context) {
        this.context = context;
        dark = (context.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        text = dark ? 0xFFF4F3F6 : INK;
        quiet = dark ? 0xFFAAA6B4 : 0xFF66626F;
        rule = dark ? 0xFF3B3843 : 0xFFD9D7DE;
        backdrop = dark ? INK : 0xFFFFFFFF;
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
        view.setTypeface(context.getResources().getFont(bold ? R.font.archivo_semibold : R.font.archivo_regular));
        view.setIncludeFontPadding(false);
        return view;
    }

    /** Big heavy type, shrunk to one line where it has to be. */
    TextView loud(String value, float size) {
        TextView view = label(value, size, true, text);
        view.setTypeface(context.getResources().getFont(R.font.archivo_loud));
        view.setLetterSpacing(-.025f);
        view.setMaxLines(1);
        return view;
    }

    TextView link(String value) {
        TextView view = label(value, 17, false, text);
        view.setPaintFlags(view.getPaintFlags() | android.graphics.Paint.UNDERLINE_TEXT_FLAG);
        view.setGravity(Gravity.CENTER_VERTICAL);
        return view;
    }

    TextView button(String value, boolean filled) {
        TextView view = label(value, 16, true, filled ? backdrop : text);
        view.setGravity(Gravity.CENTER);
        view.setPadding(dp(17), 0, dp(17), 0);
        GradientDrawable shape = shape(8, filled ? text : 0);
        shape.setStroke(dp(1.5f), text);
        view.setBackground(shape);
        return view;
    }

    View line() {
        View view = new View(context);
        view.setBackgroundColor(rule);
        view.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, Math.max(1, dp(1))));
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

    /** A tap that dims. */
    @SuppressLint("ClickableViewAccessibility")
    static <V extends View> V tap(V view, String name, Runnable action) {
        if (name != null) view.setContentDescription(name);
        view.setFocusable(true);
        view.setOnClickListener(v -> action.run());
        view.setOnTouchListener((v, event) -> {
            int kind = event.getActionMasked();
            if (kind == MotionEvent.ACTION_DOWN) v.animate().alpha(.45f).setDuration(60);
            else if (kind == MotionEvent.ACTION_UP || kind == MotionEvent.ACTION_CANCEL)
                v.animate().alpha(1).setDuration(200);
            return false;
        });
        return view;
    }
}
