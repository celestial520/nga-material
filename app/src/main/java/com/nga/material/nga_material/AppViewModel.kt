package com.nga.material.nga_material

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.nga.material.nga_material.core.ApkInstaller
import com.nga.material.nga_material.core.AppIconManager
import com.nga.material.nga_material.core.DownloadMirror
import com.nga.material.nga_material.core.nga.NameUtils
import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.core.backup.BackupPayload
import com.nga.material.nga_material.core.backup.BackupService
import com.nga.material.nga_material.data.Account
import com.nga.material.nga_material.data.AppReleaseInfo
import com.nga.material.nga_material.data.AppSettings
import com.nga.material.nga_material.data.AppStorage
import com.nga.material.nga_material.data.BlockedTopicRule
import com.nga.material.nga_material.data.Forum
import com.nga.material.nga_material.data.SavedTopicRecord
import com.nga.material.nga_material.data.TopicDetailData
import com.nga.material.nga_material.data.TopicHistory
import com.nga.material.nga_material.data.repositories.ForumRepository
import com.nga.material.nga_material.data.repositories.MessageRepository
import com.nga.material.nga_material.data.repositories.TopicRepository
import com.nga.material.nga_material.data.repositories.UpdateRepository
import com.nga.material.nga_material.data.repositories.UserRepository
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import java.time.Instant
import java.time.LocalDate

/** 编辑已发表帖子/回复的草稿。pid=0 表示主楼（可改标题），否则为回复楼层。 */
data class EditingPostDraft(
    val tid: Int,
    val fid: Int,
    val pid: Int,
    val subject: String,
    val content: String,
)

class AppViewModel(application: Application) : AndroidViewModel(application) {
    private val app = application
    val storage = AppStorage(app)

    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    var settings by mutableStateOf(AppSettings())
        private set
    var settingsLoaded by mutableStateOf(false)
        private set

    var accounts by mutableStateOf<List<Account>>(emptyList())
        private set

    var favouriteForums by mutableStateOf<List<Forum>>(emptyList())
        private set

    var history by mutableStateOf<List<TopicHistory>>(emptyList())
        private set

    var savedTopics by mutableStateOf<List<SavedTopicRecord>>(emptyList())
        private set

    /** 从离线记录进入阅读时临时覆盖网络详情。 */
    var offlineOverride by mutableStateOf<List<TopicDetailData>?>(null)
    /** 发帖/回复页预填的引用文本。 */
    var pendingQuote by mutableStateOf("")
    /** 待编辑的帖子/回复草稿；PublishScreen 检测非空且 tid 匹配时进入编辑模式。 */
    var editingPost by mutableStateOf<EditingPostDraft?>(null)

    var unreadCount by mutableStateOf(0)
    var checkingUpdate by mutableStateOf(false)
        private set
    var latestRelease by mutableStateOf<AppReleaseInfo?>(null)
    var showUpdateDialog by mutableStateOf(false)
    var updateDownloading by mutableStateOf(false)
        private set
    var updateProgress by mutableStateOf(0f)
        private set
    var updateDownloadedBytes by mutableStateOf(0L)
        private set
    var updateTotalBytes by mutableStateOf(0L)
        private set
    var updateSpeedBytesPerSec by mutableStateOf(0L)
        private set
    var updateStatus by mutableStateOf<String?>(null)
    var downloadedApkFile by mutableStateOf<java.io.File?>(null)
        private set
    var needsInstallPermission by mutableStateOf(false)
        private set

    private var downloadJob: Job? = null
    private var startupDone = false

    private val _events = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val events: SharedFlow<String> = _events

    val defaultAccount: Account?
        get() = accounts.firstOrNull { it.isDefault } ?: accounts.firstOrNull()

    private val client = NgaHttpClient(
        baseUrlProvider = { com.nga.material.nga_material.core.NgaPresets.baseUrl(settings.baseUrlPreset) },
        accountProvider = { defaultAccount },
        userAgentProvider = { com.nga.material.nga_material.core.NgaPresets.userAgent(settings.userAgentPreset) },
    )

    val forumRepo = ForumRepository(client, storage)
    val topicRepo = TopicRepository(client)
    val messageRepo = MessageRepository(client)
    val userRepo = UserRepository(client)
    val updateRepo = UpdateRepository(app)

