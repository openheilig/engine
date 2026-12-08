package com.godot.game.updater

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.os.IBinder
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Direct user-started dataSync foreground service owning the transfer, verification and
 * installer staging. One active operation at a time; cooperative cancellation between
 * chunks and atomically before commit; restarts from zero on interruption.
 */
class UpdaterService : Service() {
	private val cancelled = AtomicBoolean(false)
	private val cancelLock = Any()
	private var running = false

	override fun onBind(intent: Intent): IBinder? = null

	override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
		when (intent?.action) {
			ACTION_CANCEL -> synchronized(cancelLock) {
				cancelled.set(true)
				// Only a running job gets a state change; a bare cancel just stops us.
				if (running) Hub.controller?.onTransferCancelled() else stopSelf()
			}
			ACTION_DOWNLOAD -> startJob { runTransfer() }
			ACTION_INSTALL -> startJob { runInstall() }
		}
		return START_NOT_STICKY
	}

	private fun startJob(job: () -> Unit) {
		if (running) return
		running = true
		cancelled.set(false)
		val controller = Hub.controller ?: return finish()
		Alerts.ensureTransferChannel(this)
		startTransferForeground(controller)
		Thread {
			try {
				job()
			} finally {
				finish()
			}
		}.start()
	}

	private fun startTransferForeground(controller: Controller) {
		val notification = Alerts.transferNotification(this, 0, controller.sizeBytes)
		if (Build.VERSION.SDK_INT >= 29)
			startForeground(Alerts.NOTIFICATION_ID, notification, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
		else startForeground(Alerts.NOTIFICATION_ID, notification)
	}

	private fun updateProgress(downloaded: Long, size: Long) {
		val notification = Alerts.transferNotification(this, downloaded, size)
		getSystemService(android.app.NotificationManager::class.java)
			.notify(Alerts.PROGRESS_TAG, Alerts.NOTIFICATION_ID, notification)
	}

	private fun runTransfer() {
		val controller = Hub.controller ?: return
		val release = controller.release ?: return
		val dir = File(filesDir, "updater").apply { mkdirs() }
		val part = File(dir, "transfer.part")
		part.delete()
		try {
			Http.downloadApk(release, part,
				{ bytes ->
					controller.onTransferProgress(bytes)
					updateProgress(bytes, release.size)
				},
				{ cancelled.get() || !controller.enabled })
			val verdict = ApkValidator.validate(this, part, release, packageName)
			if (!verdict.ok) throw IllegalStateException(verdict.message)
			// A cancel landing during validation must not resurrect as ready.
			if (cancelled.get() || !controller.enabled) {
				part.delete()
				controller.onTransferCancelled()
				return
			}
			val validated = File(dir, "validated-${release.sha256}.apk")
			if (!part.renameTo(validated)) throw IllegalStateException("could not retain the validated file")
			controller.onValidated(validated)
		} catch (e: Exception) {
			part.delete()
			if (cancelled.get() || !controller.enabled) controller.onTransferCancelled()
			else controller.onFailed(e.message ?: "transfer failed")
		}
	}

	private fun runInstall() {
		val controller = Hub.controller ?: return
		val release = controller.release ?: return
		val file = controller.validatedFile ?: return
		var session: PackageInstaller.Session? = null
		var committed = false
		try {
			if (cancelled.get() || !controller.enabled) throw IllegalStateException("cancelled")
			// Recheck the retained file, installed version and install access before staging.
			if (!file.isFile || !ApkValidator.fileHashMatches(file, release))
				throw IllegalStateException("the retained update file changed")
			if (ApkValidator.installedVersion(this, packageName) >= release.versionCode)
				throw IllegalStateException("the installed version is no longer older")
			if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls())
				throw IllegalStateException("install-source access was revoked")
			val installer = packageManager.packageInstaller
			val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
			params.setAppPackageName(packageName)
			if (Build.VERSION.SDK_INT >= 31)
				params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
			val sessionId = installer.createSession(params)
			Hub.prefs(this).edit()
				.putInt("sessionId", sessionId)
				.putLong("sessionVersion", release.versionCode)
				.apply()
			val opened = installer.openSession(sessionId)
			session = opened
			val buffer = ByteArray(64 * 1024)
			file.inputStream().use { input ->
				opened.openWrite("openheilig-update.apk", 0, release.size).use { output ->
					while (true) {
						if (cancelled.get() || !controller.enabled) throw IllegalStateException("cancelled")
						val n = input.read(buffer)
						if (n < 0) break
						output.write(buffer, 0, n)
					}
					opened.fsync(output)
				}
			}
			// The final fence: once commit() runs, later cancellation is post-commit
			// reconciliation by the receiver, never a rollback of the launch.
			synchronized(cancelLock) {
				synchronized(controller) {
					if (cancelled.get() || !controller.enabled) throw IllegalStateException("cancelled")
					controller.onStaged()
					opened.commit(InstallResultReceiver.commitSender(this, sessionId))
					committed = true
				}
			}
			opened.close()
			session = null
		} catch (e: Exception) {
			// Only the owned uncommitted session is abandoned; a committed one is reconciled.
			if (!committed) {
				try {
					session?.abandon()
				} catch (ignored: Exception) {
				}
				Hub.prefs(this).edit().remove("sessionId").remove("sessionVersion").apply()
				if (cancelled.get() || !controller.enabled) controller.onTransferCancelled()
				else controller.onFailed(e.message ?: "installation could not start")
			}
		}
	}

	private fun finish() {
		running = false
		getSystemService(android.app.NotificationManager::class.java).cancel(Alerts.PROGRESS_TAG, Alerts.NOTIFICATION_ID)
		stopForeground(true)
		stopSelf()
	}

	companion object {
		const val ACTION_DOWNLOAD = "com.godot.game.updater.action.DOWNLOAD"
		const val ACTION_INSTALL = "com.godot.game.updater.action.INSTALL"
		const val ACTION_CANCEL = "com.godot.game.updater.action.CANCEL"

		// The transfer is always user-started from the foreground UI; on pre-26 devices
		// startForegroundService does not exist and a plain start from the foreground is allowed.
		private fun begin(context: Context, action: String) {
			val intent = Intent(context, UpdaterService::class.java).setAction(action)
			if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
			else context.startService(intent)
		}

		fun download(context: Context) = begin(context, ACTION_DOWNLOAD)

		fun install(context: Context) = begin(context, ACTION_INSTALL)
	}
}
