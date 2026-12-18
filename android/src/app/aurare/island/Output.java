package app.aurare.island;

import android.content.Context;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;

/** Où sort le son du téléphone en ce moment : écouteurs Bluetooth, câble, USB, ou son haut-parleur. */
final class Output {
    private Output() {}

    /** Le nom de ce téléphone (« Galaxy S25 d'Andy »), tel que l'a donné la personne dans les réglages. */
    static String device(Context ctx) {
        String name = android.provider.Settings.Global.getString(ctx.getContentResolver(), "device_name");
        return name == null || name.trim().isEmpty() ? android.os.Build.MODEL : name.trim();
    }

    /** Le nom à montrer (« AirPods de Andy », « Haut-parleur »…). */
    static String name(Context ctx) {
        AudioManager audio = ctx.getSystemService(AudioManager.class);
        if (audio == null) return "";
        AudioDeviceInfo best = null;
        for (AudioDeviceInfo d : audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)) {
            int rank = rank(d.getType());
            if (rank > 0 && (best == null || rank > rank(best.getType()))) best = d;
        }
        if (best == null) return Tr.t("Haut-parleur");
        int type = best.getType();
        if (type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER || type == AudioDeviceInfo.TYPE_BUILTIN_EARPIECE) return Tr.t("Haut-parleur");
        CharSequence product = best.getProductName();
        String shown = product == null ? "" : product.toString().trim();
        if (shown.isEmpty() || shown.equals(android.os.Build.MODEL)) {
            return Tr.t(type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || type == AudioDeviceInfo.TYPE_BLE_HEADSET ? "Écouteurs Bluetooth"
                    : type == AudioDeviceInfo.TYPE_USB_DEVICE || type == AudioDeviceInfo.TYPE_USB_HEADSET ? "USB" : "Écouteurs");
        }
        return shown;
    }

    /** Ce qui l'emporte quand plusieurs sorties existent : le Bluetooth et les câbles passent avant le haut-parleur. */
    private static int rank(int type) {
        switch (type) {
            case AudioDeviceInfo.TYPE_BLUETOOTH_A2DP: case AudioDeviceInfo.TYPE_BLE_HEADSET: case AudioDeviceInfo.TYPE_BLE_BROADCAST: return 5;
            case AudioDeviceInfo.TYPE_USB_DEVICE: case AudioDeviceInfo.TYPE_USB_HEADSET: return 4;
            case AudioDeviceInfo.TYPE_WIRED_HEADPHONES: case AudioDeviceInfo.TYPE_WIRED_HEADSET: case AudioDeviceInfo.TYPE_LINE_ANALOG: case AudioDeviceInfo.TYPE_LINE_DIGITAL: return 3;
            case AudioDeviceInfo.TYPE_BUILTIN_SPEAKER: return 1;
            default: return 0;
        }
    }
}
