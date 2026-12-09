package com.hentaipark.hentai_park

import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.webkit.WebViewCompat

internal val verifyOrigins = mapOf(
    "mikudoujin" to "https://miku-doujin.com",
    "doujinlc" to "https://doujin-lc.net",
    "nekohentai" to "https://neko-hentai.net",
    "darkmanga" to "https://www.dark-manga.com",
    "gomangax" to "https://www.go-mangax.com",
    "upmanga" to "https://www.up-manga.com",
    "mangadna" to "https://mangadna.com",
    "alphahen" to "https://www.alpha-hen.com",
    "missav" to "https://missav.ai",
    "hentaiasmr" to "https://hentaiasmr.moe",
    "nhentai" to "https://nhentai.net",
)

/** 打开站点原页面，让用户手动通过 Cloudflare 验证；验证结果与后台浏览器请求共用同一个 Profile。 */
@Composable
internal fun VerifyButton(source: String, retry: () -> Unit) {
    val origin = verifyOrigins[source] ?: return
    var open by remember { mutableStateOf(false) }
    TextButton(onClick = { open = true }) { Text("ยืนยันในเบราว์เซอร์ (Verify in browser)") }
    if (open) {
        val profile = remember { AndroidSources.verifyProfile(source) }
        var view by remember { mutableStateOf<WebView?>(null) }
        DisposableEffect(Unit) { onDispose { view?.destroy() } }
        val finish = { open = false; AndroidSources.resetPage(source); retry() }
        Dialog(onDismissRequest = finish, properties = DialogProperties(usePlatformDefaultWidth = false)) {
            Surface(Modifier.fillMaxSize()) {
                Column(Modifier.systemBarsPadding()) {
                    TextButton(onClick = finish) { Text("เสร็จแล้ว — กลับไปลองใหม่ (Done)") }
                    AndroidView(
                        factory = { context ->
                            WebView(context).apply {
                                if (profile != null) try { WebViewCompat.setProfile(this, profile) } catch (_: Exception) {}
                                settings.javaScriptEnabled = true
                                settings.domStorageEnabled = true
                                webViewClient = WebViewClient()
                                view = this
                                loadUrl(origin)
                            }
                        },
                        modifier = Modifier.fillMaxWidth().weight(1f),
                    )
                }
            }
        }
    }
}
