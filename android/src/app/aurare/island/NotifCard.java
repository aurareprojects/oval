package app.aurare.island;

import android.app.ActivityOptions;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.PendingIntent;
import android.app.RemoteInput;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * Une notification du téléphone, montrée dans l'îlot : une carte noire qui sort de la caméra, à la place de
 * la bannière d'Android : c'est l'îlot lui-même qui se morphe (ou, s'il n'est pas à l'écran, une fenêtre à part).
 * La notification d'origine est retirée pour ne pas en voir deux ; si on ne fait rien, ou qu'on range la carte
 * vers le haut, elle est reposée dans le volet, en silence. Toucher : ouvrir. Balayer de côté : l'effacer.
 */
final class NotifCard {
    private static final long SHOWN_MS = 6000;
    private static NotifCard current;
    private static String lastSeen = "";

    static boolean enabled(Context ctx) {
        return ctx.getSharedPreferences("island", Context.MODE_PRIVATE).getBoolean("notifs.island", true);
    }

    static void posted(NotificationListenerService service, StatusBarNotification sbn, NotificationListenerService.RankingMap map) {
        if (!enabled(service) || !worth(service, sbn, map)) return;
        Bundle x = sbn.getNotification().extras;
        CharSequence title = x.getCharSequence(Notification.EXTRA_TITLE), text = x.getCharSequence(Notification.EXTRA_TEXT);
        if (TextUtils.isEmpty(title) && TextUtils.isEmpty(text)) return;
        String seen = sbn.getKey() + "|" + title + "|" + text;
        if (seen.equals(lastSeen)) return;               // la même, republiée
        lastSeen = seen;
        if (current != null && current.typing) return;   // on est en train de répondre à une autre
        if (current != null) { current.keep(); current.remove(); }
        current = new NotifCard(service, sbn, title, text);
        current.show();
    }

    static void removed(StatusBarNotification sbn) {
        if (current != null && !current.typing && !current.taken && sbn != null && current.sbn.getKey().equals(sbn.getKey())) current.dismiss();
    }

    private static boolean worth(NotificationListenerService service, StatusBarNotification sbn, NotificationListenerService.RankingMap map) {
        Notification n = sbn.getNotification();
        boolean ours = sbn.getPackageName().equals(service.getPackageName()) && sbn.getId() != SystemReceiver.TEST_ID;
        if (ours || sbn.isOngoing() || !sbn.isClearable()) return false;
        if ((n.flags & (Notification.FLAG_GROUP_SUMMARY | Notification.FLAG_FOREGROUND_SERVICE)) != 0 || n.fullScreenIntent != null) return false;
        String kind = n.category == null ? "" : n.category;
        switch (kind) {
            case Notification.CATEGORY_CALL: case Notification.CATEGORY_ALARM: case Notification.CATEGORY_TRANSPORT:
            case Notification.CATEGORY_PROGRESS: case Notification.CATEGORY_SERVICE: case Notification.CATEGORY_NAVIGATION:
                return false;
            default:
        }
        if (n.extras.containsKey(Notification.EXTRA_MEDIA_SESSION)) return false;
        NotificationListenerService.Ranking rank = new NotificationListenerService.Ranking();
        if (map == null || !map.getRanking(sbn.getKey(), rank)) return false;
        // Seulement celles qu'Android aurait fait surgir, et jamais en « Ne pas déranger ».
        if (rank.getImportance() < android.app.NotificationManager.IMPORTANCE_HIGH || !rank.matchesInterruptionFilter()) return false;
        if (!service.getSystemService(PowerManager.class).isInteractive()) return false;
        if (service.getSystemService(KeyguardManager.class).isKeyguardLocked()) return false;
        return Island.allowed(service);
    }

