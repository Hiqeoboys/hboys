package id.nama.hiqeo.ui

import androidx.compose.material3.SnackbarHostState
import id.nama.hiqeo.ui.components.HiqeoSnackbarHost
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import androidx.compose.runtime.remember
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavDestination
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavDestination.Companion.hierarchy
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.navigation
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import dev.chrisbanes.haze.hazeSource
import dev.chrisbanes.haze.rememberHazeState
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.achievements.ui.AchievementsScreen
import id.nama.hiqeo.feature.auth.AccountScreen
import id.nama.hiqeo.feature.guides.ui.BeginnerGuideScreen
import id.nama.hiqeo.feature.history.ui.HistoryDetailScreen
import id.nama.hiqeo.feature.history.ui.HistoryListScreen
import id.nama.hiqeo.feature.history.ui.RiwayatDetail
import id.nama.hiqeo.feature.kartu.ui.Kartu
import id.nama.hiqeo.feature.kartu.ui.KartuScreen
import id.nama.hiqeo.feature.profile.ui.ProfilPublik
import id.nama.hiqeo.feature.profile.ui.ProfileScreen
import id.nama.hiqeo.feature.profile.ui.PublicProfileScreen
import id.nama.hiqeo.feature.plus.ui.PaywallScreen
import id.nama.hiqeo.feature.profile.ui.SettingsScreen
import id.nama.hiqeo.feature.notifications.ui.NotificationsScreen
import id.nama.hiqeo.feature.notifications.ui.NotifikasiRoute
import id.nama.hiqeo.feature.social.ui.CommunityChatScreen
import id.nama.hiqeo.feature.social.ui.CommunityInfoScreen
import id.nama.hiqeo.feature.social.ui.FriendsScreen
import id.nama.hiqeo.feature.social.ui.KomunitasChat
import id.nama.hiqeo.feature.social.ui.KomunitasInfo
import id.nama.hiqeo.feature.social.ui.SocialScreen
import id.nama.hiqeo.feature.auth.AuthUiState
import id.nama.hiqeo.feature.auth.AuthViewModel
import id.nama.hiqeo.feature.auth.ProfileOnboardingScreen
import id.nama.hiqeo.core.push.AppRoute
import id.nama.hiqeo.core.push.SafetyAlerts
import id.nama.hiqeo.feature.safety.ui.EmergencyContactsScreen
import id.nama.hiqeo.feature.safety.ui.FirstAidDetailScreen
import id.nama.hiqeo.feature.safety.ui.FirstAidListScreen
import id.nama.hiqeo.feature.safety.ui.NearbySosOverlay
import id.nama.hiqeo.feature.safety.ui.SosScreen
import id.nama.hiqeo.feature.map.ui.MountainDetailScreen
import id.nama.hiqeo.feature.map.ui.MountainListScreen
import id.nama.hiqeo.feature.map.ui.Trail3DScreen
import id.nama.hiqeo.feature.map.ui.TrailMapScreen
import id.nama.hiqeo.feature.tracking.ui.LacakHomeScreen
import id.nama.hiqeo.feature.tracking.ui.LiveTrackingScreen
import id.nama.hiqeo.feature.tracking.ui.SiapNaikScreen
import id.nama.hiqeo.ui.background.AppBackground
import id.nama.hiqeo.ui.background.BackgroundPage
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.LocalHazeState
import id.nama.hiqeo.ui.nav.HiqeoNavBar
import id.nama.hiqeo.ui.nav.NavBarItem
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.reflect.KClass
import kotlinx.serialization.Serializable

// Tab: tiap tab satu graf bersarang agar back stack-nya disimpan saat berpindah tab (setara StatefulShellRoute.indexedStack).
@Serializable object BerandaGraph
@Serializable object BerandaHome
@Serializable object PetaGraph
@Serializable object PetaHome
@Serializable object LacakGraph
@Serializable object LacakHome
@Serializable object GrupGraph
@Serializable object GrupHome
@Serializable object ProfilGraph
@Serializable object ProfilHome

