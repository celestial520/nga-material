package com.nga.material.nga_material.core

import java.io.PrintWriter
import java.io.StringWriter

/** 单条诊断日志。id 单调递增，便于排序与定位。 */
data class LogEntry(
    val id: Long,
    val timestampMs: Long,
    val level: String,
    val tag: String,
    val message: String,
    val detail: String = "",
)

/**
 * 线程安全的内存环形缓冲日志（上限 [MAX_ENTRIES] 条）。
 * - 仅驻留内存，不落盘；
 * - 写入超过上限时按 FIFO 淘汰最旧记录；
 * - 自动脱敏 Cookie / Authorization，避免泄露登录凭证；
 * - 供网络异常 / 非 2xx 响应接入，便于在「诊断日志」页统一查看与复制。
 */
object AppLogger {
    const val MAX_ENTRIES = 200
    private const val MAX_DETAIL_LENGTH = 1500

    private val lock = Any()
    private val buffer = ArrayDeque<LogEntry>()
    private var nextId = 0L

    fun log(level: String, tag: String, message: String, detail: String = "") {
        val safeMessage = sanitizeSecrets(message)
        val safeDetail = sanitizeSecrets(detail)
            .let { if (it.length > MAX_DETAIL_LENGTH) it.take(MAX_DETAIL_LENGTH) + "…[truncated]" else it }
        synchronized(lock) {
            buffer.addLast(
                LogEntry(
                    id = nextId++,
                    timestampMs = System.currentTimeMillis(),
                    level = level,
                    tag = tag,
                    message = safeMessage,
                    detail = safeDetail,
                )
            )
            while (buffer.size > MAX_ENTRIES) buffer.removeFirst()
        }
    }

    fun info(tag: String, message: String, detail: String = "") = log("INFO", tag, message, detail)
    fun warn(tag: String, message: String, detail: String = "") = log("WARN", tag, message, detail)

    /** 记录异常，自动附带堆栈到 detail。 */
    fun error(tag: String, message: String, throwable: Throwable? = null) {
        val detail = throwable?.let {
            StringWriter().use { sw ->
                it.printStackTrace(PrintWriter(sw))
                sw.toString()
            }
        }.orEmpty()
        log("ERROR", tag, message, detail)
    }

    /** 快照：按写入顺序（旧→新）返回。 */
    fun entries(): List<LogEntry> = synchronized(lock) { buffer.toList() }

    /** 导出为可复制文本，最新在前。 */
    fun exportAll(): String = synchronized(lock) {
        val sb = StringBuilder()
        sb.append("NGA Material 诊断日志 (${buffer.size}/$MAX_ENTRIES, 最新在前):\n")
        for (entry in buffer.asReversed()) {
            sb.append(formatEntry(entry)).append('\n')
        }
        sb.toString().trimEnd()
    }

    fun clear() = synchronized(lock) { buffer.clear() }

    fun formatEntry(entry: LogEntry): String = buildString {
        append('[').append(entry.level).append("][").append(entry.tag).append("] ")
            .append(entry.message)
        if (entry.detail.isNotEmpty()) append('\n').append("  ").append(entry.detail)
    }

    /** 脱敏 NGA 会话 Cookie 与鉴权头。 */
    fun sanitizeSecrets(raw: String): String = raw
        .replace(Regex("(ngaPassportCid|ngaPassportUid)=[^;\\s&]+")) { m -> "${m.groupValues[1]}=***" }
        .replace(Regex("(Cookie|Authorization)\\s*:\\s*[^\\r\\n]+", RegexOption.IGNORE_CASE)) { m -> "${m.groupValues[1]}: ***" }
}
