package com.gigaionllc.engineprobe;

import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;
import dalvik.system.BaseDexClassLoader;
import com.google.android.play.core.splitcompat.SplitCompat;
import com.google.android.play.core.splitinstall.SplitInstallManager;
import com.google.android.play.core.splitinstall.SplitInstallManagerFactory;
import com.google.android.play.core.splitinstall.SplitInstallRequest;
import com.google.android.play.core.splitinstall.SplitInstallStateUpdatedListener;
import com.google.android.play.core.splitinstall.model.SplitInstallSessionStatus;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.ServerSocket;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Set;

/** Debug-only proof of installed split and separate-package executable access. */
public final class ProbeActivity extends Activity {
    private static final String TAG = "EngineDeliveryProbe";
    private static final String MODULE = "engine1735";
    private static final String HELPER = "com.gigaionllc.engineprobe.helper";
    private static final String BINARY = "librclone_v1735.so";
    private final StringBuilder report = new StringBuilder();
    private TextView view;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        view = new TextView(this);
        view.setTextSize(15);
        view.setPadding(24, 24, 24, 24);
        setContentView(view);
        new Thread(this::checkHelper, "helper-probe").start();
        new Thread(this::checkOwnLibraries, "own-probe").start();
        SplitInstallManager manager = SplitInstallManagerFactory.create(this);
        Set<String> installed = manager.getInstalledModules();
        line("installed-before=" + installed);
        if (installed.contains(MODULE)) {
            checkFeature();
            return;
        }
        SplitInstallStateUpdatedListener listener = update -> {
            line("module-status=" + update.status() + " error=" + update.errorCode());
            if (update.status() == SplitInstallSessionStatus.INSTALLED) checkFeature();
        };
        manager.registerListener(listener);
        manager.startInstall(SplitInstallRequest.newBuilder().addModule(MODULE).build())
                .addOnSuccessListener(id -> line("module-request=" + id))
                .addOnFailureListener(e -> line("module-failed=" + e));
    }

    private void checkFeature() {
        try {
            SplitCompat.installActivity(this);
            Context split = createContextForSplit(MODULE);
            String dir = split.getApplicationInfo().nativeLibraryDir;
            line("split-nativeLibraryDir=" + dir);
            line("base-nativeLibraryDir=" + getApplicationInfo().nativeLibraryDir);
            File binary = new File(dir, BINARY);
            if (split.getClassLoader() instanceof BaseDexClassLoader) {
                String found = ((BaseDexClassLoader) split.getClassLoader()).findLibrary("rclone_v1735");
                line("split-findLibrary=" + found);
                if (found != null) binary = new File(found);
            }
            line("split-binary-exists=" + binary.exists() + " canExecute=" + binary.canExecute());
            final File found = binary;
            new Thread(() -> startAndAskVersion("split", found), "split-probe").start();
        } catch (Exception e) {
            line("split-error=" + e);
        }
    }

    /**
     * The app's own library folder as the system names it now: where the files of
     * a split that Android itself installed are. A running process can hold an
     * older name of it.
     */
    private void checkOwnLibraries() {
        try {
            String held = getApplicationInfo().nativeLibraryDir;
            String now = getPackageManager().getApplicationInfo(getPackageName(), 0).nativeLibraryDir;
            line("own-nativeLibraryDir-held=" + held);
            line("own-nativeLibraryDir-now=" + now);
            File binary = new File(now, "librclone.so");
            line("own-binary-exists=" + binary.exists() + " canExecute=" + binary.canExecute());
            startAndAskVersion("own", binary);
        } catch (Exception e) {
            line("own-error=" + e);
        }
    }

    private void checkHelper() {
        try {
            // Fixed package name plus same Android signing identity. A random
            // package or a package using a different certificate is rejected.
            int match = getPackageManager().checkSignatures(getPackageName(), HELPER);
            line("helper-signature-match=" + (match == PackageManager.SIGNATURE_MATCH));
            if (match != PackageManager.SIGNATURE_MATCH) return;
            Context helper = createPackageContext(HELPER, 0);
            String dir = helper.getApplicationInfo().nativeLibraryDir;
            line("helper-nativeLibraryDir=" + dir);
            File binary = new File(dir, BINARY);
            line("helper-binary-exists=" + binary.exists() + " canExecute=" + binary.canExecute());
            startAndAskVersion("helper", binary);
        } catch (Exception e) {
            line("helper-error=" + e);
        }
    }

    private void startAndAskVersion(String source, File binary) {
        if (!binary.isFile()) { line(source + "-missing"); return; }
        Process process = null;
        try {
            int port;
            try (ServerSocket socket = new ServerSocket(0)) { port = socket.getLocalPort(); }
            ProcessBuilder builder = new ProcessBuilder(binary.getAbsolutePath(), "rcd", "--rc-addr",
                    "127.0.0.1:" + port, "--rc-no-auth").redirectErrorStream(true);
            File output = new File(getFilesDir(), source + ".log");
            builder.redirectOutput(output).environment().put("HOME", getFilesDir().getPath());
            process = builder.start();
            line(source + "-started=true");
            String answer = null;
            String refused = null;
            for (int attempt = 0; attempt < 40 && process.isAlive(); attempt++) {
                try {
                    HttpURLConnection connection = (HttpURLConnection) new URL(
                            "http://127.0.0.1:" + port + "/core/version").openConnection();
                    connection.setRequestMethod("POST");
                    connection.setConnectTimeout(700);
                    connection.setReadTimeout(700);
                    try (InputStream in = connection.getInputStream()) {
                        answer = readUpTo(in, 2048);
                        break;
                    } finally { connection.disconnect(); }
                } catch (Exception e) {
                    refused = e.toString();
                    Thread.sleep(500);
                }
            }
            line(source + "-core-version=" + (answer == null ? "NO_ANSWER" : answer));
            // "--ez hold true": keep our own engine running for two minutes, to
            // see what installing a module or a helper does to a running one.
            if ("own".equals(source) && getIntent().getBooleanExtra("hold", false)) {
                for (int tick = 0; tick < 24; tick++) {
                    Thread.sleep(5000);
                    line("own-held alive=" + process.isAlive()
                            + " binary-still-exists=" + binary.exists()
                            + " lib-dir-now=" + getPackageManager()
                                    .getApplicationInfo(getPackageName(), 0).nativeLibraryDir);
                }
            }
            if (answer == null) {
                line(source + "-alive=" + process.isAlive() + " last-error=" + refused);
                try (InputStream in = new FileInputStream(output)) {
                    line(source + "-output=" + readUpTo(in, 2048));
                }
            }
        } catch (Exception e) {
            line(source + "-exec-error=" + e);
        } finally {
            if (process != null) process.destroy();
        }
    }

    private static String readUpTo(InputStream in, int limit) throws Exception {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        byte[] buffer = new byte[512];
        while (bytes.size() < limit) {
            int count = in.read(buffer, 0, Math.min(buffer.length, limit - bytes.size()));
            if (count < 0) break;
            bytes.write(buffer, 0, count);
        }
        return new String(bytes.toByteArray(), StandardCharsets.UTF_8);
    }

    private synchronized void line(String text) {
        Log.i(TAG, text);
        report.append(text).append('\n');
        runOnUiThread(() -> view.setText(report.toString()));
    }
}