// Rute penuh layar (navbar disembunyikan).
@Serializable data class PetaDetail(val mountainId: String)
@Serializable data class PetaJalur(val mountainId: String, val trailId: String)
@Serializable data class PetaJalur3D(val mountainId: String, val trailId: String)
@Serializable object SiapNaikRoute
@Serializable object LacakLive
@Serializable object Akun
@Serializable object LengkapiProfil
@Serializable object SosRoute
@Serializable object P3kRoute
@Serializable data class P3kDetail(val topicId: String)
@Serializable object KontakDarurat
@Serializable object RiwayatRoute
@Serializable object PencapaianRoute
@Serializable object TemanRoute
@Serializable object PengaturanRoute

@Serializable object PaywallRoute

/** `/panduan-pemula?topik=` Flutter: [topicId] membuka dan menggulir ke satu topik. */
@Serializable data class PanduanPemulaRoute(val topicId: String? = null)

private class Tab(val graph: Any, val home: KClass<*>, val item: NavBarItem)

private val tabs = listOf(
    Tab(BerandaGraph, BerandaHome::class, NavBarItem("Beranda", R.drawable.ic_lucide_house)),
    Tab(PetaGraph, PetaHome::class, NavBarItem("Peta", R.drawable.ic_lucide_map)),
    Tab(LacakGraph, LacakHome::class, NavBarItem("Track", R.drawable.ic_lucide_activity)),
    Tab(GrupGraph, GrupHome::class, NavBarItem("Sosial", R.drawable.ic_lucide_users)),
    Tab(ProfilGraph, ProfilHome::class, NavBarItem("Profil", R.drawable.ic_lucide_user)),
)

