package app.aurare.island;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Toast;
import java.util.ArrayList;

/**
 * « Partager » → Mirror : reçoit des fichiers d'une autre appli et les envoie au Mac. Aucun écran :
 * l'avancement se voit dans la pilule (RemoteService).
 */
@SuppressWarnings("deprecation")   // les versions typées n'existent qu'à partir d'Android 13
public class ShareActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (!Experiments.files(this)) {
            Toast.makeText(this, Tr.t("Allume « Fichiers » dans Réglages › Expérimental"), Toast.LENGTH_LONG).show();
            finish();
            return;
        }
        Intent in = getIntent();
        ArrayList<Uri> uris = new ArrayList<>();
        if (Intent.ACTION_SEND.equals(in.getAction())) {
            Uri one = (Uri) in.getParcelableExtra(Intent.EXTRA_STREAM);
            if (one != null) uris.add(one);
        } else if (Intent.ACTION_SEND_MULTIPLE.equals(in.getAction())) {
            ArrayList<Uri> many = in.getParcelableArrayListExtra(Intent.EXTRA_STREAM);
            if (many != null) uris.addAll(many);
        }
        if (uris.isEmpty() || !RemoteService.linked()) {
            Toast.makeText(this, Tr.t(uris.isEmpty() ? "Rien à envoyer" : "Mirror n'est pas relié au Mac"), Toast.LENGTH_SHORT).show();
        } else {
            RemoteService.upload(uris);
        }
        finish();
    }
}
