package com.godot.game.updater

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import java.util.concurrent.TimeUnit

/**
 * Opt-in available-update alerts, the required transfer notification, and the unique
 * 24-hour metadata-check work. Channels are created only when actually needed.
 */
internal object Alerts {
	const val AVAILABLE_CHANNEL = "apkupdate_updates"
	const val TRANSFER_CHANNEL = "apkupdate_downloads"
	const val AVAILABLE_TAG = "apkupdate.available"
	const val PROGRESS_TAG = "apkupdate.progress"
	const val CONFIRM_TAG = "apkupdate.confirm"
	const val NOTIFICATION_ID = 1
	private const val PERIODIC_WORK = "apkupdate.periodic-check"

	private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

	fun ensureAvailableChannel(context: Context) {
		if (Build.VERSION.SDK_INT >= 26) {
			manager(context).createNotificationChannel(
				NotificationChannel(AVAILABLE_CHANNEL, "App updates", NotificationManager.IMPORTANCE_LOW))
		}
	}

	fun ensureTransferChannel(context: Context) {
		if (Build.VERSION.SDK_INT >= 26) {
			manager(context).createNotificationChannel(
				NotificationChannel(TRANSFER_CHANNEL, "Update downloads", NotificationManager.IMPORTANCE_LOW))
		}
	}

	/** One non-urgent alert per version, only when every gate currently allows delivery. */
	fun postAvailableAlert(context: Context, release: Release) {
		val prefs = Hub.prefs(context)
		if (!prefs.getBoolean("enabled", true) || !prefs.getBoolean("notifications", false)) return
		if (Build.VERSION.SDK_INT >= 33 &&
			context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
		) return
		val manager = manager(context)
		if (!manager.areNotificationsEnabled()) return
		if (Build.VERSION.SDK_INT >= 26) {
			val channel = manager.getNotificationChannel(AVAILABLE_CHANNEL) ?: return
			if (channel.importance == NotificationManager.IMPORTANCE_NONE) return
		}
		if (prefs.getLong("alertedVersion", -1) == release.versionCode) return
		val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
		val contentIntent = PendingIntent.getActivity(
			context, 0, launch,
			PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
		val builder = if (Build.VERSION.SDK_INT >= 26)
			Notification.Builder(context, AVAILABLE_CHANNEL) else Notification.Builder(context)
		builder.setSmallIcon(android.R.drawable.ic_dialog_info)
			.setContentTitle("OpenHeilig update available")
			.setContentText("Version ${release.versionName} — tap to review.")
			.setContentIntent(contentIntent)
			.setAutoCancel(true)
		manager.notify(AVAILABLE_TAG, NOTIFICATION_ID, builder.build())
		prefs.edit().putLong("alertedVersion", release.versionCode).apply()
	}

	fun cancelAvailableAlert(context: Context) {
		manager(context).cancel(AVAILABLE_TAG, NOTIFICATION_ID)
	}

	/**
	 * Durable handoff for the system's installer confirmation: tapping the
	 * notification launches the exact confirmation intent bound to the live
	 * session. Survives process death; no recommit ever happens.
	 */
	fun postConfirmationAlert(context: Context, confirmation: Intent) {
		val prefs = Hub.prefs(context)
		if (!prefs.getBoolean("enabled", true)) return
		val sessionId = prefs.getInt("sessionId", -1)
		if (sessionId < 0) return
		ensureTransferChannel(context)
		val content = PendingIntent.getActivity(
			context, sessionId, confirmation,
			PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
		val builder = if (Build.VERSION.SDK_INT >= 26)
			Notification.Builder(context, TRANSFER_CHANNEL) else Notification.Builder(context)
		builder.setSmallIcon(android.R.drawable.stat_sys_download_done)
			.setContentTitle("Confirm the OpenHeilig update")
			.setContentText("Tap to open Android's installer confirmation.")
			.setContentIntent(content)
			.setAutoCancel(true)
		manager(context).notify(CONFIRM_TAG, NOTIFICATION_ID, builder.build())
	}

	fun cancelConfirmationAlert(context: Context) {
		manager(context).cancel(CONFIRM_TAG, NOTIFICATION_ID)
	}

	/** Transfer progress/Cancel notification; required for the user-started foreground transfer. */
	fun transferNotification(context: Context, downloaded: Long, size: Long): Notification {
		ensureTransferChannel(context)
		val cancel = PendingIntent.getService(
			context, 0, Intent(context, UpdaterService::class.java).setAction(UpdaterService.ACTION_CANCEL),
			PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
		val builder = if (Build.VERSION.SDK_INT >= 26)
			Notification.Builder(context, TRANSFER_CHANNEL) else Notification.Builder(context)
		builder.setSmallIcon(android.R.drawable.stat_sys_download)
			.setContentTitle("Downloading OpenHeilig update")
			.setContentText(if (size > 0) "$downloaded / $size bytes" else "Downloading…")
			.setProgress(1000, if (size > 0) (downloaded * 1000 / size).toInt() else 0, size <= 0)
			.setOngoing(true)
			.addAction(Notification.Action.Builder(null, "Cancel", cancel).build())
		return builder.build()
	}

	/** Unique inexact 24-hour metadata check, CONNECTED, KEEP, only while opted in. */
	fun schedulePeriodicCheck(context: Context) {
		val prefs = Hub.prefs(context)
		if (!prefs.getBoolean("enabled", true) || !prefs.getBoolean("automaticChecks", false)) return
		val request = PeriodicWorkRequestBuilder<UpdaterWorker>(24, TimeUnit.HOURS)
			.setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
			.build()
		WorkManager.getInstance(context)
			.enqueueUniquePeriodicWork(PERIODIC_WORK, ExistingPeriodicWorkPolicy.KEEP, request)
	}

	fun cancelPeriodicCheck(context: Context) {
		WorkManager.getInstance(context).cancelUniqueWork(PERIODIC_WORK)
	}
}
