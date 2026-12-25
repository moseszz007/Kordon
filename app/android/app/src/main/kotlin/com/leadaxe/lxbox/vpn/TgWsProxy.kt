package com.leadaxe.lxbox.vpn

import android.content.Context
import android.util.Log
import io.github.valnesfjord.tgwsproxyrs.NativeProxy
import org.json.JSONArray
import org.json.JSONObject

/**
 * Embedded tg-ws-proxy-rs for Telegram traffic.
 *
 * The native library is the same JNI shim the upstream Android app uses. We run it
 * as a loopback-only SOCKS5 server (Telegram-only entrance) and add a local
 * sing-box SOCKS outbound plus a route rule for Telegram DC ranges. This keeps
 * Telegram out of the VPN tunnel while every other app still uses LxBox normally.
 */
object TgWsProxy {
    private const val TAG = "TgWsProxy"
    const val TAG_OUTBOUND = "tg-ws-proxy"
    const val SOCKS_PORT = 18808
    const val MTPROTO_PORT = 18443

    private const val ARGS =
        "--socks-enabled --socks-host 127.0.0.1 --socks-port $SOCKS_PORT " +
            "--host 127.0.0.1 --port $MTPROTO_PORT " +
            "--default-domains --cf-balance --quiet"

    // Same published ranges / DC map as valnesfjord/tg-ws-proxy-rs src/inbound/socks.rs.
    private val TELEGRAM_CIDRS = listOf(
        "91.108.56.0/22",
        "91.108.4.0/22",
        "91.108.8.0/22",
        "91.108.16.0/22",
        "91.108.12.0/22",
        "149.154.160.0/20",
        "91.105.192.0/23",
        "91.108.20.0/22",
        "185.76.151.0/24",
        "95.161.76.100/32",
        "2001:b28:f23d::/48",
        "2001:b28:f23f::/48",
        "2001:67c:4e8::/48",
        "2001:b28:f23c::/48",
        "2a0a:f280::/32",
    )

    @Synchronized
    fun ensureStarted(context: Context): Boolean {
        if (!BootReceiver.isTgWsProxy(context)) {
            stop()
            return false
        }
        return try {
            if (NativeProxy.nativeIsRunning()) return true
            val err = NativeProxy.nativeStart(ARGS)
            if (err != null) {
                Log.e(TAG, "nativeStart failed: $err")
                false
            } else {
                Log.i(TAG, "started: socks=127.0.0.1:$SOCKS_PORT")
                true
            }
        } catch (t: Throwable) {
            Log.e(TAG, "nativeStart exception", t)
            false
        }
    }

    fun stop() {
        try {
            if (NativeProxy.nativeIsRunning()) NativeProxy.nativeStop()
        } catch (t: Throwable) {
            Log.w(TAG, "stop failed: ${t.message}")
        }
    }

    /** Inject the local SOCKS outbound and Telegram route rule into a sing-box config. */
    fun injectConfig(context: Context, json: String): String {
        if (!BootReceiver.isTgWsProxy(context)) return json
        if (!ensureStarted(context)) return json
        return try {
            val root = JSONObject(json)

            val outbounds = root.optJSONArray("outbounds") ?: JSONArray()
            var hasOutbound = false
            for (i in 0 until outbounds.length()) {
                val o = outbounds.optJSONObject(i) ?: continue
                if (o.optString("tag") == TAG_OUTBOUND) {
                    hasOutbound = true
                    break
                }
            }
            if (!hasOutbound) {
                val out = JSONObject()
                    .put("type", "socks")
                    .put("tag", TAG_OUTBOUND)
                    .put("server", "127.0.0.1")
                    .put("server_port", SOCKS_PORT)
                    .put("version", "5")
                outbounds.put(out)
                root.put("outbounds", outbounds)
            }

            val route = root.optJSONObject("route") ?: JSONObject()
            val oldRules = route.optJSONArray("rules") ?: JSONArray()
            var hasRule = false
            for (i in 0 until oldRules.length()) {
                val r = oldRules.optJSONObject(i) ?: continue
                if (r.optString("outbound") == TAG_OUTBOUND && r.optString("network") == "tcp") {
                    hasRule = true
                    break
                }
            }
            if (!hasRule) {
                val cidrs = JSONArray()
                for (c in TELEGRAM_CIDRS) cidrs.put(c)
                val rule = JSONObject()
                    .put("network", "tcp")
                    .put("ip_cidr", cidrs)
                    .put("outbound", TAG_OUTBOUND)
                val rules = JSONArray()
                rules.put(rule)
                for (i in 0 until oldRules.length()) rules.put(oldRules.get(i))
                route.put("rules", rules)
            }
            // "Telegram WS only": no foreign VPN for the rest of traffic.
            if (BootReceiver.isTgWsOnly(context)) route.put("final", "direct-out")
            root.put("route", route)
            root.toString()
        } catch (t: Throwable) {
            Log.w(TAG, "injectConfig failed, using original config: ${t.message}")
            json
        }
    }
}
