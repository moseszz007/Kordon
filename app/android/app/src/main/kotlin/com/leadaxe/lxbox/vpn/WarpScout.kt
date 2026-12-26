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
 * execute it from nativeLibraryDir. The scanner runs in the background and
 * streams newline-delimited JSON (-stream-json); Flutter polls status().
 */
object WarpScout {
    private const val TAG = "WarpScout"

    @Volatile private var state = "idle"
    @Volatile private var mode = "scan"
    @Volatile private var phase = ""
    @Volatile private var currentSni = ""
    @Volatile private var done = 0
    @Volatile private var total = 0
    @Volatile private var error = ""
    @Volatile private var best = ""
    private var endpoints = JSONArray()
    private var sniResults = JSONArray()
    private var process: Process? = null
    private var worker: Thread? = null

    private fun binary(ctx: Context) =
        File(ctx.applicationInfo.nativeLibraryDir, "libwarpscout.so")

    private fun account(ctx: Context) = File(ctx.filesDir, "warpscout-account.json")

    @Synchronized
    fun start(ctx: Context): String = startWorker(ctx, "scan", emptyList())

    @Synchronized
    fun startSni(ctx: Context, snisCsv: String): String {
        val list = snisCsv.split(',', '\n')
            .map { it.trim() }
            .filter { it.isNotEmpty() && it.length <= 253 }
            .distinct()
        if (list.isEmpty()) {
            state = "error"
            error = "SNI list is empty"
            return status()
        }
        return startWorker(ctx, "sni", list)
    }

    private fun startWorker(ctx: Context, runMode: String, snis: List<String>): String {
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
            endpoints = JSONArray()
            sniResults = JSONArray()
        }
        worker = Thread({
            if (runMode == "sni") runSniScan(ctx, bin, snis) else runScan(ctx, bin)
        }, "warpscout-scan").also { it.start() }
        return status()
    }

    @Synchronized
    fun stop(): String {
        try { process?.destroy() } catch (_: Throwable) {}
        process = null
        state = "idle"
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
            .put("endpoints", endpoints)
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

    private fun runScan(ctx: Context, bin: File) {
        try {
            ensureAccount(ctx, bin)?.let { fail(it); return }
            synchronized(this) {
                state = "scanning"
                phase = ""
                done = 0
                total = 0
                error = ""
                endpoints = JSONArray()
                best = ""
            }
            val acct = account(ctx)
            val errLog = File(ctx.filesDir, "warpscout-scan.log")
            val p = ProcessBuilder(
                bin.absolutePath, "scan",
                "-a", acct.absolutePath,
                "-p", "awg",
                "-P",
                "-exclude-node", "DME",
                "-stream-json",
            ).redirectError(errLog).start()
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
                if (state != "done") {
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
    private fun runSniScan(ctx: Context, bin: File, snis: List<String>) {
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
                val p = ProcessBuilder(
                    bin.absolutePath, "scan",
                    "-a", acct.absolutePath,
                    "-p", "masque-h2",
                    "-masque-sni", sni,
                    "-stream-json",
                ).redirectError(errLog).start()
                process = p
                var working = 0
                var tot = 0
                var bestEp = ""
                var gotDone = false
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
                                val res = JSONObject()
                                    .put("sni", sni)
                                    .put("working", working)
                                    .put("total", tot)
                                    .put("best", bestEp)
                                    .put("best_ip", bestIp)
                                    .put("best_port", bestPort)
                                    .put("ok", working > 0)
                                collected.add(res)
                                synchronized(this) {
                                    // working endpoints of this SNI are also useful for the config picker
                                    if (workingArr != null && workingArr.length() > 0) {
                                        endpoints = JSONArray()
                                        for (i in 0 until workingArr.length()) {
                                            workingArr.optJSONObject(i)?.let { addEndpoint(it) }
                                        }
                                    }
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
                phase = ""
                currentSni = ""
                if (state != "idle" && state != "stopped") state = "done"
            }
        } catch (t: Throwable) {
            Log.e(TAG, "sni scan failed", t)
            synchronized(this) { fail(t.message ?: "WarpScout SNI scan failed") }
        }
    }

    private fun parseJsonLine(line: String): JSONObject? {
        val trimmed = line.trim()
        if (trimmed.isEmpty() || !trimmed.startsWith("{")) return null
        return try { JSONObject(trimmed) } catch (_: Throwable) { null }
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
                    val working = r.optJSONArray("working")
                    synchronized(this) {
                        if (working != null && working.length() > 0) {
                            endpoints = JSONArray()
                            for (i in 0 until working.length()) working.optJSONObject(i)?.let { addEndpoint(it) }
                        }
                        best = r.optString("best", "")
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

    /** Generate a native AmneziaWG config for the selected endpoint. */
    @Synchronized
    fun config(ctx: Context, ip: String, port: String): String {
        val out = JSONObject()
        try {
            val bin = binary(ctx)
            val acct = account(ctx)
            if (!bin.exists()) return out.put("error", "WarpScout binary is not installed").toString()
            if (!acct.exists()) return out.put("error", "WarpScout account not registered yet").toString()
            if (ip.isBlank() || port.isBlank()) return out.put("error", "Endpoint is empty").toString()
            val errLog = File(ctx.filesDir, "warpscout-config.log")
            val p = ProcessBuilder(
                bin.absolutePath, "scan",
                "-a", acct.absolutePath,
                "-p", "awg",
                "-target", ip,
                "-port", port,
                "-conf", "-",
            ).redirectError(errLog).start()
            val cfg = p.inputStream.bufferedReader().use { it.readText() }
            val rc = p.waitFor(90, TimeUnit.SECONDS)
            if (!rc || p.exitValue() != 0 || cfg.isBlank()) {
                val tail = runCatching { errLog.readText().takeLast(500) }.getOrDefault("")
                return out.put("error", "WarpScout config failed" + if (tail.isBlank()) "" else ": $tail").toString()
            }
            out.put("ok", true).put("config", cfg)
        } catch (t: Throwable) {
            out.put("error", t.message ?: "WarpScout config failed")
        }
        return out.toString()
    }
}