    private final NotificationListenerService service;
    private final StatusBarNotification sbn;
    private final Context ctx;
    private final WindowManager wm;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final float density;
    private final LinearLayout card;
    private final FrameLayout host;
    private WindowManager.LayoutParams params;
    private boolean attached, typing;
    /** On a retiré la notification d'Android : à nous de la reposer dans le volet si elle n'est pas traitée. */
    private boolean taken;
    private Island inside;
    private final Runnable timeout = () -> { keep(); dismiss(); };

    private NotifCard(NotificationListenerService service, StatusBarNotification sbn, CharSequence title, CharSequence text) {
        this.service = service;
        this.sbn = sbn;
        ctx = IslandService.instance != null ? IslandService.instance : service;
        wm = ctx.getSystemService(WindowManager.class);
        density = ctx.getResources().getDisplayMetrics().density;
        host = new FrameLayout(ctx);
        card = new LinearLayout(ctx);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16), dp(14), dp(16), dp(14));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(Color.BLACK);
        bg.setCornerRadius(dp(30));
        card.setBackground(bg);
        card.setMinimumHeight(dp(92));
        card.setGravity(Gravity.CENTER_VERTICAL);

        LinearLayout row = new LinearLayout(ctx);
        row.setGravity(Gravity.CENTER_VERTICAL);
        ImageView icon = new ImageView(ctx);
        icon.setScaleType(ImageView.ScaleType.CENTER_CROP);
        icon.setImageDrawable(picture());
        icon.setClipToOutline(true);
        icon.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(12)); }
        });
        row.addView(icon, new LinearLayout.LayoutParams(dp(44), dp(44)));
        LinearLayout words = new LinearLayout(ctx);
        words.setOrientation(LinearLayout.VERTICAL);
        words.addView(label(15, Color.WHITE, Typeface.DEFAULT_BOLD, 1, title == null ? "" : title));
        if (!TextUtils.isEmpty(text)) words.addView(label(13, 0xA6FFFFFF, Typeface.DEFAULT, 3, text));
        LinearLayout.LayoutParams wl = new LinearLayout.LayoutParams(0, -2, 1);
        wl.leftMargin = dp(12);
        row.addView(words, wl);
        Notification.Action reply = replyAction();
        if (reply != null) {
            TextView button = label(13, Color.WHITE, Typeface.DEFAULT_BOLD, 1, Tr.t("Répondre"));
            GradientDrawable chip = new GradientDrawable();
            chip.setColor(0x24FFFFFF);
            chip.setCornerRadius(dp(99));
            button.setBackground(chip);
            button.setPadding(dp(12), dp(8), dp(12), dp(8));
            button.setOnClickListener(v -> { button.setVisibility(View.GONE); answer(reply); });
            LinearLayout.LayoutParams bl = new LinearLayout.LayoutParams(-2, -2);
            bl.leftMargin = dp(10);
            row.addView(button, bl);
        }
        card.addView(row, new LinearLayout.LayoutParams(-1, -2));
        FrameLayout.LayoutParams cl = new FrameLayout.LayoutParams(-1, -2);
        cl.leftMargin = cl.rightMargin = dp(8);
        host.addView(card, cl);
        card.setOnTouchListener(new View.OnTouchListener() {
            float sx, sy;
            @Override public boolean onTouch(View v, MotionEvent e) {
                float dx = e.getRawX() - sx, dy = e.getRawY() - sy;
                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        sx = e.getRawX(); sy = e.getRawY();
                        main.removeCallbacks(timeout);
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        if (Math.abs(dx) > dp(10) && Math.abs(dx) > Math.abs(dy)) { card.setTranslationX(dx); card.setAlpha(1 - Math.min(Math.abs(dx) / card.getWidth(), 1)); }
                        return true;
                    case MotionEvent.ACTION_UP:
                        if (Math.abs(dx) > card.getWidth() * .35f && Math.abs(dx) > Math.abs(dy)) {
                            clear();
                            remove();
                        } else if (-dy > dp(28)) { keep(); dismiss(); }
                        else if (Math.abs(dx) < dp(10) && Math.abs(dy) < dp(10) && !typing) open();
                        else {
                            card.animate().translationX(0).alpha(1).setDuration(180).start();
                            if (!typing) main.postDelayed(timeout, SHOWN_MS);
                        }
                        return true;
                    default:
                        return true;
                }
            }
        });
    }

    private Drawable picture() {
        Icon large = sbn.getNotification().getLargeIcon();
        if (large != null) {
            Drawable d = large.loadDrawable(ctx);
            if (d != null) return d;
        }
        try {
            return ctx.getPackageManager().getApplicationIcon(sbn.getPackageName());
        } catch (android.content.pm.PackageManager.NameNotFoundException e) {
            return null;
        }
    }

    private Notification.Action replyAction() {
        Notification.Action[] actions = sbn.getNotification().actions;
        if (actions == null) return null;
        for (Notification.Action a : actions) {
            RemoteInput[] inputs = a.getRemoteInputs();
            if (inputs == null || a.actionIntent == null) continue;
            for (RemoteInput in : inputs) if (in.getAllowFreeFormInput()) return a;
        }
        return null;
    }

    private void answer(Notification.Action action) {
        typing = true;
        main.removeCallbacks(timeout);
        EditText field = new EditText(ctx);
        field.setHint(Tr.t("Répondre"));
        field.setHintTextColor(0x66FFFFFF);
        field.setTextColor(Color.WHITE);
        field.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        field.setSingleLine(true);
        field.setImeOptions(EditorInfo.IME_ACTION_SEND);
        field.setPadding(dp(14), dp(10), dp(14), dp(10));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(0x1AFFFFFF);
        bg.setCornerRadius(dp(14));
        field.setBackground(bg);
        field.setOnEditorActionListener((v, id, e) -> {
            String message = field.getText().toString().trim();
            if (message.isEmpty()) return true;
            Intent fill = new Intent();
            Bundle results = new Bundle();
            for (RemoteInput in : action.getRemoteInputs()) results.putCharSequence(in.getResultKey(), message);
            RemoteInput.addResultsToIntent(action.getRemoteInputs(), fill, results);
            try {
                action.actionIntent.send(ctx, 0, fill);
                taken = false;
            } catch (PendingIntent.CanceledException ex) {
                keep();
                android.widget.Toast.makeText(ctx, Tr.t("La réponse n'est pas partie"), android.widget.Toast.LENGTH_SHORT).show();
            }
            remove();
            return true;
        });
        LinearLayout.LayoutParams fl = new LinearLayout.LayoutParams(-1, -2);
        fl.topMargin = dp(10);
        card.addView(field, fl);
        if (inside != null) { inside.notifResized(); inside.notifTyping(true); }
        else {
            params.flags &= ~WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
            update();
        }
        field.requestFocus();
        main.postDelayed(() -> ctx.getSystemService(InputMethodManager.class).showSoftInput(field, 0), 250);
    }

    private void open() {
        PendingIntent intent = sbn.getNotification().contentIntent;
        if (intent != null) {
            try {
                if (Build.VERSION.SDK_INT >= 34) {
                    ActivityOptions options = ActivityOptions.makeBasic();
                    options.setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED);
                    intent.send(ctx, 0, null, null, null, null, options.toBundle());
                } else intent.send();
                taken = false;
            } catch (PendingIntent.CanceledException ignored) {
            }
        }
        keep();
        dismiss();
    }

    /** La repose dans le volet des notifications, sans son ni bannière. */
    private void keep() {
        if (!taken) return;
        taken = false;
        Notification from = sbn.getNotification();
        android.app.NotificationManager manager = service.getSystemService(android.app.NotificationManager.class);
        manager.createNotificationChannel(new android.app.NotificationChannel("kept", Tr.t("Notifications passées par l'îlot"),
                android.app.NotificationManager.IMPORTANCE_LOW));
        Notification.Builder copy = new Notification.Builder(service, "kept").setSmallIcon(R.drawable.ic_stat)
                .setContentTitle(from.extras.getCharSequence(Notification.EXTRA_TITLE))
                .setContentText(from.extras.getCharSequence(Notification.EXTRA_TEXT))
                .setWhen(from.when).setShowWhen(true).setAutoCancel(true)
                .setContentIntent(from.contentIntent);
        if (from.getLargeIcon() != null) copy.setLargeIcon(from.getLargeIcon());
        if (from.actions != null) for (Notification.Action a : from.actions) copy.addAction(a);
        try {
            manager.notify(sbn.getKey(), 1, copy.build());
        } catch (RuntimeException ignored) {
        }
    }

    private void clear() {
        taken = false;
        try {
            service.cancelNotification(sbn.getKey());
        } catch (RuntimeException ignored) {
        }
    }

    private void show() {
        // Retirée d'Android d'abord : c'est ce qui fait partir sa bannière.
        taken = true;
        try {
            service.cancelNotification(sbn.getKey());
        } catch (RuntimeException e) {
            taken = false;
        }
        Island island = RemoteService.islandNow();
        if (island != null) {
            host.removeView(card);
            card.setBackground(null);
            card.setMinimumHeight(0);
            card.setPadding(dp(18), island.notifTopPad(), dp(18), dp(16));
            if (island.showNotif(card)) {
                inside = island;
                attached = true;
                main.postDelayed(timeout, SHOWN_MS);
                return;
            }
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(Color.BLACK);
            bg.setCornerRadius(dp(30));
            card.setBackground(bg);
            card.setMinimumHeight(dp(92));
            card.setPadding(dp(16), dp(14), dp(16), dp(14));
            FrameLayout.LayoutParams cl = new FrameLayout.LayoutParams(-1, -2);
            cl.leftMargin = cl.rightMargin = dp(8);
            host.addView(card, cl);
        }
        boolean above = ctx instanceof IslandService;
        params = new WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT,
                above ? WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY : WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
                        | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
                PixelFormat.TRANSLUCENT);
        params.gravity = Gravity.TOP;
        params.y = dp(6);
        params.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        host.setPadding(0, dp(24), 0, dp(4));       // sous la caméra
        host.setOnTouchListener((v, e) -> {
            if (e.getAction() == MotionEvent.ACTION_OUTSIDE && typing) remove();
            return false;
        });
        try {
            wm.addView(host, params);
            attached = true;
        } catch (RuntimeException e) {
            current = null;
            keep();
            return;
        }
        card.setAlpha(0);
        card.setScaleX(.6f);
        card.setScaleY(.4f);
        card.post(() -> {
            card.setPivotX(card.getWidth() / 2f);
            card.setPivotY(0);
            card.animate().alpha(1).scaleX(1).scaleY(1).setDuration(420)
                    .setInterpolator(new android.view.animation.OvershootInterpolator(1.2f)).start();
        });
        main.postDelayed(timeout, SHOWN_MS);
    }

    private void update() {
        if (!attached) return;
        try {
            wm.updateViewLayout(host, params);
        } catch (RuntimeException ignored) {
        }
    }

    private void dismiss() {
        main.removeCallbacks(timeout);
        if (inside != null) { remove(); return; }
        card.animate().alpha(0).scaleX(.6f).scaleY(.4f).setDuration(220).start();
        main.postDelayed(this::remove, 240);
    }

    private void remove() {
        main.removeCallbacks(timeout);
        if (current == this) current = null;
        if (!attached) return;
        attached = false;
        if (inside != null) { inside.endNotif(card); return; }
        try {
            wm.removeView(host);
        } catch (RuntimeException ignored) {
        }
    }

    private TextView label(float sp, int color, Typeface face, int lines, CharSequence value) {
        TextView t = new TextView(ctx);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(face);
        t.setMaxLines(lines);
        t.setEllipsize(TextUtils.TruncateAt.END);
        t.setText(value);
        return t;
    }

    private int dp(float v) { return Math.round(v * density); }
}
