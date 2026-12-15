package com.nga.material.nga_material.ui.theme

import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.FastOutLinearInEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally

/**
 * 全站统一转场（严格沿用 Bartuzen/qBitController 方案）。
 * 绝不使用整屏动态 ClipRRect 缩放。
 */
private const val TransitionDuration = 400

object DefaultTransitions {
    val enter: EnterTransition
        get() = slideInHorizontally(
            initialOffsetX = { it / 10 },
            animationSpec = tween(TransitionDuration),
        ) + fadeIn(animationSpec = tween(TransitionDuration))

    val exit: ExitTransition
        get() = slideOutHorizontally(
            targetOffsetX = { -it / 10 },
            animationSpec = tween(TransitionDuration),
        ) + fadeOut(animationSpec = tween(TransitionDuration))

    val popEnter: EnterTransition
        get() = slideInHorizontally(
            initialOffsetX = { -it / 10 },
            animationSpec = tween(TransitionDuration),
        ) + fadeIn(animationSpec = tween(TransitionDuration))

    val popExit: ExitTransition
        get() = slideOutHorizontally(
            targetOffsetX = { it / 10 },
            animationSpec = tween(TransitionDuration),
        ) + fadeOut(animationSpec = tween(TransitionDuration))

    val navBarEnter: EnterTransition
        get() = fadeIn(
            animationSpec = tween(
                durationMillis = 200,
                delayMillis = 200,
                easing = LinearOutSlowInEasing,
            )
        ) + scaleIn(
            animationSpec = tween(
                durationMillis = 200,
                delayMillis = 200,
                easing = LinearOutSlowInEasing,
            ),
            initialScale = 1f,
        )

    val navBarExit: ExitTransition
        get() = fadeOut(
            animationSpec = tween(
                durationMillis = 200,
                delayMillis = 0,
                easing = FastOutLinearInEasing,
            )
        )
}
