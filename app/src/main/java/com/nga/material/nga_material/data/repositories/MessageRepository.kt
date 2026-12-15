package com.nga.material.nga_material.data.repositories

import com.nga.material.nga_material.core.nga.NgaAppSigner
import com.nga.material.nga_material.core.nga.NgaHttpClient
import com.nga.material.nga_material.data.Account
import com.nga.material.nga_material.data.MessageConversation
import com.nga.material.nga_material.data.MessageDetailData
import com.nga.material.nga_material.data.MessageItem
import com.nga.material.nga_material.data.MessageListData
import com.nga.material.nga_material.data.NotificationData
import com.nga.material.nga_material.data.NotificationItem
import com.nga.material.nga_material.data.asLongOrNull
import com.nga.material.nga_material.data.int
import com.nga.material.nga_material.data.intOrNull
import com.nga.material.nga_material.data.obj
import com.nga.material.nga_material.data.parseJsonObject
import com.nga.material.nga_material.data.str
import com.nga.material.nga_material.data.strOrNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import java.net.URLEncoder

class MessageRepository(
    private val client: NgaHttpClient,
    private val accountProvider: () -> Account? = { client.currentAccount() },
) {
    private fun signedFields(params: Map<String, String>, output: String, signParams: String = ""): Map<String, String> {
        val acc = accountProvider()
        return NgaAppSigner.buildSignedFields(
            params = params,
            accessUid = acc?.uid ?: "",
            accessToken = acc?.cid ?: "",
            signParams = signParams,
            output = output,
        )
    }

    suspend fun getNotifications(): NotificationData {
        val acc = accountProvider()
        val uid = acc?.uid ?: ""
        val fields = signedFields(
            params = mapOf("time_limit" to "0", "get" to "111"),
            output = "14",
        ).toMutableMap()
        fields["__ngaClientChecksum"] = NgaAppSigner.makeClientChecksum(uid)
        val body = client.postSigned("${NgaAppSigner.APP_API_BASE_URL}/app_api.php?__lib=notify&__act=list", fields)
        val root = parseJsonObject(body) ?: return NotificationData()
        val result = root.obj("result") ?: root
        val replies = parseNotificationItems(result["reply"], "reply")
        val msgs = parseNotificationItems(result["msg"], "msg")
        val sys = parseNotificationItems(result["sys"], "sys")
        val unreadDirect = result.intOrNull("unread")
        val unread = unreadDirect ?: result.obj("unread_cnt")?.intOrNull("unread") ?: 0
        val checkedIn = parseIntFlag(result["checked_in"])
        return NotificationData(replies, msgs, sys, unread, checkedIn)
    }

    private fun parseNotificationItems(raw: JsonElement?, kind: String): List<NotificationItem> {
        if (raw == null) return emptyList()
        val objects: List<JsonObject> = when (raw) {
            is JsonArray -> raw.filterIsInstance<JsonObject>()
            is JsonObject -> raw.values.filterIsInstance<JsonObject>()
            else -> emptyList()
        }
        return objects.mapIndexedNotNull { index, obj ->
            parseNotification(obj, kind, index)
        }
    }

    private fun parseNotification(obj: JsonObject, fallbackKind: String, index: Int): NotificationItem {
        val fromUid = obj.intOrNull("from_uid") ?: 0
        return NotificationItem(
            id = obj.strOrNull("id") ?: "$fallbackKind-$index-$fromUid-${obj.int("about_id")}",
            kind = obj.str("type").ifEmpty { fallbackKind },
            fromUid = fromUid,
            fromName = com.nga.material.nga_material.core.nga.NameUtils.formatDisplayName(
                com.nga.material.nga_material.core.nga.NgaHtmlTopicParser.unescapeHtml(obj.str("from_uname"))
            ),
            time = obj["time"]?.asLongOrNull() ?: 0L,
            aboutId = obj.int("about_id"),
            aboutId2 = obj.int("about_id2"),
            aboutId3 = obj.int("about_id3"),
            aboutId4 = obj.int("about_id4"),
            text = com.nga.material.nga_material.core.nga.NgaHtmlTopicParser.unescapeHtml(obj.str("text")),
        )
    }

    private fun parseIntFlag(element: JsonElement?): Boolean {
        val text = when (element) {
            null -> return false
            is kotlinx.serialization.json.JsonPrimitive -> element.content.trim()
            else -> return false
        }
        return text == "1" || text.equals("true", ignoreCase = true)
    }

    suspend fun getMessageList(page: Int): MessageListData {
        val fields = signedFields(params = mapOf("page" to page.toString()), output = "12")
        val body = client.postSigned("${NgaAppSigner.APP_API_BASE_URL}/app_api.php?__lib=message&__act=list", fields)
        val root = parseJsonObject(body) ?: return MessageListData()
        val raw = root["result"]
        val items: List<JsonObject> = when (raw) {
            is JsonArray -> raw.filterIsInstance<JsonObject>()
            is JsonObject -> raw.values.filterIsInstance<JsonObject>()
            else -> emptyList()
        }
        val conversations = items.map { obj ->
            MessageConversation(
                mid = obj.intOrNull("did") ?: obj.intOrNull("mid") ?: 0,
                subject = com.nga.material.nga_material.core.nga.NgaHtmlTopicParser.unescapeHtml(obj.str("subject")),
                fromUid = obj.intOrNull("from_uid") ?: 0,
                fromUsername = com.nga.material.nga_material.core.nga.NameUtils.formatDisplayName(obj.str("from_username")),
                postsNum = obj.intOrNull("posts_num") ?: 0,
                lastModify = obj["last_modify"]?.asLongOrNull() ?: 0L,
                lastFromUsername = com.nga.material.nga_material.core.nga.NameUtils.formatDisplayName(obj.str("last_from_username")),
            )
        }
        return MessageListData(
            conversations = conversations,
            currentPage = root.intOrNull("currentPage") ?: page,
            nextPage = root.intOrNull("nextPage") ?: 0,
        )
    }

    suspend fun getMessageDetail(did: Int, page: Int): MessageDetailData {
        val fields = signedFields(
            params = mapOf("did" to did.toString(), "page" to page.toString()),
            output = "12",
            signParams = did.toString(),
        )
        val body = client.postSigned("${NgaAppSigner.APP_API_BASE_URL}/app_api.php?__lib=message&__act=detail", fields)
        val root = parseJsonObject(body) ?: return MessageDetailData()
        val raw = root["result"]
        val items: List<JsonObject> = when (raw) {
            is JsonArray -> raw.filterIsInstance<JsonObject>()
            is JsonObject -> raw.values.filterIsInstance<JsonObject>()
            else -> emptyList()
        }
        val messages = items.map { obj ->
            val user = obj.obj("user")
            val content = com.nga.material.nga_material.core.nga.NgaHtmlTopicParser.unescapeHtml(
                obj.str("content").replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), "\n")
            )
            MessageItem(
                id = obj.intOrNull("id") ?: 0,
                subject = com.nga.material.nga_material.core.nga.NgaHtmlTopicParser.unescapeHtml(obj.str("subject")),
                content = content,
                addTime = obj["addTime"]?.asLongOrNull() ?: 0L,
                fromUid = user?.intOrNull("uid") ?: obj.intOrNull("uid") ?: 0,
                fromUsername = com.nga.material.nga_material.core.nga.NameUtils.formatDisplayName(
                    user?.str("username") ?: obj.str("username")
                ),
            )
        }
        return MessageDetailData(
            messages = messages,
            currentPage = root.intOrNull("currentPage") ?: page,
            nextPage = root.intOrNull("nextPage") ?: 0,
        )
    }

    suspend fun sendMessage(
        recipients: List<String>,
        subject: String,
        content: String,
        mid: Int? = null,
    ): String? {
        val isNew = mid == null || mid == 0
        val gbk = client.gbk
        val encode = { s: String -> URLEncoder.encode(s, gbk.name()) }
        val form = linkedMapOf(
            "__lib" to "message",
            "__act" to "message",
            "__output" to "8",
            "act" to if (isNew) "new" else "reply",
            "to" to recipients.map { it.trim() }.filter { it.isNotEmpty() }.joinToString(","),
            "mid" to (mid ?: 0).toString(),
            "subject" to subject,
            "content" to content,
        )
        val body = form.entries.joinToString("&") { (k, v) -> "$k=${encode(v)}" }
        val raw = client.postRawForm(
            "nuke.php",
            body,
            charset = gbk,
            decodeCharset = gbk,
        )
        val map = parseJsonObject(raw) ?: return null
        val data = map.obj("data") ?: map
        return data.strOrNull("0") ?: map.strOrNull("0")
    }

}
