package app.aurare.island;

import android.util.Base64;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import javax.net.ssl.*;
import org.json.JSONObject;

/** WebSocket chiffré (wss) vers le Mac, sans bibliothèque. Voir PROTOCOL.md. */
final class Link implements Closeable {
    static final int PAGE_PORT = 8766, SOCKET_PORT = 8767;
    private final SSLSocket socket;
    private final DataInputStream in;
    private final OutputStream out;
    private final SecureRandom random = new SecureRandom();

    Link(String host, Pin pin) throws IOException {
        socket = (SSLSocket) pin.sockets().createSocket();
        socket.connect(new java.net.InetSocketAddress(host, SOCKET_PORT), 5000);
        socket.setSoTimeout(40000);      // trois pings sans réponse
        socket.startHandshake();
        in = new DataInputStream(new BufferedInputStream(socket.getInputStream()));
        out = socket.getOutputStream();

        byte[] key = new byte[16];
        random.nextBytes(key);
        out.write(("GET / HTTP/1.1\r\nHost: " + host + ":" + SOCKET_PORT + "\r\nUpgrade: websocket\r\n"
                + "Connection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: "
                + Base64.encodeToString(key, Base64.NO_WRAP) + "\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
        out.flush();
        StringBuilder head = new StringBuilder();
        while (head.indexOf("\r\n\r\n") < 0) {
            int c = in.read();
            if (c < 0 || head.length() > 4000) throw new IOException("réponse inattendue");
            head.append((char) c);
        }
        if (!head.toString().startsWith("HTTP/1.1 101")) throw new IOException("connexion refusée");
    }

    synchronized void send(JSONObject message) throws IOException {
        try {
            message.put("v", 1);
        } catch (org.json.JSONException ignored) {
        }
        frame(1, message.toString().getBytes(StandardCharsets.UTF_8));
    }

    private synchronized void frame(int opcode, byte[] data) throws IOException {
        ByteArrayOutputStream f = new ByteArrayOutputStream();
        f.write(0x80 | opcode);
        if (data.length < 126) {
            f.write(0x80 | data.length);
        } else if (data.length < 65536) {
            f.write(0x80 | 126);
            f.write(data.length >> 8);
            f.write(data.length & 255);
        } else {        // au-delà de 64 Ko (une liste avec ses pochettes) : la longueur sur 8 octets
            f.write(0x80 | 127);
            for (int shift = 56; shift >= 0; shift -= 8) f.write((int) ((long) data.length >> shift) & 255);
        }
        byte[] mask = new byte[4];
        random.nextBytes(mask);
        f.write(mask);
        for (int i = 0; i < data.length; i++) f.write(data[i] ^ mask[i % 4]);
        out.write(f.toByteArray());
        out.flush();
    }

    /** Attend le prochain message JSON. */
    JSONObject read() throws IOException {
        ByteArrayOutputStream message = new ByteArrayOutputStream();
        while (true) {
            int first = in.readUnsignedByte(), second = in.readUnsignedByte();
            long length = second & 127;
            if (length == 126) length = in.readUnsignedShort();
            else if (length == 127) length = in.readLong();
            if (length < 0 || length > 4_000_000) throw new IOException("message trop gros");
            byte[] data = new byte[(int) length];
            in.readFully(data);
            int opcode = first & 15;
            if (opcode == 8) throw new IOException("fermé");
            if (opcode == 9) { frame(10, data); continue; }
            if (opcode == 10) continue;
            message.write(data);
            if ((first & 0x80) == 0) continue;
            try {
                return new JSONObject(message.toString("UTF-8"));
            } catch (org.json.JSONException e) {
                throw new IOException(e);
            }
        }
    }

    /** Peut être appelé de partout : fermer du TLS écrit sur le réseau, ce qu'Android interdit au fil principal. */
    @Override public void close() {
        new Thread(() -> {
            try {
                socket.close();
            } catch (IOException ignored) {
            }
        }).start();
    }
}
