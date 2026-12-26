package com.leadaxe.lxbox.vpn

import android.content.Context
import android.util.Log
import io.github.valnesfjord.tgwsproxyrs.NativeProxy
import org.json.JSONArray
import org.json.JSONObject

/**
 * Embedded tg-ws-proxy-rs for Telegram traffic.
 *
 * Telegram app TCP traffic from the TUN inbound is sent to the local Telegram-only
 * SOCKS5 listener. The proxy itself is configured to use a loopback SOCKS inbound
 * of the same sing-box config, and that inbound is routed to the original route
 * final (the selected VPN / WARP / MASQUE direction). This lets the proxy's WSS
 * connections use the VPN tunnel too, which is required on whitelist networks.
 */
object TgWsProxy {
    private const val TAG = "TgWsProxy"
    const val TAG_OUTBOUND = "tg-ws-proxy"
    const val TAG_OUT_INBOUND = "tgws-out"
    const val SOCKS_PORT = 18808
    const val MTPROTO_PORT = 18443
    const val OUTBOUND_SOCKS_PORT = 18809
    private const val OUT_USER = "tgws"
    private const val OUT_PASS = "tgws-local-7f3a9c2e5b1d"

    private const val ARGS =
        "--socks-enabled --socks-host 127.0.0.1 --socks-port $SOCKS_PORT " +
            "--host 127.0.0.1 --port $MTPROTO_PORT " +
            "--outbound-proxy socks5h://$OUT_USER:$OUT_PASS@127.0.0.1:$OUTBOUND_SOCKS_PORT " +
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
                Log.i(TAG, "started: socks=127.0.0.1:$SOCKS_PORT outbound=socks5h://127.0.0.1:$OUTBOUND_SOCKS_PORT")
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

    /** Inject the local SOCKS outbound, the tgws-out inbound, and Telegram route rules. */
    fun injectConfig(context: Context, json: String): String {
        if (!BootReceiver.isTgWsProxy(context)) return json
        if (!ensureStarted(context)) return json
        return try {
            val root = JSONObject(json)

            // 1. Loopback SOCKS inbound that the proxy uses for its own WSS/TLS connections.
            val inbounds = root.optJSONArray("inbounds") ?: JSONArray()
            var hasInbound = false
            for (i in 0 until inbounds.length()) {
                val inb = inbounds.optJSONObject(i) ?: continue
                if (inb.optString("tag") == TAG_OUT_INBOUND) {
                    hasInbound = true
                    break
                }
            }
            if (!hasInbound) {
                val users = JSONArray().put(
                    JSONObject().put("username", OUT_USER).put("password", OUT_PASS)
                )
                val inb = JSONObject()
                    .put("type", "socks")
                    .put("tag", TAG_OUT_INBOUND)
                    .put("listen", "127.0.0.1")
                    .put("listen_port", OUTBOUND_SOCKS_PORT)
                    .put("users", users)
                inbounds.put(inb)
                root.put("inbounds", inbounds)
            }

            // 2. Local SOCKS outbound for Telegram app traffic -> tg-ws-proxy.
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

            // 3. Route rules.
            val route = root.optJSONObject("route") ?: JSONObject()
            val originalFinal = route.optString("final", "")
            val oldRules = route.optJSONArray("rules") ?: JSONArray()
            val rules = JSONArray()

            // Proxy's own outbound traffic must use the originally selected VPN direction,
            // even in "Telegram WS only" mode where the rest of traffic is direct.
            if (originalFinal.isNotEmpty()) {
                rules.put(
                    JSONObject()
                        .put("inbound", JSONArray().put(TAG_OUT_INBOUND))
                        .put("outbound", originalFinal)
                )
            }

            // Telegram app traffic from TUN only: never match the proxy's own outbound.
            val cidrs = JSONArray()
            for (c in TELEGRAM_CIDRS) cidrs.put(c)
            rules.put(
                JSONObject()
                    .put("inbound", JSONArray().put("tun-in"))
                    .put("network", "tcp")
                    .put("ip_cidr", cidrs)
                    .put("outbound", TAG_OUTBOUND)
            )

            for (i in 0 until oldRules.length()) {
                val r = oldRules.optJSONObject(i) ?: continue
                // Skip an older injected copy if present.
                if (r.optString("outbound") == TAG_OUTBOUND ||
                    r.optJSONArray("inbound")?.optString(0) == TAG_OUT_INBOUND
                ) continue
                rules.put(r)
            }
            route.put("rules", rules)

            // "Telegram WS only": no foreign VPN for non-Telegram traffic.
            if (BootReceiver.isTgWsOnly(context)) route.put("final", "direct-out")
            root.put("route", route)
            root.toString()
        } catch (t: Throwable) {
            Log.w(TAG, "injectConfig failed, using original config: ${t.message}")
            json
        }
    }
}
