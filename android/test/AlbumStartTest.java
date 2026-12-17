package app.aurare.island;

import java.util.Arrays;
import java.util.List;

public class AlbumStartTest {
    public static void main(String[] args) {
        List<String> album = Arrays.asList("a", "b", "c", "d");
        check(album, "a", "[a, b, c, d]", "le premier titre : tout l'album");
        check(album, "c", "[c, d]", "un titre du milieu : de lui à la fin");
        check(album, "d", "[d]", "le dernier titre : lui seul");
        check(album, "z", "[z, a, b, c, d]", "un titre que l'album ne liste pas : lui, puis l'album");
        check(Arrays.<String>asList(), "z", "[z]", "album vide : le titre seul");
        System.out.println("AlbumStart : tout est bon");
    }

    private static void check(List<String> ids, String id, String wanted, String what) {
        String got = AlbumStart.from(ids, id).toString();
        if (!got.equals(wanted)) throw new AssertionError(what + " : " + got + " au lieu de " + wanted);
    }
}
