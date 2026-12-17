package app.aurare.island;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.animation.OvershootInterpolator;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import java.util.ArrayList;

/** « Envoyer au Mac » : une zone avec un « + », puis Galerie ou Fichiers. S'ouvre en secouant le téléphone, îlot ouvert. */
public class SendActivity extends Activity {
    private float density;

    private int dp(float v) { return Math.round(v * density); }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        density = getResources().getDisplayMetrics().density;
        FrameLayout screen = new FrameLayout(this);
        screen.setBackgroundColor(0x66000000);
        screen.setOnClickListener(v -> finish());

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16), dp(16), dp(16), dp(16));
        card.setBackground(round(Color.BLACK, 38));
        card.setClickable(true);

        LinearLayout zone = new LinearLayout(this);
        zone.setOrientation(LinearLayout.VERTICAL);
        zone.setGravity(Gravity.CENTER);
        GradientDrawable dashed = round(0x0DFFFFFF, 24);
        dashed.setStroke(dp(1.5f), 0x40FFFFFF, dp(7), dp(5));
        zone.setBackground(dashed);
        TextView plus = text(44, Color.WHITE, "+", Typeface.create("sans-serif-light", Typeface.NORMAL));
        zone.addView(plus);
        zone.addView(text(14, 0x99FFFFFF, Tr.t("Envoyer au Mac"), Typeface.create("sans-serif-medium", Typeface.NORMAL)));
        card.addView(zone, new LinearLayout.LayoutParams(-1, dp(150)));

        LinearLayout choices = new LinearLayout(this);
        choices.setVisibility(View.GONE);
        choices.addView(choice(Tr.t("Galerie"), v -> pick("image/*", true)), new LinearLayout.LayoutParams(0, dp(48), 1));
        LinearLayout.LayoutParams second = new LinearLayout.LayoutParams(0, dp(48), 1);
        second.leftMargin = dp(10);
        choices.addView(choice(Tr.t("Fichiers"), v -> pick("*/*", false)), second);
        LinearLayout.LayoutParams cl = new LinearLayout.LayoutParams(-1, -2);
        cl.topMargin = dp(12);
        card.addView(choices, cl);
        zone.setOnClickListener(v -> {
            choices.setVisibility(View.VISIBLE);
            plus.animate().rotation(45).setDuration(300).start();
        });

        FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(-1, -2, Gravity.TOP);
        at.leftMargin = at.rightMargin = dp(16);
        at.topMargin = dp(64);
        screen.addView(card, at);
        setContentView(screen);
        card.setScaleX(.7f); card.setScaleY(.7f); card.setAlpha(0);
        card.animate().scaleX(1).scaleY(1).alpha(1).setDuration(380).setInterpolator(new OvershootInterpolator(1.3f)).start();
    }

    private GradientDrawable round(int color, float radius) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(radius));
        return d;
    }

    private TextView text(float sp, int color, String value, Typeface face) {
        TextView t = new TextView(this);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(face);
        t.setGravity(Gravity.CENTER);
        t.setText(value);
        return t;
    }

    private TextView choice(String label, View.OnClickListener click) {
        TextView t = text(15, Color.WHITE, label, Typeface.create("sans-serif-medium", Typeface.NORMAL));
        t.setBackground(round(0x26FFFFFF, 99));
        t.setOnClickListener(click);
        return t;
    }

    private void pick(String type, boolean gallery) {
        Intent ask = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type)
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        if (gallery && android.os.Build.VERSION.SDK_INT >= 33) {
            ask = new Intent(android.provider.MediaStore.ACTION_PICK_IMAGES)
                    .putExtra(android.provider.MediaStore.EXTRA_PICK_IMAGES_MAX, 20);
        }
        startActivityForResult(ask, 1);
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (result != RESULT_OK || data == null) return;
        ArrayList<Uri> uris = new ArrayList<>();
        ClipData many = data.getClipData();
        for (int i = 0; many != null && i < many.getItemCount(); i++) uris.add(many.getItemAt(i).getUri());
        if (uris.isEmpty() && data.getData() != null) uris.add(data.getData());
        if (uris.isEmpty()) return;
        if (RemoteService.linked()) RemoteService.upload(uris);
        else Toast.makeText(this, Tr.t("Mirror n'est pas relié au Mac"), Toast.LENGTH_SHORT).show();
        finish();
    }
}