@Composable
fun HiqeoNavHost(authViewModel: AuthViewModel, alerts: SafetyAlerts, shell: ShellViewModel = hiltViewModel()) {
    val navController = rememberNavController()
    val socialUnread by shell.socialUnread.collectAsStateWithLifecycle()
    val userId by shell.userId.collectAsStateWithLifecycle()
    // Badge Sosial disegarkan saat aplikasi kembali ke depan dan saat akun berganti.
    LifecycleStartEffect(userId) {
        shell.refresh()
        onStopOrDispose {}
    }
    val state by authViewModel.state.collectAsStateWithLifecycle()
    val entry by navController.currentBackStackEntryAsState()
    val destination = entry?.destination
    val selectedTab = tabs.indexOfFirst { tab -> destination?.hierarchy?.any { it.hasRoute(tab.graph::class) } == true }.coerceAtLeast(0)
    val showNavBar = tabs.any { destination?.hasRoute(it.home) == true }
    val hazeState = rememberHazeState()
    val snackbar = remember { SnackbarHostState() }

    val sosAlert by alerts.alert.collectAsStateWithLifecycle()
    val pendingRoute by alerts.route.collectAsStateWithLifecycle()

    LaunchedEffect(state.needsOnboarding) {
        if (state.needsOnboarding) navController.navigate(LengkapiProfil) { launchSingleTop = true }
    }
    // Rute dari ketukan notifikasi push (MainActivity) dan baris inbox.
    LaunchedEffect(pendingRoute) {
        pendingRoute?.let {
            alerts.consumeRoute()
            navController.openRoute(it)
        }
    }

    CompositionLocalProvider(LocalHazeState provides hazeState, LocalHiqeoSnackbar provides snackbar) {
        Box(Modifier.fillMaxSize()) {
            AppBackground(Modifier.hazeSource(hazeState), page = backgroundPageFor(destination)) {
                NavHost(
                    navController,
                    startDestination = BerandaGraph,
                    enterTransition = { fadeIn(tween(HiqeoMotion.SCREEN_FADE_MS)) },
                    exitTransition = { fadeOut(tween(HiqeoMotion.TAB_FADE_MS)) },
                ) {
                    tabGraphs(navController, state)
                    composable<PetaDetail> {
                        MountainDetailScreen(
                            onBack = navController::popBackStack,
                            onOpenTrail = { m, t -> navController.navigate(PetaJalur(m, t)) },
                            onOpenTrail3D = { m, t -> navController.navigate(PetaJalur3D(m, t)) },
                            onOpenPaywall = { navController.navigate(PaywallRoute) },
                        )
                    }
                    composable<PetaJalur> { TrailMapScreen(onBack = navController::popBackStack) }
                    composable<PetaJalur3D> { backStack ->
                        val route = backStack.toRoute<PetaJalur3D>()
                        Trail3DScreen(
                            onBack = navController::popBackStack,
                            // WebGL tidak tersedia: ganti layar 3D dengan peta 2D jalur yang sama.
                            onOpen2D = { navController.navigate(PetaJalur(route.mountainId, route.trailId)) { popUpTo<PetaJalur3D> { inclusive = true } } },
                        )
                    }
                    composable<SiapNaikRoute> {
                        SiapNaikScreen(
                            onBack = navController::popBackStack,
                            onStarted = { navController.navigate(LacakLive) { popUpTo<SiapNaikRoute> { inclusive = true } } },
                            onOpenPaywall = { navController.navigate(PaywallRoute) },
                        )
                    }
                    composable<LacakLive> {
                        LiveTrackingScreen(onBack = navController::popBackStack, onClosed = { navController.popBackStack() }, onSos = { navController.navigate(SosRoute) })
                    }
                    composable<SosRoute> {
                        SosScreen(
                            onBack = navController::popBackStack,
                            onContacts = { navController.navigate(KontakDarurat) },
                            onFirstAid = { navController.navigate(P3kRoute) },
                        )
                    }
                    composable<P3kRoute> { FirstAidListScreen(onBack = navController::popBackStack, onOpen = { navController.navigate(P3kDetail(it)) }) }
                    composable<P3kDetail> { backStack ->
                        FirstAidDetailScreen(backStack.toRoute<P3kDetail>().topicId, onBack = navController::popBackStack)
                    }
                    composable<KontakDarurat> { EmergencyContactsScreen(onBack = navController::popBackStack) }
                    composable<RiwayatRoute> {
                        HistoryListScreen(
                            onBack = navController::popBackStack,
                            onOpen = { navController.navigate(RiwayatDetail(it)) },
                            onOpenPaywall = { navController.navigate(PaywallRoute) },
                        )
                    }
                    composable<RiwayatDetail> {
                        HistoryDetailScreen(
                            onBack = navController::popBackStack,
                            onCreateCard = { navController.navigate(Kartu(it)) },
                        )
                    }
                    composable<Kartu> { KartuScreen(onBack = navController::popBackStack) }
                    composable<PencapaianRoute> { AchievementsScreen(onBack = navController::popBackStack) }
                    composable<TemanRoute> {
                        FriendsScreen(onBack = navController::popBackStack, onOpenProfile = { navController.navigate(ProfilPublik(it)) })
                    }
                    composable<ProfilPublik> { PublicProfileScreen(onBack = navController::popBackStack) }
                    composable<KomunitasChat> {
                        CommunityChatScreen(onBack = navController::popBackStack, onOpenInfo = { navController.navigate(KomunitasInfo(it)) })
                    }
                    composable<KomunitasInfo> {
                        CommunityInfoScreen(
                            onBack = navController::popBackStack,
                            // Keluar/hapus: kembali ke daftar komunitas, ruang chat ikut ditutup.
                            onGone = { navController.popBackStack<KomunitasChat>(inclusive = true) },
                            onOpenProfile = { navController.navigate(ProfilPublik(it)) },
                        )
                    }
                    composable<NotifikasiRoute> {
                        NotificationsScreen(onBack = navController::popBackStack, onRoute = navController::openRoute)
                    }
                    composable<PengaturanRoute> { SettingsScreen(onBack = navController::popBackStack) }
                    composable<PaywallRoute> { PaywallScreen(onBack = navController::popBackStack) }
                    composable<PanduanPemulaRoute> { backStack ->
                        BeginnerGuideScreen(
                            initialTopicId = backStack.toRoute<PanduanPemulaRoute>().topicId,
                            onBack = navController::popBackStack,
                            onOpenSiapNaik = { navController.navigate(SiapNaikRoute) },
                            onOpenFirstAid = { navController.navigate(P3kRoute) },
                        )
                    }
                    composable<Akun> {
                        AccountScreen(state, authViewModel, onEditProfile = { navController.navigate(LengkapiProfil) })
                    }
                    composable<LengkapiProfil> {
                        ProfileOnboardingScreen(state, authViewModel, onDone = { navController.popBackStack() })
                    }
                }
            }
            AnimatedVisibility(
                showNavBar,
                modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding(),
                enter = slideInVertically(tween(HiqeoMotion.NAV_HIDE_MS, easing = HiqeoMotion.navHide)) { it * 2 },
                exit = slideOutVertically(tween(HiqeoMotion.NAV_HIDE_MS, easing = HiqeoMotion.navHide)) { it * 2 },
            ) {
                HiqeoNavBar(
                    tabs.map { tab -> if (tab.graph == GrupGraph) tab.item.copy(badge = socialUnread) else tab.item },
                    selectedTab,
                    onSelect = { navController.switchTab(tabs[it].graph) },
                )
            }
            HiqeoSnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(bottom = if (showNavBar) NavBarReservedHeight else 0.dp))
            sosAlert?.let { NearbySosOverlay(it, onDismiss = alerts::dismiss, modifier = Modifier.align(Alignment.TopCenter)) }
        }
    }
}

