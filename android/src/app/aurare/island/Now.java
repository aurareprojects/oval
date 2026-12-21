package app.aurare.island;

import android.graphics.Bitmap;
import android.graphics.Color;
import android.os.SystemClock;

/** Ce que l'îlot montre : un titre, d'où qu'il vienne (le Mac ou le téléphone). */
final class Now {
    boolean mac;                         // vrai : ça joue sur le Mac ; faux : sur le téléphone
    String title = "", artist = "", app = "";
    String appBundle = "";              // Mac : l'identifiant de l'app (pour son icône) ; téléphone : le nom du paquet
    long duration;                       // ms, 0 : direct
    long position;                       // ms, au moment `at`
    long at = SystemClock.elapsedRealtime();
    boolean playing;
    String fromKind = "", fromName = "";   // d'où ça joue (« la playlist », « A-List Pop »), si le Mac le dit
    String fromPath = "", albumPath = "", artistPath = "";   // les pages Deezer : d'où ça joue, l'album, l'artiste
    int macTint = 0;                       // la couleur calculée par le Mac (0 : pas reçue)
    String badge = "", output = "";      // « lossless » / « hires » / « atmos », et le nom de la sortie du son
    boolean remembered;                  // vrai : plus rien ne joue, c'est le dernier morceau gardé (voir LastPlayed)
    boolean live;                        // vrai : pas de musique, la pilule ne montre que ce qui se passe sur le téléphone (voir Live)
    boolean file;                        // vrai : ce n'est pas de la musique mais un fichier reçu du Mac
    Bitmap art;
    String artId = "";
    Boolean favorite, shuffle;           // null : l'app ne le dit pas
    int repeat = -1;                     // -1 : inconnu, 0 off, 1 all, 2 one
    int tint = 0xFF8B5CF6;        // sans pochette : le violet de Mirror
    /** Le Mac montre encore la pochette de ce titre-là (la nouvelle n'est pas arrivée) : la bascule attend. */
    String coverOf = "", platform = "";       // `platform` : le site qui joue dans un navigateur du Mac (« youtube »)

    /** Position maintenant, calculée depuis la dernière annonce. */
    long now() {
        long p = position + (playing ? SystemClock.elapsedRealtime() - at : 0);
        return duration > 0 ? Math.min(Math.max(p, 0), duration) : Math.max(p, 0);
    }

    /** Même couleur que sur le Mac : la couleur moyenne de la pochette, éclaircie pour rester lisible. */
    static int tintOf(Bitmap art) {
        if (art == null) return Color.WHITE;
        // La moyenne de toute la pochette, comme sur le Mac (réduire à 1 × 1 ne lirait que le pixel du milieu).
        int side = 32;
        Bitmap small = Bitmap.createScaledBitmap(art, side, side, true);
        int[] pixels = new int[side * side];
        small.getPixels(pixels, 0, side, 0, 0, side, side);
        long r = 0, g = 0, b = 0;
        for (int p : pixels) {
            r += Color.red(p);
            g += Color.green(p);
            b += Color.blue(p);
        }
        int pixel = Color.rgb((int) (r / pixels.length), (int) (g / pixels.length), (int) (b / pixels.length));
        float[] hsv = new float[3];
        Color.colorToHSV(pixel, hsv);
        hsv[1] = Math.min(hsv[1], 0.55f);
        hsv[2] = Math.max(hsv[2], 0.8f);
        return Color.HSVToColor(hsv);
    }
}
