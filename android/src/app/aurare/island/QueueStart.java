package app.aurare.island;

import java.text.Normalizer;
import java.util.List;

/** Où commence « À suivre » dans la file que donne une app. Règle pure, testée par `test/QueueStartTest.java`. */
final class QueueStart {
    private QueueStart() { }

    /**
     * `titles` : la file de l'app ; `active` : la place du titre qu'elle dit jouer (-1 : inconnue) ; `playing` : le titre
     * qui joue vraiment. Apple Music donne parfois le numéro du titre d'avant : sans cette vérification, le titre en
     * cours s'affichait en première ligne, et rien ne pouvait passer devant.
     */
    static int of(List<String> titles, int active, String playing) {
        int from = active + 1;
        String now = plain(playing);
        if (now.isEmpty() || (active >= 0 && now.equals(plain(titles.get(active))))) return from;
        int until = active < 0 ? titles.size() : Math.min(titles.size(), from + 3);
        for (int i = from; i < until; i++) if (now.equals(plain(titles.get(i)))) return i + 1;
        return from;
    }

    private static String plain(String title) {
        if (title == null) return "";
        return Normalizer.normalize(title, Normalizer.Form.NFD).toLowerCase()
                .replaceAll("\\(.*?\\)|\\[.*?\\]", "").replaceAll("[^\\p{L}\\p{N}]", "");
    }
}
