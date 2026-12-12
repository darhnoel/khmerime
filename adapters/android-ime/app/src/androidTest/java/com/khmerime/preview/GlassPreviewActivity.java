package com.khmerime.preview;

import android.app.Activity;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.Drawable;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.TextView;

/**
 * A text field over bright diagonal stripes, with the keyboard drawn on top of the
 * stripes (adjustNothing), so the keyboard's blur and translucency show in a
 * screenshot. Java, not Kotlin: the test APK carries no Kotlin stdlib of its own
 * when launched outside instrumentation. Launch after installing the test APK:
 *
 *   adb shell am start -n com.khmerime.debug.test/com.khmerime.preview.GlassPreviewActivity
 */
public class GlassPreviewActivity extends Activity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        float dp = getResources().getDisplayMetrics().density;
        FrameLayout root = new FrameLayout(this);
        root.setBackground(new StripesDrawable(40 * dp));

        TextView label = new TextView(this);
        label.setText("GLASS ក ខ 123");
        label.setTextColor(Color.BLACK);
        label.setBackgroundColor(0x88FFFFFF);
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 44f);
        label.setPadding((int) (10 * dp), 0, (int) (10 * dp), 0);
        FrameLayout.LayoutParams labelParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER_HORIZONTAL | Gravity.BOTTOM);
        labelParams.bottomMargin = (int) (150 * dp);
        root.addView(label, labelParams);

        final EditText field = new EditText(this);
        field.setHint("type here");
        field.setBackgroundColor(Color.WHITE);
        int pad = (int) (12 * dp);
        field.setPadding(pad, pad, pad, pad);
        FrameLayout.LayoutParams fieldParams = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, Gravity.TOP);
        int m = (int) (16 * dp);
        fieldParams.setMargins(m, (int) (48 * dp), m, 0);
        root.addView(field, fieldParams);

        setContentView(root);
        field.requestFocus();
        field.post(new Runnable() {
            @Override
            public void run() {
                getSystemService(InputMethodManager.class).showSoftInput(field, 0);
            }
        });
    }

    private static final class StripesDrawable extends Drawable {
        private final int[] colors = {0xFFE63946, 0xFFF1C40F, 0xFF2A9D8F, 0xFF264653, Color.WHITE};
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final float band;

        StripesDrawable(float band) {
            this.band = band;
            paint.setStrokeWidth(band * 1.05f);
        }

        @Override
        public void draw(Canvas canvas) {
            Rect b = getBounds();
            float span = b.width() + b.height();
            int i = 0;
            for (float x = -b.height(); x < span; x += band * 1.414f, i++) {
                paint.setColor(colors[i % colors.length]);
                canvas.drawLine(x, 0f, x + b.height(), b.height(), paint);
            }
        }

        @Override public void setAlpha(int alpha) {}
        @Override public void setColorFilter(ColorFilter colorFilter) {}
        @Override public int getOpacity() { return PixelFormat.OPAQUE; }
    }
}