/**
 * Latar per rute seperti Flutter: tab memakai halaman cabang shell (`_pageForBranch`), rute penuh layar memakai
 * `PageBackground(page:)` masing-masing. Rute yang di Flutter hanya menggambar kisi titik di atas `canvasColor`
 * (tanpa aura) dipetakan ke [BackgroundPage.PetaPenuh].
 */
private fun backgroundPageFor(destination: NavDestination?): BackgroundPage {
    fun on(vararg routes: KClass<*>) = destination?.hierarchy?.any { d -> routes.any { d.hasRoute(it) } } == true
    return when {
        on(BerandaGraph::class, NotifikasiRoute::class, SiapNaikRoute::class) -> BackgroundPage.Beranda
        on(LacakGraph::class) -> BackgroundPage.Track
        on(GrupGraph::class) -> BackgroundPage.Grup
        on(ProfilGraph::class) -> BackgroundPage.Profil
        on(PengaturanRoute::class, Akun::class, LengkapiProfil::class, SosRoute::class) -> BackgroundPage.Pengaturan
        on(PaywallRoute::class) -> BackgroundPage.HiqeoPlus
        // Tab Peta native adalah daftar gunung (Flutter: peta penuh), jadi memakai konfigurasi petaDaftar.
        on(PetaGraph::class) -> BackgroundPage.PetaDaftar
        on(
            PetaDetail::class, PetaJalur::class, PetaJalur3D::class, LacakLive::class, RiwayatRoute::class,
            RiwayatDetail::class, PencapaianRoute::class, TemanRoute::class, P3kRoute::class, P3kDetail::class,
            PanduanPemulaRoute::class, Kartu::class,
        ) -> BackgroundPage.PetaPenuh
        else -> BackgroundPage.Lainnya
    }
}

private fun NavHostController.openRoute(route: AppRoute) {
    when (route) {
        is AppRoute.Community -> navigate(KomunitasChat(route.communityId)) { launchSingleTop = true }
        AppRoute.Friends -> navigate(TemanRoute) { launchSingleTop = true }
        AppRoute.Contacts -> navigate(KontakDarurat) { launchSingleTop = true }
        AppRoute.Notifications -> navigate(NotifikasiRoute) { launchSingleTop = true }
    }
}

