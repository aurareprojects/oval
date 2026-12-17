package app.aurare.island;

/** Test sans Android : `sh android/test/run.sh`. Un `main` simple, il échoue en lançant une erreur. */
public class SourceChooserTest {
    static int n;
    static void eq(Object a, Object b, String what) {
        n++;
        if (!a.equals(b)) throw new AssertionError(what + " : attendu " + b + ", obtenu " + a);
    }

    public static void main(String[] x) {
        SourceChooser.Pick MAC = SourceChooser.Pick.MAC, PH = SourceChooser.Pick.PHONE, NONE = SourceChooser.Pick.NONE;
        SourceChooser s = new SourceChooser();
        eq(s.pick(false, false, false, false, false, 0, 0), NONE, "rien du tout");
        eq(s.pick(true, true, true, true, false, 0, 0), MAC, "sans choix, le Mac d'abord");
        // Le téléphone démarre en dernier : il prend le focus.
        s.transition(true, false, true, 100);
        s.transition(false, false, true, 200);
        eq(s.pick(true, true, true, true, false, 0, 300), PH, "le dernier démarré gagne");
        // Il se met en pause alors que le Mac joue : on passe au Mac tout de suite, même déplié.
        s.transition(false, true, false, 1000);
        eq(s.pick(true, true, true, false, false, 0, 1100), MAC, "l'autre joue : on la montre");
        eq(s.pick(true, true, true, false, true, 0, 1100), MAC, "même déplié");
        eq(s.pick(true, false, true, false, false, 1000, 5000), PH, "plus personne : le dernier qui a joué");
        // Plus rien ne joue : la pilule reste 10 s après la pause, puis disparaît.
        eq(s.pick(false, false, true, false, false, 1000, 5000), PH, "après la pause");
        eq(s.pick(false, false, true, false, false, 1000, 20000), NONE, "puis plus rien");
        // Focus forcé.
        s.focus(true, 30000);
        eq(s.pick(true, false, true, false, false, 29000, 31000), MAC, "focus : le Mac");
        eq(s.focusIsMac(), true, "focus Mac");
        // Les deux en pause, et la source montrée disparaît un instant (liaison qui saute, app qui republie son lecteur
        // à vide) : on garde ce qu'on montrait. L'îlot alternait sinon tout seul entre Apple Music et Deezer.
        eq(s.pick(false, false, true, false, false, 29000, 31000), SourceChooser.Pick.KEEP, "le Mac s'absente : pas le morceau du téléphone");
        eq(s.pick(false, false, true, true, false, 29000, 31000), PH, "le Mac s'absente, le téléphone joue : lui");
        s.focus(false, 40000);
        eq(s.pick(true, false, false, false, false, 39000, 41000), SourceChooser.Pick.KEEP, "le téléphone s'absente : pas le morceau du Mac");
        eq(s.pick(true, false, false, false, true, 39000, 41000), SourceChooser.Pick.KEEP, "même déplié");
        // Rien ne joue, personne n'a encore été choisi (app fraîchement lancée), un morceau en pause de chaque côté :
        // ouvrir ou fermer l'îlot ne doit pas changer de morceau.
        SourceChooser fresh = new SourceChooser();
        eq(fresh.pick(true, false, true, false, true, 0, 5000), PH, "sans choix, déplié : le même que fermé");
        eq(fresh.pick(true, false, true, false, false, 0, 5000), PH, "sans choix, fermé juste après");
        eq(fresh.pick(true, false, false, false, true, 0, 5000), MAC, "sans choix, le Mac seul");
        System.out.println("SourceChooserTest : " + n + " vérifications OK");
    }
}
