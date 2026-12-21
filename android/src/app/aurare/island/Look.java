package app.aurare.island;

import android.app.Activity;
import android.graphics.Color;
import android.view.Gravity;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;

/** Le décor commun des écrans d'accueil (connexion, réglages de départ) : fond noir, lumière violette, plein écran sous les barres. */
final class Look {
    private Look() { }

    static android.graphics.drawable.GradientDrawable rounded(android.content.Context c, int color, float radiusDp) {
        android.graphics.drawable.GradientDrawable shape = new android.graphics.drawable.GradientDrawable();
        shape.setColor(color);
        shape.setCornerRadius(radiusDp * c.getResources().getDisplayMetrics().density);
        return shape;
    }

    static android.widget.TextView label(android.content.Context c, String words, float size, int color) {
        android.widget.TextView text = new android.widget.TextView(c);
        text.setText(words);
        text.setTextSize(size);
        text.setTextColor(color);
        text.setGravity(Gravity.CENTER);
        return text;
    }

    /** Pose `box` sur le fond de l'appli ; son contenu reste entre les barres du téléphone, et remonte avec le clavier. */
    static void page(Activity activity, LinearLayout box) {
        float d = activity.getResources().getDisplayMetrics().density;
        // La lumière derrière, qui ne bouge pas quand le clavier fait défiler.
        FrameLayout frame = new FrameLayout(activity);
        frame.setBackgroundColor(0xFF08080A);
        ImageView halo = new ImageView(activity);
        halo.setImageResource(R.drawable.halo);
        // Pleine largeur, sans bande sur les côtés : la hauteur suit le rapport de l'image (780 x 1920).
        halo.setScaleType(ImageView.ScaleType.FIT_XY);
        frame.addView(halo, new FrameLayout.LayoutParams(-1, Math.round(activity.getResources().getDisplayMetrics().widthPixels * 1920f / 780f), Gravity.TOP));
        ScrollView scroll = new ScrollView(activity);
        scroll.setFillViewport(true);
        scroll.addView(box);
        frame.addView(scroll);
        activity.setContentView(frame);
        // Sous les barres du téléphone : le fond monte jusqu'en haut et descend jusqu'en bas.
        android.view.Window window = activity.getWindow();
        window.getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        window.setDecorFitsSystemWindows(false);
        window.setStatusBarColor(Color.TRANSPARENT);
        window.setNavigationBarColor(Color.TRANSPARENT);
        window.setNavigationBarContrastEnforced(false);
        final int side = Math.round(28 * d), basePad = box.getPaddingTop(), baseBottom = box.getPaddingBottom();
        frame.setOnApplyWindowInsetsListener((v, insets) -> {
            android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            int keyboard = insets.getInsets(WindowInsets.Type.ime()).bottom;
            box.setPadding(side + bars.left, basePad + bars.top, side + bars.right, baseBottom + Math.max(bars.bottom, keyboard));
            return WindowInsets.CONSUMED;
        });
        frame.requestApplyInsets();
    }
}
