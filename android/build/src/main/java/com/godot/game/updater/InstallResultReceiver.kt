package com.godot.game.updater

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

/**
 * Durable callback for the committed PackageInstaller session. Validates the received
 * session id against persisted owned state, routes the system confirmation through the
 * resumed foreground activity or a session-bound notification, and reconciles the real
 * installed version. Pending user action is never reported as success.
 */
class InstallResultReceiver : BroadcastReceiver() {
	override fun onReceive(context: Context, intent: Intent) {
		val prefs = Hub.prefs(context)
		val sessionId = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
		if (sessionId != prefs.getInt("sessionId", -1)) return
		val expected = prefs.getLong("sessionVersion", -1)
		val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
		val controller = Hub.controller
		when (status) {
			PackageInstaller.STATUS_PENDING_USER_ACTION -> {
				val confirmation: Intent? = if (Build.VERSION.SDK_INT >= 33)
					intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
				else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_INTENT)
				if (confirmation == null) {
					// Fail closed: a lost confirmation is a failure, never silent success.
					clearSession(context)
					controller?.onFailed("Android's installer confirmation could not be opened.")
					return
				}
				// The controller launches it only while resumed and gated; without a live
				// controller the durable session-bound notification carries the handoff.
				controller?.onInstallerConfirmation(confirmation)
					?: Alerts.postConfirmationAlert(context, confirmation)
			}
			PackageInstaller.STATUS_SUCCESS -> {
				clearSession(context)
				val installed = ApkValidator.installedVersion(context, context.packageName)
				if (installed >= expected && expected > 0) {
					prefs.edit().remove("pendingRelease").remove("validatedPath").remove("dismissedVersion").apply()
					controller?.onInstalled()
					// shortcut: after app replacement the old process is usually gone;
					// the next launch reconciles the installed version on startup.
				}
			}
			else -> {
				clearSession(context)
				if (status == PackageInstaller.STATUS_FAILURE_ABORTED) controller?.onInstallAborted()
				else controller?.onFailed(installFailureMessage(status))
			}
		}
	}

	private fun clearSession(context: Context) {
		Hub.prefs(context).edit().remove("sessionId").remove("sessionVersion").apply()
		Alerts.cancelConfirmationAlert(context)
	}

	private fun installFailureMessage(status: Int) = when (status) {
		PackageInstaller.STATUS_FAILURE_BLOCKED -> "The device policy blocked installation."
		PackageInstaller.STATUS_FAILURE_INVALID -> "The downloaded package is not valid."
		PackageInstaller.STATUS_FAILURE_CONFLICT -> "The update conflicts with the installed app."
		PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "The update is incompatible with this device."
		PackageInstaller.STATUS_FAILURE_STORAGE -> "Not enough storage to install the update."
		else -> "Installation did not complete."
	}

	companion object {
		/** Per-session mutable commit callback as required from target SDK 35+. */
		fun commitSender(context: Context, sessionId: Int): android.content.IntentSender {
			val callback = Intent(context, InstallResultReceiver::class.java)
				.putExtra(PackageInstaller.EXTRA_SESSION_ID, sessionId)
			val flags = if (Build.VERSION.SDK_INT >= 31)
				PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
			else PendingIntent.FLAG_UPDATE_CURRENT
			return PendingIntent.getBroadcast(context, sessionId, callback, flags).intentSender
		}
	}
}
