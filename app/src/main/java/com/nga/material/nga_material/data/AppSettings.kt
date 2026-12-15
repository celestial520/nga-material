package com.nga.material.nga_material.data

data class AppSettings(
    val themeMode: Int = 0,
    val colorPreset: Int = 0,
    val baseUrlPreset: String = "bbs",
    val userAgentPreset: String = "android",
    val fontScale: Double = 1.0,
    val listFontScale: Double = 1.0,
    val lineHeight: Double = 1.5,
    val downloadMirror: String = "ghFast",
    val appIconStyle: String = "icon_n02",
    val autoCheckIn: Boolean = false,
    val autoCheckUpdate: Boolean = true,
    val threadReadMode: String = "list",
    val defaultReadStyle: String = "tree",
    val blockUsers: Set<String> = emptySet(),
    val blockWords: Set<String> = emptySet(),
    val followedUsers: Map<String, String> = emptyMap(),
    val userNotes: Map<String, String> = emptyMap(),
    val blockedTopics: List<BlockedTopicRule> = emptyList(),
    val lastCheckInByUid: Map<String, String> = emptyMap(),
)