    val isLoggedIn: Boolean get() = defaultAccount != null

    init {
        viewModelScope.launch {
            settings = storage.settingsFlow.first()
            AppIconManager.reconcileAliasOnUpgrade(app)
            accounts = storage.loadAccounts()
            // 清洗旧版本遗留的 URL 编码用户名（如 %D4%F8%BE%AD...）
            val cleaned = accounts.map { acc ->
                if (acc.username.contains('%')) {
                    acc.copy(username = NameUtils.decodeCookieUsername(acc.username))
                } else acc
            }
            if (cleaned != accounts) {
                accounts = cleaned
                storage.saveAccounts(cleaned)
            }
            favouriteForums = forumRepo.loadFavouriteForums()
            history = storage.loadHistory()
            savedTopics = storage.loadSavedTopics()
            cleanupExpiredBlockedTopics()
            settingsLoaded = true
        }
    }

    fun emit(message: String) {
        _events.tryEmit(message)
    }

    // ---------------- 设置 ----------------

    fun updateSettings(transform: (AppSettings) -> AppSettings) {
        val old = settings
        val next = transform(old)
        settings = next
        viewModelScope.launch { storage.saveSettings(next) }
        if (next.appIconStyle != old.appIconStyle) {
            AppIconManager.setAppIcon(app, next.appIconStyle)
        }
    }

    fun setThemeMode(value: Int) = updateSettings { it.copy(themeMode = value.coerceIn(0, 2)) }
    fun setColorPreset(value: Int) = updateSettings { it.copy(colorPreset = value.coerceIn(0, 2)) }
    fun setBaseUrlPreset(key: String) = updateSettings { it.copy(baseUrlPreset = key) }
    fun setUserAgentPreset(key: String) = updateSettings { it.copy(userAgentPreset = key) }
    fun setFontScale(value: Double) = updateSettings { it.copy(fontScale = value.coerceIn(0.85, 1.45)) }
    fun setListFontScale(value: Double) = updateSettings { it.copy(listFontScale = value.coerceIn(0.85, 1.45)) }
    fun setLineHeight(value: Double) = updateSettings { it.copy(lineHeight = value.coerceIn(1.2, 1.9)) }
    fun setDownloadMirror(name: String) = updateSettings { it.copy(downloadMirror = name) }
    fun setAutoCheckIn(enabled: Boolean) = updateSettings { it.copy(autoCheckIn = enabled) }
    fun setAutoCheckUpdate(enabled: Boolean) = updateSettings { it.copy(autoCheckUpdate = enabled) }
    fun setThreadReadMode(mode: String) = updateSettings { it.copy(threadReadMode = if (mode == "tree") "tree" else "list") }
    fun setDefaultReadStyle(mode: String) = updateSettings { it.copy(defaultReadStyle = if (mode == "tree") "tree" else "list") }

    fun setAppIcon(styleId: String) {
        val ok = AppIconManager.setAppIcon(app, styleId)
        if (ok) {
            updateSettings { it.copy(appIconStyle = styleId) }
            emit("桌面图标已切换")
        } else {
            emit("图标切换失败")
        }
    }

    fun addBlockUser(uid: String) {
        val v = uid.trim()
        if (v.isEmpty()) return
        updateSettings { it.copy(blockUsers = it.blockUsers + v) }
    }

    fun removeBlockUser(uid: String) {
        updateSettings { it.copy(blockUsers = it.blockUsers - uid) }
    }

    fun addBlockWord(word: String) {
        val v = word.trim()
        if (v.isEmpty()) return
        updateSettings { it.copy(blockWords = it.blockWords + v) }
    }

    fun removeBlockWord(word: String) {
        updateSettings { it.copy(blockWords = it.blockWords - word) }
    }

    /** 从云端拉取黑名单并合并到本地设置。 */
    fun pullBlockListFromCloud() {
        if (defaultAccount == null) {
            emit("请先登录账号")
            return
        }
        viewModelScope.launch {
            runCatchingCancellableCompat { userRepo.getBlockInfo() }
                .onSuccess { info ->
                    updateSettings { s ->
                        s.copy(
                            blockUsers = (s.blockUsers + info.blockUserList).toSet(),
                            blockWords = (s.blockWords + info.blockWordList).toSet(),
                        )
                    }
                    emit("已从云端拉取黑名单（用户 ${info.blockUserList.size} · 词 ${info.blockWordList.size}）")
                }
                .onFailure { emit("拉取黑名单失败：${it.message}") }
        }
    }

