package app.aurare.island;

import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/**
 * La page « Notifications », comme sur le Mac : une ligne par conversation, à effacer une par une ou toutes.
 * Effacer ici efface aussi sur le Mac. La liste elle-même est tenue par NotifCard.
 */
final class NotifsView {
    final ScrollView view;
    private final LinearLayout list;
    private final Context ctx;
    private final float density;
    /** Une notification s'ouvre : l'îlot se referme. */
    Runnable opened = () -> { };

    NotifsView(Context context) {
        ctx = context;
        density = context.getResources().getDisplayMetrics().density;
        view = new ScrollView(context);
        view.setVerticalScrollBarEnabled(false);
        view.setFillViewport(true);
        // Fondu en haut et en bas selon le défilement, comme la liste d'attente.
        view.setVerticalFadingEdgeEnabled(true);
        view.setFadingEdgeLength(dp(Tokens.FADE_BOTTOM));
        view.setOutlineProvider(android.view.ViewOutlineProvider.BOUNDS);      // rien ne dépasse sous la liste
        view.setClipToOutline(true);
        list = new LinearLayout(context);
        list.setOrientation(LinearLayout.VERTICAL);
        list.setPadding(0, 0, 0, dp(10));
        view.addView(list);
        refresh();
    }

    private int dp(float v) { return Math.round(v * density); }

    private TextView text(String s, float sp, int color, boolean bold) {
        TextView t = new TextView(ctx);
        t.setText(s);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(bold ? Type.of(ctx, 600) : Type.of(ctx, 400));
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setIncludeFontPadding(false);
        return t;
    }

