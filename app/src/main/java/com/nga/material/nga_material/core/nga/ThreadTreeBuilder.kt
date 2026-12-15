package com.nga.material.nga_material.core.nga

import com.nga.material.nga_material.data.Reply
import java.util.Collections
import java.util.IdentityHashMap

class QuoteRef(
    val targetPid: Int? = null,
    val targetTid: Int? = null,
    val isMainFloor: Boolean = false,
    val crossTopic: Boolean = false,
)

class ThreadChildNode(
    val reply: Reply,
    val parentPid: Int?,
    val parentAuthor: Int?,
)

class ThreadRootNode(
    val reply: Reply,
    val children: List<ThreadChildNode>,
) {
    val collapsedByDefault: Boolean get() = children.size > 3
    val visibleCount: Int get() = if (collapsedByDefault) 2 else children.size
    val visibleChildren: List<ThreadChildNode> get() = children.take(visibleCount)
    val hiddenCount: Int get() = if (collapsedByDefault) children.size - visibleCount else 0
}

class ThreadTreeData(
    val mainFloor: Reply?,
    val roots: List<ThreadRootNode>,
) {
    val isEmpty: Boolean get() = mainFloor == null && roots.isEmpty()
    val rootCount: Int get() = roots.size
    val descendantCount: Int get() = roots.sumOf { it.children.size }
}

/** 楼中楼递进树纯逻辑构建器。 */
object ThreadTreeBuilder {
    private val reReplyToPid = Regex("^\\[b\\]\\s*Reply to\\s*\\[pid=(\\d+),(\\d+),(\\d+)\\]")
    private val rePid = Regex("^\\[pid=(\\d+),(\\d+),(\\d+)\\]")
    private val reTid = Regex("^\\[tid=(\\d+)\\]")

    fun extractPrimaryQuoteRef(content: String, currentTid: Int): QuoteRef? {
        var s = content.trimStart()
        if (s.startsWith("[quote]")) {
            s = s.substring("[quote]".length).trimStart()
        }

        val tidMatch = reTid.find(s)
        if (tidMatch != null) {
            val t = tidMatch.groupValues[1].toIntOrNull()
            if (t != null) {
                return QuoteRef(
                    targetTid = t,
                    isMainFloor = true,
                    crossTopic = isCrossTopic(t, currentTid),
                )
            }
        }

        val pidMatch = reReplyToPid.find(s) ?: rePid.find(s) ?: return null
        val a = pidMatch.groupValues[1].toIntOrNull() ?: return null
        val b = pidMatch.groupValues[2].toIntOrNull()
        val cross = if (b == null) false else isCrossTopic(b, currentTid)
        if (a == 0) {
            return QuoteRef(targetTid = b, isMainFloor = true, crossTopic = cross)
        }
        return QuoteRef(targetPid = a, targetTid = b, crossTopic = cross)
    }

    private fun isCrossTopic(tid: Int, currentTid: Int): Boolean = tid > 0 && tid != currentTid

    fun buildThreadTree(
        replies: List<Reply>,
        currentTid: Int,
        onlyAuthorId: Int? = null,
    ): ThreadTreeData {
        var main: Reply? = null
        val candidates = ArrayList<Reply>()
        for (r in replies) {
            if (r.lou == 0) {
                if (main == null) main = r
                continue
            }
            if (onlyAuthorId != null && r.authorId != onlyAuthorId) continue
            candidates.add(r)
        }

        val byPid = HashMap<Int, Reply>()
        for (r in candidates) {
            val pid = r.pid
            if (pid != null && !byPid.containsKey(pid)) byPid[pid] = r
        }

        val parentOf = IdentityHashMap<Reply, Reply?>()
        for (r in candidates) {
            val ref = extractPrimaryQuoteRef(r.content, currentTid)
            if (ref == null || ref.isMainFloor || ref.crossTopic) {
                parentOf[r] = null
                continue
            }
            val target = ref.targetPid?.let { byPid[it] }
            if (target == null || target === r || (main != null && target === main)) {
                parentOf[r] = null
            } else {
                parentOf[r] = target
            }
        }

        fun rootOf(start: Reply): Reply {
            var cur = start
            val seen: MutableSet<Reply> = Collections.newSetFromMap(IdentityHashMap())
            while (true) {
                if (!seen.add(cur)) return cur
                val p = parentOf[cur]
                if (p == null) return cur
                cur = p
            }
        }

        val rootByReply = IdentityHashMap<Reply, Reply>()
        for (r in candidates) {
            rootByReply[r] = rootOf(r)
        }

        val rootReplies = candidates.filter { rootByReply[it] === it }.sortedWith(::compareByLou)
        val childrenByRoot = IdentityHashMap<Reply, MutableList<Reply>>()
        for (r in candidates) {
            val root = rootByReply[r]!!
            if (root === r) continue
            childrenByRoot.getOrPut(root) { ArrayList() }.add(r)
        }

        val roots = ArrayList<ThreadRootNode>()
        for (root in rootReplies) {
            val childReplies = (childrenByRoot[root] ?: emptyList()).sortedWith(::compareByLou)
            val children = ArrayList<ThreadChildNode>()
            for (child in childReplies) {
                val parent = parentOf[child]
                children.add(
                    ThreadChildNode(
                        reply = child,
                        parentPid = parent?.pid ?: quotedPid(child, currentTid),
                        parentAuthor = parent?.authorId,
                    )
                )
            }
            roots.add(ThreadRootNode(root, children))
        }
        return ThreadTreeData(mainFloor = main, roots = roots)
    }

    private fun compareByLou(a: Reply, b: Reply): Int =
        (a.lou ?: 0).compareTo(b.lou ?: 0)

    private fun quotedPid(reply: Reply, currentTid: Int): Int? =
        extractPrimaryQuoteRef(reply.content, currentTid)?.targetPid
}