    /** 把本地黑名单同步到云端。 */
    fun pushBlockListToCloud() {
        if (defaultAccount == null) {
            emit("请先登录账号")
            return
        }
        viewModelScope.launch {
            val s = settings
            val info = com.nga.material.nga_material.data.BlockInfoData(
                blockUserList = s.blockUsers.toList(),
                blockWordList = s.blockWords.toList(),
            )
            runCatchingCancellableCompat { userRepo.setBlockInfo(info) }
                .onSuccess { emit("黑名单已同步到云端") }
                .onFailure { emit("同步黑名单失败：${it.message}") }
        }
    }

    private inline fun <T> runCatchingCancellableCompat(block: () -> T): Result<T> =
        com.nga.material.nga_material.core.runCatchingCancellable(block)

    fun setFollowedUser(uid: String, name: String, followed: Boolean) {
        updateSettings {
            val map = it.followedUsers.toMutableMap()
            if (followed) map[uid] = name else map.remove(uid)
            it.copy(followedUsers = map)
        }
    }

    fun setUserNote(uid: String, note: String) {
        updateSettings {
            val map = it.userNotes.toMutableMap()
            val trimmed = note.trim()
            if (trimmed.isEmpty()) map.remove(uid) else map[uid] = trimmed
            it.copy(userNotes = map)
        }
    }

    fun addBlockedTopic(
        tid: Int,
        subject: String,
        mode: String,
        durationMs: Long = 7L * 24 * 3600 * 1000,
    ) {
        val now = System.currentTimeMillis()
        val rule = BlockedTopicRule(
            tid = tid,
            subject = subject,
            mode = if (mode == "hide") "hide" else "collapse",
            createdAtMs = now,
            expireAtMs = if (durationMs <= 0L) 0L else now + durationMs,
        )
        updateSettings { s ->
            s.copy(blockedTopics = (s.blockedTopics.filter { it.tid != tid } + rule).takeLast(200))
        }
    }

    fun removeBlockedTopic(tid: Int) {
        updateSettings { s -> s.copy(blockedTopics = s.blockedTopics.filter { it.tid != tid }) }
    }

    private fun cleanupExpiredBlockedTopics() {
        val now = System.currentTimeMillis()
        val active = settings.blockedTopics.filter { it.expireAtMs == 0L || it.expireAtMs > now }
        if (active.size != settings.blockedTopics.size) {
            updateSettings { it.copy(blockedTopics = active) }
        }
    }

    // ---------------- 账号 ----------------

    fun saveLogin(uid: String, cid: String, username: String) {
        if (uid.isBlank() || cid.isBlank()) {
            emit("登录信息不完整")
            return
        }
        viewModelScope.launch {
            val name = username.ifBlank { "UID $uid" }
            val next = accounts.filter { it.uid != uid }
                .map { it.copy(isDefault = false) } + Account(uid, cid, name, true)
            accounts = next
            storage.saveAccounts(next)
            emit("登录成功：$name")
            refreshAccountProfile(uid)
            syncFavouriteForumsFromCloud(silent = true)
        }
    }

    /** 登录/启动后按 UID 拉取真实用户名与头像并落盘，失败静默。 */
    private fun refreshAccountProfile(uid: String) {
        viewModelScope.launch {
            val info = runCatching { userRepo.getUserInfo(uid) }.getOrNull() ?: return@launch
            val current = accounts.firstOrNull { it.uid == uid } ?: return@launch
            val refreshedName = info.username.trim()
                .takeIf { it.isNotEmpty() && !it.startsWith("UID ") }
                ?.let { NameUtils.formatDisplayName(it) }
            val updated = current.copy(
                username = refreshedName ?: current.username,
                avatarUrl = info.avatarUrl?.takeIf { it.isNotBlank() } ?: current.avatarUrl,
            )
            if (updated != current) {
                accounts = accounts.map { if (it.uid == uid) updated else it }
                storage.saveAccounts(accounts)
            }
        }
    }

