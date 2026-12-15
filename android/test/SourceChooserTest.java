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
        // Il se met en pause alors que le Mac joue : on reste dessus 10 s, puis on bascule.
        s.transition(false, true, false, 1000);
        eq(s.pick(true, true, true, false, false, 0, 5000), PH, "pause récente : on reste");
        eq(s.pick(true, true, true, false, false, 0, 12000), MAC, "pause longue : on passe au Mac");
        eq(s.pick(true, true, true, false, true, 0, 12000), PH, "déplié : jamais de saut");
        // Plus rien ne joue : la pilule reste 10 s après la pause, puis disparaît.
        eq(s.pick(false, false, true, false, false, 1000, 5000), PH, "après la pause");
        eq(s.pick(false, false, true, false, false, 1000, 20000), NONE, "puis plus rien");
        // Tap sur l'étiquette.
        s.focus(true, 30000);
        eq(s.pick(true, false, true, false, false, 29000, 31000), MAC, "tap : le Mac");
        eq(s.focusIsMac(), true, "focus Mac");
        System.out.println("SourceChooserTest : " + n + " vérifications OK");
    }
}
