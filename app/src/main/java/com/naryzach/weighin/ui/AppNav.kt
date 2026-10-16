package com.naryzach.weighin.ui

import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.automirrored.filled.ShowChart
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.naryzach.weighin.core.Units
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.components.LocalSnackbar
import com.naryzach.weighin.ui.history.HistoryScreen
import com.naryzach.weighin.ui.home.HomeScreen
import com.naryzach.weighin.ui.settings.DiagnosticsScreen
import com.naryzach.weighin.ui.settings.OnboardingScreen
import com.naryzach.weighin.ui.settings.PairScreen
import com.naryzach.weighin.ui.settings.PrivacyScreen
import com.naryzach.weighin.ui.settings.SettingsScreen
import com.naryzach.weighin.ui.trends.TrendsScreen
import kotlinx.coroutines.flow.StateFlow

private enum class Tab(val route: String, val label: String, val icon: ImageVector) {
    HOME("home", "Today", Icons.Filled.Home),
    TRENDS("trends", "Trends", Icons.AutoMirrored.Filled.ShowChart),
    HISTORY("history", "History", Icons.Filled.History),
}

@Composable
fun AppNav(openPrivacy: StateFlow<Boolean>, onPrivacyHandled: () -> Unit) {
    val c = LocalContainer.current
    val settings by c.settingsState.collectAsStateWithLifecycle()
    val s = settings ?: return // first frame: the settings file is still being read
    val nav = rememberNavController()
    val snackbar = remember { SnackbarHostState() }
    val backStack by nav.currentBackStackEntryAsState()
    val route = backStack?.destination?.route
    val showBar = Tab.entries.any { it.route == route }
    val wantsPrivacy by openPrivacy.collectAsStateWithLifecycle()

    // listen for the scale while the app is on screen and a scale is paired
    LifecycleResumeEffect(s.scaleAddress, s.profileSet, s.units) {
        if (s.profileSet && s.scaleAddress != null) c.scale.startListening(s.scaleAddress, s.scaleName, s.units)
        onPauseOrDispose { c.scale.stopListening() }
    }

    // a reading from the scale: confirm it and leave a way back
    LaunchedEffect(Unit) {
        c.saved.collect { m ->
            val units = c.settingsState.value?.units ?: s.units
            val r = snackbar.showSnackbar("Saved ${Units.weight(m.weightKg, units)}", "Undo", duration = SnackbarDuration.Long)
            if (r == SnackbarResult.ActionPerformed) c.repo.delete(m)
        }
    }
    LaunchedEffect(wantsPrivacy) {
        if (wantsPrivacy) { nav.navigate("privacy"); onPrivacyHandled() }
    }

    CompositionLocalProvider(LocalSnackbar provides snackbar) {
        if (!s.profileSet) {
            Scaffold(snackbarHost = { SnackbarHost(snackbar) }) { padding ->
                androidx.compose.foundation.layout.Box(Modifier.padding(padding)) { OnboardingScreen() }
            }
            return@CompositionLocalProvider
        }
        Scaffold(
            snackbarHost = { SnackbarHost(snackbar) },
            bottomBar = {
                if (showBar) NavigationBar {
                    Tab.entries.forEach { tab ->
                        NavigationBarItem(
                            selected = route == tab.route,
                            onClick = {
                                if (tab.route == Tab.HOME.route) {
                                    if (!nav.popBackStack(Tab.HOME.route, inclusive = false)) {
                                        nav.navigate(Tab.HOME.route) {
                                            popUpTo(nav.graph.findStartDestination().id) { saveState = true }
                                            launchSingleTop = true
                                            restoreState = true
                                        }
                                    }
                                } else {
                                    nav.navigate(tab.route) {
                                        popUpTo(nav.graph.findStartDestination().id) { saveState = true }
                                        launchSingleTop = true
                                        restoreState = true
                                    }
                                }
                            },
                            icon = { Icon(tab.icon, null) },
                            label = { Text(tab.label) },
                        )
                    }
                }
            },
        ) { padding ->
            NavHost(
                nav,
                startDestination = Tab.HOME.route,
                modifier = Modifier.padding(padding).consumeWindowInsets(padding),
                enterTransition = { fadeIn(animationSpec = tween(120)) },
                exitTransition = { fadeOut(animationSpec = tween(120)) },
                popEnterTransition = { fadeIn(animationSpec = tween(120)) },
                popExitTransition = { fadeOut(animationSpec = tween(120)) },
            ) {
                composable(Tab.HOME.route) {
                    HomeScreen(
                        onOpenSettings = { nav.navigate("settings") },
                        onOpenPair = { nav.navigate("pair") },
                        onOpenTrends = {
                            nav.navigate(Tab.TRENDS.route) {
                                popUpTo(nav.graph.findStartDestination().id) { saveState = true }
                                launchSingleTop = true
                                restoreState = true
                            }
                        },
                        onOpenHealthSettings = { nav.navigate("settings") },
                    )
                }
                composable(Tab.TRENDS.route) { TrendsScreen() }
                composable(Tab.HISTORY.route) { HistoryScreen() }
                composable("settings") {
                    SettingsScreen(
                        onBack = { nav.popBackStack() },
                        onOpenPair = { nav.navigate("pair") },
                        onOpenDiagnostics = { nav.navigate("diagnostics") },
                        onOpenPrivacy = { nav.navigate("privacy") },
                    )
                }
                composable("pair") { PairScreen(onBack = { nav.popBackStack() }) }
                composable("diagnostics") { DiagnosticsScreen(onBack = { nav.popBackStack() }) }
                composable("privacy") { PrivacyScreen(onBack = { nav.popBackStack() }) }
            }
        }
    }
}
