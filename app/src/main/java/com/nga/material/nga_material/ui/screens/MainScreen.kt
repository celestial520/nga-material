package com.nga.material.nga_material.ui.screens

import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.nga.material.nga_material.AppViewModel
import com.nga.material.nga_material.ui.components.InAppUpdateDialog
import com.nga.material.nga_material.ui.theme.DefaultTransitions
import com.nga.material.nga_material.ui.theme.NgaTheme

@Composable
fun NgaRoot() {
    val vm: AppViewModel = viewModel()
    NgaTheme(vm.settings) {
        if (!vm.settingsLoaded) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
        } else {
            MainScreen(vm)
        }
    }
}

@Composable
private fun MainScreen(vm: AppViewModel) {
    val nav = rememberNavController()
    val snackbarHostState = remember { SnackbarHostState() }

    LaunchedEffect(Unit) {
        vm.events.collect { message ->
            snackbarHostState.showSnackbar(message)
        }
    }
    LaunchedEffect(vm.settingsLoaded) {
        if (vm.settingsLoaded) vm.runStartupTasks()
    }

    Box(modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        NavHost(
            navController = nav,
            startDestination = Routes.MAIN,
            enterTransition = { DefaultTransitions.enter },
            exitTransition = { DefaultTransitions.exit },
            popEnterTransition = { DefaultTransitions.popEnter },
            popExitTransition = { DefaultTransitions.popExit },
        ) {
            composable(Routes.MAIN) { MainTabsScreen(vm, nav) }

            composable(
                route = Routes.FORUM_DETAIL,
                arguments = listOf(
                    navArgument("fid") { type = NavType.IntType },
                    navArgument("name") { type = NavType.StringType; defaultValue = "" },
                    navArgument("type") { type = NavType.IntType; defaultValue = 0 },
                ),
            ) { entry ->
                val fid = entry.arguments?.getInt("fid") ?: 0
                val name = Uri.decode(entry.arguments?.getString("name") ?: "")
                val type = entry.arguments?.getInt("type") ?: 0
                ForumDetailScreen(vm, nav, fid, name, type)
            }

            composable(
                route = Routes.TOPIC_DETAIL,
                arguments = listOf(
                    navArgument("tid") { type = NavType.IntType },
                    navArgument("fid") { type = NavType.IntType; defaultValue = -1 },
                    navArgument("page") { type = NavType.IntType; defaultValue = 1 },
                    navArgument("pid") { type = NavType.IntType; defaultValue = 0 },
                    navArgument("authorId") { type = NavType.IntType; defaultValue = 0 },
                ),
            ) { entry ->
                TopicDetailScreen(
                    vm = vm,
                    nav = nav,
                    tid = entry.arguments?.getInt("tid") ?: 0,
                    fidArg = entry.arguments?.getInt("fid") ?: -1,
                    initialPage = entry.arguments?.getInt("page") ?: 1,
                    initialPid = entry.arguments?.getInt("pid") ?: 0,
                    authorIdArg = entry.arguments?.getInt("authorId") ?: 0,
                )
            }

            composable(
                route = Routes.THREAD_TREE,
                arguments = listOf(
                    navArgument("tid") { type = NavType.IntType },
                    navArgument("fid") { type = NavType.IntType; defaultValue = -1 },
                    navArgument("authorId") { type = NavType.IntType; defaultValue = 0 },
                ),
            ) { entry ->
                ThreadTreeScreen(
                    vm = vm,
                    nav = nav,
                    tid = entry.arguments?.getInt("tid") ?: 0,
                    fidArg = entry.arguments?.getInt("fid") ?: -1,
                    authorIdArg = entry.arguments?.getInt("authorId") ?: 0,
                )
            }

            composable(
                route = Routes.PUBLISH,
                arguments = listOf(
                    navArgument("fid") { type = NavType.IntType },
                    navArgument("tid") { type = NavType.IntType },
                ),
            ) { entry ->
                PublishScreen(
                    vm = vm,
                    nav = nav,
                    fid = entry.arguments?.getInt("fid") ?: 0,
                    tid = entry.arguments?.getInt("tid") ?: 0,
                )
            }

            composable(Routes.MESSAGES) { NotificationsMessagesScreen(vm, nav) }

            composable(
                route = Routes.MESSAGE_DETAIL,
                arguments = listOf(navArgument("did") { type = NavType.IntType }),
            ) { entry ->
                MessageDetailScreen(vm, nav, entry.arguments?.getInt("did") ?: 0)
            }

            composable(
                route = Routes.PROFILE,
                arguments = listOf(
                    navArgument("uid") { type = NavType.StringType },
                    navArgument("name") { type = NavType.StringType; defaultValue = "" },
                ),
            ) { entry ->
                UserProfileScreen(
                    vm = vm,
                    nav = nav,
                    uid = entry.arguments?.getString("uid") ?: "",
                    initialName = Uri.decode(entry.arguments?.getString("name") ?: ""),
                )
            }

            composable(Routes.LOGIN) { LoginScreen(vm, nav) }
            composable(Routes.SETTINGS) { SettingsScreen(vm, nav) }
            composable(Routes.FOLLOWED_NOTES) { FollowedAndNotesScreen(vm, nav) }
            composable(Routes.BLOCKLIST) { BlocklistScreen(vm, nav) }
            composable(Routes.ABOUT) { AboutScreen(vm, nav) }
            composable(Routes.BACKUP) { BackupRestoreScreen(vm, nav) }
            composable(Routes.FAVOURITES) { FavouritesHistoryScreen(vm, nav) }
            composable(Routes.LOGS) { LogsScreen(vm, nav) }

            composable(
                route = Routes.SEARCH_FORUM,
                arguments = listOf(
                    navArgument("fid") { type = NavType.IntType },
                    navArgument("name") { type = NavType.StringType; defaultValue = "" },
                ),
            ) { entry ->
                SearchScreen(
                    vm = vm,
                    nav = nav,
                    initialFid = entry.arguments?.getInt("fid"),
                    initialForumName = Uri.decode(entry.arguments?.getString("name") ?: ""),
                )
            }

            composable(
                route = Routes.SHARE_CARD,
                arguments = listOf(
                    navArgument("tid") { type = NavType.IntType },
                    navArgument("floorPid") { type = NavType.IntType; defaultValue = 0 },
                ),
            ) { entry ->
                ShareCardScreen(
                    vm = vm,
                    nav = nav,
                    tid = entry.arguments?.getInt("tid") ?: 0,
                    floorPid = entry.arguments?.getInt("floorPid") ?: 0,
                )
            }

            composable(
                route = Routes.PHOTO,
                arguments = listOf(navArgument("url") { type = NavType.StringType; defaultValue = "" }),
            ) { entry ->
                PhotoPreviewScreen(
                    nav = nav,
                    url = Uri.decode(entry.arguments?.getString("url") ?: ""),
                )
            }
        }

        SnackbarHost(
            hostState = snackbarHostState,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(bottom = 84.dp),
        )

        if (vm.showUpdateDialog) {
            InAppUpdateDialog(vm, onDismiss = { vm.showUpdateDialog = false })
        }
    }
}

