package com.naryzach.weighin

import android.content.Intent
import android.os.Bundle
import android.graphics.Color
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.LaunchedEffect
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.naryzach.weighin.data.ThemeMode
import com.naryzach.weighin.ui.AppNav
import com.naryzach.weighin.ui.components.LocalContainer
import com.naryzach.weighin.ui.theme.WeighInTheme
import kotlinx.coroutines.flow.MutableStateFlow

class MainActivity : ComponentActivity() {
    /** Health Connect opened us to explain why WeighIn wants its permissions. */
    private val openPrivacy = MutableStateFlow(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val container = (application as WeighInApp).container
        if (savedInstanceState == null) handle(intent)
        setContent {
            val settings by container.settingsState.collectAsStateWithLifecycle()
            // the clock and battery icons must follow the app's own light/dark choice, not just the system's
            val systemDark = isSystemInDarkTheme()
            val dark = when (settings?.themeMode ?: ThemeMode.SYSTEM) {
                ThemeMode.SYSTEM -> systemDark
                ThemeMode.LIGHT -> false
                ThemeMode.DARK -> true
            }
            LaunchedEffect(dark) {
                enableEdgeToEdge(
                    statusBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT) { dark },
                    navigationBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT) { dark },
                )
            }
            CompositionLocalProvider(LocalContainer provides container) {
                WeighInTheme(settings?.themeMode ?: ThemeMode.SYSTEM) {
                    AppNav(openPrivacy, onPrivacyHandled = { openPrivacy.value = false })
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent?) {
        when (intent?.action) {
            "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE", "android.intent.action.VIEW_PERMISSION_USAGE" -> openPrivacy.value = true
        }
    }
}
