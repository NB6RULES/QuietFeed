package com.nb6rules.quietfeed;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.view.View;
import android.view.animation.AccelerateDecelerateInterpolator;

/** The sleepy stack of feed cards from the app icon. It breathes. */
final class Mascot extends View {
    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path face = new Path();
    private final ValueAnimator breath = ValueAnimator.ofFloat(0, 1);

    Mascot(Context context) {
        super(context);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeCap(Paint.Cap.ROUND);
        line.setStrokeWidth(5.5f);
        line.setColor(Ui.INK);
        face.moveTo(27, 53.5f); face.rQuadTo(7.5f, 9, 15, 0);
        face.moveTo(58, 53.5f); face.rQuadTo(7.5f, 9, 15, 0);
        face.moveTo(45.5f, 70); face.rQuadTo(4.5f, 4.5f, 9, 0);
        breath.setDuration(2200);
        breath.setRepeatCount(ValueAnimator.INFINITE);
        breath.setRepeatMode(ValueAnimator.REVERSE);
        breath.setInterpolator(new AccelerateDecelerateInterpolator());
        breath.addUpdateListener(a -> invalidate());
    }

    // Runs only while visible, and not when the user has turned animations off.
    @Override public void onVisibilityAggregated(boolean visible) {
        super.onVisibilityAggregated(visible);
        if (visible && ValueAnimator.areAnimatorsEnabled()) { if (!breath.isStarted()) breath.start(); }
        else breath.cancel();
    }
    @Override protected void onDetachedFromWindow() { breath.cancel(); super.onDetachedFromWindow(); }

    @Override protected void onDraw(Canvas canvas) {
        float lift = breath.isStarted() ? (float) breath.getAnimatedValue() : 0;
        canvas.scale(getWidth() / 100f, getHeight() / 100f);
        card(canvas, 26, 12 - 5 * lift, 48, 40, 10, 0xFFFFB199);
        card(canvas, 19, 19.5f - 2.5f * lift, 62, 45, 12, Ui.SUN);
        card(canvas, 11, 28, 78, 60, 17, 0xFFFFFAF2);
        fill.setColor(0xFFFFAF98);
        canvas.drawOval(20.5f, 63.3f, 31.5f, 70.7f, fill);
        canvas.drawOval(68.5f, 63.3f, 79.5f, 70.7f, fill);
        canvas.drawPath(face, line);
    }
    private void card(Canvas canvas, float x, float y, float w, float h, float r, int color) {
        fill.setColor(color);
        canvas.drawRoundRect(x, y, x + w, y + h, r, r, fill);
    }
}
