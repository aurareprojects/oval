package app.aurare.island;

import android.app.Activity;
import android.content.ClipData;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Toast;
import java.util.ArrayList;

/** Ouvre la galerie ou les fichiers et envoie au Mac ce qui est choisi. La zone elle-même est dans l'îlot (DropZone). */
public class SendActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (state != null) return;                 // recréée pendant que le sélecteur est ouvert : on attend sa réponse
        boolean gallery = getIntent().getBooleanExtra("gallery", false);
        try { pick(gallery ? "image/*" : "*/*", gallery); } catch (RuntimeException none) { finish(); }
    }

    private void pick(String type, boolean gallery) {
        Intent ask = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type)
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        if (gallery && android.os.Build.VERSION.SDK_INT >= 33) {
            ask = new Intent(android.provider.MediaStore.ACTION_PICK_IMAGES)
                    .putExtra(android.provider.MediaStore.EXTRA_PICK_IMAGES_MAX, 20);
        }
        startActivityForResult(ask, 1);
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (result != RESULT_OK || data == null) { finish(); return; }
        ArrayList<Uri> uris = new ArrayList<>();
        ClipData many = data.getClipData();
        for (int i = 0; many != null && i < many.getItemCount(); i++) uris.add(many.getItemAt(i).getUri());
        if (uris.isEmpty() && data.getData() != null) uris.add(data.getData());
        if (uris.isEmpty()) { finish(); return; }
        if (RemoteService.linked()) RemoteService.upload(uris);
        else Toast.makeText(this, Tr.t("Mirror n'est pas relié au Mac"), Toast.LENGTH_SHORT).show();
        finish();
    }
}
