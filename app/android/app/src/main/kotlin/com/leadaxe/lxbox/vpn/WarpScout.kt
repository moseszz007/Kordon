package com.leadaxe.lxbox.vpn

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Embedded WarpScout CLI scanner (vernette/warpscout).
 *
 * The arm64 binary is packaged as libwarpscout.so in jniLibs so Android can
 * execute it from nativeLibraryDir. Scans run in the background and stream
 * newline-delimited JSON (-stream-json); Flutter polls status().
 */
object WarpScout {
    private const val TAG = "WarpScout"
    private const val DEFAULT_PROTOCOL = "awg31"
    private val PROTOCOLS = setOf("wg", "awg", "awg31", "masque", "masque-h2")
    private val BEST_BY = setOf("ping", "speed")
    private val SWEEP_MODES = setOf("open", "all")
    private val INNER_PROTOCOLS = setOf("wg", "awg", "awg31")
    private val I1_PROTOS = setOf("quic", "dns", "sip", "stun", "random")

    @Volatile private var state = "idle"
    @Volatile private var mode = "scan"
    @Volatile private var phase = ""
    @Volatile private var currentSni = ""
    @Volatile private var done = 0
    @Volatile private var total = 0
    @Volatile private var error = ""
    @Volatile private var best = ""
    @Volatile private var proto = ""
    @Volatile private var totalCount = 0
    @Volatile private var workingCount = 0
    @Volatile private var hasResult = false
    private var endpoints = JSONArray()
    private var picks = JSONArray()
    private var torn = JSONArray()
    private var sniResults = JSONArray()
    private var process: Process? = null
    private var worker: Thread? = null
    private var lastOptions = ScanOptions()

    private data class ScanOptions(
        val protocol: String = DEFAULT_PROTOCOL,
        val ipv6: Boolean = false,
        val port: Int = 0,
        val timeoutSec: Int = 2,
        val jobs: Int = 10,
        val samplePerSubnet: Int = 5,
        val full: Boolean = false,
        val customTarget: String = "",
        val tunnelPingCount: Int = 0,
        val pingTarget: String = "",
        val speedTest: Boolean = false,
        val bestBy: String = "ping",
        val sweepPorts: String = "",
        val throughEndpoint: String = "",
        val innerProtocol: String = "wg",
        val includeNodes: String = "",
        val excludeNodes: String = "",
        val includeCountries: String = "",
        val excludeCountries: String = "",
        val awgJunkCount: Int = 0,
        val awgJunkMin: Int = 0,
        val awgJunkMax: Int = 0,
        val awgI1: String = "",
        val awgAutoI1: Boolean = false,
        val awgGenI1: String = "quic",
        val masqueSni: String = "",
        val masqueAttempts: Int = 3,
        val mtu: Int = 0,
        val dns: String = ""
    )

    private fun binary(ctx: Context) =
        File(ctx.applicationInfo.nativeLibraryDir, "libwarpscout.so")

    private fun account(ctx: Context) = File(ctx.filesDir, "warpscout-account.json")

    private fun optCsv(o: JSONObject, key: String): String {
        val v = o.opt(key) ?: return ""
        if (v is JSONArray) {
            val out = ArrayList<String>()
            for (i in 0 until v.length()) {
                val s = v.opt(i)?.toString()?.trim().orEmpty()
                if (s.isNotEmpty()) out.add(s)
            }
            return out.joinToString(",")
        }
        return v.toString().trim()
    }

