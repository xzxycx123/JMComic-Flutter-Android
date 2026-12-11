package com.jmcomic.jm_comic

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.webkit.WebChromeClient
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast

/** Displays the mirror's real content settings and keeps site verification in the WebView. */
class PixivViewerActivity : Activity() {
    companion object {
        const val DARK_EXTRA = "dark"
        const val REQUEST = 0x5056
        const val LEVEL_EXTRA = "viewerLevel"
        private const val PATH = "/setting/contents_display"
        private const val SETTINGS_URL = "https://pxve.cc$PATH"
        private val hosts = setOf("pxve.cc", "pixiv.pictures")
    }

    private lateinit var browser: WebView
    private var rendererGone = false
    private var closing = false

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dark = intent.getBooleanExtra(DARK_EXTRA, false)
        val surface = if (dark) Color.rgb(20, 20, 19) else Color.WHITE
        val ink = if (dark) Color.WHITE else Color.rgb(20, 20, 19)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(surface)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false)
            root.setOnApplyWindowInsetsListener { view, insets ->
                val bars = insets.getInsets(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
                )
                view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
                insets
            }
        } else {
            window.statusBarColor = surface
            window.navigationBarColor = surface
            window.decorView.systemUiVisibility = if (dark) 0 else
                View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
            root.fitsSystemWindows = true
        }

        root.addView(LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            val accent = if (dark) Color.rgb(101, 191, 255) else Color.rgb(0, 109, 182)
            val inset = (16 * resources.displayMetrics.density).toInt()
            addView(TextView(this@PixivViewerActivity).apply {
                text = "Pixiv Viewer"
                textSize = 18f
                setTextColor(ink)
                setPadding(inset, 0, 0, 0)
            }, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(Button(this@PixivViewerActivity, null, android.R.attr.borderlessButtonStyle).apply {
                text = "分级设置"
                setTextColor(accent)
                setOnClickListener {
                    val host = browser.url?.let(Uri::parse)?.takeIf(::isViewerUrl)?.host ?: "pxve.cc"
                    browser.loadUrl("https://$host$PATH")
                }
            })
            addView(Button(this@PixivViewerActivity, null, android.R.attr.borderlessButtonStyle).apply {
                text = "完成"
                setTextColor(accent)
                setOnClickListener { closeViewer() }
            })
        }, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT,
        ))

        val progress = ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
            max = 100
        }
        root.addView(progress, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            (3 * resources.displayMetrics.density).toInt(),
        ))

        val errorPanel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(surface)
            visibility = View.GONE
            addView(TextView(this@PixivViewerActivity).apply {
                text = "暂时无法连接 Pixiv Viewer"
                setTextColor(ink)
            })
            addView(Button(this@PixivViewerActivity).apply {
                text = "重试"
                setOnClickListener {
                    val current = browser.url?.let(Uri::parse)?.takeIf(::isViewerUrl)
                    browser.loadUrl(current?.toString() ?: SETTINGS_URL)
                }
            })
            addView(Button(this@PixivViewerActivity).apply {
                text = "切换 Viewer 线路"
                setOnClickListener {
                    val host = if (browser.url?.let(Uri::parse)?.host == "pxve.cc")
                        "pixiv.pictures" else "pxve.cc"
                    browser.loadUrl("https://$host$PATH")
                }
            })
        }
        browser = runCatching { WebView(this) }.getOrElse {
            Toast.makeText(this, "请更新或启用系统 WebView 后重试", Toast.LENGTH_LONG).show()
            finish()
            return
        }
        browser.apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            webChromeClient = object : WebChromeClient() {
                override fun onProgressChanged(view: WebView, newProgress: Int) {
                    progress.progress = newProgress
                    progress.visibility = if (newProgress == 100) View.INVISIBLE else View.VISIBLE
                }
            }
            webViewClient = object : WebViewClient() {
                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    rendererGone = true
                    (view.parent as? FrameLayout)?.removeView(view)
                    view.destroy()
                    Toast.makeText(this@PixivViewerActivity, "网页已停止，请重新打开", Toast.LENGTH_SHORT).show()
                    finish()
                    return true
                }

                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                    request.isForMainFrame && !isViewerUrl(request.url)

                override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                    errorPanel.visibility = View.GONE
                    progress.visibility = View.VISIBLE
                }

                override fun onReceivedError(
                    view: WebView, request: WebResourceRequest, error: WebResourceError,
                ) {
                    if (request.isForMainFrame) {
                        progress.visibility = View.INVISIBLE
                        errorPanel.visibility = View.VISIBLE
                    }
                }
            }
        }
        root.addView(FrameLayout(this).apply {
            addView(browser)
            addView(errorPanel, FrameLayout.LayoutParams(-1, -1))
        }, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            root.post {
                val lightBars = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or
                    WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
                root.windowInsetsController?.setSystemBarsAppearance(
                    if (dark) 0 else lightBars, lightBars,
                )
            }
        }
        if (savedInstanceState == null || browser.restoreState(savedInstanceState) == null) {
            browser.loadUrl(SETTINGS_URL)
        }
    }

    private fun isViewerUrl(uri: Uri): Boolean =
        uri.scheme == "https" && uri.host in hosts && uri.userInfo == null &&
            (uri.port == -1 || uri.port == 443)

    // Read only the two preferences saved by Viewer. All verification stays on the site.
    private fun closeViewer() {
        if (closing || rendererGone || !::browser.isInitialized) return
        val uri = browser.url?.let(Uri::parse)
        if (uri == null || !isViewerUrl(uri) || uri.path != PATH) {
            finish()
            return
        }
        closing = true
        browser.postDelayed({ if (!isFinishing && !isDestroyed) finish() }, 1200)
        browser.evaluateJavascript("""
            (() => {
              if (!['https://pxve.cc', 'https://pixiv.pictures'].includes(location.origin)
                  || location.pathname !== '$PATH') return null;
              try {
                // The quiz can occupy the same URL. Do not read stale preferences
                // until the actual display settings have been rendered.
                const controls = document.querySelectorAll('.setting-cell-group .van-switch');
                if (controls.length < 2 || !controls[0].getClientRects().length ||
                    !controls[1].getClientRects().length) return null;
                const entry = JSON.parse(localStorage.getItem('PXV_CNT_SHOW'));
                if (!entry || (entry.expires !== -1 && entry.expires <= Date.now()/1000)) return null;
                const flags = entry.data;
                if (typeof flags.r18 !== 'boolean' || typeof flags.r18g !== 'boolean') return null;
                if (controls[0].classList.contains('van-switch--on') !== flags.r18 ||
                    controls[1].classList.contains('van-switch--on') !== flags.r18g) return null;
                return flags.r18 ? (flags.r18g ? 2 : 1) : 0;
              } catch (_) { return null; }
            })()
        """.trimIndent()) { raw ->
            if (isFinishing || isDestroyed) return@evaluateJavascript
            val level = raw?.toIntOrNull()
            if (level != null && level in 0..2) {
                setResult(RESULT_OK, Intent().putExtra(LEVEL_EXTRA, level))
            }
            finish()
        }
    }

    @Deprecated("Android back dispatch is opted out for this activity.")
    override fun onBackPressed() {
        if (rendererGone || !::browser.isInitialized) return
        if (browser.url?.let(Uri::parse)?.path != PATH && browser.canGoBack()) {
            browser.goBack()
        } else {
            closeViewer()
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        if (::browser.isInitialized && !rendererGone) browser.saveState(outState)
        super.onSaveInstanceState(outState)
    }

    override fun onDestroy() {
        if (::browser.isInitialized && !rendererGone) {
            (browser.parent as? FrameLayout)?.removeView(browser)
            browser.destroy()
        }
        super.onDestroy()
    }
}
