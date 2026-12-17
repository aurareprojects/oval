package app.aurare.island;

import android.content.Context;
import android.graphics.Typeface;
import android.util.SparseArray;

/** La typo de l'îlot : Inter, la plus proche de celle du Mac (SF Pro, qu'Apple réserve à ses systèmes). Licence : android/fonts/OFL.txt. */
final class Type {
    private static final SparseArray<Typeface> made = new SparseArray<>();

    static synchronized Typeface of(Context context, int weight) {
        Typeface face = made.get(weight);
        if (face == null) {
            try {
                face = new Typeface.Builder(context.getAssets(), "inter.ttf").setFontVariationSettings("'wght' " + weight + ", 'opsz' 14").setWeight(weight).build();
            } catch (RuntimeException ignored) {
            }
            if (face == null) face = Typeface.create(Typeface.DEFAULT, weight, false);
            made.put(weight, face);
        }
        return face;
    }
}
