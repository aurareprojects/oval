package app.aurare.island;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.ImageFormat;
import android.graphics.SurfaceTexture;
import android.hardware.camera2.*;
import android.media.Image;
import android.media.ImageReader;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.view.Gravity;
import android.view.Surface;
import android.view.TextureView;
import android.widget.FrameLayout;
import android.widget.TextView;
import com.google.zxing.*;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import java.nio.ByteBuffer;
import java.util.Collections;

/** Scanne le QR code de la fenêtre « Téléphone » du Mac et rouvre l'écran de connexion, déjà rempli. Caméra seulement ici, jamais en fond. */
public final class ScanActivity extends Activity {
    private TextureView view;
    private CameraDevice camera;
    private CameraCaptureSession session;
    private ImageReader reader;
    private HandlerThread thread;
    private Handler work;
    private volatile boolean done;
    private long last;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        view = new TextureView(this);
        root.addView(view, new FrameLayout.LayoutParams(-1, -1, Gravity.CENTER));
        TextView hint = new TextView(this);
        hint.setText(Tr.t("Vise le QR code de la fenêtre « Téléphone » du Mac"));
        hint.setTextColor(Color.WHITE);
        hint.setTextSize(16);
        hint.setGravity(Gravity.CENTER);
        hint.setPadding(48, 96, 48, 0);
        hint.setShadowLayer(8, 0, 0, Color.BLACK);
        root.addView(hint, new FrameLayout.LayoutParams(-1, -2, Gravity.TOP));
        setContentView(root);
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) requestPermissions(new String[] { Manifest.permission.CAMERA }, 7);
    }

    @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        if (results.length == 0 || results[0] != PackageManager.PERMISSION_GRANTED) finish(); else open();
    }

    @Override protected void onResume() {
        super.onResume();
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) open();
    }

    @Override protected void onPause() {
        close();
        super.onPause();
    }

    private void open() {
        if (camera != null || thread != null) return;
        if (!view.isAvailable()) {
            view.setSurfaceTextureListener(new TextureView.SurfaceTextureListener() {
                @Override public void onSurfaceTextureAvailable(SurfaceTexture t, int w, int h) { open(); }
                @Override public void onSurfaceTextureSizeChanged(SurfaceTexture t, int w, int h) { }
                @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture t) { return true; }
                @Override public void onSurfaceTextureUpdated(SurfaceTexture t) { }
            });
            return;
        }
        thread = new HandlerThread("scan");
        thread.start();
        work = new Handler(thread.getLooper());
        try {
            CameraManager manager = (CameraManager) getSystemService(CAMERA_SERVICE);
            String id = null;
            for (String candidate : manager.getCameraIdList()) {
                Integer facing = manager.getCameraCharacteristics(candidate).get(CameraCharacteristics.LENS_FACING);
                if (facing != null && facing == CameraCharacteristics.LENS_FACING_BACK) { id = candidate; break; }
            }
            if (id == null) { finish(); return; }
            android.util.Size best = null;
            for (android.util.Size s : manager.getCameraCharacteristics(id).get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP).getOutputSizes(ImageFormat.YUV_420_888))
                if (s.getWidth() <= 1280 && s.getHeight() <= 960 && s.getWidth() * 9 == s.getHeight() * 16 && (best == null || s.getWidth() > best.getWidth())) best = s;
            if (best == null) best = new android.util.Size(1280, 720);
            final android.util.Size size = best;
            // Écran en portrait : l'image du capteur est tournée, on garde le bon rapport largeur / hauteur.
            int w = getResources().getDisplayMetrics().widthPixels;
            view.setLayoutParams(new FrameLayout.LayoutParams(w, w * size.getWidth() / size.getHeight(), Gravity.CENTER));
            reader = ImageReader.newInstance(size.getWidth(), size.getHeight(), ImageFormat.YUV_420_888, 2);
            reader.setOnImageAvailableListener(r -> look(r), work);
            manager.openCamera(id, new CameraDevice.StateCallback() {
                @Override public void onOpened(CameraDevice device) {
                    camera = device;
                    try {
                        SurfaceTexture texture = view.getSurfaceTexture();
                        texture.setDefaultBufferSize(size.getWidth(), size.getHeight());
                        Surface preview = new Surface(texture);
                        CaptureRequest.Builder request = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);
                        request.addTarget(preview);
                        request.addTarget(reader.getSurface());
                        request.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE);
                        device.createCaptureSession(java.util.Arrays.asList(preview, reader.getSurface()), new CameraCaptureSession.StateCallback() {
                            @Override public void onConfigured(CameraCaptureSession s) {
                                session = s;
                                try { s.setRepeatingRequest(request.build(), null, work); } catch (Exception e) { finish(); }
                            }
                            @Override public void onConfigureFailed(CameraCaptureSession s) { finish(); }
                        }, work);
                    } catch (Exception e) { finish(); }
                }
                @Override public void onDisconnected(CameraDevice device) { device.close(); }
                @Override public void onError(CameraDevice device, int error) { device.close(); finish(); }
            }, work);
        } catch (Exception e) {
            finish();
        }
    }

    /** Une image sur cinq environ : on cherche un QR code, et on s'arrête dès qu'on en trouve un du bon format. */
    private void look(ImageReader r) {
        Image image = r.acquireLatestImage();
        if (image == null) return;
        try {
            long now = android.os.SystemClock.elapsedRealtime();
            if (done || now - last < 150) return;
            last = now;
            Image.Plane plane = image.getPlanes()[0];
            ByteBuffer buffer = plane.getBuffer();
            byte[] data = new byte[buffer.remaining()];
            buffer.get(data);
            int width = image.getWidth(), height = image.getHeight(), stride = plane.getRowStride();
            PlanarYUVLuminanceSource source = new PlanarYUVLuminanceSource(data, stride, height, 0, 0, width, height, false);
            Result result = new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(source)),
                    Collections.singletonMap(DecodeHintType.TRY_HARDER, Boolean.TRUE));
            String text = result.getText();
            if (text == null || !text.startsWith("island://")) return;
            done = true;
            runOnUiThread(() -> {
                startActivity(new Intent(this, MainActivity.class).setData(Uri.parse(text)).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP));
                finish();
            });
        } catch (ReaderException e) {
            // Pas de QR code dans cette image.
        } finally {
            image.close();
        }
    }

    private void close() {
        try { if (session != null) session.close(); } catch (Exception ignored) { }
        try { if (camera != null) camera.close(); } catch (Exception ignored) { }
        try { if (reader != null) reader.close(); } catch (Exception ignored) { }
        session = null; camera = null; reader = null;
        if (thread != null) { thread.quitSafely(); thread = null; }
    }
}
