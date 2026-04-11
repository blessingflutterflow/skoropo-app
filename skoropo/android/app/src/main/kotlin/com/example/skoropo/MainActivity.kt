package com.example.skoropo

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onStart() {
        super.onStart()
        createJobNotificationChannel()
    }

    private fun createJobNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        // Skip if already created
        if (manager.getNotificationChannel("skoropo_jobs") != null) return

        val channel = NotificationChannel(
            "skoropo_jobs",
            "Job Alerts",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description       = "Incoming job notifications for providers"
            enableVibration(true)
            vibrationPattern  = longArrayOf(0, 400, 200, 400)
            val audioAttrs    = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE), audioAttrs)
        }

        manager.createNotificationChannel(channel)
    }
}
