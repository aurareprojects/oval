package app.aurare.island;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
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
import android.view.View;
import android.view.Surface;
import android.view.TextureView;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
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
    private long last, tuned;
    private CaptureRequest.Builder request;
    private int comp, compMin, compMax;       // correction d'exposition en crans (négative : image plus sombre)

    private Frame frame;
    private android.animation.ValueAnimator sweep;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xFF08080A);
        view = new TextureView(this);
        root.addView(view, new FrameLayout.LayoutParams(-1, -1, Gravity.CENTER));
        frame = new Frame(this);
        root.addView(frame, new FrameLayout.LayoutParams(-1, -1));
        float d = getResources().getDisplayMetrics().density;
        TextView close = new TextView(this);
        close.setText("✕");
        close.setTextColor(Color.WHITE);
        close.setTextSize(18);
        close.setGravity(Gravity.CENTER);
        close.setBackground(round(0x33FFFFFF, 22 * d));
        close.setOnClickListener(v -> finish());
        FrameLayout.LayoutParams cp = new FrameLayout.LayoutParams(Math.round(44 * d), Math.round(44 * d), Gravity.TOP | Gravity.START);
        cp.leftMargin = Math.round(20 * d);
        cp.topMargin = Math.round(20 * d);
        root.addView(close, cp);
        close.setOnApplyWindowInsetsListener((v, insets) -> {
            android.graphics.Insets bars = insets.getInsets(android.view.WindowInsets.Type.systemBars() | android.view.WindowInsets.Type.displayCutout());
            ((FrameLayout.LayoutParams) v.getLayoutParams()).topMargin = Math.round(12 * d) + bars.top;
            v.requestLayout();
            return insets;
        });
        LinearLayout words = new LinearLayout(this);
        words.setOrientation(LinearLayout.VERTICAL);
        words.setGravity(Gravity.CENTER_HORIZONTAL);
        TextView title = new TextView(this);
        title.setText(Tr.t("Scanne le QR code de ton Mac"));
        title.setTextColor(Color.WHITE);
        title.setTextSize(22);
        title.setTypeface(null, android.graphics.Typeface.BOLD);
        title.setGravity(Gravity.CENTER);
        words.addView(title);
        View where = Hints.whereOnMac(this);
        where.setPadding(0, Math.round(12 * d), 0, 0);
        words.addView(where);
        View note = Hints.lock(this, Tr.t("La caméra ne sert qu'à lire ce code"));
        note.setPadding(0, Math.round(18 * d), 0, 0);
        words.addView(note);
        FrameLayout.LayoutParams wp = new FrameLayout.LayoutParams(-1, -2, Gravity.TOP);
        wp.leftMargin = wp.rightMargin = Math.round(28 * d);
        wp.topMargin = Math.round(frame.holeBottom() + 36 * d);
        root.addView(words, wp);
        setContentView(root);
        getWindow().getAttributes().layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        getWindow().setDecorFitsSystemWindows(false);
        getWindow().setStatusBarColor(Color.TRANSPARENT);
        getWindow().setNavigationBarColor(Color.TRANSPARENT);
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) requestPermissions(new String[] { Manifest.permission.CAMERA }, 7);
    }

    private static android.graphics.drawable.GradientDrawable round(int color, float radius) {
        android.graphics.drawable.GradientDrawable g = new android.graphics.drawable.GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(radius);
        return g;
    }

    /**
     * Le décor du scan : le fond de l'appli (violet, comme l'accueil) recouvre l'image de la caméra, avec un trou aux bords doux
     * pour le QR code, quatre coins qui brillent et un trait de lumière qui monte et descend. Le fond « se diffuse » dans le trou.
     */
    static final class Frame extends android.view.View {
        private final android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
        private final android.graphics.Bitmap halo;
        private final float d;
        float sweep;           // 0 → 1 : position du trait de lumière
        boolean found;         // vrai quand un code vient d'être lu : les coins passent au blanc

        Frame(Context context) {
            super(context);
            d = context.getResources().getDisplayMetrics().density;
            halo = android.graphics.BitmapFactory.decodeResource(context.getResources(), R.drawable.halo);
            setLayerType(LAYER_TYPE_SOFTWARE, null);   // le flou du trou ne marche pas sur le processeur graphique
        }

        private float side() {
            android.util.DisplayMetrics m = getResources().getDisplayMetrics();
            return Math.min(Math.min(m.widthPixels, m.heightPixels) * 0.68f, 300 * d);
        }
        private float top() { return getResources().getDisplayMetrics().heightPixels * 0.2f; }
        float holeBottom() { return top() + side(); }

        @Override protected void onDraw(android.graphics.Canvas c) {
            int w = getWidth(), h = getHeight();
            float side = side(), left = (w - side) / 2f, top = top();
            android.graphics.RectF hole = new android.graphics.RectF(left, top, left + side, top + side);
            float radius = 28 * d;
            // 1. Le fond : presque noir, puis la lumière violette de l'accueil.
            c.drawColor(0xF208080A);
            if (halo != null) {
                paint.setAlpha(255);
                c.drawBitmap(halo, null, new android.graphics.RectF(0, 0, w, w * 1920f / 780f), paint);
            }
            // 2. Le trou, aux bords flous : du fond vers la caméra, sans arête.
            paint.setXfermode(new android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.CLEAR));
            paint.setMaskFilter(new android.graphics.BlurMaskFilter(26 * d, android.graphics.BlurMaskFilter.Blur.NORMAL));
            android.graphics.RectF inner = new android.graphics.RectF(hole);
            inner.inset(10 * d, 10 * d);
            c.drawRoundRect(inner, radius, radius, paint);
            paint.setXfermode(null);
            paint.setMaskFilter(null);
            // 3. Les quatre coins, avec leur lueur.
            int color = found ? Color.WHITE : 0xFFA78BFA;
            float len = 40 * d;
            paint.setStyle(android.graphics.Paint.Style.STROKE);
            paint.setStrokeCap(android.graphics.Paint.Cap.ROUND);
            for (int pass = 0; pass < 2; pass++) {
                paint.setStrokeWidth((pass == 0 ? 9 : 4) * d);
                paint.setColor(color);
                paint.setAlpha(pass == 0 ? 70 : 255);
                if (pass == 0) paint.setMaskFilter(new android.graphics.BlurMaskFilter(6 * d, android.graphics.BlurMaskFilter.Blur.NORMAL));
                else paint.setMaskFilter(null);
                corners(c, hole, radius, len);
            }
            // 4. Le trait de lumière qui passe dans le cadre.
            float y = hole.top + 14 * d + (hole.height() - 28 * d) * (0.5f - 0.5f * (float) Math.cos(sweep * Math.PI * 2));
            paint.setStyle(android.graphics.Paint.Style.FILL);
            paint.setShader(new android.graphics.LinearGradient(hole.left + 14 * d, 0, hole.right - 14 * d, 0,
                    new int[] { 0x00A78BFA, 0xFFA78BFA, 0x00A78BFA }, null, android.graphics.Shader.TileMode.CLAMP));
            paint.setAlpha(found ? 0 : 200);
            c.drawRoundRect(hole.left + 14 * d, y - 1.5f * d, hole.right - 14 * d, y + 1.5f * d, 2 * d, 2 * d, paint);
            paint.setShader(null);
        }

        private void corners(android.graphics.Canvas c, android.graphics.RectF r, float radius, float len) {
            android.graphics.Path path = new android.graphics.Path();
            float k = radius * 2;
            path.moveTo(r.left, r.top + len); path.lineTo(r.left, r.top + radius); path.arcTo(r.left, r.top, r.left + k, r.top + k, 180, 90, false); path.lineTo(r.left + len, r.top);
            path.moveTo(r.right - len, r.top); path.lineTo(r.right - radius, r.top); path.arcTo(r.right - k, r.top, r.right, r.top + k, 270, 90, false); path.lineTo(r.right, r.top + len);
            path.moveTo(r.right, r.bottom - len); path.lineTo(r.right, r.bottom - radius); path.arcTo(r.right - k, r.bottom - k, r.right, r.bottom, 0, 90, false); path.lineTo(r.right - len, r.bottom);
            path.moveTo(r.left + len, r.bottom); path.lineTo(r.left + radius, r.bottom); path.arcTo(r.left, r.bottom - k, r.left + k, r.bottom, 90, 90, false); path.lineTo(r.left, r.bottom - len);
            c.drawPath(path, paint);
        }
    }

    @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        if (results.length == 0 || results[0] != PackageManager.PERMISSION_GRANTED) finish(); else open();
    }

    @Override protected void onResume() {
        super.onResume();
        sweep = android.animation.ValueAnimator.ofFloat(0, 1);
        sweep.setDuration(2600);
        sweep.setRepeatCount(android.animation.ValueAnimator.INFINITE);
        sweep.setInterpolator(new android.view.animation.LinearInterpolator());
        sweep.addUpdateListener(a -> { frame.sweep = (float) a.getAnimatedValue(); frame.invalidate(); });
        sweep.start();
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) open();
    }

    @Override protected void onPause() {
        if (sweep != null) sweep.cancel();     // rien ne tourne hors de l'écran de scan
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
            android.util.Range<Integer> range = manager.getCameraCharacteristics(id).get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE);
            compMin = range == null ? 0 : range.getLower();
            compMax = range == null ? 0 : range.getUpper();
            // Écran en portrait : l'image du capteur est tournée, on garde le bon rapport largeur / hauteur.
            // Image qui remplit tout l'écran (rognée sur les côtés), au bon rapport.
            android.util.DisplayMetrics m = getResources().getDisplayMetrics();
            int w = Math.max(m.widthPixels, m.heightPixels * size.getHeight() / size.getWidth());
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
                        request = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);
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
            int[] spread = levels(data, stride, width, height);
            tune(spread[2], now);
            Result result = read(data, stride, width, height, false);
            // Écran trop flashy ou reflets : on étire le contraste (le blanc brûlé et le noir bouché se séparent), puis on réessaie.
            if (result == null) result = read(data, stride, width, height, true);
            if (result == null) return;
            String text = result.getText();
            Uri link = pairLink(text);
            if (link == null) return;
            done = true;
            runOnUiThread(() -> {
                frame.found = true;
                frame.invalidate();
                startActivity(new Intent(this, MainActivity.class).setData(link).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP));
                finish();
            });
        } finally {
            image.close();
        }
    }

    private static final java.util.Map<DecodeHintType, Object> HINTS = new java.util.EnumMap<>(DecodeHintType.class);
    static { HINTS.put(DecodeHintType.TRY_HARDER, Boolean.TRUE); HINTS.put(DecodeHintType.POSSIBLE_FORMATS, Collections.singletonList(BarcodeFormat.QR_CODE)); }

    /** Lit un QR code ; avec « stretch », le contraste est étiré entre les 2 % les plus sombres et les 2 % les plus clairs. */
    private static Result read(byte[] data, int stride, int width, int height, boolean stretch) {
        byte[] luma = data;
        if (stretch) {
            int[] lv = levels(data, stride, width, height);
            int lo = lv[0], hi = Math.max(lv[1], lv[0] + 24);
            luma = new byte[data.length];
            for (int i = 0; i < data.length; i++) {
                int v = ((data[i] & 0xFF) - lo) * 255 / (hi - lo);
                luma[i] = (byte) (v < 0 ? 0 : Math.min(v, 255));
            }
        }
        PlanarYUVLuminanceSource source = new PlanarYUVLuminanceSource(luma, stride, height, 0, 0, width, height, false);
        try {
            return new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(source)), HINTS);
        } catch (ReaderException e) {
            try { return new QRCodeReader().decode(new BinaryBitmap(new com.google.zxing.common.GlobalHistogramBinarizer(source)), HINTS); }
            catch (ReaderException again) { return null; }
        }
    }

    /** { clair 2 %, sombre 98 %, moyenne } de la luminance (un pixel sur 4 dans chaque sens, assez pour décider). */
    private static int[] levels(byte[] data, int stride, int width, int height) {
        int[] histogram = new int[256];
        long sum = 0, count = 0;
        for (int y = 0; y < height; y += 4) for (int x = 0; x < width; x += 4) {
            int v = data[y * stride + x] & 0xFF;
            histogram[v]++; sum += v; count++;
        }
        long low = count / 50, high = count - count / 50, seen = 0;
        int lo = 0, hi = 255;
        for (int v = 0; v < 256; v++) { seen += histogram[v]; if (seen >= low) { lo = v; break; } }
        seen = 0;
        for (int v = 0; v < 256; v++) { seen += histogram[v]; if (seen >= high) { hi = v; break; } }
        return new int[] { lo, hi, count == 0 ? 128 : (int) (sum / count) };
    }

    /**
     * Un écran de Mac très lumineux « brûle » l'image : le QR code devient une tache blanche. Si l'image est trop claire,
     * on baisse l'exposition de la caméra, cran par cran, jusqu'à retrouver du contraste (et on remonte si elle devient trop sombre).
     */
    private void tune(int mean, long now) {
        if (request == null || session == null || now - tuned < 350 || compMin == compMax) return;
        int next = comp;
        if (mean > 150 && comp > compMin) next = Math.max(compMin, comp - Math.max(1, (compMax - compMin) / 8));
        else if (mean < 70 && comp < 0) next = Math.min(0, comp + 1);
        if (next == comp) return;
        comp = next;
        tuned = now;
        try {
            request.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, comp);
            session.setRepeatingRequest(request.build(), null, work);
        } catch (Exception ignored) { }
    }

    /**
     * Ce que le QR du Mac contient : « http://adresse:port/#pin=123456&key=… » (la page d'installation, que n'importe quel
     * appareil photo ouvre). On en tire adresse, code et empreinte ; « island://pair?… » est accepté tel quel.
     */
    static Uri pairLink(String text) {
        if (text == null) return null;
        Uri uri = Uri.parse(text.trim());
        if ("island".equals(uri.getScheme())) return uri.getQueryParameter("host") == null ? null : uri;
        if (!"http".equals(uri.getScheme()) && !"https".equals(uri.getScheme())) return null;
        String host = uri.getHost(), fragment = uri.getFragment();
        if (host == null || fragment == null) return null;
        String pin = null, key = null;
        for (String part : fragment.split("&")) {
            if (part.startsWith("pin=")) pin = part.substring(4);
            else if (part.startsWith("key=")) key = part.substring(4);
        }
        if (pin == null || !pin.matches("\\d{6}")) return null;
        Uri.Builder link = new Uri.Builder().scheme("island").authority("pair").appendQueryParameter("host", host).appendQueryParameter("pin", pin);
        if (key != null && key.matches("[0-9a-f]{64}")) link.appendQueryParameter("key", key);
        return link.build();
    }

    private void close() {
        try { if (session != null) session.close(); } catch (Exception ignored) { }
        try { if (camera != null) camera.close(); } catch (Exception ignored) { }
        try { if (reader != null) reader.close(); } catch (Exception ignored) { }
        session = null; camera = null; reader = null;
        if (thread != null) { thread.quitSafely(); thread = null; }
    }
}
