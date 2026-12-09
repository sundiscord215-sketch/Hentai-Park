@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.hentaipark.hentai_park

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

private suspend fun diagnosticReport(context: Context, redacted: Boolean): String {
    val recent = RuntimeJournal.recent()
    val native = suspendCancellableCoroutine<List<Map<String, Any?>>> { continuation ->
        NativeCrashLog.read(context) { rows, error ->
            if (continuation.isActive) {
                if (error != null) continuation.resumeWithException(error) else continuation.resume(rows.orEmpty())
            }
        }
    }
    return buildString {
        appendLine(if (redacted) "Android" else "Android API ${Build.VERSION.SDK_INT}")
        for (line in recent) appendLine(line)
        for ((h, src) in listOf("miku-doujin.com" to "mikudoujin", "nhentai.net" to "nhentai", "t1.nhentai.net" to "nhentai", "missav.ai" to "missav", "hentaiasmr.moe" to "hentaiasmr", "www.alpha-hen.com" to "alphahen"))
            for (line in networkProbe(h, src)) appendLine(line)
        for (h in listOf("nhentai.net", "t1.nhentai.net", "i.nhentai.net", "e-hentai.org", "ehgt.org", "api.e-hentai.org", "surrit.com", "hentaiasmr.moe"))
            for (line in dotProbe(h)) appendLine(line)
        for (record in native) {
            val fields = record["fields"] as? Map<*, *> ?: continue
            append(record["time"])
            for (key in listOf("event", "reason", "type", "exitStatus", "library")) {
                fields[key]?.let { append(" $key=$it") }
            }
            appendLine()
        }
    }.trimEnd()
}

private suspend fun dotProbe(host: String): List<String> = withContext(Dispatchers.IO) {
    val out = mutableListOf("dot-probe $host")
    var ip: String? = null
    try {
        val raw = javax.net.ssl.SSLSocketFactory.getDefault().createSocket("1.1.1.1", 853) as javax.net.ssl.SSLSocket
        raw.soTimeout = 4000
        raw.startHandshake()
        val q = java.io.ByteArrayOutputStream()
        q.write(byteArrayOf(0x12, 0x34, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0))
        for (label in host.split('.')) { q.write(label.length); q.write(label.toByteArray()) }
        q.write(byteArrayOf(0, 0, 1, 0, 1))
        val msg = q.toByteArray()
        raw.outputStream.write(byteArrayOf((msg.size shr 8).toByte(), msg.size.toByte()) + msg)
        raw.outputStream.flush()
        val inp = java.io.DataInputStream(raw.inputStream)
        val len = inp.readUnsignedShort()
        val buf = ByteArray(len); inp.readFully(buf)
        raw.close()
        var pos = 12
        while (buf[pos].toInt() != 0) pos += (buf[pos].toInt() and 0xff) + 1
        pos += 5
        val an = ((buf[6].toInt() and 0xff) shl 8) or (buf[7].toInt() and 0xff)
        val found = mutableListOf<String>()
        repeat(an) {
            if ((buf[pos].toInt() and 0xC0) == 0xC0) pos += 2 else { while (buf[pos].toInt() != 0) pos += (buf[pos].toInt() and 0xff) + 1; pos += 1 }
            val type = ((buf[pos].toInt() and 0xff) shl 8) or (buf[pos + 1].toInt() and 0xff)
            val rdlen = ((buf[pos + 8].toInt() and 0xff) shl 8) or (buf[pos + 9].toInt() and 0xff)
            if (type == 1 && rdlen == 4) found += (0..3).joinToString(".") { (buf[pos + 10 + it].toInt() and 0xff).toString() }
            pos += 10 + rdlen
        }
        out += "dot ok " + (if (found.isEmpty()) "no A (rcode ${buf[3].toInt() and 15})" else found.joinToString(","))
        ip = found.firstOrNull()
    } catch (e: Exception) { out += "dot fail ${e.javaClass.simpleName} ${e.message?.take(80)}" }
    if (ip != null) {
        try {
            val socket = java.net.Socket()
            socket.connect(java.net.InetSocketAddress(ip, 443), 4000)
            socket.soTimeout = 5000
            val ssl = (javax.net.ssl.SSLSocketFactory.getDefault() as javax.net.ssl.SSLSocketFactory).createSocket(socket, host, 443, true) as javax.net.ssl.SSLSocket
            ssl.startHandshake()
            ssl.outputStream.write("GET / HTTP/1.1\r\nHost: $host\r\nConnection: close\r\nUser-Agent: Mozilla/5.0\r\n\r\n".toByteArray())
            out += "tls+http ok " + ssl.inputStream.bufferedReader().readLine()
            ssl.close()
        } catch (e: Exception) { out += "tls fail ${e.javaClass.simpleName} ${e.message?.take(80)}" }
    }
    out
}