private fun NavHostController.switchTab(graph: Any) {
    val start = this.graph.findStartDestination().id
    navigate(graph) {
        popUpTo(start) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

private fun androidx.navigation.NavGraphBuilder.tabGraphs(nav: NavHostController, state: AuthUiState) {
    navigation<BerandaGraph>(startDestination = BerandaHome) {
        composable<BerandaHome> {
            val username = state.user?.username
            TabHome(
                title = stringResource(R.string.app_name),
                subtitle = if (state.signedIn && username != null) stringResource(R.string.home_signed_in, username) else stringResource(R.string.home_guest),
                links = listOf(
                    "Siap Naik" to { nav.navigate(SiapNaikRoute) },
                    "Panduan Pemula" to { nav.navigate(PanduanPemulaRoute()) },
                    "P3K" to { nav.navigate(P3kRoute) },
                    "SOS" to { nav.navigate(SosRoute) },
                    stringResource(R.string.home_open_account) to { nav.navigate(Akun) },
                ),
            )
        }
    }
    navigation<PetaGraph>(startDestination = PetaHome) {
        composable<PetaHome> { MountainListScreen(onOpen = { nav.navigate(PetaDetail(it)) }) }
    }
    navigation<LacakGraph>(startDestination = LacakHome) {
        composable<LacakHome> {
            LacakHomeScreen(
                onHiking = { nav.navigate(SiapNaikRoute) },
                onOpenLive = { nav.navigate(LacakLive) },
                onRiwayat = { nav.navigate(RiwayatRoute) },
            )
        }
    }
    navigation<GrupGraph>(startDestination = GrupHome) {
        composable<GrupHome> {
            SocialScreen(
                onOpenCommunity = { nav.navigate(KomunitasChat(it)) },
                onOpenNotifications = { nav.navigate(NotifikasiRoute) },
                onOpenFriends = { nav.navigate(TemanRoute) },
                onSignIn = { nav.navigate(Akun) },
                onOpenPaywall = { nav.navigate(PaywallRoute) },
                onOpenProfile = { nav.navigate(ProfilPublik(it)) },
            )
        }
    }
    navigation<ProfilGraph>(startDestination = ProfilHome) {
        composable<ProfilHome> {
            ProfileScreen(
                onAccount = { nav.navigate(Akun) },
                onOpenKartu = { nav.navigate(Kartu(it)) },
                onOpenHistory = { nav.navigate(RiwayatRoute) },
                links = listOf(
                    stringResource(R.string.home_open_account) to { nav.navigate(Akun) },
                    "Riwayat" to { nav.navigate(RiwayatRoute) },
                    "Teman" to { nav.navigate(TemanRoute) },
                    "Pencapaian" to { nav.navigate(PencapaianRoute) },
                    "Kontak Darurat" to { nav.navigate(KontakDarurat) },
                    "Hiqeo Plus" to { nav.navigate(PaywallRoute) },
                    "Pengaturan" to { nav.navigate(PengaturanRoute) },
                ),
            )
        }
    }
}

/** Isi sementara tab Fase 2: judul + tautan ke rute penuh layar. */
@Composable
private fun TabHome(title: String, subtitle: String?, links: List<Pair<String, () -> Unit>>) {
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    val dir = LocalLayoutDirection.current
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(
            start = insets.calculateStartPadding(dir) + HiqeoSpacing.lg,
            end = insets.calculateEndPadding(dir) + HiqeoSpacing.lg,
            top = insets.calculateTopPadding() + HiqeoSpacing.lg,
            bottom = insets.calculateBottomPadding() + NavBarReservedHeight,
        ),
        verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
    ) {
        item { Text(title, style = MaterialTheme.typography.displaySmall) }
        subtitle?.let { item { Text(it, style = MaterialTheme.typography.bodyMedium, color = LocalHiqeoColors.current.textSecondary) } }
        items(links, key = { it.first }) { (label, onClick) ->
            GlassSurface(Modifier.fillMaxWidth(), onClick = onClick) {
                Text(label, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(horizontal = HiqeoSpacing.xl, vertical = 18.dp))
            }
        }
    }
}