@Composable
private fun MainTabsScreen(vm: AppViewModel, rootNav: androidx.navigation.NavController) {
    val tabNav = rememberNavController()
    val backStackEntry by tabNav.currentBackStackEntryAsState()
    val currentRoute = backStackEntry?.destination?.route ?: "forums"
    val tabs = listOf(
        Triple("forums", "版块", Icons.Default.Home),
        Triple("favourites", "收藏", Icons.Default.Favorite),
        Triple("search", "搜索", Icons.Default.Search),
        Triple("mine", "我的", Icons.Default.Person),
    )

    Scaffold(
        bottomBar = {
            NavigationBar {
                for ((route, label, icon) in tabs) {
                    NavigationBarItem(
                        selected = currentRoute == route,
                        onClick = {
                            if (currentRoute != route) {
                                tabNav.navigate(route) {
                                    popUpTo(tabNav.graph.findStartDestination().id) {
                                        saveState = true
                                    }
                                    launchSingleTop = true
                                    restoreState = true
                                }
                            }
                        },
                        icon = { Icon(icon, contentDescription = label) },
                        label = { Text(label) },
                    )
                }
            }
        },
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
    ) { padding ->
        NavHost(
            navController = tabNav,
            startDestination = "forums",
            modifier = Modifier.padding(padding),
            enterTransition = { DefaultTransitions.navBarEnter },
            exitTransition = { DefaultTransitions.navBarExit },
            popEnterTransition = { DefaultTransitions.navBarEnter },
            popExitTransition = { DefaultTransitions.navBarExit },
        ) {
            composable("forums") { ForumsScreen(vm, rootNav) }
            composable("favourites") { FavouritesHistoryScreen(vm, rootNav, showBackButton = false) }
            composable("search") { SearchScreen(vm, rootNav) }
            composable("mine") { MineScreen(vm, rootNav) }
        }
    }
}
