package app.aurare.island;

import java.util.ArrayList;
import java.util.List;

/** « Lancer l'album » depuis un de ses titres : on part de ce titre, comme sur le Mac. Règle pure, testée. */
final class AlbumStart {
    private AlbumStart() { }

    /** `ids` : les titres de l'album dans l'ordre. Rend ceux à jouer, `id` en premier. */
    static List<String> from(List<String> ids, String id) {
        int at = ids.indexOf(id);
        if (at >= 0) return new ArrayList<>(ids.subList(at, ids.size()));
        List<String> out = new ArrayList<>();
        out.add(id);
        out.addAll(ids);
        return out;
    }
}