    fun importCookies(raw: String) {
        var uid: String? = null
        var cid: String? = null
        var uname: String? = null
        for (part in raw.split(";")) {
            val idx = part.indexOf('=')
            if (idx <= 0) continue
            val key = part.substring(0, idx).trim()
            val value = part.substring(idx + 1).trim()
            when (key) {
                "ngaPassportUid" -> uid = value
                "ngaPassportCid" -> cid = value
                "ngaPassportUrlencodedUname" -> uname = NameUtils.decodeCookieUsername(value)
            }
        }
        if (uid.isNullOrBlank() || cid.isNullOrBlank()) {
            emit("Cookies 缺少 ngaPassportUid 或 ngaPassportCid")
            return
        }
        saveLogin(uid, cid, uname ?: "")
    }

    fun switchAccount(uid: String) {
        viewModelScope.launch {
            val next = accounts.map { it.copy(isDefault = it.uid == uid) }
            accounts = next
            storage.saveAccounts(next)
            emit("已切换账号")
            syncFavouriteForumsFromCloud(silent = true)
        }
    }

    fun deleteAccount(uid: String) {
        viewModelScope.launch {
            var next = accounts.filter { it.uid != uid }
            if (next.isNotEmpty() && next.none { it.isDefault }) {
                next = next.mapIndexed { index, acc -> acc.copy(isDefault = index == 0) }
            }
            accounts = next
            storage.saveAccounts(next)
            unreadCount = 0
            emit("已删除账号")
        }
    }

    fun logoutAll() {
        viewModelScope.launch {
            accounts = emptyList()
            storage.saveAccounts(emptyList())
            unreadCount = 0
            emit("已退出全部账号")
        }
    }

    // ---------------- 启动任务 / 更新 ----------------

    fun runStartupTasks() {
        if (startupDone || !settingsLoaded) return
        startupDone = true
        viewModelScope.launch {
            val acc = defaultAccount
            if (acc != null) {
                refreshAccountProfile(acc.uid)
                syncFavouriteForumsFromCloud(silent = true)
                runCatching { messageRepo.getNotifications() }
                    .onSuccess { unreadCount = it.unread }
                    .onFailure { /* 静默 */ }
            }
            if (settings.autoCheckIn && acc != null) {
                val today = LocalDate.now().toString()
                if (settings.lastCheckInByUid[acc.uid] != today) {
                    val msg = runCatching { userRepo.checkIn() }.getOrElse { "自动签到失败：${it.message}" }
                    markCheckedIn(acc.uid)
                    emit("自动签到：${msg.ifBlank { "已完成" }}")
                }
            }
            if (settings.autoCheckUpdate) {
                checkUpdateInternal(manual = false)
            }
        }
    }

    fun checkUpdate(manual: Boolean = true) {
        if (checkingUpdate) return
        viewModelScope.launch { checkUpdateInternal(manual) }
    }

    private suspend fun checkUpdateInternal(manual: Boolean) {
        checkingUpdate = true
        try {
            val release = updateRepo.checkLatest()
            latestRelease = release
            val newer = UpdateRepository.isNewerVersion(release.tagName, BuildConfig.VERSION_NAME)
            if (newer) {
                updateStatus = null
                showUpdateDialog = true
            } else if (manual) {
                emit("当前已是最新版本 v${BuildConfig.VERSION_NAME}")
            }
        } catch (e: Exception) {
            if (manual) emit("检查更新失败：${e.message}")
        } finally {
            checkingUpdate = false
        }
    }

