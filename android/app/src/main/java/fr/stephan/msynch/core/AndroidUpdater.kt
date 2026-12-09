package fr.stephan.msynch.core

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale

data class UpdateUiState(
    val currentVersion: String = "1.0.0",
    val autoUpdate: Boolean = true,
    val isChecking: Boolean = false,
    val isDownloading: Boolean = false,
    val downloadProgress: Float = 0f,
    val availableVersion: String? = null,
    val apkDownloadUrl: String? = null,
    val statusMessage: String = ""
)

class AndroidUpdater(private val context: Context) {
    private val prefs = context.getSharedPreferences("msynch_updater", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val repo = "starbudweiser/mSYNCH"
    private val checkIntervalMs = 24L * 3600L * 1000L

    private val currentVersion: String = try {
        @Suppress("DEPRECATION")
        context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "1.0.0"
    } catch (_: Exception) {
        "1.0.0"
    }

    private val _state = MutableStateFlow(
        UpdateUiState(
            currentVersion = currentVersion,
            autoUpdate = prefs.getBoolean("auto_update", true),
            statusMessage = msgUpToDate(currentVersion)
        )
    )
    val state: StateFlow<UpdateUiState> = _state

    fun setAutoUpdate(enabled: Boolean) {
        prefs.edit().putBoolean("auto_update", enabled).apply()
        _state.value = _state.value.copy(autoUpdate = enabled)
    }

    fun checkDailyIfNeeded() {
        if (!_state.value.autoUpdate) return
        val last = prefs.getLong("last_check_ms", 0L)
        if (System.currentTimeMillis() - last >= checkIntervalMs) {
            checkNow()
        }
    }

    fun checkNow() {
        if (_state.value.isChecking || _state.value.isDownloading) return
        _state.value = _state.value.copy(isChecking = true, statusMessage = msgChecking())

        scope.launch {
            try {
                val conn = (URL("https://api.github.com/repos/$repo/releases/latest").openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    setRequestProperty("Accept", "application/vnd.github+json")
                    setRequestProperty("User-Agent", "mSYNCH-Android/$currentVersion")
                    connectTimeout = 12_000
                    readTimeout = 15_000
                }
                val code = conn.responseCode
                if (code != 200) {
                    conn.disconnect()
                    _state.value = _state.value.copy(
                        isChecking = false,
                        availableVersion = null,
                        apkDownloadUrl = null,
                        statusMessage = msgUpToDate(currentVersion)
                    )
                    return@launch
                }
                val body = conn.inputStream.bufferedReader().use { it.readText() }
                conn.disconnect()
                prefs.edit().putLong("last_check_ms", System.currentTimeMillis()).apply()

                val json = JSONObject(body)
                val tag = json.optString("tag_name", "").trimStart('v', 'V', ' ')
                val assets = json.optJSONArray("assets")
                var apkUrl: String? = null
                if (assets != null) {
                    for (i in 0 until assets.length()) {
                        val item = assets.optJSONObject(i) ?: continue
                        val name = item.optString("name", "")
                        if (name.endsWith(".apk", ignoreCase = true)) {
                            apkUrl = item.optString("browser_download_url", "").ifBlank { null }
                            break
                        }
                    }
                }

                if (tag.isNotBlank() && apkUrl != null && isNewer(tag, currentVersion)) {
                    _state.value = _state.value.copy(
                        isChecking = false,
                        availableVersion = tag,
                        apkDownloadUrl = apkUrl,
                        statusMessage = msgAvailable(tag)
                    )
                } else {
                    _state.value = _state.value.copy(
                        isChecking = false,
                        availableVersion = null,
                        apkDownloadUrl = null,
                        statusMessage = msgUpToDate(currentVersion)
                    )
                }
            } catch (_: Exception) {
                _state.value = _state.value.copy(
                    isChecking = false,
                    statusMessage = msgError()
                )
            }
        }
    }

    fun downloadAndInstall() {
        val urlStr = _state.value.apkDownloadUrl ?: return
        if (_state.value.isDownloading) return

        // Android 8+ : vérifier la permission d'installation de paquets inconnus
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !context.packageManager.canRequestPackageInstalls()) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            _state.value = _state.value.copy(statusMessage = msgInstallPermNeeded())
            return
        }

        _state.value = _state.value.copy(
            isDownloading = true,
            downloadProgress = 0f,
            statusMessage = msgDownloading(0)
        )

