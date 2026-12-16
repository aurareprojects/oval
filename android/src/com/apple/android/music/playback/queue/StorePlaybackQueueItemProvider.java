package com.apple.android.music.playback.queue;

import android.os.Parcel;
import android.os.Parcelable;

/**
 * « Ces titres du catalogue » : ce qu'Apple Music attend pour ajouter à sa file (voir PhoneQueue).
 * Apple relit l'objet avec sa propre classe du même nom : le nom et l'ordre des champs ne changent pas.
 */
public final class StorePlaybackQueueItemProvider implements Parcelable {
    private final String[] ids;
    public StorePlaybackQueueItemProvider(String[] ids) { this.ids = ids; }
    @Override public int describeContents() { return 0; }
    @Override public void writeToParcel(Parcel out, int flags) {
        // Le premier nombre est le numéro de cet ajout : Apple range les titres sous ce numéro, deux ajouts
        // avec le même se marchent dessus. Les trois suivants sont ses valeurs par défaut.
        out.writeInt(java.util.concurrent.ThreadLocalRandom.current().nextInt(100_000, 1_000_000_000));
        out.writeInt(-1); out.writeInt(0); out.writeInt(-1);
        out.writeString(null); out.writeString(null); out.writeString(null);
        out.writeInt(0); out.writeString(null); out.writeInt(0);
        out.writeInt(ids.length); out.writeStringArray(ids);
    }
    public static final Parcelable.Creator<StorePlaybackQueueItemProvider> CREATOR = new Parcelable.Creator<StorePlaybackQueueItemProvider>() {
        @Override public StorePlaybackQueueItemProvider createFromParcel(Parcel in) {
            for (int i = 0; i < 4; i++) in.readInt();
            for (int i = 0; i < 3; i++) in.readString();
            in.readInt(); in.readString(); in.readInt();
            String[] ids = new String[in.readInt()];
            in.readStringArray(ids);
            return new StorePlaybackQueueItemProvider(ids);
        }
        @Override public StorePlaybackQueueItemProvider[] newArray(int n) { return new StorePlaybackQueueItemProvider[n]; }
    };
}
