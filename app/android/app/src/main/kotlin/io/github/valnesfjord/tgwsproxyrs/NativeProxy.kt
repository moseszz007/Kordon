package io.github.valnesfjord.tgwsproxyrs

import android.util.Log

/**
 * JNI boundary for tg-ws-proxy-rs (see crates/android-jni/src/android.rs).
 * The package name and class name are part of the native contract:
 * io/github/valnesfjord/tgwsproxyrs/NativeProxy.
 */
object NativeProxy {
    private const val TAG = "TgWsProxy"

    init {
        System.loadLibrary("tg_ws_proxy_jni")
    }

    @JvmStatic
    external fun nativeStart(args: String): String?

    @JvmStatic
    external fun nativeStop()

    @JvmStatic
    external fun nativeIsRunning(): Boolean

    @JvmStatic
    fun onNativeLog(line: String) {
        Log.d(TAG, line)
    }

    @JvmStatic
    fun onNativeListening(link: String) {
        Log.i(TAG, "listening: $link")
    }

    @JvmStatic
    fun onNativeError(message: String) {
        Log.e(TAG, "native error: $message")
    }

    @JvmStatic
    fun onNativeStopped() {
        Log.d(TAG, "stopped")
    }
}