    private fun parseOptions(raw: String): ScanOptions {
        if (raw.isBlank()) return ScanOptions()
        val o = runCatching { JSONObject(raw) }.getOrDefault(JSONObject())
        val protocol = o.optString("protocol", DEFAULT_PROTOCOL).let {
            if (it in PROTOCOLS) it else DEFAULT_PROTOCOL
        }
        val bestBy = o.optString("bestBy", "ping").let {
            if (it in BEST_BY) it else "ping"
        }
        val sweep = o.optString("sweepPorts", "").let {
            if (it in SWEEP_MODES) it else ""
        }
        val inner = o.optString("innerProtocol", "wg").let {
            if (it in INNER_PROTOCOLS) it else "wg"
        }
        val genI1 = o.optString("awgGenI1", "quic").let {
            if (it in I1_PROTOS) it else "quic"
        }
        return ScanOptions(
            protocol = protocol,
            ipv6 = o.optBoolean("ipv6", false),
            port = o.optInt("port", 0).coerceIn(0, 65535),
            timeoutSec = o.optInt("timeoutSec", 2).coerceIn(1, 60),
            jobs = o.optInt("jobs", 10).coerceIn(1, 64),
            samplePerSubnet = o.optInt("samplePerSubnet", 5).coerceIn(0, 256),
            full = o.optBoolean("full", false),
            customTarget = o.optString("customTarget", "").trim(),
            tunnelPingCount = o.optInt("tunnelPingCount", 0).coerceIn(0, 64),
            pingTarget = o.optString("pingTarget", "").trim(),
            speedTest = o.optBoolean("speedTest", false),
            bestBy = bestBy,
            sweepPorts = sweep,
            throughEndpoint = o.optString("throughEndpoint", "").trim(),
            innerProtocol = inner,
            includeNodes = optCsv(o, "includeNodes"),
            excludeNodes = optCsv(o, "excludeNodes"),
            includeCountries = optCsv(o, "includeCountries"),
            excludeCountries = optCsv(o, "excludeCountries"),
            awgJunkCount = o.optInt("awgJunkCount", 0).coerceIn(0, 128),
            awgJunkMin = o.optInt("awgJunkMin", 0).coerceIn(0, 1280),
            awgJunkMax = o.optInt("awgJunkMax", 0).coerceIn(0, 1280),
            awgI1 = o.optString("awgI1", "").trim(),
            awgAutoI1 = o.optBoolean("awgAutoI1", false),
            awgGenI1 = genI1,
            masqueSni = o.optString("masqueSni", "").trim(),
            masqueAttempts = o.optInt("masqueAttempts", 3).coerceIn(1, 10),
            mtu = o.optInt("mtu", 0).coerceIn(0, 65535),
            dns = optCsv(o, "dns")
        )
    }

    private fun appendCsv(args: MutableList<String>, flag: String, value: String) {
        val v = value.trim()
        if (v.isNotEmpty()) {
            args.add(flag)
            args.add(v)
        }
    }

    private fun buildScanArgs(acct: String, o: ScanOptions): List<String> {
        val args = ArrayList<String>()
        args.add("scan")
        args.add("-a"); args.add(acct)
        args.add("-p"); args.add(o.protocol)
        args.add("-no-report")
        if (o.ipv6) args.add("-6")
        if (o.port > 0 && o.sweepPorts.isEmpty()) {
            args.add("-port"); args.add(o.port.toString())
        }
        if (o.timeoutSec > 0) { args.add("-timeout"); args.add(o.timeoutSec.toString()) }
        if (o.jobs > 0) { args.add("-tunnel-jobs"); args.add(o.jobs.toString()) }
        if (o.full) {
            args.add("-full")
        } else if (o.samplePerSubnet > 0) {
            args.add("-sample"); args.add(o.samplePerSubnet.toString())
        }
        appendCsv(args, "-target", o.customTarget)
        if (o.sweepPorts.isNotEmpty()) { args.add("-sweep-ports"); args.add(o.sweepPorts) }
        if (o.throughEndpoint.isNotEmpty()) {
            args.add("-through"); args.add(o.throughEndpoint)
            args.add("-inner-proto"); args.add(o.innerProtocol)
        }
        val pings = if (o.pingTarget.isNotEmpty() && o.tunnelPingCount <= 0) 10 else o.tunnelPingCount
        if (pings > 0) {
            args.add("-P")
            args.add("-tun-ping-count")
            args.add(pings.coerceAtLeast(3).toString())
        }
        appendCsv(args, "-ping-target", o.pingTarget)
        if (o.speedTest || o.bestBy == "speed") args.add("-speed")
        if (o.bestBy == "speed") { args.add("-best-by"); args.add("speed") }
        appendCsv(args, "-node", o.includeNodes)
        appendCsv(args, "-exclude-node", o.excludeNodes)
        appendCsv(args, "-country", o.includeCountries)
        appendCsv(args, "-exclude-country", o.excludeCountries)
        if (o.protocol == "awg" || o.protocol == "awg31") {
            if (o.awgJunkCount > 0) { args.add("-jc"); args.add(o.awgJunkCount.toString()) }
            if (o.awgJunkMin > 0) { args.add("-jmin"); args.add(o.awgJunkMin.toString()) }
            if (o.awgJunkMax > 0) { args.add("-jmax"); args.add(o.awgJunkMax.toString()) }
            if (o.awgAutoI1) {
                args.add("-gen-i1"); args.add(o.awgGenI1)
            } else if (o.awgI1.isNotEmpty()) {
                args.add("-i1"); args.add(o.awgI1)
            }
        }
        if (o.protocol == "masque" || o.protocol == "masque-h2") {
            appendCsv(args, "-masque-sni", o.masqueSni)
            if (o.masqueAttempts > 0) {
                args.add("-masque-attempts"); args.add(o.masqueAttempts.toString())
            }
        }
        args.add("-stream-json")
        return args
    }

