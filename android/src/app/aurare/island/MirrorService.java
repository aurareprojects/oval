package app.aurare.island;

import android.service.notification.NotificationListenerService;

/**
 * Vide exprès : être « écouteur de notifications » est la condition d'Android pour
 * voir et mettre en pause le lecteur d'une autre application (Apple Music).
 * Aucune notification n'est lue.
 */
public class MirrorService extends NotificationListenerService {
}