    /** Ce qui ouvre une notification : la sienne sur ce téléphone ; venue du Mac, l'app du même nom si elle est installée. */
    private boolean open(NotifCard.Kept entry) {
        if (entry.open != null) try {
            if (android.os.Build.VERSION.SDK_INT >= 34) {
                android.app.ActivityOptions how = android.app.ActivityOptions.makeBasic();
                how.setPendingIntentBackgroundActivityStartMode(android.app.ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED);
                entry.open.send(ctx, 0, null, null, null, null, how.toBundle());
            } else entry.open.send();
            return true;
        } catch (android.app.PendingIntent.CanceledException ignored) {
        }
        String name = entry.app.isEmpty() ? entry.conv : entry.app;
        android.content.pm.PackageManager apps = ctx.getPackageManager();
        android.content.Intent all = new android.content.Intent(android.content.Intent.ACTION_MAIN).addCategory(android.content.Intent.CATEGORY_LAUNCHER);
        for (android.content.pm.ResolveInfo app : apps.queryIntentActivities(all, 0)) {
            if (!String.valueOf(app.loadLabel(apps)).equalsIgnoreCase(name)) continue;
            android.content.Intent go = apps.getLaunchIntentForPackage(app.activityInfo.packageName);
            if (go == null) continue;
            try { ctx.startActivity(go.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)); return true; } catch (RuntimeException ignored) { }
        }
        return false;
    }

    /** L'icône de l'app d'une notification : celle du téléphone, ou (venue du Mac) l'app du même nom si elle est installée. */
    private Drawable iconOf(NotifCard.Kept entry) {
        android.content.pm.PackageManager apps = ctx.getPackageManager();
        try {
            if (!entry.pkg.isEmpty()) return apps.getApplicationIcon(entry.pkg);
        } catch (android.content.pm.PackageManager.NameNotFoundException ignored) {
        }
        String name = entry.app.isEmpty() ? entry.conv : entry.app;
        android.content.Intent all = new android.content.Intent(android.content.Intent.ACTION_MAIN).addCategory(android.content.Intent.CATEGORY_LAUNCHER);
        for (android.content.pm.ResolveInfo app : apps.queryIntentActivities(all, 0))
            if (String.valueOf(app.loadLabel(apps)).equalsIgnoreCase(name)) return app.loadIcon(apps);
        return null;
    }

    /** La hauteur voulue pour montrer le titre et les 4 premières notifications (0 : rien à montrer, la page garde celle du lecteur). */
    int wantedPx(int width) {
        if (list.getChildCount() < 2) return 0;
        int h = list.getPaddingBottom();
        for (int i = 0; i < Math.min(list.getChildCount(), 5); i++) {
            View c = list.getChildAt(i);
            c.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED));
            h += c.getMeasuredHeight() + (c.getLayoutParams() instanceof LinearLayout.LayoutParams ? ((LinearLayout.LayoutParams) c.getLayoutParams()).topMargin : 0);
        }
        return h;
    }

    void refresh() {
        list.removeAllViews();
        list.setPadding(0, 0, 0, dp(10));
        java.util.List<NotifCard.Kept> all = NotifCard.kept();
        LinearLayout head = new LinearLayout(ctx);
        head.setGravity(Gravity.CENTER_VERTICAL);
        head.addView(text(Tr.t("Notifications"), 15, Color.WHITE, true), new LinearLayout.LayoutParams(0, -2, 1));
        if (!all.isEmpty()) {
            TextView clear = text(Tr.t("Tout effacer"), 12, 0x99FFFFFF, false);
            clear.setPadding(dp(12), dp(8), 0, dp(8));
            clear.setOnClickListener(v -> NotifCard.discard(ctx, NotifCard.kept()));
            head.addView(clear);
        }
        list.addView(head);
        if (all.isEmpty()) {
            TextView none = text(Tr.t("Rien de neuf"), 13, 0x99FFFFFF, false);
            none.setGravity(Gravity.CENTER);
            // Au milieu de toute la tuile : en bas, la place que le titre prend en haut.
            list.setPadding(0, 0, 0, dp(20));
            list.addView(none, new LinearLayout.LayoutParams(-1, 0, 1));
            return;
        }
        for (NotifCard.Kept entry : all) {
            LinearLayout row = new LinearLayout(ctx);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(12), dp(9), dp(4), dp(9));
            GradientDrawable back = new GradientDrawable();
            back.setColor(0x12FFFFFF);
            back.setCornerRadius(dp(14));
            row.setBackground(back);
            Drawable logo = iconOf(entry);      // le logo de l'app, comme sur le Mac
            Drawable photo = null;              // la photo de la personne : devant, le logo de l'app en petit dessus (comme sur iPhone et sur le Mac)
            try { if (entry.photo != null) photo = entry.photo.loadDrawable(ctx); } catch (RuntimeException ignored) { }
            final boolean round = photo != null;
            if (photo != null || logo != null) {
                android.widget.FrameLayout badge = new android.widget.FrameLayout(ctx);
                android.widget.ImageView img = new android.widget.ImageView(ctx);
                img.setImageDrawable(photo != null ? photo : logo);
                img.setScaleType(android.widget.ImageView.ScaleType.CENTER_CROP);
                img.setOutlineProvider(new android.view.ViewOutlineProvider() {
                    @Override public void getOutline(View v, android.graphics.Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), round ? v.getWidth() / 2f : dp(7)); }
                });
                img.setClipToOutline(true);
                badge.addView(img, new android.widget.FrameLayout.LayoutParams(dp(36), dp(36)));
                if (photo != null && logo != null) {
                    android.widget.ImageView small = new android.widget.ImageView(ctx);
                    small.setImageDrawable(logo);
                    small.setOutlineProvider(new android.view.ViewOutlineProvider() {
                        @Override public void getOutline(View v, android.graphics.Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(4)); }
                    });
                    small.setClipToOutline(true);
                    android.widget.FrameLayout.LayoutParams sl = new android.widget.FrameLayout.LayoutParams(dp(16), dp(16), Gravity.BOTTOM | Gravity.END);
                    badge.addView(small, sl);
                }
                LinearLayout.LayoutParams il = new LinearLayout.LayoutParams(dp(40), dp(38));
                il.rightMargin = dp(10);
                row.addView(badge, il);
            }
            LinearLayout col = new LinearLayout(ctx);
            col.setOrientation(LinearLayout.VERTICAL);
            boolean same = entry.app.isEmpty() || entry.app.equalsIgnoreCase(entry.conv);
            col.addView(text(entry.conv, 13, Color.WHITE, true));
            if (!same) col.addView(text(entry.acct.isEmpty() ? entry.app : entry.app + "  ·  " + entry.acct, 11, 0x80FFFFFF, true));
            java.util.List<String[]> shown = entry.lines.isEmpty() ? java.util.Collections.singletonList(new String[]{"", entry.text}) : entry.lines;
            for (String[] line : shown) {
                TextView t = text((line[0].isEmpty() ? "" : line[0] + "  ") + line[1], 12, 0x99FFFFFF, false);
                t.setPadding(0, dp(3), 0, 0);
                if (!line[0].isEmpty()) {
                    android.text.SpannableString sp = new android.text.SpannableString(t.getText());
                    sp.setSpan(new android.text.style.ForegroundColorSpan(Color.WHITE), 0, line[0].length(), 0);
                    sp.setSpan(new android.text.style.StyleSpan(android.graphics.Typeface.BOLD), 0, line[0].length(), 0);
                    t.setText(sp);
                }
                col.addView(t);
            }
            row.addView(col, new LinearLayout.LayoutParams(0, -2, 1));
            TextView x = text("✕", 12, 0x99FFFFFF, false);
            x.setGravity(Gravity.CENTER);
            x.setContentDescription(Tr.t("Effacer"));
            x.setOnClickListener(v -> NotifCard.discard(ctx, java.util.Collections.singletonList(entry)));
            row.addView(x, new LinearLayout.LayoutParams(dp(36), dp(36)));
            row.setOnClickListener(v -> {
                if (!open(entry)) return;
                NotifCard.discard(ctx, java.util.Collections.singletonList(entry));
                opened.run();
            });
            LinearLayout.LayoutParams rl = new LinearLayout.LayoutParams(-1, -2);
            rl.topMargin = dp(6);
            list.addView(row, rl);
        }
    }
}
