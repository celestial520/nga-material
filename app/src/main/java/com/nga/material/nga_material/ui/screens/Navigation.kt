package com.nga.material.nga_material.ui.screens

import android.net.Uri
import androidx.navigation.NavController

object Routes {
    const val MAIN = "main"
    const val FORUM_DETAIL = "forum/{fid}?name={name}&type={type}"
    const val TOPIC_DETAIL = "topic/{tid}?fid={fid}&page={page}&pid={pid}&authorId={authorId}"
    const val THREAD_TREE = "tree/{tid}?fid={fid}&authorId={authorId}"
    const val PUBLISH = "publish/{fid}/{tid}"
    const val MESSAGES = "messages"
    const val MESSAGE_DETAIL = "message/{did}"
    const val PROFILE = "profile/{uid}?name={name}"
    const val LOGIN = "login"
    const val SETTINGS = "settings"
    const val FOLLOWED_NOTES = "followed_notes"
    const val BLOCKLIST = "blocklist"
    const val ABOUT = "about"
    const val BACKUP = "backup"
    const val FAVOURITES = "favourites"
    const val LOGS = "logs"
    const val SEARCH_FORUM = "searchforum/{fid}?name={name}"
    const val SHARE_CARD = "sharecard/{tid}?floorPid={floorPid}"
    const val PHOTO = "photo?url={url}"
}

fun NavController.openForum(fid: Int, name: String, type: Int = 0) {
    navigate("forum/$fid?name=${Uri.encode(name)}&type=$type")
}

fun NavController.openTopic(
    tid: Int,
    fid: Int? = null,
    page: Int = 1,
    pid: Int? = null,
    authorId: Int? = null,
) {
    navigate(
        "topic/$tid?fid=${fid ?: -1}&page=$page&pid=${pid ?: 0}&authorId=${authorId ?: 0}"
    )
}

fun NavController.openTree(tid: Int, fid: Int? = null, authorId: Int? = null) {
    navigate("tree/$tid?fid=${fid ?: -1}&authorId=${authorId ?: 0}")
}

/** 按持久化阅读模式自动打开帖子：tree 走递进树，list 走普通列表。 */
fun NavController.openTopicAuto(tid: Int, fid: Int?, authorId: Int?, readMode: String) {
    if (readMode == "tree") {
        openTree(tid, fid, authorId)
    } else {
        openTopic(tid, fid, authorId = authorId)
    }
}

/** 切换阅读模式时替换当前帖子页，避免叠加返回栈。 */
fun NavController.openTreeReplace(tid: Int, fid: Int?, authorId: Int?) {
    navigate("tree/$tid?fid=${fid ?: -1}&authorId=${authorId ?: 0}") {
        popUpTo(Routes.TOPIC_DETAIL) { inclusive = true }
    }
}

fun NavController.openTopicReplace(tid: Int, fid: Int?, authorId: Int?) {
    navigate("topic/$tid?fid=${fid ?: -1}&page=1&pid=0&authorId=${authorId ?: 0}") {
        popUpTo(Routes.THREAD_TREE) { inclusive = true }
    }
}

fun NavController.openPublish(fid: Int, tid: Int = 0) {
    navigate("publish/$fid/$tid")
}

fun NavController.openProfile(uid: String, name: String = "") {
    navigate("profile/$uid?name=${Uri.encode(name)}")
}

fun NavController.openMessage(did: Int) {
    navigate("message/$did")
}

fun NavController.openPhoto(url: String) {
    navigate("photo?url=${Uri.encode(url)}")
}

fun NavController.openForumSearch(fid: Int, name: String) {
    navigate("searchforum/$fid?name=${Uri.encode(name)}")
}

fun NavController.openShareCard(tid: Int, floorPid: Int = 0) {
    navigate("sharecard/$tid?floorPid=$floorPid")
}