    fun startUpdateDownload(mirror: DownloadMirror) {
        val release = latestRelease ?: return
        if (updateDownloading) return
        val apkUrl = release.apkDownloadUrl
        if (apkUrl.isNullOrBlank()) {
            updateStatus = "该版本未提供 APK 下载地址"
            return
        }
        downloadJob?.cancel()
        updateDownloading = true
        updateProgress = 0f
        updateDownloadedBytes = 0L
        updateTotalBytes = release.apkSize ?: 0L
        updateSpeedBytesPerSec = 0L
        downloadedApkFile = null
        needsInstallPermission = false
        updateStatus = null
        downloadJob = viewModelScope.launch {
            val scope = this
            try {
                val file = updateRepo.downloadApk(
                    release = release,
                    mirror = mirror,
                    onProgress = { downloaded, total, speed ->
                        updateDownloadedBytes = downloaded
                        val effectiveTotal = when {
                            total > 0L -> total
                            updateTotalBytes > 0L -> updateTotalBytes
                            else -> release.apkSize ?: -1L
                        }
                        if (effectiveTotal > 0L) updateTotalBytes = effectiveTotal
                        updateSpeedBytesPerSec = speed
                        updateProgress = if (effectiveTotal > 0L) {
                            (downloaded.toFloat() / effectiveTotal.toFloat()).coerceIn(0f, 1f)
                        } else -1f
                    },
                    isCancelled = { !scope.isActive },
                )
                if (file != null) {
                    downloadedApkFile = file
                    if (!ApkInstaller.canRequestPackageInstalls(app)) {
                        needsInstallPermission = true
                        updateStatus = "已下载完成，请先允许“安装未知应用”权限"
                    } else {
                        needsInstallPermission = false
                        updateStatus = "下载完成，正在调起安装"
                        val started = ApkInstaller.installApk(app, file)
                        if (!started) updateStatus = "调起系统安装失败，请重试"
                    }
                } else {
                    updateStatus = "已取消下载"
                }
            } catch (e: Exception) {
                updateStatus = "下载失败：${e.message}"
            } finally {
                updateDownloading = false
            }
        }
    }

    fun openInstallPermissionSettings() {
        ApkInstaller.openUnknownSourcesSettings(app)
    }

    fun installDownloadedApk() {
        val file = downloadedApkFile ?: return
        if (!ApkInstaller.canRequestPackageInstalls(app)) {
            needsInstallPermission = true
            updateStatus = "请先授予“安装未知应用”权限"
            ApkInstaller.openUnknownSourcesSettings(app)
            return
        }
        needsInstallPermission = false
        val started = ApkInstaller.installApk(app, file)
        updateStatus = if (started) "正在调起安装程序" else "调起安装失败，请稍后重试"
    }

    fun cancelUpdateDownload() {
        downloadJob?.cancel()
        downloadJob = null
        updateDownloading = false
        updateStatus = "已取消下载"
    }

    fun checkInNow() {
        viewModelScope.launch {
            val acc = defaultAccount
            if (acc == null) {
                emit("请先登录账号")
                return@launch
            }
            val msg = runCatching { userRepo.checkIn() }.getOrElse { "签到失败：${it.message}" }
            if (isCheckInSuccessMessage(msg)) {
                markCheckedIn(acc.uid)
            }
            emit(msg.ifBlank { "签到失败，请稍后重试" })
        }
    }

    private fun isCheckInSuccessMessage(message: String): Boolean {
        if (message.isBlank()) return false
        return message.contains("签到成功") ||
            message.contains("已经签到") ||
            message.contains("已签到") ||
            message.contains("签到已完成") ||
            message.contains("今天已")
    }

    private fun markCheckedIn(uid: String) {
        val today = LocalDate.now().toString()
        updateSettings { it.copy(lastCheckInByUid = it.lastCheckInByUid + (uid to today)) }
    }

    // ---------------- 收藏版块 / 历史 / 离线 ----------------

    fun addFavouriteForum(forum: Forum) {
        viewModelScope.launch {
            forumRepo.addFavouriteForum(forum)
            favouriteForums = storage.loadFavouriteForums()
            emit("已收藏版块：${forum.name}")
        }
    }

    fun removeFavouriteForum(forum: Forum) {
        viewModelScope.launch {
            forumRepo.removeFavouriteForum(forum)
            favouriteForums = storage.loadFavouriteForums()
            emit("已取消收藏版块")
        }
    }

    fun saveFavouriteForums(list: List<Forum>) {
        favouriteForums = list
        viewModelScope.launch { storage.saveFavouriteForums(list) }
    }

