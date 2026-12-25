package fr.stephan.msynch.core

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.IBinder
import androidx.core.app.NotificationCompat

class SyncService : Service() {
    companion object {
        const val CHANNEL_ID = "msynch_sync_channel"
        var sharedEngine: P2PClientServer? = null
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("mSYNCH")
            .setContentText(when (java.util.Locale.getDefault().language) { "fr" -> "Synchronisation P2P LAN active"; "es" -> "Sincronización P2P LAN activa"; "it" -> "Sincronizzazione P2P LAN attiva"; else -> "LAN P2P sync running" })
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setOngoing(true)
            .build()
        startForeground(1001, notification)

        if (sharedEngine == null) {
            val id = DeviceIdentity(applicationContext)
            sharedEngine = P2PClientServer(applicationContext, id).also { it.start() }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createNotificationChannel() {
        val mgr = getSystemService(NotificationManager::class.java)
        val ch = NotificationChannel(CHANNEL_ID, "mSYNCH", NotificationManager.IMPORTANCE_LOW)
        mgr.createNotificationChannel(ch)
    }
}
