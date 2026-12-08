package com.godot.game.updater

import android.content.Context
import android.os.Build
import androidx.work.Worker
import androidx.work.WorkerParameters

/**
 * Opt-in daily metadata check. Metadata only: it may post one deduplicated alert when
 * every preference/permission/channel gate currently allows it. It never downloads,
 * installs or shows UI. Rechecks policy and its stop flag before any effect.
 */
class UpdaterWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
	override fun doWork(): Result {
		val context = applicationContext
		val prefs = Hub.prefs(context)
		if (isStopped || !prefs.getBoolean("enabled", true) || !prefs.getBoolean("automaticChecks", false))
			return Result.success()
		val installedVersion = ApkValidator.installedVersion(context, context.packageName)
		val outcome = Checks.perform(context, manual = false, installedVersion = installedVersion)
		val release = outcome.release ?: return Result.success()
		if (isStopped) return Result.success()
		val controller = Hub.controller
		if (controller != null) {
			// Live engine: present the offer through the owned UI path (respects dismissal).
			controller.onWorkerOffer(release, Checks.localeTags(context))
		}
		if (prefs.getBoolean("notifications", false)) Alerts.postAvailableAlert(context, release)
		return Result.success()
	}
}
