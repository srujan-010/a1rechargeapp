package com.a1recharge.app

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val channel = "com.a1recharge.app/upi"
    private var upiResult: MethodChannel.Result? = null

    private val upiLauncher = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { activityResult ->
        val data = activityResult.data
        if (data != null) {
            val response = data.getStringExtra("response") ?: ""
            upiResult?.success(response)
        } else {
            upiResult?.success("Status=Failed")
        }
        upiResult = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel).setMethodCallHandler { call, result ->
            if (call.method == "startUpiPayment") {
                val upiUrl = call.argument<String>("url")
                if (upiUrl != null) {
                    this.upiResult = result
                    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(upiUrl))
                    val chooser = Intent.createChooser(intent, "Pay with")
                    upiLauncher.launch(chooser)
                } else {
                    result.error("INVALID_URL", "UPI URL is null", null)
                }
            } else {
                result.notImplemented()
            }
        }
    }
}
