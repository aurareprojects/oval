package app.aurare.island;

/**
 * Quelle source l'îlot montre-t-il : le Mac ou le téléphone ? Règles pures (aucun appel Android, l'heure
 * est donnée par l'appelant) : elles se testent sur un simple JVM, voir android/test/SourceChooserTest.java.
 *
 * - La source qui a DÉMARRÉ en dernier prend le focus, et le garde même en pause.
 * - Si la source choisie reste en pause plus de IDLE_MS et que l'autre joue, on passe à l'autre.
 * - Rien de choisi : celle qui joue (le Mac d'abord), sinon la dernière connue, un moment seulement.
 */
final class SourceChooser {
    static final long IDLE_MS = 10000;

    /** Ce qu'on montre. */
    enum Pick { MAC, PHONE, NONE }

    private Boolean focusMac;          // null : pas encore de choix
    private long focusPausedAt;

    /** Une source se met à jour : a-t-elle démarré, ou s'est-elle mise en pause ? */
    void transition(boolean onMac, boolean wasPlaying, boolean isPlaying, long now) {
        if (isPlaying && !wasPlaying) focusMac = onMac;
        if (wasPlaying && !isPlaying && focusMac != null && focusMac == onMac) focusPausedAt = now;
    }

    /** Force le focus (tap sur l'étiquette, « Reprendre ici » réussi). */
    void focus(boolean onMac, long now) {
        focusMac = onMac;
        focusPausedAt = now;
    }

    /**
     * @param pausedSince depuis quand plus rien ne joue (pour laisser la pilule un moment après une pause)
     * @param expanded    l'îlot est déplié : on ne le vide jamais sous les doigts
     */
    Pick pick(boolean macThere, boolean macPlays, boolean phoneThere, boolean phonePlays,
              boolean expanded, long pausedSince, long now) {
        if (focusMac != null) {
            boolean mineThere = focusMac ? macThere : phoneThere, minePlays = focusMac ? macPlays : phonePlays;
            boolean otherThere = focusMac ? phoneThere : macThere, otherPlays = focusMac ? phonePlays : macPlays;
            Pick mine = focusMac ? Pick.MAC : Pick.PHONE, other = focusMac ? Pick.PHONE : Pick.MAC;
            if (mineThere) {
                if (minePlays) return mine;
                if (otherThere && otherPlays && !(expanded || now - focusPausedAt < IDLE_MS)) return other;
                if (!otherThere || !otherPlays) return expanded || now - pausedSince < IDLE_MS ? mine : Pick.NONE;
                return mine;
            }
        }
        if (macThere && macPlays) return Pick.MAC;
        if (phoneThere && phonePlays) return Pick.PHONE;
        if (!macThere && !phoneThere) return Pick.NONE;
        return expanded || now - pausedSince < IDLE_MS ? (macThere ? Pick.MAC : Pick.PHONE) : Pick.NONE;
    }

    boolean focusIsMac() { return focusMac != null && focusMac; }
}
