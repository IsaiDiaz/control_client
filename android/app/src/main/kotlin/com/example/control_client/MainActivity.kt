package com.example.control_client

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val createTemplate = 1206
    private var pending: Pair<ByteArray, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "control/users_template")
            .setMethodCallHandler { call, result ->
                if (call.method != "save") return@setMethodCallHandler result.notImplemented()
                val bytes = call.argument<ByteArray>("bytes")
                val name = call.argument<String>("name")
                if (pending != null || bytes == null || name == null) {
                    return@setMethodCallHandler result.error("unavailable", null, null)
                }
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                pending = bytes to result
                try {
                    startActivityForResult(intent, createTemplate)
                } catch (_: Exception) {
                    pending = null
                    result.error("picker", null, null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != createTemplate) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (bytes, result) = pending ?: return
        pending = null
        if (resultCode == Activity.RESULT_CANCELED) return result.success(false)
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || uri.scheme != "content") {
            return result.error("destination", null, null)
        }
        Thread {
            try {
                checkNotNull(contentResolver.openOutputStream(uri)).use { it.write(bytes) }
                result.success(true)
            } catch (_: Exception) {
                result.error("write", null, null)
            }
        }.start()
    }
}
