package app.aurare.island;

import android.content.Context;
import android.content.pm.PackageManager;

/**
 * Deux éditions du même code (voir docs/DECOUPAGE.md) :
 * - « Play » : le lecteur et la télécommande, sans service d'accessibilité, sans installation de mises à jour ;
 * - « complète » : tout, y compris les fonctions expérimentales.
 * On la reconnaît à ce que son manifeste déclare : rien à régler dans le code.
 */
final class Edition {
    private static Boolean full;

    private Edition() { }

    static boolean full(Context context) {
        if (full == null) {
            boolean found = false;
            try {
                String[] asked = context.getPackageManager().getPackageInfo(context.getPackageName(),
                        PackageManager.GET_PERMISSIONS).requestedPermissions;
                if (asked != null) for (String p : asked) if ("android.permission.REQUEST_INSTALL_PACKAGES".equals(p)) found = true;
            } catch (PackageManager.NameNotFoundException ignored) {
            }
            full = found;
        }
        return full;
    }
}