    @Synchronized
    fun start(ctx: Context): String = start(ctx, "")

    @Synchronized
    fun start(ctx: Context, optionsJson: String): String =
        startWorker(ctx, "scan", emptyList(), parseOptions(optionsJson))

    @Synchronized
    fun startSni(ctx: Context, snisCsv: String): String = startSni(ctx, snisCsv, "")

    @Synchronized
    fun startSni(ctx: Context, snisCsv: String, optionsJson: String): String {
        val list = snisCsv.split(',', '\n')
            .map { it.trim() }
            .filter { it.isNotEmpty() && it.length <= 253 }
            .distinct()
        if (list.isEmpty()) {
            state = "error"
            error = "SNI list is empty"
            return status()
        }
        val base = if (optionsJson.isBlank()) lastOptions else parseOptions(optionsJson)
        return startWorker(ctx, "sni", list, base.copy(protocol = "masque-h2"))
    }

    private fun startWorker(
        ctx: Context,
        runMode: String,
        snis: List<String>,
        options: ScanOptions
    ): String {
        if (worker?.isAlive == true) return status()
        val bin = binary(ctx)
        if (!bin.exists()) {
            state = "error"
            error = "WarpScout binary is not installed for this ABI"
            return status()
        }
        synchronized(this) {
            state = "starting"
            mode = runMode
            phase = ""
            currentSni = ""
            done = 0
            total = 0
            error = ""
            best = ""
            proto = options.protocol
            totalCount = 0
            workingCount = 0
            hasResult = false
            endpoints = JSONArray()
            picks = JSONArray()
            torn = JSONArray()
            sniResults = JSONArray()
            lastOptions = options
        }
        worker = Thread({
            if (runMode == "sni") runSniScan(ctx, bin, snis, options) else runScan(ctx, bin, options)
        }, "warpscout-scan").also { it.start() }
        return status()
    }

    @Synchronized
    fun stop(): String {
        try { process?.destroy() } catch (_: Throwable) {}
        process = null
        if (state != "done" && state != "error") {
            if (endpoints.length() > 0 || sniResults.length() > 0) {
                hasResult = true
                state = "done"
            } else {
                state = "idle"
            }
        }
        phase = ""
        currentSni = ""
        return status()
    }

    @Synchronized
    fun status(): String {
        val o = JSONObject()
            .put("state", state)
            .put("mode", mode)
            .put("phase", phase)
            .put("current_sni", currentSni)
            .put("done", done)
            .put("total", total)
            .put("error", error)
            .put("best", best)
            .put("proto", proto)
            .put("total_count", totalCount)
            .put("working_count", workingCount)
            .put("has_result", hasResult)
            .put("endpoints", endpoints)
            .put("picks", picks)
            .put("torn", torn)
            .put("sni_results", sniResults)
        return o.toString()
    }

    private fun fail(msg: String) {
        state = "error"
        error = msg
    }