        scope.launch {
            try {
                val updatesDir = File(context.cacheDir, "updates").apply { mkdirs() }
                val outFile = File(updatesDir, "mSYNCH-update.apk")
                if (outFile.exists()) outFile.delete()

                val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = true
                    connectTimeout = 15_000
                    readTimeout = 60_000
                }
                if (conn.responseCode !in 200..299) {
                    conn.disconnect()
                    throw IllegalStateException("HTTP ${conn.responseCode}")
                }
                val total = conn.contentLengthLong
                var downloaded = 0L
                val buf = ByteArray(16_384)
                conn.inputStream.use { input ->
                    FileOutputStream(outFile).use { output ->
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            output.write(buf, 0, n)
                            downloaded += n
                            if (total > 0) {
                                val pct = (downloaded.toFloat() / total.toFloat()).coerceIn(0f, 1f)
                                _state.value = _state.value.copy(
                                    downloadProgress = pct,
                                    statusMessage = msgDownloading((pct * 100).toInt())
                                )
                            }
                        }
                    }
                }
                conn.disconnect()

                val apkUri = FileProvider.getUriForFile(
                    context,
                    "${context.packageName}.fileprovider",
                    outFile
                )
                val installIntent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(apkUri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(installIntent)

                _state.value = _state.value.copy(
                    isDownloading = false,
                    downloadProgress = 1f,
                    statusMessage = msgReadyToInstall()
                )
            } catch (_: Exception) {
                _state.value = _state.value.copy(
                    isDownloading = false,
                    downloadProgress = 0f,
                    statusMessage = msgDownloadError()
                )
            }
        }
    }

    private fun isNewer(candidate: String, current: String): Boolean {
        val a = candidate.split(".").mapNotNull { it.toIntOrNull() }
        val b = current.split(".").mapNotNull { it.toIntOrNull() }
        val n = maxOf(a.size, b.size)
        for (i in 0 until n) {
            val va = a.getOrElse(i) { 0 }
            val vb = b.getOrElse(i) { 0 }
            if (va != vb) return va > vb
        }
        return false
    }

    private fun lang(): String = Locale.getDefault().language.lowercase()

    private fun msgChecking() = when (lang()) {
        "fr" -> "Vérification des mises à jour…"
        "es" -> "Comprobando actualizaciones…"
        "it" -> "Controllo aggiornamenti…"
        else -> "Checking for updates…"
    }

    private fun msgUpToDate(v: String) = when (lang()) {
        "fr" -> "mSYNCH est à jour (v$v)."
        "es" -> "mSYNCH está actualizado (v$v)."
        "it" -> "mSYNCH è aggiornato (v$v)."
        else -> "mSYNCH is up to date (v$v)."
    }

    private fun msgAvailable(v: String) = when (lang()) {
        "fr" -> "Version $v disponible."
        "es" -> "Versión $v disponible."
        "it" -> "Versione $v disponibile."
        else -> "Version $v is available."
    }

    private fun msgDownloading(pct: Int) = when (lang()) {
        "fr" -> "Téléchargement… $pct %"
        "es" -> "Descargando… $pct %"
        "it" -> "Download… $pct %"
        else -> "Downloading… $pct%"
    }

    private fun msgReadyToInstall() = when (lang()) {
        "fr" -> "Installation lancée."
        "es" -> "Instalación iniciada."
        "it" -> "Installazione avviata."
        else -> "Installer launched."
    }

    private fun msgInstallPermNeeded() = when (lang()) {
        "fr" -> "Autorisez l'installation d'applis puis relancez."
        "es" -> "Autorice la instalación de apps y reintente."
        "it" -> "Autorizza l'installazione di app e riprova."
        else -> "Allow app installs, then tap update again."
    }

    private fun msgDownloadError() = when (lang()) {
        "fr" -> "Échec du téléchargement de la mise à jour."
        "es" -> "Error al descargar la actualización."
        "it" -> "Impossibile scaricare l'aggiornamento."
        else -> "Failed to download the update."
    }

    private fun msgError() = when (lang()) {
        "fr" -> "Impossible de vérifier les mises à jour."
        "es" -> "No se pudieron comprobar las actualizaciones."
        "it" -> "Impossibile controllare gli aggiornamenti."
        else -> "Unable to check for updates."
    }
}
