package com.godot.game.updater

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.UsedByGodot
import org.godotengine.godot.plugin.GodotPlugin

/**
 * Native singleton bridge consumed by the existing settings UI
 * (Engine.get_singleton("OpenHeiligUpdater")). The plugin owns the transfer and
 * installer state; the Godot side is presentation only.
 */
class OpenHeiligUpdaterPlugin(godot: Godot) : GodotPlugin(godot), Controller.Host {
	private lateinit var controller: Controller

	init {
		controller = Controller(getContext(), this)
		Hub.controller = controller
	}

	override fun getPluginName() = "OpenHeiligUpdater"

	private val folderRequest = 19431
	@Volatile private var folderResult = ""

	private val logRequest = 19432
	@Volatile private var logSource = ""
	@Volatile private var logResult = ""

	/** Opens the system save dialog; the chosen file receives a copy of [path]. */
	@UsedByGodot
	fun saveLog(path: String) {
		logSource = path
		logResult = ""
		runOnUi {
			try {
				val activity = getActivity() ?: error("No foreground activity")
				activity.startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT)
					.addCategory(Intent.CATEGORY_OPENABLE)
					.setType("text/plain")
					.putExtra(Intent.EXTRA_TITLE, "openheilig-log.txt"), logRequest)
			} catch (failure: Exception) {
				android.util.Log.w("OpenHeiligLog", "Save dialog failed", failure)
				logResult = "error"
			}
		}
	}

	/** "" while pending, then "ok", "cancel" or "error". */
	@UsedByGodot
	fun saveLogResult(): String = logResult

	private fun copyLog(resultCode: Int, data: Intent?) {
		if (resultCode != Activity.RESULT_OK) {
			logResult = "cancel"
			return
		}
		logResult = try {
			val uri = requireNotNull(data?.data) { "save dialog returned no document" }
			val destination = requireNotNull(getContext().contentResolver.openOutputStream(uri)) {
				"destination cannot be opened"
			}
			destination.use { output ->
				java.io.File(logSource).inputStream().use { input -> input.copyTo(output) }
			}
			"ok"
		} catch (failure: Exception) {
			android.util.Log.w("OpenHeiligLog", "Log copy failed", failure)
			"error"
		}
	}

	@UsedByGodot
	fun chooseRetailFolder() {
		folderResult = ""
		android.util.Log.d("OpenHeiligRetail", "Opening document-tree picker")
		runOnUi {
			try {
				val activity = getActivity() ?: error("No foreground activity")
				activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
					.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or
						Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION), folderRequest)
			} catch (_: Exception) {
				folderResult = "error"
			}
		}
	}

	@UsedByGodot
	fun retailFolderResult(): String = folderResult

	override fun onMainActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
		if (requestCode == logRequest) {
			copyLog(resultCode, data)
			return
		}
		if (requestCode != folderRequest) return
		android.util.Log.d("OpenHeiligRetail", "Document-tree result: $resultCode")
		if (resultCode != Activity.RESULT_OK) {
			folderResult = "cancel"
			return
		}
		folderResult = try {
			val uri = requireNotNull(data?.data)
			require(uri.scheme == "content" && android.provider.DocumentsContract.isTreeUri(uri))
			// The import copies everything while this activity owns the grant.
			uri.toString()
		} catch (failure: IllegalArgumentException) {
			android.util.Log.w("OpenHeiligRetail", "Folder picker returned no document tree", failure)
			"error"
		}
	}

	/** JSON snapshot of the updater state for the settings panel polling. */
	@UsedByGodot
	fun snapshot(): String = controller.snapshot()

	@UsedByGodot
	fun check() = controller.check()

	@UsedByGodot
	fun download() = controller.download()

	@UsedByGodot
	fun install() = controller.install()

	@UsedByGodot
	fun later() = controller.later()

	@UsedByGodot
	fun cancel() = controller.cancel()

	@UsedByGodot
	fun openInstallSettings() = controller.openInstallSettings()

	@UsedByGodot
	fun openNotificationSettings() = controller.openNotificationSettings()

	@UsedByGodot
	fun setPreference(key: String, on: Boolean) = controller.setPreference(key, on)

	/** Installed app version for the settings About page. */
	@UsedByGodot
	fun appInfo(): String {
		val json = org.json.JSONObject()
		json.put("versionName", com.godot.game.BuildConfig.VERSION_NAME)
		json.put("versionCode", com.godot.game.BuildConfig.VERSION_CODE)
		return json.toString()
	}

	override fun onGodotSetupCompleted() {
		// Startup reconciliation after restart or in-place app replacement.
		controller.reconcileStartup()
	}

	override fun onMainResume() {
		// Settings return grants no result; recheck access and report truthfully.
		controller.onHostResume()
	}

	override fun onMainPause() {
		// Track the real activity resume state for the foreground-only confirmation.
		controller.onHostPause()
	}

	// --- Controller.Host ---

	override fun startActivity(intent: Intent) {
		val activity: Activity? = getActivity()
		if (activity != null) activity.startActivity(intent)
		else getContext().startActivity(intent)
	}

	override fun requestAlertPermission() {
		if (Build.VERSION.SDK_INT < 33) return
		val activity: Activity? = getActivity()
		if (activity == null ||
			activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
		) return
		activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
	}

	override fun runOnUi(action: () -> Unit) {
		runOnUiThread(Runnable { action() })
	}

	override fun postConfirmationAlert(confirmation: Intent) {
		Alerts.postConfirmationAlert(getContext(), confirmation)
	}
}