    /** 从云端拉取收藏版块并与本地合并；silent=false 时提示结果。 */
    fun syncFavouriteForumsFromCloud(silent: Boolean = true) {
        viewModelScope.launch {
            val merged = runCatching { forumRepo.syncCloudFavouriteForums() }.getOrNull()
            if (merged != null) {
                favouriteForums = merged
                if (!silent) emit("已同步云端收藏版块")
            }
        }
    }

    fun recordHistory(tid: Int, fid: Int?, subject: String, author: String?) {
        val item = TopicHistory(tid, fid, subject, author, System.currentTimeMillis())
        val next = (listOf(item) + history.filter { it.tid != tid }).take(200)
        history = next
        viewModelScope.launch { storage.saveHistory(next) }
    }

    fun clearHistory() {
        history = emptyList()
        viewModelScope.launch { storage.saveHistory(emptyList()) }
    }

    fun removeHistory(tid: Int) {
        val next = history.filter { it.tid != tid }
        history = next
        viewModelScope.launch { storage.saveHistory(next) }
    }

    fun saveOfflineTopic(
        tid: Int,
        fid: Int?,
        subject: String,
        author: String?,
        pages: List<TopicDetailData>,
        totalPages: Int,
        capped: Boolean,
    ) {
        viewModelScope.launch {
            val record = SavedTopicRecord(
                tid = tid,
                fid = fid,
                subject = subject,
                author = author,
                savedPages = pages.size,
                totalPages = totalPages,
                capped = capped,
                savedAt = System.currentTimeMillis(),
                pages = pages,
            )
            storage.saveSavedTopic(record)
            savedTopics = storage.loadSavedTopics()
            emit("离线保存成功（${pages.size} 页）")
        }
    }

    fun deleteSavedTopic(tid: Int) {
        viewModelScope.launch {
            storage.deleteSavedTopic(tid)
            savedTopics = storage.loadSavedTopics()
            emit("已删除离线帖子")
        }
    }

    suspend fun loadSavedTopic(tid: Int): SavedTopicRecord? = storage.loadSavedTopic(tid)

    suspend fun fetchAllTopicPages(tid: Int, onProgress: (Int, Int) -> Unit, isCancelled: () -> Boolean): List<TopicDetailData> {
        val first = topicRepo.getTopicDetail(tid, page = 1)
        val pages = ArrayList<TopicDetailData>()
        pages.add(first)
        onProgress(1, first.totalPage)
        for (p in 2..first.totalPage.coerceAtMost(50)) {
            if (isCancelled()) break
            val data = runCatching { topicRepo.getTopicDetail(tid, page = p) }.getOrNull() ?: break
            pages.add(data)
            onProgress(p, first.totalPage)
        }
        return pages
    }

    // ---------------- 备份 ----------------

    fun settingsToJsonMap(s: AppSettings): Map<String, JsonElement> {
        val blockedTopics = json.encodeToJsonElement(
            ListSerializer(BlockedTopicRule.serializer()),
            s.blockedTopics,
        )
        return linkedMapOf(
            "themeMode" to JsonPrimitive(s.themeMode),
            "colorPreset" to JsonPrimitive(s.colorPreset),
            "baseUrlPreset" to JsonPrimitive(s.baseUrlPreset),
            "userAgentPreset" to JsonPrimitive(s.userAgentPreset),
            "fontScale" to JsonPrimitive(s.fontScale),
            "listFontScale" to JsonPrimitive(s.listFontScale),
            "lineHeight" to JsonPrimitive(s.lineHeight),
            "downloadMirror" to JsonPrimitive(s.downloadMirror),
            "appIconStyle" to JsonPrimitive(s.appIconStyle),
            "autoCheckIn" to JsonPrimitive(s.autoCheckIn),
            "autoCheckUpdate" to JsonPrimitive(s.autoCheckUpdate),
            "threadReadMode" to JsonPrimitive(s.threadReadMode),
            "defaultReadStyle" to JsonPrimitive(s.defaultReadStyle),
            "blockUsers" to JsonArray(s.blockUsers.map { JsonPrimitive(it) }),
            "blockWords" to JsonArray(s.blockWords.map { JsonPrimitive(it) }),
            "followedUsers" to JsonObject(s.followedUsers.mapValues { JsonPrimitive(it.value) }),
            "userNotes" to JsonObject(s.userNotes.mapValues { JsonPrimitive(it.value) }),
            "blockedTopics" to blockedTopics,
        )
    }

