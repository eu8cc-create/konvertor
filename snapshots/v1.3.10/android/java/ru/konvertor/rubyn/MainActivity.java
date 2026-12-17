package ru.konvertor.rubyn;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

public class MainActivity extends Activity {
    private WebView webView;
    private Object updateManager;

    // Мост для JS: надёжное хранение настроек (localStorage для file:// в WebView
    // на части устройств не переживает перезапуск, SharedPreferences — переживает)
    public static class Prefs {
        private final SharedPreferences sp;

        Prefs(Context ctx) {
            sp = ctx.getSharedPreferences("conv_prefs", Context.MODE_PRIVATE);
        }

        @JavascriptInterface
        public String get(String key) {
            String v = sp.getString(key, "");
            return v == null ? "" : v;
        }

        @JavascriptInterface
        public void set(String key, String value) {
            sp.edit().putString(key, value == null ? "" : value).apply();
        }
    }

    // Мост для синхронизации системных панелей с темой приложения.
    public static class Ui {
        private final MainActivity activity;

        Ui(MainActivity activity) {
            this.activity = activity;
        }

        @JavascriptInterface
        public void setDark(final boolean dark) {
            activity.runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    activity.applyUiTheme(dark);
                }
            });
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        webView = new WebView(this);
        WebSettings s = webView.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setLoadWithOverviewMode(true);
        s.setUseWideViewPort(true);
        s.setBuiltInZoomControls(false);

        webView.addJavascriptInterface(new Prefs(this), "Prefs");
        webView.addJavascriptInterface(new Ui(this), "Ui");
        updateManager = createUpdateManager();
        if (updateManager != null) {
            webView.addJavascriptInterface(updateManager, "Update");
        }

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, String url) {
                return !isLocalAsset(url);
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return !isLocalAsset(request.getUrl().toString());
            }
        });
        applyEdgeToEdge();
        applyUiTheme(isDarkTheme());
        webView.loadUrl("file:///android_asset/converter.html");
        setContentView(webView);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (webView != null) {
            webView.evaluateJavascript("window.autoRefreshRates && window.autoRefreshRates()", null);
        }
        if (updateManager != null) {
            callUpdateManager("onResume");
        }
    }

    @Override
    protected void onDestroy() {
        callUpdateManager("shutdown");
        super.onDestroy();
    }

    /**
     * В sideload-сборке класс UpdateManager есть и подключает самообновление.
     * В Play-сборке его нет: Class.forName бросает исключение, мост не создаётся.
     */
    private Object createUpdateManager() {
        try {
            Class<?> cls = Class.forName("ru.konvertor.rubyn.UpdateManager");
            java.lang.reflect.Constructor<?> ctor =
                    cls.getDeclaredConstructor(Activity.class, WebView.class);
            ctor.setAccessible(true);
            return ctor.newInstance(this, webView);
        } catch (Throwable ignored) {
            return null;
        }
    }

    private void callUpdateManager(String method) {
        if (updateManager == null) return;
        try {
            updateManager.getClass().getDeclaredMethod(method).invoke(updateManager);
        } catch (Throwable ignored) { }
    }

    private void applyEdgeToEdge() {
        if (Build.VERSION.SDK_INT >= 35) {
            getWindow().setDecorFitsSystemWindows(false);
            webView.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
                @Override
                public WindowInsets onApplyWindowInsets(View v, WindowInsets insets) {
                    v.setPadding(
                        insets.getSystemWindowInsetLeft(),
                        insets.getSystemWindowInsetTop(),
                        insets.getSystemWindowInsetRight(),
                        insets.getSystemWindowInsetBottom()
                    );
                    return insets;
                }
            });
        }
    }

    private boolean isDarkTheme() {
        SharedPreferences sp = getSharedPreferences("conv_prefs", MODE_PRIVATE);
        String theme = sp.getString("theme", "auto");
        if ("dark".equals(theme)) return true;
        if ("light".equals(theme)) return false;
        int mode = getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK;
        return mode == Configuration.UI_MODE_NIGHT_YES;
    }

    private void applyUiTheme(boolean dark) {
        int background = dark ? 0xFF0F1115 : 0xFFEEF1F5;
        int statusBar = dark ? 0xFF0F1115 : 0xFFFFFFFF;
        // На API 24–25 нет светлых иконок навигации, поэтому тёмная панель.
        int navBar = dark ? 0xFF0F1115 : (Build.VERSION.SDK_INT >= 26 ? 0xFFFFFFFF : 0xFF202124);
        getWindow().setStatusBarColor(statusBar);
        getWindow().setNavigationBarColor(navBar);
        getWindow().getDecorView().setBackgroundColor(background);
        if (webView != null) webView.setBackgroundColor(background);

        int flags = getWindow().getDecorView().getSystemUiVisibility();
        if (Build.VERSION.SDK_INT >= 26) {
            flags &= ~(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
            if (!dark) {
                flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            }
        } else {
            flags &= ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
            if (!dark) flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
        }
        getWindow().getDecorView().setSystemUiVisibility(flags);
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                int lightBars = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS |
                        WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                controller.setSystemBarsAppearance(dark ? 0 : lightBars, lightBars);
            }
        }
    }

    private boolean isLocalAsset(String url) {
        return url != null && url.startsWith("file:///android_asset/");
    }

    private void finishBack() {
        super.onBackPressed();
    }

    @Override
    public void onBackPressed() {
        if (webView == null) {
            finishBack();
            return;
        }
        if (webView.canGoBack()) {
            webView.goBack();
            return;
        }
        webView.evaluateJavascript("(function(){return !!(window.appBack && window.appBack());})()", new ValueCallback<String>() {
            @Override
            public void onReceiveValue(String value) {
                if (!"true".equals(value)) finishBack();
            }
        });
    }
}
