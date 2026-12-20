package com.fregie.pho

import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import run.Run

import android.content.ContentUris
import android.content.ContentValues
import android.net.Uri
import android.os.Build
import android.provider.MediaStore

import android.content.Intent
import java.io.File
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat


class MainActivity : FlutterActivity() {
  private val CHANNEL = "com.example.img_syncer/RunGrpcServer"

  override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler {
        call,
        result ->
      if (call.method == "RunGrpcServer") {
        val re =  Run.runGrpcServer()
        result.success(re)
      } else if (call.method == "scanFile") {
        scanFile(call.argument("path"), call.argument("volumeName"), call.argument("relativePath"), call.argument("mimeType"))
        result.success(null)
      } else {
        result.notImplemented()
      }
    }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.example.img_syncer/notifications").setMethodCallHandler {
        call, result ->
      when (call.method) {
        "requestAuthorization" -> {
          if (Build.VERSION.SDK_INT >= 33 &&
              checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 1001)
          }
          result.success(true)
        }
        "checkAuthorizationStatus" -> {
          result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
        }
        "sendLocalNotification" -> {
          showNotification(call.argument<String>("title") ?: "wdFotos",
              call.argument<String>("body") ?: "", 0, 0, false)
          result.success(null)
        }
        "showSyncProgress" -> {
          showNotification(call.argument<String>("title") ?: "wdFotos",
              call.argument<String>("body") ?: "",
              call.argument<Int>("progress") ?: 0,
              call.argument<Int>("max") ?: 0, true)
          result.success(null)
        }
        "cancelSyncProgress" -> {
          NotificationManagerCompat.from(this).cancel(SYNC_NOTIFICATION_ID)
          result.success(null)
        }
        "isTv" -> {
          val uiMode = resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK
          result.success(uiMode == Configuration.UI_MODE_TYPE_TELEVISION)
        }
        else -> result.notImplemented()
      }
    }
  }

  private fun showNotification(title: String, body: String, progress: Int, max: Int, ongoing: Boolean) {
    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val channel = NotificationChannel("wdfotos_sync", "wdFotos",
          NotificationManager.IMPORTANCE_LOW)
      manager.createNotificationChannel(channel)
    }
    val builder = NotificationCompat.Builder(this, "wdfotos_sync")
        .setSmallIcon(android.R.drawable.stat_notify_sync)
        .setContentTitle(title)
        .setContentText(body)
        .setOngoing(ongoing)
        .setOnlyAlertOnce(true)
    if (max > 0) {
      builder.setProgress(max, progress, false)
    }
    try {
      NotificationManagerCompat.from(this).notify(
          if (ongoing) SYNC_NOTIFICATION_ID else SYNC_NOTIFICATION_ID + 1,
          builder.build())
    } catch (e: SecurityException) {
      // Sin permiso de notificaciones: la sincronización sigue sin avisos.
    }
  }

  companion object {
    private const val SYNC_NOTIFICATION_ID = 2001
  }

  private fun scanFile(path: String?, volumeName: String?, relativePath: String?, mimeType: String?) {
    // if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        // val values = ContentValues().apply {
        //     put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
        //     put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
        //     put(MediaStore.MediaColumns.IS_PENDING, 1)
        // }

        // val contentUri: Uri = MediaStore.Files.getContentUri(volumeName)
        // val itemUri = contentResolver.insert(contentUri, values)
        
        // values.clear()
        // values.put(MediaStore.MediaColumns.IS_PENDING, 0)
        // contentResolver.update(itemUri!!, values, null, null)
        // } else {
            val mediaScanIntent = Intent(Intent.ACTION_MEDIA_SCANNER_SCAN_FILE)
            val file = File(path)
            val contentUri = Uri.fromFile(file)
            mediaScanIntent.data = contentUri
            sendBroadcast(mediaScanIntent)
        // }
  }
}
