package com.godot.game.updater

import android.content.Context
import android.content.SharedPreferences

/** Process-wide access shared by the Godot plugin, transfer service and install receiver. */
internal object Hub {
	@Volatile
	var controller: Controller? = null

	fun prefs(context: Context): SharedPreferences =
		context.applicationContext.getSharedPreferences("apkupdate", Context.MODE_PRIVATE)
}