    /** Run `warpscout register` when the account file does not exist yet. */
    private fun ensureAccount(ctx: Context, bin: File): String? {
        val acct = account(ctx)
        if (acct.exists()) return null
        synchronized(this) { state = "registering" }
        val log = File(ctx.filesDir, "warpscout-register.log")
        val p = ProcessBuilder(bin.absolutePath, "register", "-a", acct.absolutePath)
            .redirectErrorStream(true)
            .redirectOutput(log)
            .start()
        val ok = p.waitFor(180, TimeUnit.SECONDS) && p.exitValue() == 0 && acct.exists()
        if (ok) return null
        val tail = runCatching { log.readText().takeLast(600) }.getOrDefault("")
        return "WarpScout register failed" + if (tail.isBlank()) "" else ": $tail"
    }

    private fun runScan(ctx: Context, bin: File, options: ScanOptions) {
        try {
            ensureAccount(ctx, bin)?.let { fail(it); return }
            synchronized(this) {
                state = "scanning"
                phase = ""
                done = 0
                total = 0
                error = ""
                endpoints = JSONArray()
                picks = JSONArray()
                torn = JSONArray()
                best = ""
                proto = options.protocol
                totalCount = 0
                workingCount = 0
                hasResult = false
            }
            val acct = account(ctx)
            val errLog = File(ctx.filesDir, "warpscout-scan.log")
            val cmd = ArrayList<String>()
            cmd.add(bin.absolutePath)
            cmd.addAll(buildScanArgs(acct.absolutePath, options))
            val p = ProcessBuilder(cmd).redirectError(errLog).start()
            process = p
            p.inputStream.bufferedReader().useLines { lines ->
                for (line in lines) {
                    if (state == "idle" || state == "stopped") break
                    handleLine(line)
                }
            }
            val rc = p.waitFor()
            synchronized(this) {
                process = null
                if (state != "done" && state != "error") {
                    if (rc != 0) {
                        val tail = runCatching { errLog.readText().takeLast(600) }.getOrDefault("")
                        fail("WarpScout exited with $rc" + if (tail.isBlank()) "" else ": $tail")
                    } else {
                        state = "done"
                    }
                }
            }
        } catch (t: Throwable) {
            Log.e(TAG, "scan failed", t)
            synchronized(this) { fail(t.message ?: "WarpScout scan failed") }
        }
    }

