package app.aurare.island;

import android.accessibilityservice.AccessibilityService;
import android.content.Intent;
import android.view.accessibility.AccessibilityEvent;

/**
 * Ne lit rien : sert seulement à poser l'îlot AU-DESSUS de la barre d'état, où une fenêtre
 * ordinaire ne reçoit pas les touchers. Android le relance tout seul au démarrage du téléphone.
 */
public class IslandService extends AccessibilityService {
    static volatile IslandService instance;

    @Override protected void onServiceConnected() {
        instance = this;
        // Au démarrage du téléphone : relancer la liaison avec le Mac, si le téléphone est appairé.
        try {
            if (getSharedPreferences("island", MODE_PRIVATE).getString("token", null) != null)
                startForegroundService(new Intent(this, RemoteService.class));
        } catch (RuntimeException ignored) {
        }
        RemoteService.islandContextChanged();
    }

    @Override public void onAccessibilityEvent(AccessibilityEvent event) { }

    @Override public void onInterrupt() { }

    @Override public boolean onUnbind(Intent intent) {
        instance = null;
        RemoteService.islandContextChanged();
        return super.onUnbind(intent);
    }
}
