package app.aurare.island;

import java.io.*;
import java.net.*;
import javax.net.ssl.SSLSocket;

/**
 * Relais sur le téléphone seulement (127.0.0.1) : la page de la télécommande lui parle en
 * clair, lui parle au Mac en chiffré et vérifie son empreinte. Ainsi la page s'affiche
 * sans qu'aucun certificat soit installé dans Android.
 */
final class Tunnel {
    private static final java.util.List<ServerSocket> open = new java.util.ArrayList<>();
    private static String target = "";

    static synchronized void start(String host, String pin) throws IOException {
        String wanted = host + " " + pin;
        if (wanted.equals(target)) return;
        for (ServerSocket server : open) server.close();
        open.clear();
        target = "";
        for (int port : new int[] {Link.PAGE_PORT, Link.SOCKET_PORT}) {
            ServerSocket server = new ServerSocket();
            server.setReuseAddress(true);
            server.bind(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), port));
            open.add(server);
            thread(() -> {
                while (!server.isClosed()) {
                    try {
                        Socket local = server.accept();
                        thread(() -> join(local, host, port, pin));
                    } catch (IOException ignored) {
                        // fermé par un nouveau « start »
                    }
                }
            });
        }
        target = wanted;
    }

    private static void join(Socket local, String host, int port, String pin) {
        try (Socket plain = local; SSLSocket mac = (SSLSocket) new Pin(pin).sockets().createSocket()) {
            mac.connect(new InetSocketAddress(host, port), 5000);
            mac.startHandshake();
            thread(() -> {
                copy(plain, mac);
                close(mac);
            });
            copy(mac, plain);
        } catch (IOException ignored) {
            // Mac injoignable ou inconnu : la page voit la connexion se fermer.
        }
    }

    private static void copy(Socket from, Socket to) {
        try {
            InputStream in = from.getInputStream();
            OutputStream out = to.getOutputStream();
            byte[] buffer = new byte[16384];
            for (int n; (n = in.read(buffer)) > 0; ) {
                out.write(buffer, 0, n);
                out.flush();
            }
        } catch (IOException ignored) {
        }
        close(to);
    }

    private static void close(Socket socket) {
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }

    private static void thread(Runnable work) {
        Thread thread = new Thread(work, "island-relais");
        thread.setDaemon(true);
        thread.start();
    }
}
