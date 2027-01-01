package com.leadaxe.lxbox.vpn

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.leadaxe.lxbox.MainActivity
import com.leadaxe.lxbox.R

/// Built-in "Auto VPN by Wi-Fi" automation.
///
/// While enabled, the service keeps a low-priority foreground notification and
/// listens to connectivity changes. When the underlying (non-VPN) network
/// changes:
///   - connected to one of the home Wi-Fi SSIDs -> stop the VPN;
///   - connected to any other Wi-Fi, mobile data or Ethernet -> start the VPN.
///
/// The decision is made only when the underlying network identity changes, so
/// a manual Stop on the same network is not overridden. The service runs in
/// the `:bg` process next to BoxVpnService and shares TunnelState with it.
class WifiAutomationService : Service() {

    companion object {
        private const val TAG = "WifiAutomation"
        private const val CHANNEL_ID = "kordon_wifi_automation"
        private const val NOTIFICATION_ID = 4919
        private const val DEBOUNCE_MS = 900L
        private const val START_COOLDOWN_MS = 5000L

        private enum class Target { ON, OFF }

        private data class Decision(val key: String, val target: Target?)

        @Volatile
        private var lastStartAttemptMs = 0L

        /// Start the service when Wi-Fi automation is enabled, stop it otherwise.
        fun sync(ctx: Context) {
            val app = ctx.applicationContext
            if (!BootReceiver.isWifiAutomationEnabled(app)) {
                stop(app)
                return
            }
            try {
                ContextCompat.startForegroundService(
                    app,
                    Intent(app, WifiAutomationService::class.java),
                )
            } catch (t: Throwable) {
                Log.w(TAG, "startForegroundService failed: ${t.message}")
                evaluateOnce(app)
            }
        }

        fun stop(ctx: Context) {
            val app = ctx.applicationContext
            runCatching { app.stopService(Intent(app, WifiAutomationService::class.java)) }
        }

        /// One-shot evaluation without the service (boot fallback).
        fun evaluateOnce(ctx: Context): String? {
            val app = ctx.applicationContext
            val d = decision(app) ?: return null
            val target = d.target ?: return null
            apply(app, target)
            return target.name
        }

        private fun normalizeSsid(raw: String): String {
            var s = raw.trim()
            if (s.length >= 2 && s.startsWith("\"") && s.endsWith("\"")) {
                s = s.substring(1, s.length - 1).trim()
            }
            return s
        }

        private fun decision(ctx: Context): Decision? {
            val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return null
            // Any connected Wi-Fi (even without internet, when mobile data is
            // also up) decides first: home SSID -> OFF, other SSID -> ON.
            val wifi = pickWifiNetwork(cm)
            if (wifi != null) {
                val r = WifiInfoReader.read(ctx)
                if (r !is WifiInfoReader.Result.Success) {
                    Log.w(TAG, "Wi-Fi SSID unavailable (${r.javaClass.simpleName}); keeping VPN state")
                    return Decision("wifi|?", null)
                }
                val ssid = normalizeSsid(r.ssid)
                if (ssid.isEmpty()) return Decision("wifi|?", null)
                val home = BootReceiver.homeWifiSsids(ctx).map { normalizeSsid(it) }.toSet()
                val target = if (home.contains(ssid)) Target.OFF else Target.ON
                return Decision("wifi|$ssid", target)
            }
            // No Wi-Fi: mobile data, Ethernet or another non-VPN network.
            val net = pickUnderlyingNetwork(cm) ?: return null
            val caps = runCatching { cm.getNetworkCapabilities(net) }.getOrNull() ?: return null
            val kind = when {
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cell"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "eth"
                else -> "other"
            }
            return Decision("net|$kind", Target.ON)
        }

        private fun pickWifiNetwork(cm: ConnectivityManager): Network? {
            val active = cm.activeNetwork
            val activeCaps = active?.let {
                runCatching { cm.getNetworkCapabilities(it) }.getOrNull()
            }
            if (active != null && activeCaps != null &&
                activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                !activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            ) {
                return active
            }
            val all = runCatching { cm.allNetworks }.getOrDefault(emptyArray())
            for (n in all) {
                val caps = runCatching { cm.getNetworkCapabilities(n) }.getOrNull() ?: continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return n
            }
            return null
        }

        /// Finds the real network under a VPN: activeNetwork when it is not a
        /// VPN, otherwise a non-VPN network with INTERNET capability.
        private fun pickUnderlyingNetwork(cm: ConnectivityManager): Network? {
            val active = cm.activeNetwork
            val activeCaps = active?.let {
                runCatching { cm.getNetworkCapabilities(it) }.getOrNull()
            }
            if (active != null && activeCaps != null &&
                activeCaps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                !activeCaps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            ) {
                return active
            }
            val all = runCatching { cm.allNetworks }.getOrDefault(emptyArray())
            var best: Network? = null
            var bestScore = -1
            for (n in all) {
                val caps = runCatching { cm.getNetworkCapabilities(n) }.getOrNull() ?: continue
                if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
                var score = 0
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) score += 40
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) score += 20
                if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) score += 10
                if (score > bestScore) {
                    bestScore = score
                    best = n
                }
            }
            return best
        }

        private fun apply(ctx: Context, target: Target) {
            val status = TunnelState.status
            Log.i(TAG, "target=$target status=$status")
            when (target) {
                Target.OFF -> {
                    if (status == VpnStatus.Started || status == VpnStatus.Starting) {
                        BoxVpnService.stop(ctx)
                    }
                }
                Target.ON -> {
                    if (status != VpnStatus.Stopped) return
                    val now = System.currentTimeMillis()
                    if (now - lastStartAttemptMs < START_COOLDOWN_MS) return
                    lastStartAttemptMs = now
                    val needConsent = BootReceiver.hasTun(ctx) && VpnService.prepare(ctx) != null
                    if (needConsent) {
                        Log.w(TAG, "VPN consent is required; cannot start automatically")
                        return
                    }
                    BoxVpnService.start(ctx)
                }
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var cm: ConnectivityManager? = null
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var lastKey: String? = null
    private val evaluateRunnable = Runnable { evaluate(force = false) }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        val mgr = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        cm = mgr
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = schedule()
            override fun onLost(network: Network) = schedule()
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = schedule()
        }
        callback = cb
        try {
            if (mgr != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                mgr.registerDefaultNetworkCallback(cb, handler)
            } else {
                val req = NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .build()
                mgr?.registerNetworkCallback(req, cb, handler)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "registerNetworkCallback failed: ${t.message}")
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!BootReceiver.isWifiAutomationEnabled(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        schedule(immediate = true)
        return START_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        callback?.let { cb -> runCatching { cm?.unregisterNetworkCallback(cb) } }
        callback = null
        super.onDestroy()
    }

    private fun schedule(immediate: Boolean = false) {
        if (!BootReceiver.isWifiAutomationEnabled(this)) return
        handler.removeCallbacks(evaluateRunnable)
        handler.postDelayed(evaluateRunnable, if (immediate) 100L else DEBOUNCE_MS)
    }

    private fun evaluate(force: Boolean) {
        if (!BootReceiver.isWifiAutomationEnabled(this)) {
            stopSelf()
            return
        }
        val d = decision(applicationContext) ?: return
        val first = lastKey == null
        if (!force && !first && d.key == lastKey) return
        if (d.target == null) {
            Log.w(TAG, "cannot decide for ${d.key}; keeping VPN state")
            return
        }
        lastKey = d.key
        apply(applicationContext, d.target)
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        val ch = NotificationChannel(
            CHANNEL_ID,
            L10n.str(this, R.string.wifi_automation_channel),
            NotificationManager.IMPORTANCE_LOW,
        )
        ch.setShowBadge(false)
        ch.enableVibration(false)
        nm.createNotificationChannel(ch)
    }

    private fun buildNotification(): android.app.Notification {
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val pi = PendingIntent.getActivity(this, 0, intent, flags)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_lxbox_tile)
            .setContentTitle(L10n.str(this, R.string.app_name))
            .setContentText(L10n.str(this, R.string.wifi_automation_notification))
            .setContentIntent(pi)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }
}