    /** Sequentially test MASQUE H2 with every SNI from the list. */
    private fun runSniScan(ctx: Context, bin: File, snis: List<String>, options: ScanOptions) {
        try {
            ensureAccount(ctx, bin)?.let { fail(it); return }
            val acct = account(ctx)
            val collected = mutableListOf<JSONObject>()
            for ((idx, sni) in snis.withIndex()) {
                if (state == "idle" || state == "stopped") return
                synchronized(this) {
                    state = "scanning"
                    phase = "SNI ${idx + 1}/${snis.size}"
                    currentSni = sni
                    done = 0
                    total = 0
                }
                val errLog = File(ctx.filesDir, "warpscout-sni.log")
                val args = ArrayList<String>()
                args.add(bin.absolutePath)
                args.add("scan")
                args.add("-a"); args.add(acct.absolutePath)
                args.add("-p"); args.add("masque-h2")
                args.add("-masque-sni"); args.add(sni)
                args.add("-masque-attempts"); args.add(options.masqueAttempts.toString())
                args.add("-tunnel-jobs"); args.add(options.jobs.toString())
                args.add("-no-report")
                args.add("-stream-json")
                val p = ProcessBuilder(args).redirectError(errLog).start()
                process = p
                var working = 0
                var tot = 0
                var bestEp = ""
                var gotDone = false
                var bestObj: JSONObject? = null
                p.inputStream.bufferedReader().useLines { lines ->
                    for (line in lines) {
                        if (state == "idle" || state == "stopped") break
                        val parsed = parseJsonLine(line) ?: continue
                        when (parsed.optString("event")) {
                            "progress" -> synchronized(this) {
                                done = parsed.optInt("done")
                                total = parsed.optInt("total")
                            }
                            "done" -> {
                                val r = parsed.optJSONObject("result") ?: continue
                                gotDone = true
                                working = r.optInt("working_count")
                                tot = r.optInt("total")
                                bestEp = r.optString("best")
                                val workingArr = r.optJSONArray("working")
                                val bestIp = bestEp.substringBeforeLast(':', "")
                                val bestPort = bestEp.substringAfterLast(':', "")
                                var chosen: JSONObject? = null
                                if (workingArr != null) {
                                    for (i in 0 until workingArr.length()) {
                                        val ep = workingArr.optJSONObject(i) ?: continue
                                        if (ep.optString("endpoint") == bestEp) {
                                            chosen = ep
                                            break
                                        }
                                    }
                                    if (chosen == null && workingArr.length() > 0) {
                                        chosen = workingArr.optJSONObject(0)
                                    }
                                }
                                bestObj = chosen
                                val res = JSONObject()
                                    .put("sni", sni)
                                    .put("working", working)
                                    .put("total", tot)
                                    .put("best", bestEp)
                                    .put("best_ip", bestIp)
                                    .put("best_port", bestPort)
                                    .put("ok", working > 0)
                                if (chosen != null) copyEndpointDetails(chosen, res)
                                collected.add(res)
                                synchronized(this) {
                                    best = bestEp
                                }
                            }
                            "error" -> synchronized(this) { error = parsed.optString("error") }
                        }
                    }
                }
                val rc = p.waitFor()
                process = null
                if (!gotDone) {
                    val tail = runCatching { errLog.readText().takeLast(400) }.getOrDefault("")
                    collected.add(
                        JSONObject()
                            .put("sni", sni)
                            .put("working", 0)
                            .put("total", 0)
                            .put("best", "")
                            .put("best_ip", "")
                            .put("best_port", "")
                            .put("ok", false)
                            .put("error", if (rc != 0) "exit $rc" + if (tail.isBlank()) "" else ": $tail" else "no result")
                    )
                }
            }
            collected.sortWith(compareByDescending<JSONObject> { it.optInt("working") }
                .thenByDescending { it.optInt("total") })
            synchronized(this) {
                val arr = JSONArray()
                for (r in collected) arr.put(r)
                sniResults = arr
                proto = "masque-h2"
                hasResult = collected.isNotEmpty()
                val bestSni = collected.firstOrNull { it.optInt("working") > 0 }
                if (bestSni != null) {
                    best = bestSni.optString("best")
                    workingCount = bestSni.optInt("working")
                    totalCount = bestSni.optInt("total")
                }
                phase = ""
                currentSni = ""
                if (state != "idle" && state != "stopped") state = "done"
            }
        } catch (t: Throwable) {
            Log.e(TAG, "sni scan failed", t)
            synchronized(this) { fail(t.message ?: "WarpScout SNI scan failed") }
        }
    }

    private fun copyEndpointDetails(src: JSONObject, dst: JSONObject) {
        for (key in listOf("endpoint", "node", "node_city", "node_country", "seen_as",
            "ping_ms", "tun_ping_ms", "loss_pct", "speed_mbps", "measured", "torn")) {
            if (src.has(key) && !src.isNull(key)) dst.put(key, src.get(key))
        }
    }

    private fun parseJsonLine(line: String): JSONObject? {
        val trimmed = line.trim()
        if (trimmed.isEmpty() || !trimmed.startsWith("{")) return null
        return try { JSONObject(trimmed) } catch (_: Throwable) { null }
    }

    private fun copyEndpoints(arr: JSONArray?): JSONArray {
        val out = JSONArray()
        if (arr != null) {
            for (i in 0 until arr.length()) {
                arr.optJSONObject(i)?.let { out.put(it) }
            }
        }
        return out
    }

    private fun handleLine(line: String) {
        val e = parseJsonLine(line) ?: return
        try {
            when (e.optString("event")) {
                "progress" -> synchronized(this) {
                    phase = e.optString("phase")
                    done = e.optInt("done")
                    total = e.optInt("total")
                }
                "endpoint" -> {
                    val ep = e.optJSONObject("endpoint") ?: return
                    synchronized(this) { addEndpoint(ep) }
                }
                "done" -> {
                    val r = e.optJSONObject("result") ?: return
                    synchronized(this) {
                        proto = r.optString("proto", proto)
                        totalCount = r.optInt("total")
                        workingCount = r.optInt("working_count")
                        best = r.optString("best", "")
                        val working = r.optJSONArray("working")
                        endpoints = copyEndpoints(working)
                        picks = copyEndpoints(r.optJSONArray("picks"))
                        torn = copyEndpoints(r.optJSONArray("torn"))
                        hasResult = true
                        done = total
                        state = "done"
                    }
                }
                "error" -> synchronized(this) { error = e.optString("error") }
            }
        } catch (_: Throwable) {
            // Ignore a malformed stream line.
        }
    }

