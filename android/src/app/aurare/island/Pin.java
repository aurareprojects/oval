package app.aurare.island;

import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import javax.net.ssl.*;

/**
 * « Ce Mac et aucun autre » : on compare l'empreinte de sa clé publique (SHA-256) à celle
 * retenue à l'appairage. Sans empreinte connue (première fois), on l'accepte et on la note.
 */
final class Pin {
    private final String expected;
    /** L'empreinte du Mac qui vient de répondre. */
    volatile String seen;

    Pin(String expected) {
        this.expected = expected == null || expected.isEmpty() ? null : expected;
    }

    SSLSocketFactory sockets() {
        try {
            SSLContext context = SSLContext.getInstance("TLS");
            context.init(null, new TrustManager[] {new X509TrustManager() {
                @Override public void checkClientTrusted(X509Certificate[] chain, String type) throws CertificateException {
                    throw new CertificateException("jamais utilisé");
                }
                @Override public void checkServerTrusted(X509Certificate[] chain, String type) throws CertificateException {
                    String found = fingerprint(chain[0]);
                    if (expected != null && !expected.equalsIgnoreCase(found))
                        throw new CertificateException("ce n'est pas le Mac appairé");
                    seen = found;
                }
                @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
            }}, new SecureRandom());
            return context.getSocketFactory();
        } catch (java.security.GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    }

    static String fingerprint(X509Certificate certificate) throws CertificateException {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256").digest(certificate.getPublicKey().getEncoded());
            StringBuilder text = new StringBuilder();
            for (byte b : hash) text.append(String.format("%02x", b & 255));
            return text.toString();
        } catch (java.security.NoSuchAlgorithmException e) {
            throw new CertificateException(e);
        }
    }
}
