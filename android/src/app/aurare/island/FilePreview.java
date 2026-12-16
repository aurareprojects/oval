package app.aurare.island;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.pdf.PdfRenderer;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.util.Size;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Un fichier vient d'arriver du Mac : l'îlot se morphe en aperçu (photo, image d'une vidéo, première page d'un PDF).
 * Toucher : ouvrir dans la bonne appli. Glisser vers le haut : ranger. Sinon il part tout seul, le compte à rebours le dit.
 */
final class FilePreview {
    private static final long SHOWN_MS = 8000;

    /** Faux : l'îlot n'est pas à l'écran, à l'appelant de faire autrement. */
    static boolean show(Island island, Context ctx, String name, Uri uri, String mime, Runnable open) {
        float density = ctx.getResources().getDisplayMetrics().density;
        LinearLayout card = new LinearLayout(ctx);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(density, 16), island.notifTopPad(), dp(density, 16), dp(density, 16));

        FrameLayout frame = new FrameLayout(ctx);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0x14FFFFFF);
        bg.setCornerRadius(dp(density, 18));
        frame.setBackground(bg);
        frame.setClipToOutline(true);
        frame.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(density, 18)); }
        });
        ImageView image = new ImageView(ctx);
        image.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        image.setImageResource(R.drawable.file_glyph);
        frame.addView(image, new FrameLayout.LayoutParams(-1, -1));
        card.addView(frame, new LinearLayout.LayoutParams(-1, dp(density, 190)));

        TextView title = text(ctx, 15, Color.WHITE, Typeface.DEFAULT_BOLD, name);
        LinearLayout.LayoutParams tl = new LinearLayout.LayoutParams(-1, -2);
        tl.topMargin = dp(density, 12);
        card.addView(title, tl);
        TextView hint = text(ctx, 12, 0x80FFFFFF, Typeface.DEFAULT, "");
        card.addView(hint, new LinearLayout.LayoutParams(-1, -2));

        Handler main = new Handler(Looper.getMainLooper());
        final long end = android.os.SystemClock.elapsedRealtime() + SHOWN_MS;
        Runnable tick = new Runnable() {
            @Override public void run() {
                long left = end - android.os.SystemClock.elapsedRealtime();
                if (left <= 0) { island.endNotif(card); return; }
                hint.setText(Tr.t("Reçu du Mac · toucher pour ouvrir") + " · " + (left + 999) / 1000 + " s");
                main.postDelayed(this, 200);
            }
        };
        card.setOnTouchListener(new View.OnTouchListener() {
            float sy;
            @Override public boolean onTouch(View v, MotionEvent e) {
                if (e.getActionMasked() == MotionEvent.ACTION_DOWN) sy = e.getRawY();
                if (e.getActionMasked() == MotionEvent.ACTION_UP) {
                    float dy = e.getRawY() - sy;
                    if (Math.abs(dy) < dp(density, 10)) open.run();
                    else if (dy > -dp(density, 24)) return true;
                    main.removeCallbacks(tick);
                    island.endNotif(card);
                }
                return true;
            }
        });
        if (!island.showNotif(card)) return false;
        tick.run();
        new Thread(() -> {
            Bitmap picture = read(ctx, uri, mime == null ? "" : mime);
            if (picture != null) main.post(() -> {
                image.setScaleType(mime.equals("application/pdf") ? ImageView.ScaleType.FIT_START : ImageView.ScaleType.CENTER_CROP);
                image.setImageBitmap(picture);
            });
        }).start();
        return true;
    }

    /** La vignette, ou rien : on garde alors l'icône de fichier. */
    private static Bitmap read(Context ctx, Uri uri, String mime) {
        try {
            if (mime.equals("application/pdf")) {
                try (ParcelFileDescriptor file = ctx.getContentResolver().openFileDescriptor(uri, "r");
                     PdfRenderer pdf = new PdfRenderer(file);
                     PdfRenderer.Page page = pdf.openPage(0)) {
                    int w = 900, h = Math.max(1, w * page.getHeight() / Math.max(page.getWidth(), 1));
                    Bitmap b = Bitmap.createBitmap(w, Math.min(h, 1400), Bitmap.Config.ARGB_8888);
                    b.eraseColor(Color.WHITE);
                    android.graphics.Matrix fit = new android.graphics.Matrix();
                    fit.setScale(w / (float) page.getWidth(), w / (float) page.getWidth());
                    page.render(b, null, fit, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
                    return b;
                }
            }
            if ((mime.startsWith("image/") || mime.startsWith("video/")) && android.os.Build.VERSION.SDK_INT >= 29)
                return ctx.getContentResolver().loadThumbnail(uri, new Size(900, 600), null);
        } catch (Exception | OutOfMemoryError ignored) {
        }
        return null;
    }

    private static TextView text(Context ctx, float sp, int color, Typeface face, String value) {
        TextView t = new TextView(ctx);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(face);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.MIDDLE);
        t.setText(value);
        return t;
    }

    private static int dp(float density, float v) { return Math.round(v * density); }
}