    fun exportBackupJson(): String {
        return BackupService.encodeBackup(
            settings = settingsToJsonMap(settings),
            favouriteForums = favouriteForums,
            exportedAt = Instant.now().toString(),
        )
    }

    fun applyBackup(payload: BackupPayload) {
        val m = payload.settings
        fun str(key: String): String? =
            (m[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
        fun intVal(key: String): Int? =
            (m[key] as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull
        fun dblVal(key: String): Double? =
            (m[key] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
        fun boolVal(key: String): Boolean? {
            val p = m[key] as? JsonPrimitive ?: return null
            return p.booleanOrNull ?: p.intOrNull?.let { it != 0 }
        }
        fun stringList(key: String): List<String>? {
            val arr = m[key] as? JsonArray ?: return null
            return arr.mapNotNull { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content }
        }
        fun stringMap(key: String): Map<String, String>? {
            val obj = m[key] as? JsonObject ?: return null
            val result = LinkedHashMap<String, String>()
            for ((k, v) in obj) {
                val p = v as? JsonPrimitive ?: continue
                if (p.isString) result[k] = p.content
            }
            return result
        }

        var next = settings
        intVal("themeMode")?.let { next = next.copy(themeMode = it.coerceIn(0, 2)) }
        intVal("colorPreset")?.let { next = next.copy(colorPreset = it.coerceIn(0, 2)) }
        str("baseUrlPreset")?.let { v ->
            if (com.nga.material.nga_material.core.NgaPresets.baseUrls.any { it.key == v }) next = next.copy(baseUrlPreset = v)
        }
        str("userAgentPreset")?.let { v ->
            if (com.nga.material.nga_material.core.NgaPresets.userAgents.any { it.key == v }) next = next.copy(userAgentPreset = v)
        }
        dblVal("fontScale")?.let { next = next.copy(fontScale = it.coerceIn(0.85, 1.45)) }
        dblVal("listFontScale")?.let { next = next.copy(listFontScale = it.coerceIn(0.85, 1.45)) }
        dblVal("lineHeight")?.let { next = next.copy(lineHeight = it.coerceIn(1.2, 1.9)) }
        str("downloadMirror")?.let { next = next.copy(downloadMirror = it) }
        str("appIconStyle")?.let { if (AppIconManager.styles.any { s -> s.id == it }) next = next.copy(appIconStyle = it) }
        boolVal("autoCheckIn")?.let { next = next.copy(autoCheckIn = it) }
        boolVal("autoCheckUpdate")?.let { next = next.copy(autoCheckUpdate = it) }
        str("threadReadMode")?.let { next = next.copy(threadReadMode = if (it == "tree") "tree" else "list") }
        str("defaultReadStyle")?.let { next = next.copy(defaultReadStyle = if (it == "tree") "tree" else "list") }
        stringList("blockUsers")?.let { next = next.copy(blockUsers = it.map { v -> v.trim() }.filter { v -> v.isNotEmpty() }.toSet()) }
        stringList("blockWords")?.let { next = next.copy(blockWords = it.map { v -> v.trim() }.filter { v -> v.isNotEmpty() }.toSet()) }
        stringMap("followedUsers")?.let { next = next.copy(followedUsers = it) }
        stringMap("userNotes")?.let { next = next.copy(userNotes = it) }
        (m["blockedTopics"] as? JsonArray)?.let { arr ->
            val parsed = runCatching {
                json.decodeFromJsonElement(ListSerializer(BlockedTopicRule.serializer()), arr)
            }.getOrNull()
            if (parsed != null) next = next.copy(blockedTopics = parsed)
        }
        settings = next
        favouriteForums = payload.favouriteForums
        viewModelScope.launch {
            storage.saveSettings(next)
            storage.saveFavouriteForums(payload.favouriteForums)
        }
        AppIconManager.setAppIcon(app, next.appIconStyle)
        emit("备份恢复成功")
    }

    fun topicUrl(tid: Int): String {
        val base = com.nga.material.nga_material.core.NgaPresets.baseUrl(settings.baseUrlPreset).trimEnd('/')
        return "$base/read.php?tid=$tid"
    }
}
