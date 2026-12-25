package com.bwpexperts.botportal

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlertDialog
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Typeface
import android.graphics.drawable.Animatable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.util.Base64
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.MimeTypeMap
import android.webkit.RenderProcessGoneDetail
import android.webkit.URLUtil
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import java.io.File

/** One screen: the portal (or the Control page of the admin), with files, downloads and alerts of the phone. */
class MainActivity : ComponentActivity() {
    private lateinit var root: FrameLayout
    private var web: WebView? = null
    private lateinit var cover: ImageView
    private lateinit var offline: LinearLayout
    private var failed = false
    private var openTab: String? = null
    private var waiting: ValueCallback<Array<Uri>>? = null
    private val host = Uri.parse(BuildConfig.SITE).host
    private val start = BuildConfig.SITE + BuildConfig.START

    private val picker = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        val d = r.data
        val many = d?.clipData
        val one = d?.data
        val list = when {
            r.resultCode != RESULT_OK -> null
            many != null -> Array(many.itemCount) { many.getItemAt(it).uri }
            one != null -> arrayOf(one)
            else -> null
        }
        waiting?.onReceiveValue(list)
        waiting = null
    }
    private val askPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        val light = resources.getBoolean(R.bool.light)
        WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = light
            isAppearanceLightNavigationBars = light
        }
        root = FrameLayout(this)
        root.setBackgroundColor(getColor(R.color.ground))
        cover = ImageView(this)
        cover.setImageResource(R.drawable.bot_live)
        offline = offlinePage()
        root.addView(cover, FrameLayout.LayoutParams(dp(112), dp(112), Gravity.CENTER))
        root.addView(offline, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
        setContentView(root)
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, all ->
            val i = all.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime())
            v.setPadding(i.left, i.top, i.right, i.bottom)
            WindowInsetsCompat.CONSUMED
        }
        openTab = intent.getStringExtra("tab")
        makeWeb()
        load()
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() = back()
        })
        if (BuildConfig.ALERTS) Alerts.start(this)
    }

    /** The bot of the logo blinks until the page is there. */
    private fun load() {
        offline.visibility = View.GONE
        cover.visibility = View.VISIBLE
        (cover.drawable as? Animatable)?.start()
        web?.loadUrl(start)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun makeWeb() {
        val w = WebView(this)
        w.setBackgroundColor(getColor(R.color.ground))
        w.visibility = View.INVISIBLE
        w.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            userAgentString = "$userAgentString BotPortalApp/${BuildConfig.VERSION_NAME}"
        }
        CookieManager.getInstance().setAcceptCookie(true)
        w.addJavascriptInterface(Bridge(), "BotApp") // only pages of our own server are ever opened here
        w.webViewClient = Pages()
        w.webChromeClient = Dialogs()
        w.setDownloadListener { url, agent, disposition, mime, _ -> if (url.startsWith("https://")) download(url, agent, disposition, mime) }
        root.addView(w, 1, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
        web = w
    }

    private inner class Pages : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val u = request.url
            if (u.scheme == "https" && u.host == host) return false
            if (u.scheme in listOf("https", "http", "mailto", "tel", "tg", "whatsapp")) try {
                startActivity(Intent(Intent.ACTION_VIEW, u).addCategory(Intent.CATEGORY_BROWSABLE))
            } catch (e: ActivityNotFoundException) {
                say(getString(R.string.no_app))
            }
            return true
        }

        override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) { failed = false }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (!request.isForMainFrame) return
            failed = true
            view.visibility = View.INVISIBLE
            cover.visibility = View.GONE
            offline.visibility = View.VISIBLE
        }

        override fun onPageFinished(view: WebView, url: String) {
            if (failed) return
            view.evaluateJavascript(HELPER, null)
            offline.visibility = View.GONE
            view.visibility = View.VISIBLE
            cover.visibility = View.GONE
            (cover.drawable as? Animatable)?.stop()
            CookieManager.getInstance().flush()
            if (Uri.parse(url).path != "/portal") return
            goToTab()
            if (BuildConfig.ALERTS && Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
                askPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
        }

        // Android may stop the page when the phone needs memory. Then it is opened again.
        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            root.removeView(view)
            view.destroy()
            makeWeb()
            load()
            return true
        }
    }

    private inner class Dialogs : WebChromeClient() {
        override fun onShowFileChooser(view: WebView, done: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
            waiting?.onReceiveValue(null)
            waiting = done
            val kinds = params.acceptTypes.flatMap { it.split(',') }.map { it.trim() }.filter { it.isNotEmpty() }
            val pick = Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, params.mode == FileChooserParams.MODE_OPEN_MULTIPLE)
            if (kinds.isNotEmpty() && kinds.all { it.contains('/') }) pick.putExtra(Intent.EXTRA_MIME_TYPES, kinds.toTypedArray())
            return try {
                picker.launch(pick)
                true
            } catch (e: ActivityNotFoundException) {
                waiting = null
                say(getString(R.string.no_app))
                false
            }
        }

        override fun onJsAlert(view: WebView, url: String, message: String, result: JsResult) = ask(message, result, false)
        override fun onJsConfirm(view: WebView, url: String, message: String, result: JsResult) = ask(message, result, true)
        override fun onJsBeforeUnload(view: WebView, url: String, message: String, result: JsResult) = ask(message, result, true)
        override fun onJsPrompt(view: WebView, url: String, message: String, defaultValue: String?, result: JsPromptResult): Boolean {
            val field = EditText(this@MainActivity)
            field.setText(defaultValue ?: "")
            val box = FrameLayout(this@MainActivity)
            box.setPadding(dp(20), dp(8), dp(20), 0)
            box.addView(field)
            AlertDialog.Builder(this@MainActivity).setMessage(message).setView(box)
                .setPositiveButton(android.R.string.ok) { _, _ -> result.confirm(field.text.toString()) }
                .setNegativeButton(android.R.string.cancel) { _, _ -> result.cancel() }
                .setOnCancelListener { result.cancel() }.show()
            return true
        }

        private fun ask(message: String, result: JsResult, choice: Boolean): Boolean {
            val d = AlertDialog.Builder(this@MainActivity).setMessage(message)
                .setPositiveButton(android.R.string.ok) { _, _ -> result.confirm() }
                .setOnCancelListener { result.cancel() }
            if (choice) d.setNegativeButton(android.R.string.cancel) { _, _ -> result.cancel() }
            d.show()
            return true
        }
    }

    /** Back closes a window of the page, then goes to Home of the portal, then leaves the app. */
    private fun back() {
        val w = web
        if (w == null || offline.visibility == View.VISIBLE) { moveTaskToBack(true); return }
        w.evaluateJavascript(BACK) { done ->
            if (done == "true") return@evaluateJavascript
            if (w.canGoBack() && Uri.parse(w.url ?: "").path != BuildConfig.START) w.goBack() else moveTaskToBack(true)
        }
    }

    private fun goToTab() {
        val t = openTab ?: return
        openTab = null
        if (t.all { it in 'a'..'z' }) web?.evaluateJavascript("setTimeout(()=>document.querySelector('nav [data-go=\"$t\"]')?.click(),900)", null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openTab = intent.getStringExtra("tab") ?: return
        goToTab()
    }

    override fun onPause() {
        super.onPause()
        CookieManager.getInstance().flush()
    }

    override fun onDestroy() {
        web?.let { root.removeView(it); it.destroy() }
        web = null
        super.onDestroy()
    }

    // Files from the server go through the download service of the phone; files made in the page come through the bridge.
    private fun download(url: String, agent: String?, disposition: String?, mime: String?) {
        if (Uri.parse(url).host != host || !mayWrite()) return
        try {
            val name = URLUtil.guessFileName(url, disposition, mime)
            val job = DownloadManager.Request(Uri.parse(url)).setTitle(name).setMimeType(mime)
                .addRequestHeader("Cookie", CookieManager.getInstance().getCookie(url) ?: "")
                .addRequestHeader("User-Agent", agent ?: "")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
            (getSystemService(DOWNLOAD_SERVICE) as DownloadManager).enqueue(job)
            say(getString(R.string.saved, name))
        } catch (e: Exception) {
            say(getString(R.string.not_saved))
        }
    }

    private fun mayWrite(): Boolean {
        if (Build.VERSION.SDK_INT >= 29 || checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED) return true
        askPermission.launch(Manifest.permission.WRITE_EXTERNAL_STORAGE)
        return false
    }

    private inner class Bridge {
        @JavascriptInterface
        fun save(name: String, data: String) {
            val clean = name.replace(Regex("[^\\p{L}\\p{N}._ -]"), "-").take(80).ifBlank { "file" }
            runOnUiThread {
                if (mayWrite()) try {
                    store(clean, Base64.decode(data, Base64.DEFAULT))
                    say(getString(R.string.saved, clean))
                } catch (e: Exception) {
                    say(getString(R.string.not_saved))
                }
            }
        }
    }

    private fun store(name: String, bytes: ByteArray) {
        if (Build.VERSION.SDK_INT < 29) {
            @Suppress("DEPRECATION")
            File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), name).writeBytes(bytes)
            return
        }
        val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase()) ?: "application/octet-stream"
        val v = ContentValues()
        v.put(MediaStore.Downloads.DISPLAY_NAME, name)
        v.put(MediaStore.Downloads.MIME_TYPE, type)
        val to = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v)!!
        contentResolver.openOutputStream(to)!!.use { it.write(bytes) }
    }

    private fun offlinePage(): LinearLayout {
        val page = LinearLayout(this)
        page.orientation = LinearLayout.VERTICAL
        page.gravity = Gravity.CENTER
        page.setPadding(dp(32), 0, dp(32), dp(40))
        page.visibility = View.GONE
        val picture = ImageView(this)
        picture.setImageResource(R.drawable.bot)
        page.addView(picture, LinearLayout.LayoutParams(dp(84), dp(84)))
        val title = TextView(this)
        title.setText(R.string.offline_title)
        title.textSize = 24f
        title.typeface = Typeface.DEFAULT_BOLD
        title.setTextColor(getColor(R.color.ink))
        title.setPadding(0, dp(24), 0, dp(8))
        page.addView(title, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT))
        val text = TextView(this)
        text.setText(R.string.offline_text)
        text.textSize = 16f
        text.gravity = Gravity.CENTER
        text.setTextColor(getColor(R.color.soft))
        page.addView(text, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT))
        val again = Button(this)
        again.setText(R.string.retry)
        again.isAllCaps = false
        again.textSize = 16f
        again.setTextColor(getColor(R.color.onaccent))
        again.backgroundTintList = getColorStateList(R.color.accent)
        again.setOnClickListener { load() }
        val size = LinearLayout.LayoutParams(dp(180), dp(56))
        size.topMargin = dp(24)
        page.addView(again, size)
        return page
    }

    private fun say(t: String) = Toast.makeText(this, t, Toast.LENGTH_LONG).show()
    private fun dp(n: Int) = (n * resources.displayMetrics.density).toInt()

    companion object {
        // Files that the page makes itself (report, settings) go to the app; the page's own text about alerts is replaced.
        const val HELPER = """(()=>{if(window.__app)return;window.__app=1;
const made=new Map(),make=URL.createObjectURL.bind(URL),press=HTMLAnchorElement.prototype.click;
URL.createObjectURL=b=>{const u=make(b);made.set(u,b);return u};
HTMLAnchorElement.prototype.click=function(){const b=made.get(this.href);if(!b)return press.call(this);const n=this.download||'file',r=new FileReader();r.onload=()=>BotApp.save(n,r.result.split(',')[1]);r.readAsDataURL(b)};
const s=document.getElementById('apS');if(s){const t='Alerts come from this app: payments, bookings and WhatsApp problems, about every 15 minutes. Telegram tells you at once.',f=()=>{if(s.textContent!==t)s.textContent=t};f();new MutationObserver(f).observe(s,{childList:true,characterData:true,subtree:true})}
})()"""
        const val BACK = """(()=>{const d=[...document.querySelectorAll('dialog[open]')].pop();if(d){d.close();return true}
const m=document.getElementById('menu');if(m&&m.getAttribute('aria-expanded')==='true'){m.click();return true}
const h=document.querySelector('nav [data-go=home]'),a=document.getElementById('app');if(h&&a&&!a.hidden&&!h.hasAttribute('aria-current')){h.click();return true}return false})()"""
    }
}
