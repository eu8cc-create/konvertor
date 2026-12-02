package ru.konvertor.rubyn;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageInstaller;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.content.pm.SigningInfo;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Проверка обновлений и установка нового APK.
 * Работает только с HTTPS, проверяет SHA-256 и подпись APK.
 */
public class UpdateManager {
    private static final String FEED_URL =
            "https://raw.githubusercontent.com/eu8cc-create/konvertor/main/update.json";
    private static final String FALLBACK_FEED_URL =
            "https://github.com/eu8cc-create/konvertor/releases/latest/download/update.json";
    private static final int TIMEOUT_MS = 15000;
    private static final int BUFFER_SIZE = 8192;

    private final Activity activity;
    private final WebView webView;
    private final ExecutorService executor = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());
    private volatile File pendingApk;

    UpdateManager(Activity activity, WebView webView) {
        this.activity = activity;
        this.webView = webView;
    }

    @JavascriptInterface
    public String versionCode() {
        return String.valueOf(installedVersionCode());
    }

    @JavascriptInterface
    public String versionName() {
        try {
            return activity.getPackageManager()
                    .getPackageInfo(activity.getPackageName(), 0).versionName;
        } catch (Exception e) {
            return "";
        }
    }

    @JavascriptInterface
    public void checkForUpdates() {
        executor.execute(new Runnable() {
            @Override
            public void run() {
                doCheck();
            }
        });
    }

    @JavascriptInterface
    public void downloadAndInstall(final String apkUrl, final String sha256) {
        if (apkUrl == null || !apkUrl.startsWith("https://")) {
            send("error", "Небезопасная ссылка обновления");
            return;
        }
        executor.execute(new Runnable() {
            @Override
            public void run() {
                doDownload(apkUrl, sha256);
            }
        });
    }

    void onResume() {
        File apk = pendingApk;
        if (apk != null && apk.isFile() && canInstall()) {
            install(apk);
        }
    }

    void shutdown() {
        executor.shutdownNow();
        main.removeCallbacksAndMessages(null);
    }

    private void doCheck() {
        String json = fetchText(FEED_URL);
        if (json == null) {
            json = fetchText(FALLBACK_FEED_URL);
        }
        if (json == null) {
            send("check_error", "Не удалось получить данные об обновлении");
            return;
        }
        try {
            JSONObject remote = new JSONObject(json);
            int remoteCode = remote.optInt("versionCode", 0);
            if (remoteCode <= installedVersionCode()) {
                send("latest", "");
                return;
            }
            JSONObject out = new JSONObject();
            out.put("status", "available");
            out.put("version", remote.optString("version", ""));
            out.put("versionCode", remoteCode);
            out.put("apkUrl", remote.optString("apkUrl", ""));
            out.put("sha256", remote.optString("sha256", ""));
            out.put("notes", remote.optString("notes", ""));
            out.put("size", remote.optLong("size", 0));
            sendJson(out);
        } catch (Exception e) {
            send("check_error", message(e));
        }
    }

    private String fetchText(String urlText) {
        HttpURLConnection conn = null;
        try {
            URL url = new URL(urlText);
            conn = (HttpURLConnection) url.openConnection();
            conn.setConnectTimeout(TIMEOUT_MS);
            conn.setReadTimeout(TIMEOUT_MS);
            conn.setInstanceFollowRedirects(true);
            conn.setRequestProperty("Accept", "application/json");
            conn.setRequestProperty("Cache-Control", "no-cache");
            conn.setRequestProperty("User-Agent", "Konvertor/" + versionName());
            if (conn.getResponseCode() != 200) return null;
            return readText(conn.getInputStream());
        } catch (Exception e) {
            return null;
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    private void doDownload(String apkUrl, String sha256) {
        HttpURLConnection conn = null;
        File outFile = new File(activity.getCacheDir(), "updates/update.apk");
        try {
            File dir = outFile.getParentFile();
            if (dir != null && !dir.exists() && !dir.mkdirs()) {
                throw new Exception("Не удалось создать папку обновления");
            }
            if (outFile.exists() && !outFile.delete()) {
                throw new Exception("Не удалось удалить старый файл обновления");
            }

            conn = (HttpURLConnection) new URL(apkUrl).openConnection();
            conn.setConnectTimeout(TIMEOUT_MS);
            conn.setReadTimeout(TIMEOUT_MS);
            conn.setInstanceFollowRedirects(true);
            conn.setRequestProperty("User-Agent", "Konvertor/" + versionName());
            if (conn.getResponseCode() != 200) {
                throw new Exception("HTTP " + conn.getResponseCode());
            }

            int total = conn.getContentLength();
            InputStream in = conn.getInputStream();
            FileOutputStream out = new FileOutputStream(outFile);
            try {
                byte[] buf = new byte[BUFFER_SIZE];
                long read = 0;
                int last = -1;
                int n;
                while ((n = in.read(buf)) > 0) {
                    out.write(buf, 0, n);
                    read += n;
                    if (total > 0) {
                        int percent = (int) (read * 100 / total);
                        if (percent != last) {
                            last = percent;
                            sendProgress(percent);
                        }
                    }
                }
            } finally {
                try { in.close(); } catch (Exception ignored) { }
                try { out.close(); } catch (Exception ignored) { }
            }

            send("verifying", "");
            String actual = sha256(outFile);
            if (sha256 != null && sha256.length() > 0 && !sha256.equalsIgnoreCase(actual)) {
                outFile.delete();
                send("error", "Контрольная сумма APK не совпадает");
                return;
            }
            if (!signaturesMatch(outFile)) {
                outFile.delete();
                send("error", "Подпись APK не совпадает с установленным приложением");
                return;
            }

            pendingApk = outFile;
            if (!canInstall()) {
                send("permission", "Разрешите установку приложений из этого источника");
                openInstallSettings();
                return;
            }
            install(outFile);
        } catch (Exception e) {
            if (outFile.isFile()) outFile.delete();
            send("error", message(e));
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    private void install(File apk) {
        try {
            PackageManager pm = activity.getPackageManager();
            PackageInstaller installer = pm.getPackageInstaller();
            PackageInstaller.SessionParams params =
                    new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
            params.setAppPackageName(activity.getPackageName());
            int sessionId = installer.createSession(params);
            PackageInstaller.Session session = installer.openSession(sessionId);
            try {
                InputStream in = new FileInputStream(apk);
                OutputStream out = session.openWrite("base.apk", 0, apk.length());
                try {
                    copy(in, out);
                    session.fsync(out);
                } finally {
                    try { in.close(); } catch (Exception ignored) { }
                    try { out.close(); } catch (Exception ignored) { }
                }

                Intent result = new Intent(activity, InstallResultReceiver.class);
                result.putExtra("sessionId", sessionId);
                int flags = PendingIntent.FLAG_UPDATE_CURRENT;
                if (Build.VERSION.SDK_INT >= 31) flags |= PendingIntent.FLAG_MUTABLE;
                PendingIntent pending = PendingIntent.getBroadcast(activity, sessionId, result, flags);
                session.commit(pending.getIntentSender());
            } finally {
                session.close();
            }
            send("installing", "");
        } catch (Exception e) {
            send("error", message(e));
        }
    }

    private boolean canInstall() {
        if (Build.VERSION.SDK_INT >= 26) {
            return activity.getPackageManager().canRequestPackageInstalls();
        }
        return true;
    }

    private void openInstallSettings() {
        try {
            Intent intent;
            if (Build.VERSION.SDK_INT >= 26) {
                intent = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + activity.getPackageName()));
            } else {
                intent = new Intent(Settings.ACTION_SECURITY_SETTINGS);
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(intent);
        } catch (Exception e) {
            send("error", "Не удалось открыть настройки установки");
        }
    }

    private boolean signaturesMatch(File apk) {
        try {
            PackageManager pm = activity.getPackageManager();
            int flags = Build.VERSION.SDK_INT >= 28
                    ? PackageManager.GET_SIGNING_CERTIFICATES
                    : PackageManager.GET_SIGNATURES;
            PackageInfo installed = pm.getPackageInfo(activity.getPackageName(), flags);
            PackageInfo archive = pm.getPackageArchiveInfo(apk.getAbsolutePath(), flags);
            if (archive == null) return false;
            Set<String> a = signatureSet(installed);
            Set<String> b = signatureSet(archive);
            a.retainAll(b);
            return !a.isEmpty();
        } catch (Exception e) {
            return false;
        }
    }

    private Set<String> signatureSet(PackageInfo info) {
        Set<String> out = new HashSet<>();
        if (info == null) return out;
        if (Build.VERSION.SDK_INT >= 28) {
            SigningInfo signing = info.signingInfo;
            if (signing != null) {
                Signature[] sigs = signing.hasMultipleSigners()
                        ? signing.getApkContentsSigners()
                        : signing.getSigningCertificateHistory();
                if (sigs != null) {
                    for (Signature s : sigs) out.add(s.toCharsString());
                }
            }
        } else if (info.signatures != null) {
            for (Signature s : info.signatures) out.add(s.toCharsString());
        }
        return out;
    }

    private int installedVersionCode() {
        try {
            PackageInfo info = activity.getPackageManager()
                    .getPackageInfo(activity.getPackageName(), 0);
            if (Build.VERSION.SDK_INT >= 28) return (int) info.getLongVersionCode();
            return info.versionCode;
        } catch (Exception e) {
            return 0;
        }
    }

    private static String sha256(File file) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        FileInputStream in = new FileInputStream(file);
        try {
            byte[] buf = new byte[BUFFER_SIZE];
            int n;
            while ((n = in.read(buf)) > 0) digest.update(buf, 0, n);
        } finally {
            in.close();
        }
        StringBuilder hex = new StringBuilder();
        for (byte b : digest.digest()) {
            hex.append(String.format("%02x", b & 0xff));
        }
        return hex.toString();
    }

    private static String readText(InputStream in) throws Exception {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try {
            byte[] buf = new byte[BUFFER_SIZE];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        } finally {
            in.close();
        }
        return out.toString("UTF-8");
    }

    private static void copy(InputStream in, OutputStream out) throws Exception {
        byte[] buf = new byte[BUFFER_SIZE];
        int n;
        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
    }

    private static String message(Exception e) {
        String m = e.getMessage();
        return m == null || m.length() == 0 ? e.getClass().getSimpleName() : m;
    }

    private void send(String status, String message) {
        try {
            JSONObject out = new JSONObject();
            out.put("status", status);
            if (message != null && message.length() > 0) out.put("message", message);
            sendJson(out);
        } catch (Exception ignored) { }
    }

    private void sendProgress(int percent) {
        try {
            JSONObject out = new JSONObject();
            out.put("status", "downloading");
            out.put("progress", percent);
            sendJson(out);
        } catch (Exception ignored) { }
    }

    private void sendJson(final JSONObject data) {
        final String js = "window.onUpdateStatus && window.onUpdateStatus("
                + JSONObject.quote(data.toString()) + ");";
        main.post(new Runnable() {
            @Override
            public void run() {
                if (webView != null) webView.evaluateJavascript(js, null);
            }
        });
    }
}
