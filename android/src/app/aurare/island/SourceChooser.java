package app.aurare.island;

/**
 * Quelle source l'îlot montre-t-il : le Mac ou le téléphone ? Règles pures (aucun appel Android, l'heure
 * est donnée par l'appelant) : elles se testent sur un simple JVM, voir android/test/SourceChooserTest.java.
 *
 * - On montre toujours l'appareil qui joue ; il n'y a pas de bascule à la main.
 * - Les deux jouent : celui qui a démarré en dernier. Aucun : le dernier qui a joué.
 * - La source choisie s'absente et l'autre ne joue pas : on garde ce qu'on montrait (KEEP), jamais l'autre en pause.
 * - Rien de choisi : celle qui joue (le Mac d'abord), sinon la dernière connue, un moment seulement.
 */
final class SourceChooser {
    static final long IDLE_MS = 10000;

    /** Ce qu'on montre. */
    enum Pick { MAC, PHONE, NONE, KEEP }

    private Boolean focusMac;          // null : pas encore de choix
    private long focusPausedAt;

    /** Une source se met à jour : a-t-elle démarré, ou s'est-elle mise en pause ? */
    void transition(boolean onMac, boolean wasPlaying, boolean isPlaying, long now) {
        if (isPlaying && !wasPlaying) focusMac = onMac;
        if (wasPlaying && !isPlaying && focusMac != null && focusMac == onMac) focusPausedAt = now;
    }

    /** Force le focus. */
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
                if (otherThere && otherPlays) return other;
                return expanded || now - pausedSince < IDLE_MS ? mine : Pick.NONE;
            }
            if (otherThere && !otherPlays) return Pick.KEEP;
        }
        if (macThere && macPlays) return Pick.MAC;
        if (phoneThere && phonePlays) return Pick.PHONE;
        if (!macThere && !phoneThere) return Pick.NONE;
        // Rien ne joue : le même appareil que celui montré îlot fermé (celui du focus, le téléphone faute de choix).
        // Choisir « le Mac d'abord » seulement déplié faisait changer de morceau à chaque ouverture et fermeture.
        boolean mac = focusIsMac() ? macThere : !phoneThere;
        return expanded || now - pausedSince < IDLE_MS ? (mac ? Pick.MAC : Pick.PHONE) : Pick.NONE;
    }

    boolean focusIsMac() { return focusMac != null && focusMac; }
}
