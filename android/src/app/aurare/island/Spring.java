package app.aurare.island;

import android.view.Choreographer;

/**
 * Le ressort du Mac (`Theme.open` : réponse 0,42 s, amortissement 0,76 ; `Theme.close` : 0,36 s, 0,9),
 * joué à la main à chaque image : léger rebond à l'ouverture, arrêt net à la fermeture.
 */
final class Spring implements Choreographer.FrameCallback {
    float x, v, target;
    private float response = .42f, damping = .76f;
    private long lastNanos;
    private boolean running;
    private final java.util.function.Consumer<Float> frame;
    Runnable done = () -> { };

    Spring(java.util.function.Consumer<Float> frame) { this.frame = frame; }

    void to(float value, float response, float damping, Runnable end) {
        target = value;
        this.response = response;
        this.damping = damping;
        done = end == null ? () -> { } : end;
        if (running) return;
        running = true;
        lastNanos = 0;
        Choreographer.getInstance().postFrameCallback(this);
    }

    void stop() {
        running = false;
        Choreographer.getInstance().removeFrameCallback(this);
    }

    @Override public void doFrame(long nanos) {
        if (!running) return;
        if (lastNanos == 0) lastNanos = nanos;
        float dt = Math.min((nanos - lastNanos) / 1e9f, 0.032f);
        lastNanos = nanos;
        float k = (float) Math.pow(2 * Math.PI / response, 2), c = 2 * damping * (float) Math.sqrt(k);
        int steps = 4;
        for (int i = 0; i < steps; i++) {
            float h = dt / steps;
            v += (-k * (x - target) - c * v) * h;
            x += v * h;
        }
        if (Math.abs(x - target) < 0.0015f && Math.abs(v) < 0.02f) {
            x = target;
            v = 0;
            running = false;
            frame.accept(x);
            done.run();
            return;
        }
        frame.accept(x);
        Choreographer.getInstance().postFrameCallback(this);
    }
}
