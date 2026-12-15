package com.nga.material.nga_material.core

import kotlinx.coroutines.CancellationException

/**
 * 与 kotlin.runCatching 语义一致，但绝不吞掉协程取消异常。
 * Compose LaunchedEffect / 协程作用域内必须使用本函数，
 * 否则当用户离开页面触发 [CancellationException] 时会被包装成 Result.failure，
 * 进而在 onFailure 里更新已离开 composition 的 State，产生
 * "The coroutine scope left the composition" 报错。
 */
inline fun <T> runCatchingCancellable(block: () -> T): Result<T> = try {
    Result.success(block())
} catch (e: CancellationException) {
    throw e
} catch (e: Throwable) {
    Result.failure(e)
}
