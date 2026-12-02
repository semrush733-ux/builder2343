package com.bwpexperts.billing.nativeplugin;

import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.provider.MediaStore;
import android.util.Base64;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.MimeTypeMap;
import android.webkit.URLUtil;
import android.webkit.WebBackForwardList;
import android.webkit.WebStorage;
import android.webkit.WebView;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import androidx.activity.OnBackPressedCallback;
import androidx.annotation.NonNull;
import androidx.appcompat.app.AlertDialog;
import androidx.appcompat.app.AppCompatActivity;
import androidx.biometric.BiometricManager;
import androidx.biometric.BiometricPrompt;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;
import androidx.core.content.pm.PackageInfoCompat;
import androidx.core.content.pm.ShortcutInfoCompat;
import androidx.core.content.pm.ShortcutManagerCompat;
import androidx.core.graphics.Insets;
import androidx.core.graphics.drawable.IconCompat;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import androidx.lifecycle.Lifecycle;
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout;
import androidx.webkit.JavaScriptReplyProxy;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;

import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.WebViewListener;
import com.getcapacitor.annotation.CapacitorPlugin;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Native features for Android (BWP app shell).
 *
 * Everything that makes the app more than a plain web view lives in this plugin, so the
 * generated Capacitor project (MainActivity etc.) stays untouched:
 *
 *  - injects src/bwp-bridge.js into the billing website and answers its requests through an
 *    origin-restricted message channel ("bwpNative")
 *  - Android Back button: go back in history, "press back again to exit" on the first page
 *  - pull-to-refresh
 *  - safe areas (status bar, cut-out, navigation bar, keyboard) and status-bar colour
 *  - downloads: save to Downloads, then Open / Share
 *  - print (native print dialog, also "Save as PDF")
 *  - share sheet
 *  - file inputs: camera OR gallery/files chooser
 *  - deep links (https://bill.bwpexperts.com/...)
 *  - optional screenshot protection per screen (off by default)
 *  - app lock: fingerprint / face / screen lock when the app opens (off by default, see settings)
 *  - privacy screen: the app's content is hidden in the recent apps screen
 *  - home-screen shortcuts (long-press the app icon), from app-config.json -> quickActions
 *  - the app's own settings screen (src/settings.html), opened from the portal menu
 */
@CapacitorPlugin(name = "BwpNative")
public class BwpNativePlugin extends Plugin {

    private static final String TAG = "BwpNative";
    private static final String DOWNLOAD_DIR = "bwp-downloads";
    private static final long EXIT_WINDOW_MS = 2000L;
    private static final long REFRESH_TIMEOUT_MS = 12000L;
    private static final long DOWNLOAD_MAX_AGE_MS = 24L * 60L * 60L * 1000L;

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();

    // Configuration (capacitor.config.ts -> plugins.BwpNative)
    private String appName = "";
    private String homeUrl = "https://bill.bwpexperts.com/login";
    private final Set<String> allowedHosts = new HashSet<>();
    private int brandColor = Color.parseColor("#014F4A");
    private int shellColor = Color.WHITE;
    private boolean pullToRefresh = true;
    private String exitMessage = "Press back again to exit";

    // State
    private SwipeRefreshLayout swipe;
    private SystemBarsDrawable barsDrawable;
    private BwpChromeClient chromeClient;
    private String bridgeScript = "";
    private volatile boolean refreshAllowedByPage = true;
    private volatile String lastUrl = null;
    private volatile String lastErrorDetail = "";
    private volatile long lastErrorAt = 0L;
    private long lastBackPress = 0L;
    private int topColor = Color.WHITE;
    private int bottomColor = Color.WHITE;

    // App lock, privacy screen and the settings screen. Stored on the phone only.
    private static final String PREFS = "bwp_native";
    private static final String KEY_LOCK = "lock_enabled";
    private static final String KEY_LOCK_DELAY = "lock_delay_seconds";
    private static final String KEY_PRIVACY = "privacy_screen";
    private static final int DEFAULT_LOCK_DELAY = 60;
    private static final int[] LOCK_DELAYS = { 0, 60, 300, 900 };
    // Fingerprint / face, with the phone's PIN, pattern or password as the alternative.
    private static final int AUTHENTICATORS =
        BiometricManager.Authenticators.BIOMETRIC_WEAK | BiometricManager.Authenticators.DEVICE_CREDENTIAL;
    static final String ACTION_APP_SETTINGS = "com.bwpexperts.billing.nativeplugin.APP_SETTINGS";
    private static final String SETTINGS_PAGE = "settings.html";
    private static final int INK = Color.parseColor("#0E2B2F");
    private static final int INK_SOFT = Color.parseColor("#4B6663");

    // Kept for the whole app process: a recreated screen stays unlocked, a restarted app starts locked.
    private static boolean sUnlocked = false;
    private static long sBackgroundAt = -1L;

    private SharedPreferences prefs;
    private BiometricPrompt biometricPrompt;
    private AuthDone authDone;
    private boolean promptActive = false;
    private long promptStartedAt = 0L;
    private long promptEndedAt = 0L;
    private FrameLayout lockView;
    private TextView lockHint;
    private TextView lockStatus;
    private boolean pathSecure = false;
    private AlertDialog openDialog;
    private String latestVersionUrl = "";
    private String shareText = "";
    private int pageTop = Color.WHITE;
    private int pageBottom = Color.WHITE;

    /** Answer of one fingerprint / face / screen-lock prompt. */
    private interface AuthDone {
        void done(boolean ok, String message);
    }

    private final Runnable stopRefreshing = () -> {
        if (swipe != null) {
            swipe.setRefreshing(false);
        }
    };

    // ------------------------------------------------------------------ lifecycle

    @Override
    public void load() {
        readConfig();
        final AppCompatActivity activity = getActivity();
        final WebView webView = getBridge().getWebView();
        prefs = getContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);

        // The keyboard must resize the page, never cover the focused field.
        activity.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);

        // First, so that a locked app never shows the page, not even for a moment.
        step("app lock", () -> installAppLock(activity));
        step("native channel", () -> installNativeChannel(webView));
        step("page errors", this::installWebViewClient);
        step("bridge script", () -> installBridgeScript(webView));
        step("pull to refresh", () -> installContainer(activity, webView));
        step("safe areas", () -> installInsetsHandling(activity));
        step("back button", () -> installBackHandler(activity));
        step("downloads", () -> installDownloadListener(webView));
        step("file chooser", () -> installFileChooser(webView));
        step("page listener", this::installPageListener);
        step("theme", () -> applyTheme(shellColor, shellColor));
        step("privacy screen", this::applyWindowSecurity);
        step("shortcuts", () -> installShortcuts(activity));
        step("deep link", () -> openDeepLink(activity.getIntent(), true));
    }

    /** One feature failing must never stop the app from starting. */
    private void step(String name, Runnable action) {
        try {
            action.run();
        } catch (Throwable t) {
            Log.e(TAG, "Could not set up: " + name, t);
        }
    }

    @Override
    protected void handleOnPause() {
        super.handleOnPause();
        // Write the login cookies to disk so the session survives the app being closed.
        try {
            CookieManager.getInstance().flush();
        } catch (Throwable ignored) {
            // not critical
        }
    }

    @Override
    protected void handleOnNewIntent(Intent intent) {
        super.handleOnNewIntent(intent);
        openDeepLink(intent, false);
    }

    @Override
    protected void handleOnStart() {
        super.handleOnStart();
        checkLockOnReturn();
    }

    @Override
    protected void handleOnStop() {
        super.handleOnStop();
        // When the app left the screen. Not while it is locked, and not for our own prompt:
        // the phone's PIN / pattern screen also stops the app for a moment.
        sBackgroundAt = sUnlocked && !promptActive ? SystemClock.elapsedRealtime() : -1L;
    }

    private void readConfig() {
        homeUrl = getConfig().getString("homeUrl", homeUrl);
        String[] hosts = getConfig().getArray("allowedHosts");
        if (hosts != null) {
            for (String host : hosts) {
                if (host != null && !host.trim().isEmpty()) {
                    allowedHosts.add(host.trim().toLowerCase(Locale.ROOT));
                }
            }
        }
        if (allowedHosts.isEmpty()) {
            Uri home = Uri.parse(homeUrl);
            if (home.getHost() != null) {
                allowedHosts.add(home.getHost().toLowerCase(Locale.ROOT));
            }
        }
        brandColor = parseColor(getConfig().getString("brandColor", null), brandColor);
        shellColor = parseColor(getConfig().getString("backgroundColor", null), shellColor);
        pullToRefresh = getConfig().getBoolean("pullToRefresh", true);
        exitMessage = getConfig().getString("exitMessage", exitMessage);
        appName = getConfig().getString("appName", "");
        if (appName == null || appName.trim().isEmpty()) {
            // Fall back to the name shown under the launcher icon.
            try {
                appName = getContext().getApplicationInfo().loadLabel(getContext().getPackageManager()).toString();
            } catch (Exception e) {
                appName = "App";
            }
        }
        topColor = shellColor;
        bottomColor = shellColor;
        pageTop = shellColor;
        pageBottom = shellColor;
        String latest = getConfig().getString("latestVersionUrlAndroid", "");
        latestVersionUrl = latest == null ? "" : latest;
        String share = getConfig().getString("shareText", "");
        shareText = share == null ? "" : share;
    }

    // ------------------------------------------------------------------ channel between the website and this plugin

    /** Answers one message of the channel with a JSON string. */
    private interface ReplySink {
        void send(String json);
    }

    private Set<String> allowedOrigins() {
        Set<String> origins = new HashSet<>();
        for (String host : allowedHosts) {
            origins.add("https://" + host);
        }
        return origins;
    }

    /**
     * Capacitor only injects its own JavaScript bridge into the local pages, not into remote
     * websites. The billing website therefore talks to this plugin through its own channel,
     * which Android exposes ONLY to the allowed https origins (window.bwpNative).
     */
    private void installNativeChannel(final WebView webView) {
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            WebViewCompat.addWebMessageListener(webView, "bwpNative", allowedOrigins(), (view, message, sourceOrigin, isMainFrame, replyProxy) -> {
                if (!isMainFrame) {
                    return;
                }
                final JavaScriptReplyProxy proxy = replyProxy;
                handleMessage(message.getData(), json -> main.post(() -> {
                    try {
                        proxy.postMessage(json);
                    } catch (Throwable t) {
                        Log.w(TAG, "Could not answer the page", t);
                    }
                }));
            });
        } else {
            // Very old WebView: classic interface, with the page origin checked on every message.
            webView.addJavascriptInterface(new LegacyChannel(), "bwpNativeLegacy");
        }
    }

    private class LegacyChannel {

        @JavascriptInterface
        public void postMessage(final String data) {
            main.post(() -> {
                final WebView webView = getBridge().getWebView();
                if (!isAllowedUrl(webView.getUrl())) {
                    return;
                }
                handleMessage(data, json -> main.post(() ->
                    webView.evaluateJavascript("window.__bwpNativeReply && window.__bwpNativeReply(" + JSONObject.quote(json) + ");", null)
                ));
            });
        }
    }

    private void handleMessage(String data, final ReplySink sink) {
        final String id;
        final String method;
        final JSONObject args;
        try {
            JSONObject message = new JSONObject(data == null ? "{}" : data);
            id = message.optString("id", "");
            method = message.optString("method", "");
            JSONObject given = message.optJSONObject("args");
            args = given != null ? given : new JSONObject();
        } catch (Exception e) {
            return;
        }
        dispatch(method, new NativeCall() {
            private boolean answered = false;

            private synchronized void answer(boolean ok, JSONObject result, String error) {
                if (answered) {
                    return;
                }
                answered = true;
                try {
                    JSONObject reply = new JSONObject();
                    reply.put("id", id);
                    reply.put("ok", ok);
                    if (result != null) {
                        reply.put("result", result);
                    }
                    if (error != null) {
                        reply.put("error", error);
                    }
                    sink.send(reply.toString());
                } catch (Exception ignored) {
                    // nothing to answer with
                }
            }

            @Override
            public String getString(String key) {
                return args.isNull(key) ? null : args.optString(key, null);
            }

            @Override
            public String getString(String key, String fallback) {
                return args.isNull(key) ? fallback : args.optString(key, fallback);
            }

            @Override
            public boolean getBoolean(String key, boolean fallback) {
                return args.optBoolean(key, fallback);
            }

            @Override
            public void resolve() {
                answer(true, new JSONObject(), null);
            }

            @Override
            public void resolve(JSObject result) {
                answer(true, result, null);
            }

            @Override
            public void reject(String message) {
                answer(false, null, message);
            }

            @Override
            public void reject(String message, Exception cause) {
                answer(false, null, message);
            }
        });
    }

    private void dispatch(String method, final NativeCall call) {
        try {
            switch (method == null ? "" : method) {
                case "saveFile":
                    worker.execute(() -> doSaveFile(call));
                    break;
                case "printPage":
                    doPrintPage(call);
                    break;
                case "share":
                    doShare(call);
                    break;
                case "setTheme":
                    doSetTheme(call);
                    break;
                case "setRefreshAllowed":
                    doSetRefreshAllowed(call);
                    break;
                case "pageReady":
                    doPageReady(call);
                    break;
                case "setScreenSecure":
                    doSetScreenSecure(call);
                    break;
                case "openExternal":
                    doOpenExternal(call);
                    break;
                case "getLastUrl":
                    doGetLastUrl(call);
                    break;
                case "openSettings":
                    main.post(this::openSettingsPage);
                    call.resolve();
                    break;
                case "haptic":
                    main.post(() -> getBridge().getWebView().performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP));
                    call.resolve();
                    break;
                default:
                    call.reject("Unknown method: " + method);
            }
        } catch (Throwable t) {
            Log.e(TAG, "Native call failed: " + method, t);
            call.reject("Native call failed");
        }
    }

    /** The same methods through the Capacitor bridge (used by the local launch / error screens). */
    private void fromCapacitor(String method, final PluginCall call) {
        dispatch(method, new NativeCall() {
            @Override
            public String getString(String key) {
                return call.getString(key);
            }

            @Override
            public String getString(String key, String fallback) {
                return call.getString(key, fallback);
            }

            @Override
            public boolean getBoolean(String key, boolean fallback) {
                Boolean value = call.getBoolean(key, fallback);
                return value != null ? value : fallback;
            }

            @Override
            public void resolve() {
                call.resolve();
            }

            @Override
            public void resolve(JSObject result) {
                call.resolve(result);
            }

            @Override
            public void reject(String message) {
                call.reject(message);
            }

            @Override
            public void reject(String message, Exception cause) {
                call.reject(message, cause);
            }
        });
    }

    @PluginMethod
    public void saveFile(PluginCall call) {
        fromCapacitor("saveFile", call);
    }

    @PluginMethod
    public void printPage(PluginCall call) {
        fromCapacitor("printPage", call);
    }

    @PluginMethod
    public void share(PluginCall call) {
        fromCapacitor("share", call);
    }

    @PluginMethod
    public void setTheme(PluginCall call) {
        fromCapacitor("setTheme", call);
    }

    @PluginMethod
    public void setRefreshAllowed(PluginCall call) {
        fromCapacitor("setRefreshAllowed", call);
    }

    @PluginMethod
    public void pageReady(PluginCall call) {
        fromCapacitor("pageReady", call);
    }

    @PluginMethod
    public void setScreenSecure(PluginCall call) {
        fromCapacitor("setScreenSecure", call);
    }

    @PluginMethod
    public void openExternal(PluginCall call) {
        fromCapacitor("openExternal", call);
    }

    @PluginMethod
    public void getLastUrl(PluginCall call) {
        fromCapacitor("getLastUrl", call);
    }

    @PluginMethod
    public void openSettings(PluginCall call) {
        fromCapacitor("openSettings", call);
    }

    @PluginMethod
    public void haptic(PluginCall call) {
        fromCapacitor("haptic", call);
    }

    // ------------------------------------------------------------------ settings screen (src/settings.html)
    // These methods are only used by the app's own settings screen. Every change to the app lock
    // asks for the fingerprint / face / screen lock first.

    @PluginMethod
    public void getAppInfo(final PluginCall call) {
        getActivity().runOnUiThread(() -> call.resolve(appInfo()));
    }

    @PluginMethod
    public void setLockEnabled(final PluginCall call) {
        final boolean enabled = Boolean.TRUE.equals(call.getBoolean("enabled", false));
        getActivity().runOnUiThread(() -> {
            if (enabled == lockEnabled()) {
                JSObject same = new JSObject();
                same.put("enabled", enabled);
                call.resolve(same);
                return;
            }
            authenticate("Confirm it's you", enabled ? "To turn on App lock" : "To turn off App lock", (ok, message) -> {
                if (!ok) {
                    call.reject(message + " App lock was not changed.");
                    return;
                }
                prefs.edit().putBoolean(KEY_LOCK, enabled).apply();
                // The person just proved who they are: no new prompt until the app is away again.
                sUnlocked = true;
                sBackgroundAt = -1L;
                JSObject result = new JSObject();
                result.put("enabled", enabled);
                call.resolve(result);
            });
        });
    }

    @PluginMethod
    public void setLockDelay(final PluginCall call) {
        Integer asked = call.getInt("seconds", DEFAULT_LOCK_DELAY);
        final int seconds = nearestLockDelay(asked == null ? DEFAULT_LOCK_DELAY : asked);
        getActivity().runOnUiThread(() -> {
            final JSObject result = new JSObject();
            result.put("delay", seconds);
            if (!lockEnabled()) {
                prefs.edit().putInt(KEY_LOCK_DELAY, seconds).apply();
                call.resolve(result);
                return;
            }
            authenticate("Confirm it's you", "To change when App lock asks", (ok, message) -> {
                if (!ok) {
                    call.reject(message + " Nothing was changed.");
                    return;
                }
                prefs.edit().putInt(KEY_LOCK_DELAY, seconds).apply();
                sUnlocked = true;
                sBackgroundAt = -1L;
                call.resolve(result);
            });
        });
    }

    @PluginMethod
    public void setPrivacyScreen(final PluginCall call) {
        final boolean enabled = Boolean.TRUE.equals(call.getBoolean("enabled", false));
        getActivity().runOnUiThread(() -> {
            prefs.edit().putBoolean(KEY_PRIVACY, enabled).apply();
            applyWindowSecurity();
            JSObject result = new JSObject();
            result.put("enabled", privacyEnabled());
            call.resolve(result);
        });
    }

    @PluginMethod
    public void clearCache(final PluginCall call) {
        getActivity().runOnUiThread(() -> {
            try {
                // Files only (pages, scripts, images). The login cookies and site storage stay.
                getBridge().getWebView().clearCache(true);
                call.resolve();
            } catch (Exception e) {
                call.reject("Could not clear the cache", e);
            }
        });
    }

    @PluginMethod
    public void closeSettings(final PluginCall call) {
        getActivity().runOnUiThread(() -> {
            leaveSettingsPage();
            call.resolve();
        });
    }

    // ------------------------------------------------------------------ bridge script

    private void installBridgeScript(WebView webView) {
        String source = readAsset("public/bwp-bridge.js");
        if (source.isEmpty()) {
            Log.w(TAG, "public/bwp-bridge.js not found in the app assets. Run: npx cap sync android");
            return;
        }
        bridgeScript = "window.__BWP_CONFIG__ = " + buildScriptConfig() + ";\n" + source;

        // Preferred: run at document start on the billing website only.
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(webView, bridgeScript, allowedOrigins());
        }
        // Older WebViews are covered in the page listener (script is idempotent).
    }

    private String buildScriptConfig() {
        try {
            JSONObject json = new JSONObject();
            json.put("platform", "android");
            json.put("appName", appName);
            json.put("homeUrl", homeUrl);
            json.put("allowedHosts", new JSONArray(new ArrayList<>(allowedHosts)));
            json.put("pullToRefresh", pullToRefresh);
            json.put("downloadExtensions", toJsonArray(getConfig().getArray("downloadExtensions")));
            json.put("secureScreenPaths", toJsonArray(getConfig().getArray("secureScreenPaths")));
            return json.toString();
        } catch (Exception e) {
            return "{}";
        }
    }

    private static JSONArray toJsonArray(String[] values) {
        JSONArray array = new JSONArray();
        if (values != null) {
            for (String value : values) {
                array.put(value);
            }
        }
        return array;
    }

    private String readAsset(String path) {
        StringBuilder out = new StringBuilder();
        try (InputStream in = getContext().getAssets().open(path);
             BufferedReader reader = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            char[] buffer = new char[8192];
            int read;
            while ((read = reader.read(buffer)) != -1) {
                out.append(buffer, 0, read);
            }
        } catch (Exception e) {
            return "";
        }
        return out.toString();
    }

    /** Replaces Capacitor's page client with one that only shows the error screen for real connection problems. */
    private void installWebViewClient() {
        getBridge().setWebViewClient(new BwpWebViewClient(getBridge(), new BwpWebViewClient.Reporter() {
            @Override
            public void onMainPageFailed(String detail, String url) {
                lastErrorDetail = detail == null ? "" : detail;
                lastErrorAt = SystemClock.elapsedRealtime();
                if (isAllowedUrl(url)) {
                    lastUrl = url;
                }
                Log.w(TAG, "Page failed to load: " + lastErrorDetail);
            }

            @Override
            public boolean isOwnSite(String url) {
                return isAllowedUrl(url);
            }

            @Override
            public String errorPageUrl() {
                String local = getBridge().getLocalUrl();
                return local == null ? null : local + "/error.html";
            }
        }));
    }

    private void installPageListener() {
        getBridge().addWebViewListener(new WebViewListener() {
            @Override
            public void onPageStarted(WebView webView) {
                String url = webView.getUrl();
                refreshAllowedByPage = true;
                if (isAllowedUrl(url)) {
                    lastUrl = url;
                } else if (isLocalUrl(url)) {
                    applyTheme(shellColor, shellColor);
                }
            }

            @Override
            public void onPageLoaded(WebView webView) {
                main.removeCallbacks(stopRefreshing);
                stopRefreshing.run();
                String url = webView.getUrl();
                if (isAllowedUrl(url)) {
                    // Safety net for WebViews without document-start scripts.
                    if (!bridgeScript.isEmpty()) {
                        webView.evaluateJavascript(bridgeScript, null);
                    }
                } else if (isLocalUrl(url)) {
                    // Tell the local error screen which page to retry and why the load failed.
                    StringBuilder script = new StringBuilder("if(window.__bwpShell){");
                    if (lastUrl != null) {
                        script.append("window.__bwpShell.setRetryUrl(").append(JSONObject.quote(lastUrl)).append(");");
                    }
                    // The reason belongs to the failure that just brought up this screen. A failed page
                    // also reports "started" and "finished", so freshness is judged by time, not by events.
                    boolean fresh = SystemClock.elapsedRealtime() - lastErrorAt < 20000L;
                    if (url != null && url.contains("error.html") && fresh && !lastErrorDetail.isEmpty()) {
                        script.append("window.__bwpShell.setErrorDetail(").append(JSONObject.quote(lastErrorDetail)).append(");");
                    }
                    script.append("}");
                    webView.evaluateJavascript(script.toString(), null);
                }
            }

            @Override
            public void onReceivedError(WebView webView) {
                main.removeCallbacks(stopRefreshing);
                stopRefreshing.run();
            }
        });
    }

    // ------------------------------------------------------------------ container + pull to refresh

    /**
     * Puts the web view inside: SwipeRefreshLayout > FrameLayout > WebView.
     * The SwipeRefreshLayout is also the view that receives the safe-area padding.
     */
    private void installContainer(AppCompatActivity activity, final WebView webView) {
        ViewGroup parent = (ViewGroup) webView.getParent();
        if (parent == null) {
            return;
        }
        int index = parent.indexOfChild(webView);
        ViewGroup.LayoutParams params = webView.getLayoutParams();
        parent.removeView(webView);

        FrameLayout holder = new FrameLayout(activity);
        holder.addView(
            webView,
            new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        );

        swipe = new SwipeRefreshLayout(activity);
        swipe.addView(
            holder,
            new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        );
        barsDrawable = new SystemBarsDrawable(topColor, bottomColor);
        swipe.setBackground(barsDrawable);
        swipe.setColorSchemeColors(brandColor);
        swipe.setEnabled(pullToRefresh);
        // "Can the content still scroll up?" - if yes, the pull gesture belongs to the page.
        swipe.setOnChildScrollUpCallback((layout, child) ->
            !refreshAllowedByPage || webView.getScrollY() > 0 || isLocalUrl(webView.getUrl())
        );
        swipe.setOnRefreshListener(() -> {
            webView.reload();
            main.removeCallbacks(stopRefreshing);
            main.postDelayed(stopRefreshing, REFRESH_TIMEOUT_MS);
        });

        if (params != null) {
            parent.addView(swipe, index, params);
        } else {
            parent.addView(swipe, index);
        }
    }

    // ------------------------------------------------------------------ safe areas + status bar

    private void installInsetsHandling(AppCompatActivity activity) {
        if (swipe == null) {
            return;
        }
        final View decor = activity.getWindow().getDecorView();
        ViewCompat.setOnApplyWindowInsetsListener(swipe, (view, insets) -> {
            view.post(this::applySafeArea);
            return insets;
        });
        decor.getViewTreeObserver().addOnGlobalLayoutListener(this::applySafeArea);
        ViewCompat.requestApplyInsets(swipe);
    }

    /**
     * Pads the container by exactly the amount it is covered by system bars, the display
     * cut-out or the keyboard. It measures real positions, so it is correct both on
     * edge-to-edge devices (Android 15+) and on older ones, where the answer is simply 0.
     */
    private void applySafeArea() {
        if (swipe == null || swipe.getWidth() == 0 || swipe.getHeight() == 0) {
            return;
        }
        View decor = getActivity().getWindow().getDecorView();
        WindowInsetsCompat root = ViewCompat.getRootWindowInsets(decor);
        if (root == null) {
            return;
        }
        Insets bars = root.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
        Insets keyboard = root.getInsets(WindowInsetsCompat.Type.ime());
        int insetBottom = Math.max(bars.bottom, keyboard.bottom);

        int[] at = new int[2];
        swipe.getLocationInWindow(at);
        int left = at[0];
        int top = at[1];
        int right = left + swipe.getWidth();
        int bottom = top + swipe.getHeight();

        // Space that something else (for example Capacitor itself) already keeps free
        // between this container and the web view, so it is never applied twice.
        int gapLeft = 0;
        int gapTop = 0;
        int gapRight = 0;
        int gapBottom = 0;
        WebView webView = getBridge().getWebView();
        if (webView != null && webView.getWidth() > 0 && webView.getHeight() > 0) {
            int[] web = new int[2];
            webView.getLocationInWindow(web);
            gapLeft = Math.max(0, web[0] - (left + swipe.getPaddingLeft()));
            gapTop = Math.max(0, web[1] - (top + swipe.getPaddingTop()));
            gapRight = Math.max(0, (right - swipe.getPaddingRight()) - (web[0] + webView.getWidth()));
            gapBottom = Math.max(0, (bottom - swipe.getPaddingBottom()) - (web[1] + webView.getHeight()));
        }

        int padLeft = Math.max(0, bars.left - left - gapLeft);
        int padTop = Math.max(0, bars.top - top - gapTop);
        int padRight = Math.max(0, right - (decor.getWidth() - bars.right) - gapRight);
        int padBottom = Math.max(0, bottom - (decor.getHeight() - insetBottom) - gapBottom);

        if (
            padLeft != swipe.getPaddingLeft() ||
            padTop != swipe.getPaddingTop() ||
            padRight != swipe.getPaddingRight() ||
            padBottom != swipe.getPaddingBottom()
        ) {
            swipe.setPadding(padLeft, padTop, padRight, padBottom);
        }
        if (barsDrawable != null) {
            barsDrawable.setTopHeight(padTop);
        }
    }

    private void applyTheme(int top, int bottom) {
        topColor = top;
        bottomColor = bottom;
        if (barsDrawable != null) {
            barsDrawable.setColors(top, bottom);
        }
        Window window = getActivity().getWindow();
        if (Build.VERSION.SDK_INT < 35) {
            // From Android 15 the bars are transparent and the container paints behind them.
            window.setStatusBarColor(top);
            window.setNavigationBarColor(bottom);
        }
        WindowInsetsControllerCompat controller = WindowCompat.getInsetsController(window, window.getDecorView());
        controller.setAppearanceLightStatusBars(isLight(top));
        controller.setAppearanceLightNavigationBars(isLight(bottom));
    }

    private static boolean isLight(int color) {
        double luminance = (0.299 * Color.red(color) + 0.587 * Color.green(color) + 0.114 * Color.blue(color)) / 255.0;
        return luminance > 0.6;
    }

    private static int parseColor(String value, int fallback) {
        if (value == null || value.trim().isEmpty()) {
            return fallback;
        }
        try {
            return Color.parseColor(value.trim());
        } catch (IllegalArgumentException e) {
            return fallback;
        }
    }

    // ------------------------------------------------------------------ back button

    private void installBackHandler(final AppCompatActivity activity) {
        activity.getOnBackPressedDispatcher().addCallback(activity, new OnBackPressedCallback(true) {
            @Override
            public void handleOnBackPressed() {
                WebView webView = getBridge().getWebView();
                if (isLocked()) {
                    // Nothing behind the lock screen may be reached; Back simply leaves the app.
                    activity.moveTaskToBack(true);
                    return;
                }
                if (isSettingsPage(webView.getUrl())) {
                    leaveSettingsPage();
                    return;
                }
                if (canGoBackInSite(webView)) {
                    webView.goBack();
                    return;
                }
                long now = SystemClock.elapsedRealtime();
                if (now - lastBackPress <= EXIT_WINDOW_MS) {
                    lastBackPress = 0L;
                    // Leave the app but keep the page and the login in memory.
                    activity.moveTaskToBack(true);
                } else {
                    lastBackPress = now;
                    Toast.makeText(activity, exitMessage, Toast.LENGTH_SHORT).show();
                }
            }
        });
    }

    /** True when "back" should go to the previous website page (never to the local shell pages). */
    private boolean canGoBackInSite(WebView webView) {
        if (webView == null || !webView.canGoBack() || isLocalUrl(webView.getUrl())) {
            return false;
        }
        try {
            WebBackForwardList history = webView.copyBackForwardList();
            int current = history.getCurrentIndex();
            if (current <= 0) {
                return false;
            }
            String previous = history.getItemAtIndex(current - 1).getUrl();
            return !isLocalUrl(previous);
        } catch (Exception e) {
            return true;
        }
    }

    // ------------------------------------------------------------------ links

    private boolean isAllowedUrl(String url) {
        if (url == null) {
            return false;
        }
        try {
            Uri uri = Uri.parse(url);
            String host = uri.getHost();
            return "https".equalsIgnoreCase(uri.getScheme()) && host != null && allowedHosts.contains(host.toLowerCase(Locale.ROOT));
        } catch (Exception e) {
            return false;
        }
    }

    private boolean isLocalUrl(String url) {
        if (url == null) {
            return true;
        }
        try {
            String local = getBridge().getLocalUrl();
            if (local != null && url.startsWith(local)) {
                return true;
            }
            String host = Uri.parse(url).getHost();
            return host == null || "localhost".equalsIgnoreCase(host);
        } catch (Exception e) {
            return false;
        }
    }

    /** Opens https://bill.bwpexperts.com/... links (Android App Links) inside the app. */
    private void openDeepLink(Intent intent, boolean coldStart) {
        if (intent != null && ACTION_APP_SETTINGS.equals(intent.getAction())) {
            // "App settings" home-screen shortcut.
            openSettingsPage();
            return;
        }
        if (intent == null || !Intent.ACTION_VIEW.equals(intent.getAction()) || intent.getData() == null) {
            return;
        }
        final String url = intent.getData().toString();
        if (!isAllowedUrl(url)) {
            return;
        }
        final WebView webView = getBridge().getWebView();
        // On a cold start this runs right after the launch screen was requested and replaces it.
        webView.post(() -> webView.loadUrl(url));
        if (coldStart) {
            lastUrl = url;
        }
    }

    private void openExternally(String url) {
        try {
            Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            getContext().startActivity(intent);
        } catch (Exception e) {
            toast("No app found to open this link");
        }
    }

    // ------------------------------------------------------------------ downloads

    private void installDownloadListener(final WebView webView) {
        webView.setDownloadListener((url, userAgent, contentDisposition, mimeType, contentLength) -> {
            if (url == null) {
                return;
            }
            boolean inPage = url.startsWith("blob:") || url.startsWith("data:");
            if (!inPage && !isAllowedUrl(url)) {
                // A file on another website: the phone's browser downloads it.
                openExternally(url);
                return;
            }
            String name = inPage ? "" : URLUtil.guessFileName(url, contentDisposition, mimeType);
            // The page fetches the file with the user's session and calls saveFile() below.
            String script =
                "(function(){" +
                "if(!window.__bwp){" + "try{" + bridgeScript + "}catch(e){}" + "}" +
                "if(window.__bwp){window.__bwp.download(" +
                JSONObject.quote(url) + "," + JSONObject.quote(name) + "," + JSONObject.quote(mimeType == null ? "" : mimeType) +
                ");}" +
                "})();";
            main.post(() -> webView.evaluateJavascript(script, null));
        });
    }

    private void doSaveFile(final NativeCall call) {
        String data = call.getString("data");
        if (data == null) {
            call.reject("No file data");
            return;
        }
        final String name = safeFileName(call.getString("name", "download"));
        final String mime = resolveMime(call.getString("mime", ""), name);
        try {
            File dir = new File(getContext().getCacheDir(), DOWNLOAD_DIR);
            if (!dir.exists() && !dir.mkdirs()) {
                call.reject("Could not create the download folder");
                return;
            }
            deleteOldFiles(dir);
            final File file = new File(dir, name);
            try (FileOutputStream out = new FileOutputStream(file)) {
                out.write(Base64.decode(data, Base64.DEFAULT));
            }
            final boolean savedToDownloads = copyToDownloads(file, name, mime);
            getActivity().runOnUiThread(() -> showDownloadDialog(file, name, mime, savedToDownloads));
            JSObject result = new JSObject();
            result.put("name", name);
            result.put("savedToDownloads", savedToDownloads);
            call.resolve(result);
        } catch (Exception e) {
            Log.e(TAG, "saveFile failed", e);
            call.reject("Could not save the file", e);
        }
    }

    /** Folder inside the public Downloads folder, named after the app. */
    private String downloadFolderName() {
        String folder = safeFileName(appName).replace('.', ' ').trim();
        return folder.isEmpty() ? "App" : folder;
    }

    /** Android 10+: copy into the public "Download/<app name>" folder. No storage permission needed. */
    private boolean copyToDownloads(File file, String name, String mime) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return false;
        }
        ContentResolver resolver = getContext().getContentResolver();
        Uri target = null;
        try {
            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
            values.put(MediaStore.MediaColumns.MIME_TYPE, mime);
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/" + downloadFolderName());
            values.put(MediaStore.MediaColumns.IS_PENDING, 1);
            target = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            if (target == null) {
                return false;
            }
            try (InputStream in = new FileInputStream(file); OutputStream out = resolver.openOutputStream(target)) {
                if (out == null) {
                    throw new IllegalStateException("No output stream");
                }
                byte[] buffer = new byte[16384];
                int read;
                while ((read = in.read(buffer)) != -1) {
                    out.write(buffer, 0, read);
                }
            }
            ContentValues done = new ContentValues();
            done.put(MediaStore.MediaColumns.IS_PENDING, 0);
            resolver.update(target, done, null, null);
            return true;
        } catch (Exception e) {
            Log.w(TAG, "Could not copy to Downloads", e);
            if (target != null) {
                try {
                    resolver.delete(target, null, null);
                } catch (Exception ignored) {
                    // nothing else to clean up
                }
            }
            return false;
        }
    }

    private void showDownloadDialog(final File file, final String name, final String mime, boolean savedToDownloads) {
        AppCompatActivity activity = getActivity();
        if (activity == null || activity.isFinishing()) {
            return;
        }
        String message = savedToDownloads ? "Saved to Downloads / " + downloadFolderName() + "." : "The file is ready.";
        openDialog = new AlertDialog.Builder(activity)
            .setTitle(name)
            .setMessage(message)
            .setPositiveButton("Open", (dialog, which) -> openFile(file, mime))
            .setNeutralButton("Share", (dialog, which) -> shareFile(file, mime))
            .setNegativeButton("Close", null)
            .show();
    }

    private Uri uriFor(File file) {
        return FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".bwpfiles", file);
    }

    private void openFile(File file, String mime) {
        try {
            Uri uri = uriFor(file);
            Intent intent = new Intent(Intent.ACTION_VIEW);
            intent.setDataAndType(uri, mime);
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            getActivity().startActivity(intent);
        } catch (ActivityNotFoundException e) {
            toast("No app installed to open this file. Use Share instead.");
            shareFile(file, mime);
        } catch (Exception e) {
            Log.e(TAG, "openFile failed", e);
            toast("Could not open the file");
        }
    }

    private void shareFile(File file, String mime) {
        try {
            Uri uri = uriFor(file);
            Intent send = new Intent(Intent.ACTION_SEND);
            send.setType(mime);
            send.putExtra(Intent.EXTRA_STREAM, uri);
            send.setClipData(ClipData.newRawUri(file.getName(), uri));
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            getActivity().startActivity(Intent.createChooser(send, "Share " + file.getName()));
        } catch (Exception e) {
            Log.e(TAG, "shareFile failed", e);
            toast("Could not share the file");
        }
    }

    private static String safeFileName(String name) {
        String safe = name == null ? "" : name.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}]+", "_").trim();
        while (safe.startsWith(".")) {
            safe = safe.substring(1);
        }
        if (safe.isEmpty()) {
            safe = "download";
        }
        if (safe.length() > 120) {
            safe = safe.substring(safe.length() - 120);
        }
        return safe;
    }

    private static String resolveMime(String mime, String name) {
        String clean = mime == null ? "" : mime.trim().toLowerCase(Locale.ROOT);
        if (!clean.isEmpty() && !"application/octet-stream".equals(clean) && !"binary/octet-stream".equals(clean)) {
            return clean;
        }
        int dot = name.lastIndexOf('.');
        if (dot >= 0 && dot < name.length() - 1) {
            String guessed = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase(Locale.ROOT));
            if (guessed != null) {
                return guessed;
            }
        }
        return "application/octet-stream";
    }

    private static void deleteOldFiles(File dir) {
        File[] files = dir.listFiles();
        if (files == null) {
            return;
        }
        long cutoff = System.currentTimeMillis() - DOWNLOAD_MAX_AGE_MS;
        for (File file : files) {
            if (file.isFile() && file.lastModified() < cutoff) {
                //noinspection ResultOfMethodCallIgnored
                file.delete();
            }
        }
    }

    // ------------------------------------------------------------------ file inputs (camera / gallery / files)

    private void installFileChooser(final WebView webView) {
        // Must be created while the activity is being created (it registers a result callback).
        chromeClient = new BwpChromeClient(getBridge());
        // Capacitor installs its own client right after the plugins load; replace it afterwards.
        main.post(() -> {
            try {
                webView.setWebChromeClient(chromeClient);
            } catch (Throwable t) {
                Log.e(TAG, "Could not install the file chooser", t);
            }
        });
    }

    // ------------------------------------------------------------------ methods called from bwp-bridge.js

    private void doPrintPage(final NativeCall call) {
        final String title = call.getString("title", appName);
        getActivity().runOnUiThread(() -> {
            try {
                PrintManager manager = (PrintManager) getActivity().getSystemService(Context.PRINT_SERVICE);
                if (manager == null) {
                    call.reject("Printing is not available on this device");
                    return;
                }
                String job = safeFileName(title);
                manager.print(job, getBridge().getWebView().createPrintDocumentAdapter(job), new PrintAttributes.Builder().build());
                call.resolve();
            } catch (Exception e) {
                call.reject("Could not start printing", e);
            }
        });
    }

    private void doShare(final NativeCall call) {
        String title = call.getString("title", "");
        String text = call.getString("text", "");
        String url = call.getString("url", "");
        StringBuilder body = new StringBuilder();
        if (text != null && !text.isEmpty()) {
            body.append(text);
        }
        if (url != null && !url.isEmpty()) {
            if (body.length() > 0) {
                body.append("\n");
            }
            body.append(url);
        }
        if (body.length() == 0) {
            call.reject("Nothing to share");
            return;
        }
        final Intent send = new Intent(Intent.ACTION_SEND);
        send.setType("text/plain");
        send.putExtra(Intent.EXTRA_TEXT, body.toString());
        if (title != null && !title.isEmpty()) {
            send.putExtra(Intent.EXTRA_SUBJECT, title);
            send.putExtra(Intent.EXTRA_TITLE, title);
        }
        getActivity().runOnUiThread(() -> {
            try {
                getActivity().startActivity(Intent.createChooser(send, null));
                call.resolve();
            } catch (Exception e) {
                call.reject("Could not open the share sheet", e);
            }
        });
    }

    private void doSetTheme(final NativeCall call) {
        final int top = parseColor(call.getString("top"), topColor);
        final int bottom = parseColor(call.getString("bottom"), bottomColor);
        getActivity().runOnUiThread(() -> {
            // Ignore late answers from a page that is no longer showing.
            if (!isLocalUrl(getBridge().getWebView().getUrl())) {
                if (isLocked()) {
                    // The lock screen keeps its own colours; the page's come back when it opens.
                    pageTop = top;
                    pageBottom = bottom;
                } else {
                    applyTheme(top, bottom);
                }
            }
            call.resolve();
        });
    }

    private void doSetRefreshAllowed(final NativeCall call) {
        refreshAllowedByPage = call.getBoolean("allowed", true);
        call.resolve();
    }

    private void doPageReady(final NativeCall call) {
        main.removeCallbacks(stopRefreshing);
        main.post(stopRefreshing);
        call.resolve();
    }

    /**
     * Screenshot / screen-recording protection. Off by default.
     * To protect specific screens, list their path prefixes in src/app-config.json -> secureScreenPaths.
     */
    private void doSetScreenSecure(final NativeCall call) {
        pathSecure = call.getBoolean("enabled", false);
        getActivity().runOnUiThread(() -> {
            applyWindowSecurity();
            call.resolve();
        });
    }

    private void doOpenExternal(final NativeCall call) {
        String url = call.getString("url", "");
        Uri uri = url == null ? null : Uri.parse(url);
        String scheme = uri == null || uri.getScheme() == null ? "" : uri.getScheme().toLowerCase(Locale.ROOT);
        List<String> safeSchemes = new ArrayList<>();
        safeSchemes.add("https");
        safeSchemes.add("http");
        safeSchemes.add("tel");
        safeSchemes.add("mailto");
        safeSchemes.add("sms");
        safeSchemes.add("geo");
        safeSchemes.add("whatsapp");
        if (!safeSchemes.contains(scheme)) {
            call.reject("This kind of link is not allowed");
            return;
        }
        openExternally(url);
        call.resolve();
    }

    private void doGetLastUrl(final NativeCall call) {
        JSObject result = new JSObject();
        result.put("url", lastUrl != null ? lastUrl : homeUrl);
        // Reason of the failure that brought up the error screen (only while it is recent).
        if (!lastErrorDetail.isEmpty() && SystemClock.elapsedRealtime() - lastErrorAt < 20000L) {
            result.put("detail", lastErrorDetail);
        }
        call.resolve(result);
    }

    // ------------------------------------------------------------------ app lock

    private boolean lockEnabled() {
        return prefs != null && prefs.getBoolean(KEY_LOCK, false);
    }

    private int lockDelaySeconds() {
        return prefs == null ? DEFAULT_LOCK_DELAY : nearestLockDelay(prefs.getInt(KEY_LOCK_DELAY, DEFAULT_LOCK_DELAY));
    }

    private static int nearestLockDelay(int seconds) {
        int best = LOCK_DELAYS[0];
        for (int option : LOCK_DELAYS) {
            if (Math.abs(option - seconds) < Math.abs(best - seconds)) {
                best = option;
            }
        }
        return best;
    }

    private boolean isLocked() {
        return lockView != null && lockView.getVisibility() == View.VISIBLE;
    }

    private int lockAvailability() {
        try {
            return BiometricManager.from(getContext()).canAuthenticate(AUTHENTICATORS);
        } catch (Throwable t) {
            return BiometricManager.BIOMETRIC_ERROR_UNSUPPORTED;
        }
    }

    private void installAppLock(AppCompatActivity activity) {
        // The lock screen comes first: if anything below fails, the app stays locked
        // ("Sign out instead" remains as the way out).
        if (lockEnabled() && !sUnlocked) {
            showLockScreen();
        }
        // Created while the screen is being created, as the biometric library expects.
        biometricPrompt = new BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), new BiometricPrompt.AuthenticationCallback() {
            @Override
            public void onAuthenticationSucceeded(@NonNull BiometricPrompt.AuthenticationResult result) {
                finishAuth(true, 0, null);
            }

            @Override
            public void onAuthenticationError(int errorCode, @NonNull CharSequence errString) {
                finishAuth(false, errorCode, String.valueOf(errString));
            }
        });
    }

    /** The app came back to the screen: lock it again when it was away for longer than the chosen time. */
    private void checkLockOnReturn() {
        if (!lockEnabled() || promptActive) {
            // Back from our own PIN / pattern screen: the prompt's answer decides.
            return;
        }
        if (sUnlocked) {
            long away = sBackgroundAt < 0 ? -1L : SystemClock.elapsedRealtime() - sBackgroundAt;
            sBackgroundAt = -1L;
            if (away >= 0 && away >= lockDelaySeconds() * 1000L) {
                sUnlocked = false;
                showLockScreen();
            }
        }
        if (!sUnlocked) {
            if (!isLocked()) {
                showLockScreen();
            }
            // Coming straight back from our own prompt (cancelled with Back on older Android, where
            // the PIN screen is a separate screen): wait for a tap on Unlock instead of asking again.
            boolean justAnswered = SystemClock.elapsedRealtime() - promptEndedAt < 2000L;
            if (!justAnswered) {
                main.postDelayed(this::promptUnlockIfLocked, 400L);
            }
        }
    }

    /** Fingerprint / face / screen-lock prompt. The answer always arrives on the main thread. */
    private void authenticate(String title, String subtitle, AuthDone done) {
        int availability = lockAvailability();
        if (availability != BiometricManager.BIOMETRIC_SUCCESS) {
            done.done(false, unavailableMessage(availability));
            return;
        }
        if (promptActive && SystemClock.elapsedRealtime() - promptStartedAt > 120000L) {
            // A prompt that never answered (the system can drop one): do not block the app for ever.
            promptActive = false;
            authDone = null;
        }
        if (promptActive || biometricPrompt == null) {
            done.done(false, "Finish the open prompt first.");
            return;
        }
        BiometricPrompt.PromptInfo.Builder builder = new BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setAllowedAuthenticators(AUTHENTICATORS)
            .setConfirmationRequired(false);
        if (subtitle != null && !subtitle.isEmpty()) {
            builder.setSubtitle(subtitle);
        }
        authDone = done;
        promptActive = true;
        promptStartedAt = SystemClock.elapsedRealtime();
        try {
            biometricPrompt.authenticate(builder.build());
        } catch (Throwable t) {
            promptActive = false;
            authDone = null;
            done.done(false, "Could not ask for your screen lock.");
        }
    }

    private void finishAuth(boolean ok, int errorCode, String detail) {
        promptActive = false;
        promptEndedAt = SystemClock.elapsedRealtime();
        if (!ok && sUnlocked && sBackgroundAt < 0) {
            AppCompatActivity activity = getActivity();
            if (activity != null && !activity.getLifecycle().getCurrentState().isAtLeast(Lifecycle.State.STARTED)) {
                // The prompt ended because the app was left: the time away counts from now.
                sBackgroundAt = SystemClock.elapsedRealtime();
            }
        }
        AuthDone done = authDone;
        authDone = null;
        if (done == null) {
            return;
        }
        if (ok) {
            done.done(true, null);
            return;
        }
        String message;
        switch (errorCode) {
            case BiometricPrompt.ERROR_USER_CANCELED:
            case BiometricPrompt.ERROR_NEGATIVE_BUTTON:
            case BiometricPrompt.ERROR_CANCELED:
            case BiometricPrompt.ERROR_TIMEOUT:
                message = "Not confirmed.";
                break;
            case BiometricPrompt.ERROR_LOCKOUT:
            case BiometricPrompt.ERROR_LOCKOUT_PERMANENT:
                message = "Too many attempts. Wait a moment, then use your PIN, pattern or password.";
                break;
            case BiometricPrompt.ERROR_NO_DEVICE_CREDENTIAL:
            case BiometricPrompt.ERROR_NO_BIOMETRICS:
                message = "This phone has no screen lock set up.";
                break;
            default:
                message = detail == null || detail.trim().isEmpty() ? "Not confirmed." : detail.trim();
        }
        done.done(false, message);
    }

    private static String unavailableMessage(int availability) {
        switch (availability) {
            case BiometricManager.BIOMETRIC_SUCCESS:
                return "";
            case BiometricManager.BIOMETRIC_ERROR_NONE_ENROLLED:
                return "Set up a screen lock (PIN, pattern or password) in your phone settings to use App lock.";
            case BiometricManager.BIOMETRIC_ERROR_SECURITY_UPDATE_REQUIRED:
                return "Your phone needs a security update before App lock can work.";
            default:
                return "App lock is not available on this phone.";
        }
    }

    /** How the phone confirms the person, in words ("your fingerprint or screen lock"). */
    private String lockMethodText() {
        boolean biometric;
        try {
            biometric = BiometricManager.from(getContext()).canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
                == BiometricManager.BIOMETRIC_SUCCESS;
        } catch (Throwable t) {
            biometric = false;
        }
        if (!biometric) {
            return "your screen lock";
        }
        PackageManager packages = getContext().getPackageManager();
        boolean finger = packages.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT);
        boolean face = Build.VERSION.SDK_INT >= 29 && packages.hasSystemFeature(PackageManager.FEATURE_FACE);
        if (finger && !face) {
            return "your fingerprint or screen lock";
        }
        if (face && !finger) {
            return "your face or screen lock";
        }
        return "your fingerprint, face or screen lock";
    }

    private void promptUnlockIfLocked() {
        AppCompatActivity activity = getActivity();
        if (promptActive && SystemClock.elapsedRealtime() - promptStartedAt > 120000L) {
            promptActive = false;
            authDone = null;
        }
        if (sUnlocked) {
            // Already confirmed (for example by a settings change): never leave the cover up.
            if (isLocked()) {
                unlock();
            }
            return;
        }
        if (
            promptActive ||
            !isLocked() ||
            activity == null ||
            activity.isFinishing() ||
            !activity.getLifecycle().getCurrentState().isAtLeast(Lifecycle.State.STARTED)
        ) {
            return;
        }
        setLockMessage("");
        authenticate("Unlock " + appName, null, (ok, message) -> {
            if (ok) {
                unlock();
            } else {
                setLockMessage(message);
            }
        });
    }

    private void showLockScreen() {
        AppCompatActivity activity = getActivity();
        if (activity == null) {
            return;
        }
        if (!isLocked()) {
            pageTop = topColor;
            pageBottom = bottomColor;
        }
        if (lockView == null) {
            ViewGroup content = activity.findViewById(android.R.id.content);
            if (content == null) {
                return;
            }
            lockView = buildLockView(activity);
            content.addView(lockView, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        }
        if (lockHint != null) {
            lockHint.setText("Use " + lockMethodText() + " to open the app.");
        }
        setLockMessage("");
        lockView.setVisibility(View.VISIBLE);
        lockView.bringToFront();
        // The page behind the lock screen is not drawn and not reachable by screen readers.
        // (Hidden, not removed from accessibility: the web view's screen-reader support then
        // stays intact after unlocking.)
        WebView webView = getBridge().getWebView();
        if (webView != null) {
            webView.setVisibility(View.INVISIBLE);
        }
        if (openDialog != null && openDialog.isShowing()) {
            openDialog.dismiss();
        }
        applyTheme(shellColor, shellColor);
    }

    private void unlock() {
        sUnlocked = true;
        sBackgroundAt = -1L;
        if (lockView != null) {
            lockView.setVisibility(View.GONE);
        }
        WebView webView = getBridge().getWebView();
        if (webView != null) {
            webView.setVisibility(View.VISIBLE);
            // Keyboard and screen-reader focus go back to the page.
            webView.requestFocus();
            if (isLocalUrl(webView.getUrl())) {
                applyTheme(shellColor, shellColor);
            } else {
                applyTheme(pageTop, pageBottom);
                webView.evaluateJavascript("window.__bwp && window.__bwp.reportTheme && window.__bwp.reportTheme();", null);
            }
        }
    }

    private void setLockMessage(String message) {
        if (lockStatus == null) {
            return;
        }
        boolean empty = message == null || message.trim().isEmpty();
        lockStatus.setText(empty ? "" : message.trim());
        lockStatus.setVisibility(empty ? View.GONE : View.VISIBLE);
    }

    /** Lock screen in the look of the launch screen: logo, app name, Unlock, and a way out. */
    private FrameLayout buildLockView(AppCompatActivity activity) {
        final float dp = activity.getResources().getDisplayMetrics().density;
        FrameLayout root = new FrameLayout(activity);
        root.setBackgroundColor(shellColor);
        // Takes every touch, so nothing behind it can be reached (the page itself is hidden while locked).
        root.setClickable(true);

        LinearLayout column = new LinearLayout(activity);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setGravity(Gravity.CENTER_HORIZONTAL);
        int pad = Math.round(28 * dp);
        column.setPadding(pad, pad, pad, pad);

        ImageView logo = new ImageView(activity);
        Bitmap bitmap = readAssetBitmap("public/logo.png");
        if (bitmap != null) {
            logo.setImageBitmap(bitmap);
        }
        logo.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        column.addView(logo, new LinearLayout.LayoutParams(Math.round(112 * dp), Math.round(112 * dp)));

        TextView name = new TextView(activity);
        name.setText(appName);
        name.setTextColor(brandColor);
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, 26);
        name.setTypeface(Typeface.DEFAULT_BOLD);
        name.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams nameParams = wrap();
        nameParams.topMargin = Math.round(14 * dp);
        column.addView(name, nameParams);

        lockHint = new TextView(activity);
        lockHint.setTextColor(INK_SOFT);
        lockHint.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        lockHint.setGravity(Gravity.CENTER);
        lockHint.setLineSpacing(0f, 1.15f);
        LinearLayout.LayoutParams hintParams = wrap();
        hintParams.topMargin = Math.round(8 * dp);
        column.addView(lockHint, hintParams);

        Button unlockButton = new Button(activity);
        unlockButton.setText("Unlock");
        unlockButton.setAllCaps(false);
        unlockButton.setTextColor(Color.WHITE);
        unlockButton.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        unlockButton.setTypeface(Typeface.DEFAULT_BOLD);
        unlockButton.setMinWidth(Math.round(180 * dp));
        unlockButton.setMinHeight(Math.round(48 * dp));
        unlockButton.setPadding(Math.round(28 * dp), 0, Math.round(28 * dp), 0);
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(brandColor);
        shape.setCornerRadius(12 * dp);
        unlockButton.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), shape, null));
        unlockButton.setStateListAnimator(null);
        unlockButton.setOnClickListener(v -> promptUnlockIfLocked());
        LinearLayout.LayoutParams unlockParams = wrap();
        unlockParams.topMargin = Math.round(32 * dp);
        column.addView(unlockButton, unlockParams);

        lockStatus = new TextView(activity);
        lockStatus.setTextColor(INK);
        lockStatus.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        lockStatus.setGravity(Gravity.CENTER);
        lockStatus.setVisibility(View.GONE);
        lockStatus.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        LinearLayout.LayoutParams statusParams = wrap();
        statusParams.topMargin = Math.round(14 * dp);
        column.addView(lockStatus, statusParams);

        TextView signOut = new TextView(activity);
        signOut.setText("Sign out instead");
        signOut.setTextColor(INK_SOFT);
        signOut.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        signOut.setPaintFlags(signOut.getPaintFlags() | Paint.UNDERLINE_TEXT_FLAG);
        signOut.setGravity(Gravity.CENTER);
        signOut.setMinHeight(Math.round(48 * dp));
        signOut.setPadding(Math.round(16 * dp), 0, Math.round(16 * dp), 0);
        signOut.setClickable(true);
        signOut.setFocusable(true);
        signOut.setOnClickListener(v -> confirmSignOut());
        LinearLayout.LayoutParams signOutParams = wrap();
        signOutParams.topMargin = Math.round(10 * dp);
        column.addView(signOut, signOutParams);

        root.addView(column, new FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
            Gravity.CENTER
        ));
        return root;
    }

    private static LinearLayout.LayoutParams wrap() {
        return new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
    }

    private Bitmap readAssetBitmap(String path) {
        try (InputStream in = getContext().getAssets().open(path)) {
            return BitmapFactory.decodeStream(in);
        } catch (Exception e) {
            return null;
        }
    }

    private void confirmSignOut() {
        AppCompatActivity activity = getActivity();
        if (activity == null || activity.isFinishing()) {
            return;
        }
        new AlertDialog.Builder(activity)
            .setTitle("Sign out?")
            .setMessage("You will need your username and password to sign in again.")
            .setPositiveButton("Sign out", (dialog, which) -> signOutAndUnlock())
            .setNegativeButton("Cancel", null)
            .show();
    }

    /**
     * The way out for someone who cannot unlock (for example after removing the phone's screen
     * lock): the login session is deleted from this phone, then the sign-in page opens.
     */
    private void signOutAndUnlock() {
        final boolean lockUsable = lockAvailability() == BiometricManager.BIOMETRIC_SUCCESS;
        setLockMessage("Signing out...");
        final CookieManager cookies = CookieManager.getInstance();
        cookies.removeAllCookies(removed -> main.post(() -> {
            try {
                cookies.flush();
                WebStorage.getInstance().deleteAllData();
            } catch (Throwable ignored) {
                // nothing else to delete
            }
            if (!lockUsable) {
                prefs.edit().putBoolean(KEY_LOCK, false).apply();
                toast("App lock is off: this phone has no screen lock.");
            }
            unlock();
            getBridge().getWebView().loadUrl(homeUrl);
        }));
    }

    // ------------------------------------------------------------------ privacy screen

    private boolean privacyEnabled() {
        // On by default where it has no side effects (Android 13+). Before that it also blocks screenshots.
        return prefs != null && prefs.getBoolean(KEY_PRIVACY, Build.VERSION.SDK_INT >= 33);
    }

    /** Privacy screen and the per-screen screenshot protection (secureScreenPaths), applied together. */
    private void applyWindowSecurity() {
        AppCompatActivity activity = getActivity();
        if (activity == null) {
            return;
        }
        boolean privacy = privacyEnabled();
        if (Build.VERSION.SDK_INT >= 33) {
            activity.setRecentsScreenshotEnabled(!privacy);
        }
        boolean secure = pathSecure || (privacy && Build.VERSION.SDK_INT < 33);
        Window window = activity.getWindow();
        if (secure) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
        }
    }

    // ------------------------------------------------------------------ home-screen shortcuts

    /** Long-press shortcuts on the app icon (src/app-config.json -> quickActions). */
    private void installShortcuts(final AppCompatActivity activity) {
        JSONObject config = getConfig().getConfigJSON();
        final JSONArray actions = config == null ? null : config.optJSONArray("quickActions");
        final Context context = activity.getApplicationContext();
        final String activityClass = activity.getClass().getName();
        worker.execute(() -> {
            try {
                int max = ShortcutManagerCompat.getMaxShortcutCountPerActivity(context);
                max = max <= 0 ? 4 : Math.min(4, max);
                List<ShortcutInfoCompat> shortcuts = new ArrayList<>();
                for (int i = 0; actions != null && i < actions.length() && shortcuts.size() < max; i++) {
                    JSONObject action = actions.optJSONObject(i);
                    if (action == null) {
                        continue;
                    }
                    String id = action.optString("id", "action-" + i);
                    String title = action.optString("title", "").trim();
                    String url = action.optString("url", "");
                    if (title.isEmpty()) {
                        continue;
                    }
                    Intent intent;
                    if ("settings".equals(id)) {
                        intent = new Intent(ACTION_APP_SETTINGS);
                    } else if (isAllowedUrl(url)) {
                        intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                    } else {
                        continue;
                    }
                    intent.setClassName(context.getPackageName(), activityClass);
                    shortcuts.add(
                        new ShortcutInfoCompat.Builder(context, id)
                            .setShortLabel(title)
                            .setLongLabel(title)
                            .setIcon(IconCompat.createWithResource(context, shortcutIcon(action.optString("icon", ""))))
                            .setIntent(intent)
                            .build()
                    );
                }
                ShortcutManagerCompat.setDynamicShortcuts(context, shortcuts);
            } catch (Throwable t) {
                Log.i(TAG, "Home-screen shortcuts not set: " + t.getMessage());
            }
        });
    }

    private static int shortcutIcon(String name) {
        switch (name == null ? "" : name) {
            case "plus":
                return R.drawable.bwp_shortcut_plus;
            case "bell":
                return R.drawable.bwp_shortcut_bell;
            case "search":
                return R.drawable.bwp_shortcut_search;
            case "settings":
                return R.drawable.bwp_shortcut_settings;
            case "home":
                return R.drawable.bwp_shortcut_home;
            default:
                return R.drawable.bwp_shortcut_link;
        }
    }

    // ------------------------------------------------------------------ settings screen

    private String settingsPageUrl() {
        String local = getBridge().getLocalUrl();
        return (local == null ? "https://localhost" : local) + "/" + SETTINGS_PAGE;
    }

    private boolean isSettingsPage(String url) {
        return url != null && url.startsWith(settingsPageUrl());
    }

    private void openSettingsPage() {
        final WebView webView = getBridge().getWebView();
        if (webView == null || isSettingsPage(webView.getUrl())) {
            return;
        }
        // Posted, so on a cold start it replaces the launch screen like a deep link does.
        webView.post(() -> webView.loadUrl(settingsPageUrl()));
    }

    /** Back to the portal page that was open before the settings screen. */
    private void leaveSettingsPage() {
        WebView webView = getBridge().getWebView();
        if (webView == null) {
            return;
        }
        try {
            WebBackForwardList history = webView.copyBackForwardList();
            int current = history.getCurrentIndex();
            if (current > 0 && isAllowedUrl(history.getItemAtIndex(current - 1).getUrl())) {
                webView.goBack();
                return;
            }
        } catch (Exception ignored) {
            // load the page instead
        }
        webView.loadUrl(lastUrl != null ? lastUrl : homeUrl);
    }

    private JSObject appInfo() {
        JSObject info = new JSObject();
        info.put("appName", appName);
        info.put("platform", "android");
        info.put("homeUrl", homeUrl);
        String version = "";
        String build = "";
        try {
            PackageInfo pkg = getContext().getPackageManager().getPackageInfo(getContext().getPackageName(), 0);
            version = pkg.versionName == null ? "" : pkg.versionName;
            build = String.valueOf(PackageInfoCompat.getLongVersionCode(pkg));
        } catch (Exception ignored) {
            // shown without a version
        }
        info.put("version", version);
        info.put("build", build);

        int availability = lockAvailability();
        JSObject lock = new JSObject();
        lock.put("enabled", lockEnabled());
        lock.put("delay", lockDelaySeconds());
        lock.put("available", availability == BiometricManager.BIOMETRIC_SUCCESS);
        lock.put("method", lockMethodText());
        lock.put("unavailableReason", unavailableMessage(availability));
        info.put("lock", lock);

        JSObject privacy = new JSObject();
        privacy.put("enabled", privacyEnabled());
        privacy.put(
            "text",
            Build.VERSION.SDK_INT >= 33
                ? "Hide the app's content in the recent apps screen."
                : "Hide the app's content in the recent apps screen. On this phone it also blocks screenshots."
        );
        info.put("privacy", privacy);
        info.put("latestVersionUrl", latestVersionUrl);
        info.put("shareText", shareText);
        return info;
    }

    private void toast(final String message) {
        main.post(() -> Toast.makeText(getContext(), message, Toast.LENGTH_SHORT).show());
    }
}