    /** Must be called under synchronized(this). */
    private fun addEndpoint(ep: JSONObject) {
        val name = ep.optString("endpoint")
        if (name.isEmpty()) return
        for (i in 0 until endpoints.length()) {
            if (endpoints.optJSONObject(i)?.optString("endpoint") == name) {
                endpoints.put(i, ep)
                return
            }
        }
        endpoints.put(ep)
    }

    private fun parseAccount(ctx: Context): JSONObject? = try {
        val acct = account(ctx)
        if (!acct.exists()) null else JSONObject(acct.readText())
    } catch (_: Throwable) {
        null
    }

    private fun pemToBase64(pem: String): String =
        pem.replace("-----BEGIN PUBLIC KEY-----", "")
            .replace("-----END PUBLIC KEY-----", "")
            .replace(Regex("\\s+"), "")
            .trim()

    private fun renderMasqueNode(
        ctx: Context,
        ip: String,
        port: String,
        o: ScanOptions
    ): JSONObject {
        val out = JSONObject()
        val account = parseAccount(ctx) ?: return out.put("error", "WarpScout account not registered yet")
        val m = account.optJSONObject("masque") ?: return out.put("error", "WarpScout account has no MASQUE device")
        val priv = m.optString("private_key", "").trim()
        val peerRaw = m.optString("peer_public_key", "").trim()
        val pub = pemToBase64(peerRaw)
        val ipv4 = m.optString("ipv4", "").trim()
        val ipv6 = m.optString("ipv6", "").trim()
        if (priv.isEmpty() || pub.isEmpty() || ipv4.isEmpty()) {
            return out.put("error", "WarpScout account has incomplete MASQUE credentials")
        }
        val portNum = port.toIntOrNull() ?: return out.put("error", "Port is invalid")
        val sni = o.masqueSni.ifBlank { "www.cloudflare.com" }
        val node = JSONObject()
            .put("type", "masque")
            .put("tag", "WarpScout $ip:$portNum")
            .put("server", ip)
            .put("server_port", portNum)
            .put("profile", "cloudflare")
            .put("vhttp", if (o.protocol == "masque-h2") "h2" else "h3")
            .put("private_key", priv)
            .put("public_key", pub)
            .put("ip", ipv4)
        if (ipv6.isNotEmpty()) node.put("ipv6", ipv6)
        if (o.mtu > 0) node.put("mtu", o.mtu)
        node.put("tls", JSONObject().put("server_name", sni))
        return out.put("ok", true)
            .put("format", "masque-json")
            .put("protocol", o.protocol)
            .put("config", node.toString())
    }

    private fun renderPlainWireguard(ctx: Context, ip: String, port: String): String? {
        val account = parseAccount(ctx) ?: return null
        val priv = account.optString("private_key", "").trim()
        val pub = account.optString("peer_public_key", "").trim()
        val ipv4 = account.optString("ipv4", "").trim()
        if (priv.isEmpty() || pub.isEmpty() || ipv4.isEmpty()) return null
        val addr = if (ipv4.contains("/")) ipv4 else "$ipv4/32"
        return buildString {
            appendLine("[Interface]")
            appendLine("PrivateKey = $priv")
            appendLine("Address = $addr")
            appendLine("DNS = 1.1.1.1, 1.0.0.1")
            appendLine()
            appendLine("[Peer]")
            appendLine("PublicKey = $pub")
            appendLine("Endpoint = $ip:$port")
            appendLine("AllowedIPs = 0.0.0.0/0")
            appendLine("PersistentKeepalive = 25")
        }
    }