private suspend fun networkProbe(host: String, source: String): List<String> = withContext(Dispatchers.IO) {
    val out = mutableListOf("probe $host")
    try {
        val addresses = java.net.InetAddress.getAllByName(host)
        out += "dns ok " + addresses.joinToString(",") { it.hostAddress.orEmpty() }
        for (address in addresses.take(3)) {
            try {
                val socket = java.net.Socket()
                socket.connect(java.net.InetSocketAddress(address, 443), 4000)
                out += "tcp ok ${address.hostAddress}"
                try {
                    socket.soTimeout = 5000
                    val ssl = (javax.net.ssl.SSLSocketFactory.getDefault() as javax.net.ssl.SSLSocketFactory).createSocket(socket, host, 443, true) as javax.net.ssl.SSLSocket
                    ssl.startHandshake()
                    out += "tls ok ${ssl.session.protocol}"
                    ssl.outputStream.write("GET / HTTP/1.1\r\nHost: $host\r\nConnection: close\r\nUser-Agent: Mozilla/5.0\r\n\r\n".toByteArray())
                    val line = ssl.inputStream.bufferedReader().readLine()
                    out += "http $line"
                    ssl.close()
                } catch (e: Exception) { out += "tls fail ${e.javaClass.simpleName} ${e.message?.take(80)}" }
                socket.close()
                break
            } catch (e: Exception) { out += "tcp fail ${address.hostAddress} ${e.javaClass.simpleName} ${e.message?.take(80)}" }
        }
    } catch (e: Exception) { out += "dns fail ${e.javaClass.simpleName} ${e.message?.take(80)}" }
    try {
        val payload = org.json.JSONObject()
            .put("url", "https://$host/?page=1").put("origin", "https://$host")
            .put("domains", org.json.JSONArray().put(host)).put("method", "GET")
            .put("headers", org.json.JSONObject()).put("timeoutMs", 20000).toString()
        val raw = AndroidSources.browserProbe(source, payload)
        val json = org.json.JSONObject(raw)
        if (json.has("error")) out += "browser error ${json.optString("error")} ${json.optString("detail").take(160)}"
        else {
            val body = String(android.util.Base64.decode(json.optString("bodyBase64"), android.util.Base64.DEFAULT), Charsets.UTF_8)
            out += "browser status ${json.optInt("status")} len ${body.length} " + body.replace(Regex("\\s+"), " ").take(60)
        }
    } catch (e: Exception) { out += "browser fail ${e.javaClass.simpleName} ${e.message?.take(80)}" }
    out
}

@Composable
private fun JournalSwitch(title: String, detail: String?, value: Boolean, enabled: Boolean, change: (Boolean) -> Unit) {
    ListItem(headlineContent = { Text(title) }, supportingContent = detail?.let { { Text(it) } },
        trailingContent = { Switch(value, null, enabled = enabled) },
        modifier = Modifier.toggleable(value, enabled = enabled, role = Role.Switch, onValueChange = change))
}

@Composable
internal fun RuntimeLogPage(prefs: ReaderPreferences, dismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var options by remember { mutableStateOf<RuntimeJournal.Options?>(null) }
    var report by remember { mutableStateOf<String?>(null) }
    var revision by remember { mutableIntStateOf(0) }
    var choice by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun action(block: suspend () -> Unit) {
        if (busy) return
        busy = true
        scope.launch {
            try { block(); error = null }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { error = "操作失败，请重试" }
            finally { busy = false }
        }
    }
    LaunchedEffect(revision, prefs.redactedLogs) {
        report = null
        try {
            options = RuntimeJournal.options()
            report = diagnosticReport(context, prefs.redactedLogs)
            error = null
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { error = "日志读取失败" }
    }
    BackHandler(onBack = dismiss)
    Column(Modifier.fillMaxSize().systemBarsPadding().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        TextButton(onClick = dismiss) { Text(prefs.tr("返回")) }
        Text(prefs.tr("运行日志"), style = MaterialTheme.typography.headlineSmall)
        FlowRow {
            TextButton(onClick = { revision++ }, enabled = !busy) { Text(prefs.tr("刷新")) }
            val displayed = report
            TextButton(onClick = { if (displayed != null) action {
                val uri = withContext(Dispatchers.IO) { ExportFileProvider.shareDiagnostic(context, displayed) }
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newUri(context.contentResolver, "hentaipark_log.txt", uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                context.startActivity(Intent.createChooser(intent, prefs.tr("导出诊断日志")))
            } }, enabled = !busy && displayed != null) { Text(prefs.tr("导出诊断日志")) }
        }
        options?.let { value ->
            val description = when {
                value.active -> "已开启，仅本次运行有效"
                value.scheduled -> "将在下次启动时开启"
                else -> "记录请求耗时、重试、缓存与播放器状态，不记录私人内容"
            }
            JournalSwitch(prefs.tr("debug 日志"), prefs.tr(description), value.active || value.scheduled, !busy) { enabled ->
                if (enabled) choice = true else action { RuntimeJournal.setDebug(false, false); revision++ }
            }
            JournalSwitch(prefs.tr("长效日志"), prefs.tr("追加保存运行日志，达到 100 MiB 后淘汰最早记录；关闭后立即覆盖历史，仅保留本次运行的最近日志。"),
                value.persistent, !busy) { enabled -> action { RuntimeJournal.retain(enabled); revision++ } }
        }
        JournalSwitch(prefs.tr("脱敏模式"), null, prefs.redactedLogs, !busy) { value -> action { prefs.setRedactedLogs(value) } }
        error?.let { Text(prefs.tr(it), color = MaterialTheme.colorScheme.error) }
        report?.let { SelectionContainer { Text(it, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall) } }
    }
    if (choice) ModalBottomSheet(onDismissRequest = { choice = false }) {
        Text(prefs.tr("开启 debug 日志"), modifier = Modifier.padding(16.dp), style = MaterialTheme.typography.titleLarge)
        listOf(false to "仅本次开启", true to "仅下次开启").forEach { (next, label) ->
            TextButton(onClick = { choice = false; action { RuntimeJournal.setDebug(!next, next); revision++ } },
                modifier = Modifier.fillMaxWidth()) { Text(prefs.tr(label)) }
        }
    }
}