    private fun runConfigCli(
        ctx: Context,
        bin: File,
        acct: File,
        proto: String,
        ip: String,
        port: String,
        o: ScanOptions
    ): String {
        val errLog = File(ctx.filesDir, "warpscout-config.log")
        val args = ArrayList<String>()
        args.add(bin.absolutePath)
        args.add("scan")
        args.add("-a"); args.add(acct.absolutePath)
        args.add("-p"); args.add(proto)
        args.add("-target"); args.add(ip)
        args.add("-port"); args.add(port)
        args.add("-conf"); args.add("-")
        args.add("-no-report")
        if (o.timeoutSec > 0) { args.add("-timeout"); args.add(o.timeoutSec.toString()) }
        if (o.jobs > 0) { args.add("-tunnel-jobs"); args.add(o.jobs.toString()) }
        if (o.mtu > 0) { args.add("-mtu"); args.add(o.mtu.toString()) }
        if (o.dns.isNotEmpty()) { args.add("-dns"); args.add(o.dns) }
        if (proto == "awg" || proto == "awg31") {
            if (o.awgJunkCount > 0) { args.add("-jc"); args.add(o.awgJunkCount.toString()) }
            if (o.awgJunkMin > 0) { args.add("-jmin"); args.add(o.awgJunkMin.toString()) }
            if (o.awgJunkMax > 0) { args.add("-jmax"); args.add(o.awgJunkMax.toString()) }
            if (o.awgAutoI1) {
                args.add("-gen-i1"); args.add(o.awgGenI1)
            } else if (o.awgI1.isNotEmpty()) {
                args.add("-i1"); args.add(o.awgI1)
            }
        }
        val p = ProcessBuilder(args).redirectError(errLog).start()
        val finished = p.waitFor(120, TimeUnit.SECONDS)
        if (!finished) {
            try { p.destroy() } catch (_: Throwable) {}
            return ""
        }
        val cfg = runCatching { p.inputStream.bufferedReader().use { it.readText() } }.getOrDefault("")
        if (p.exitValue() == 0 && cfg.contains("[Interface]") && cfg.contains("[Peer]")) return cfg
        return ""
    }

    /** Generate a config for the selected endpoint (INI for WG/AWG, sing-box JSON for MASQUE). */
    @Synchronized
    fun config(ctx: Context, ip: String, port: String): String = config(ctx, ip, port, "")

    @Synchronized
    fun config(ctx: Context, ip: String, port: String, optionsJson: String): String {
        val out = JSONObject()
        try {
            val bin = binary(ctx)
            val acct = account(ctx)
            if (!bin.exists()) return out.put("error", "WarpScout binary is not installed").toString()
            if (!acct.exists()) return out.put("error", "WarpScout account not registered yet").toString()
            if (ip.isBlank() || port.isBlank()) return out.put("error", "Endpoint is empty").toString()
            if (port.toIntOrNull() == null) return out.put("error", "Port is invalid").toString()
            val o = parseOptions(optionsJson).let {
                if (optionsJson.isBlank()) lastOptions else it
            }
            val proto = o.protocol.ifBlank { "awg" }
            if (proto == "masque" || proto == "masque-h2") {
                return renderMasqueNode(ctx, ip, port, o).toString()
            }
            val tries = when (proto) {
                "awg31" -> listOf("awg31", "awg", "wg")
                "awg" -> listOf("awg", "wg")
                else -> listOf("wg")
            }
            for (p in tries) {
                val cfg = runConfigCli(ctx, bin, acct, p, ip, port, o)
                if (cfg.isNotBlank()) {
                    return out.put("ok", true)
                        .put("format", "ini")
                        .put("protocol", p)
                        .put("config", cfg)
                        .toString()
                }
            }
            val fallback = renderPlainWireguard(ctx, ip, port)
            if (!fallback.isNullOrBlank()) {
                return out.put("ok", true)
                    .put("format", "ini")
                    .put("protocol", "wg")
                    .put("fallback", true)
                    .put("config", fallback)
                    .toString()
            }
            val tail = runCatching {
                File(ctx.filesDir, "warpscout-config.log").readText().takeLast(500)
            }.getOrDefault("")
            return out.put("error", "WarpScout config failed" + if (tail.isBlank()) "" else ": $tail").toString()
        } catch (t: Throwable) {
            out.put("error", t.message ?: "WarpScout config failed")
        }
        return out.toString()
    }
}
