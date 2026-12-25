package id.nama.hiqeo.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import androidx.navigation.NavDestination
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavDestination.Companion.hierarchy
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.navigation
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import dev.chrisbanes.haze.rememberHazeState
import id.nama.hiqeo.R
import id.nama.hiqeo.core.push.AppRoute
import id.nama.hiqeo.core.push.SafetyAlerts
import id.nama.hiqeo.feature.achievements.ui.AchievementsScreen
import id.nama.hiqeo.feature.analytics.ui.AnalyticsScreen
import id.nama.hiqeo.feature.auth.AccountScreen
import id.nama.hiqeo.feature.auth.AuthViewModel
import id.nama.hiqeo.feature.auth.ProfileOnboardingScreen
import id.nama.hiqeo.feature.auth.SignInButtons
import id.nama.hiqeo.feature.guides.ui.BeginnerGuideScreen
import id.nama.hiqeo.feature.history.ui.HistoryDetailScreen
import id.nama.hiqeo.feature.history.ui.HistoryMapScreen
import id.nama.hiqeo.feature.history.ui.PetaRiwayat
import id.nama.hiqeo.feature.history.ui.RiwayatDetail
import id.nama.hiqeo.feature.home.ui.BerandaLink
import id.nama.hiqeo.feature.home.ui.BerandaScreen
import id.nama.hiqeo.feature.jejak.ui.JejakBaru
import id.nama.hiqeo.feature.jejak.ui.JejakCommentsScreen
import id.nama.hiqeo.feature.jejak.ui.JejakComposerScreen
import id.nama.hiqeo.feature.jejak.ui.JejakKomentar
import id.nama.hiqeo.feature.kartu.ui.Kartu
import id.nama.hiqeo.feature.kartu.ui.KartuScreen
import id.nama.hiqeo.feature.map.ui.MountainDetailScreen
import id.nama.hiqeo.feature.map.ui.MountainListScreen
import id.nama.hiqeo.feature.map.ui.Trail3DScreen
import id.nama.hiqeo.feature.map.ui.TrailMapScreen
import id.nama.hiqeo.feature.notifications.ui.NotificationsScreen
import id.nama.hiqeo.feature.notifications.ui.NotifikasiRoute
import id.nama.hiqeo.feature.plus.ui.ManageSubscriptionScreen
import id.nama.hiqeo.feature.plus.ui.PaywallScreen
import id.nama.hiqeo.feature.plus.ui.StudentVerificationScreen
import id.nama.hiqeo.feature.preparation.ui.EstimasiScreen
import id.nama.hiqeo.feature.preparation.ui.SiapNaikScreen
import id.nama.hiqeo.feature.profile.ui.ProfilPublik
import id.nama.hiqeo.feature.profile.ui.ProfileLink
import id.nama.hiqeo.feature.profile.ui.ProfileScreen
import id.nama.hiqeo.feature.profile.ui.PublicProfileScreen
import id.nama.hiqeo.feature.profile.ui.SettingsScreen
import id.nama.hiqeo.feature.recap.ui.RecapScreen
import id.nama.hiqeo.feature.safety.ui.EmergencyContactsScreen
import id.nama.hiqeo.feature.safety.ui.FirstAidScreen
import id.nama.hiqeo.feature.safety.ui.NearbySosOverlay
import id.nama.hiqeo.feature.safety.ui.SosScreen
import id.nama.hiqeo.feature.social.ui.CommunityChatScreen
import id.nama.hiqeo.feature.social.ui.FriendsScreen
import id.nama.hiqeo.feature.social.ui.KomunitasChat
import id.nama.hiqeo.feature.social.ui.SocialScreen
import id.nama.hiqeo.feature.tracking.ui.LacakHomeScreen
import id.nama.hiqeo.feature.tracking.ui.LiveTrackingScreen
import id.nama.hiqeo.feature.weather.ui.CuacaRuteScreen
import id.nama.hiqeo.ui.background.AppBackground
import id.nama.hiqeo.ui.background.BackgroundPage
import id.nama.hiqeo.ui.components.HiqeoSnackbarHost
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.glass.LocalHazeState
import id.nama.hiqeo.ui.glass.glassSource
import id.nama.hiqeo.ui.nav.HiqeoNavBar
import id.nama.hiqeo.ui.nav.NavBarItem
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.HiqeoMotion
import kotlin.reflect.KClass
import kotlinx.coroutines.launch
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
@Serializable data class CuacaRute(val mountainId: String, val trailId: String)
@Serializable data class EstimasiRute(val mountainId: String, val trailId: String)

/** [prepareJogging]: layar siap mulai jogging dari Hub Lacak; false = rekaman yang sudah berjalan. */
@Serializable data class LacakLive(val prepareJogging: Boolean = false)
@Serializable object AnalitikRoute
@Serializable object RekapRoute
@Serializable object Akun
@Serializable object LengkapiProfil
@Serializable object SosRoute
@Serializable object P3kRoute
@Serializable object KontakDarurat
@Serializable object PencapaianRoute
@Serializable object TemanRoute

/** [openBackup]: dibuka dari Kelola Langganan dengan bagian cadangan cloud terbuka. */
@Serializable data class PengaturanRoute(val openBackup: Boolean = false)

/** [requireFullSocial]: dibuka dari gerbang sosial, jadi paket Starter aktif tetap ditawari paket yang membuka fitur sosial. [student]: Paket Pelajar langsung terpilih. */
@Serializable data class PaywallRoute(val requireFullSocial: Boolean = false, val student: Boolean = false)
@Serializable object KelolaLanggananRoute
@Serializable object VerifikasiPelajarRoute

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
fun HiqeoNavHost(authViewModel: AuthViewModel, alerts: SafetyAlerts, shell: ShellViewModel) {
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
    val showNavBar = destination.isTabHome()
    val tabFades = remember { TabFades() }
    DisposableEffect(navController) {
        var last: NavDestination? = null
        val listener = NavController.OnDestinationChangedListener { _, next, _ ->
            tabFades.betweenTabs = last.isTabHome() && next.isTabHome()
            last = next
        }
        navController.addOnDestinationChangedListener(listener)
        onDispose { navController.removeOnDestinationChangedListener(listener) }
    }
    val hazeState = rememberHazeState()
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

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

    // Hanya dari tab utama: rute notifikasi, onboarding, atau layar yang dipulihkan sistem tidak ditimpa.
    val restoreLive by shell.liveRestore.pending.collectAsStateWithLifecycle()
    LaunchedEffect(restoreLive) {
        if (!restoreLive) return@LaunchedEffect
        shell.liveRestore.consume()
        if (tabs.any { navController.currentDestination?.hasRoute(it.home) == true }) navController.navigate(LacakLive()) { launchSingleTop = true }
    }
    val notificationOffered by shell.notificationOffered.collectAsStateWithLifecycle()

    CompositionLocalProvider(LocalHazeState provides hazeState, LocalHiqeoSnackbar provides snackbar) {
        // Galat akun tampil di layar mana pun, supaya sesi yang gagal dibuka tidak terlihat seperti tamu biasa. Lengkapi Profil menampilkannya di dekat isian.
        SnackbarEffect(state.error.takeUnless { destination?.hasRoute(LengkapiProfil::class) == true }, authViewModel::clearError)
        Box(Modifier.fillMaxSize()) {
            AppBackground(Modifier.glassSource(hazeState), page = backgroundPageFor(destination)) {
                TabHost(selectedTab.takeIf { showNavBar }, tabFades) { TabScreen(tabs[it].graph, navController, authViewModel, shell) }
                NavHost(
                    navController,
                    startDestination = BerandaGraph,
                    enterTransition = { if (tabFades.betweenTabs) EnterTransition.None else fadeIn(tween(HiqeoMotion.SCREEN_FADE_MS)) },
                    exitTransition = { if (tabFades.betweenTabs) ExitTransition.None else fadeOut(tween(HiqeoMotion.TAB_FADE_MS)) },
                ) {
                    tabGraphs(tabFades)
                    composable<PetaDetail> {
                        MountainDetailScreen(
                            onBack = navController::popBackStack,
                            onOpenTrail = { m, t -> navController.navigate(PetaJalur(m, t)) },
                            onOpenTrail3D = { m, t -> navController.navigate(PetaJalur3D(m, t)) },
                            onOpenWeather = { m, t -> navController.navigate(CuacaRute(m, t)) },
                            onOpenEstimate = { m, t -> navController.navigate(EstimasiRute(m, t)) },
                            onOpenPaywall = { navController.navigate(PaywallRoute()) },
                            onSignIn = { navController.navigate(Akun) },
                        )
                    }
                    composable<PetaJalur> {
                        TrailMapScreen(
                            onBack = navController::popBackStack,
                            onSiapNaik = { navController.navigate(SiapNaikRoute) },
                            onOpenLive = { navController.navigate(LacakLive()) },
                            onSos = { navController.navigate(SosRoute) },
                        )
                    }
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
                            onStarted = { navController.navigate(LacakLive()) { popUpTo<SiapNaikRoute> { inclusive = true } } },
                            onOpenPaywall = { navController.navigate(PaywallRoute()) },
                            onSignIn = { navController.navigate(Akun) },
                            onOpenWeather = { m, t -> navController.navigate(CuacaRute(m, t)) },
                            onOpenEstimate = { m, t -> navController.navigate(EstimasiRute(m, t)) },
                            onOpenMountain = { navController.navigate(PetaDetail(it)) },
                        )
                    }
                    composable<CuacaRute> { CuacaRuteScreen(onBack = navController::popBackStack) }
                    composable<EstimasiRute> { EstimasiScreen(onBack = navController::popBackStack) }
                    composable<LacakLive> { backStack ->
                        LiveTrackingScreen(backStack.toRoute<LacakLive>().prepareJogging, onBack = navController::popBackStack, onClosed = { navController.popBackStack() }, onSos = { navController.navigate(SosRoute) })
                    }
                    composable<AnalitikRoute> {
                        AnalyticsScreen(
                            onBack = navController::popBackStack,
                            // Kembali ke Hub Lacak tempat mode dipilih.
                            onStartActivity = { navController.popBackStack() },
                            onOpenPlans = { navController.navigate(PaywallRoute(requireFullSocial = true)) },
                        )
                    }
                    composable<RekapRoute> {
                        RecapScreen(
                            onBack = navController::popBackStack,
                            onStartActivity = { navController.popBackStack() },
                            onOpenPlans = { navController.navigate(PaywallRoute(requireFullSocial = true)) },
                        )
                    }
                    composable<SosRoute> {
                        SosScreen(
                            onBack = navController::popBackStack,
                            onContacts = { navController.navigate(KontakDarurat) },
                            onFirstAid = { navController.navigate(P3kRoute) },
                            onSignIn = { navController.navigate(Akun) },
                        )
                    }
                    composable<P3kRoute> { FirstAidScreen(onBack = navController::popBackStack, onOpenSos = { navController.navigate(SosRoute) }) }
                    composable<KontakDarurat> { EmergencyContactsScreen(onBack = navController::popBackStack, onSignIn = { navController.navigate(Akun) }) }
                    composable<RiwayatDetail> {
                        HistoryDetailScreen(
                            onBack = navController::popBackStack,
                            onCreateCard = { navController.navigate(Kartu(it)) },
                            onOpenMap = { navController.navigate(PetaRiwayat(it)) },
                            onShareJejak = { navController.navigate(JejakBaru(it)) },
                        )
                    }
                    composable<JejakBaru> {
                        JejakComposerScreen(
                            onBack = navController::popBackStack,
                            onPosted = {
                                navController.popBackStack()
                                scope.launch { snackbar.showSnackbar("Jejak dibagikan.") }
                            },
                            onSignIn = { navController.navigate(Akun) },
                            onOpenPlans = { navController.navigate(PaywallRoute()) },
                        )
                    }
                    composable<JejakKomentar> {
                        JejakCommentsScreen(onBack = navController::popBackStack, onOpenProfile = { navController.navigate(ProfilPublik(it)) })
                    }
                    composable<PetaRiwayat> { HistoryMapScreen(onBack = navController::popBackStack) }
                    composable<Kartu> { KartuScreen(onBack = navController::popBackStack) }
                    composable<PencapaianRoute> { AchievementsScreen(onBack = navController::popBackStack, onOpenCard = { navController.navigate(Kartu(badgeId = it)) }) }
                    composable<TemanRoute> {
                        FriendsScreen(
                            onBack = navController::popBackStack,
                            onOpenProfile = { navController.navigate(ProfilPublik(it)) },
                            onSignIn = { navController.navigate(Akun) },
                            onOpenPlans = { navController.navigate(PaywallRoute(requireFullSocial = true)) },
                        )
                    }
                    composable<ProfilPublik> {
                        PublicProfileScreen(
                            onBack = navController::popBackStack,
                            onSignIn = { navController.navigate(Akun) },
                            onOpenPlans = { navController.navigate(PaywallRoute(requireFullSocial = true)) },
                            onOpenFriends = { navController.navigate(TemanRoute) { launchSingleTop = true } },
                            onOpenRoute = { userId, hikeId -> navController.navigate(PetaRiwayat(hikeId, userId)) },
                            onOpenMountain = { navController.navigate(PetaDetail(it)) },
                            onOpenComments = { navController.navigate(JejakKomentar(it.id, it.authorId)) },
                        )
                    }
                    composable<KomunitasChat> {
                        CommunityChatScreen(
                            onBack = navController::popBackStack,
                            onOpenProfile = { navController.navigate(ProfilPublik(it)) },
                            onSignIn = { navController.navigate(Akun) },
                            onOpenPaywall = { navController.navigate(PaywallRoute(requireFullSocial = true)) },
                            onOpenFriends = { navController.navigate(TemanRoute) },
                        )
                    }
                    composable<NotifikasiRoute> {
                        NotificationsScreen(onBack = navController::popBackStack, onRoute = navController::openRoute, onSignIn = { navController.navigate(Akun) })
                    }
                    composable<PengaturanRoute> { backStack ->
                        SettingsScreen(
                            onBack = navController::popBackStack,
                            onOpenPlans = { navController.openPlans(PaywallRoute()) },
                            onManagePlus = { navController.navigate(KelolaLanggananRoute) { popUpTo<KelolaLanggananRoute> { inclusive = true } } },
                            onOpenContacts = { navController.navigate(KontakDarurat) },
                            openBackup = backStack.toRoute<PengaturanRoute>().openBackup,
                        )
                    }
                    composable<PaywallRoute> { backStack ->
                        val route = backStack.toRoute<PaywallRoute>()
                        PaywallScreen(
                            requireFullSocial = route.requireFullSocial,
                            student = route.student,
                            onBack = navController::popBackStack,
                            onSignIn = { navController.navigate(Akun) },
                            onManage = { navController.navigate(KelolaLanggananRoute) { popUpTo<KelolaLanggananRoute> { inclusive = true } } },
                            onVerifyStudent = { navController.navigate(VerifikasiPelajarRoute) },
                        )
                    }
                    composable<KelolaLanggananRoute> {
                        ManageSubscriptionScreen(
                            onBack = navController::popBackStack,
                            onOpenPlans = { navController.openPlans(PaywallRoute()) },
                            onVerifyStudent = { navController.navigate(VerifikasiPelajarRoute) },
                            onOpenBackup = { navController.navigate(PengaturanRoute(openBackup = true)) },
                        )
                    }
                    composable<VerifikasiPelajarRoute> {
                        StudentVerificationScreen(
                            onBack = navController::popBackStack,
                            onSignIn = { navController.navigate(Akun) },
                            onContinue = { navController.openPlans(PaywallRoute(student = true)) },
                        )
                    }
                    composable<PanduanPemulaRoute> { backStack ->
                        BeginnerGuideScreen(
                            initialTopicId = backStack.toRoute<PanduanPemulaRoute>().topicId,
                            onBack = navController::popBackStack,
                            onOpenSiapNaik = { navController.navigate(SiapNaikRoute) },
                            onOpenFirstAid = { navController.navigate(P3kRoute) },
                        )
                    }
                    composable<Akun> {
                        AccountScreen(state, authViewModel, onOpenPlus = { navController.navigate(PaywallRoute()) }, onBack = { navController.popBackStack() })
                    }
                    composable<LengkapiProfil> {
                        ProfileOnboardingScreen(state, authViewModel, onDone = { navController.popBackStack() }, onBack = { navController.popBackStack() })
                    }
                }
            }
            val navShift = with(LocalDensity.current) { 90.dp.roundToPx() }
            AnimatedVisibility(
                showNavBar,
                modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding(),
                enter = slideInVertically(tween(HiqeoMotion.NAV_HIDE_MS, easing = HiqeoMotion.navHide)) { navShift } + fadeIn(tween(HiqeoMotion.NAV_HIDE_MS, easing = HiqeoMotion.navHide)),
                exit = slideOutVertically(tween(HiqeoMotion.NAV_HIDE_MS, easing = HiqeoMotion.navHide)) { navShift } + fadeOut(tween(HiqeoMotion.NAV_HIDE_MS, easing = HiqeoMotion.navHide)),
            ) {
                HiqeoNavBar(
                    tabs.map { tab -> if (tab.graph == GrupGraph) tab.item.copy(badge = socialUnread) else tab.item },
                    selectedTab,
                    onSelect = { navController.switchTab(tabs[it].graph) },
                )
            }
            HiqeoSnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(bottom = if (showNavBar) NavBarReservedHeight else 0.dp))
            // Tidak di atas layar SOS, rekaman, atau login: hanya setelah pengguna kembali ke tab utama.
            NotificationPrompt(showNavBar && state.signedIn && !state.needsOnboarding && !notificationOffered && sosAlert == null, shell::onNotificationOffered)
            sosAlert?.let { NearbySosOverlay(it, onDismiss = alerts::dismiss) }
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
        on(PengaturanRoute::class, Akun::class, LengkapiProfil::class, SosRoute::class, KontakDarurat::class) -> BackgroundPage.Pengaturan
        on(PaywallRoute::class, KelolaLanggananRoute::class, VerifikasiPelajarRoute::class, CuacaRute::class, EstimasiRute::class, AnalitikRoute::class, RekapRoute::class) -> BackgroundPage.HiqeoPlus
        // Tab Peta native adalah daftar gunung (Flutter: peta penuh), jadi memakai konfigurasi petaDaftar.
        on(PetaGraph::class) -> BackgroundPage.PetaDaftar
        on(
            PetaDetail::class, PetaJalur::class, PetaJalur3D::class, LacakLive::class,
            RiwayatDetail::class, PetaRiwayat::class, PencapaianRoute::class, TemanRoute::class, P3kRoute::class,
            PanduanPemulaRoute::class, Kartu::class, KomunitasChat::class, ProfilPublik::class, JejakBaru::class, JejakKomentar::class,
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

/** Paywall, Kelola Langganan, dan Verifikasi Pelajar saling membuka; Paywall lama dibuang supaya Kembali tidak berputar-putar. */
private fun NavHostController.openPlans(route: PaywallRoute) = navigate(route) { popUpTo<PaywallRoute> { inclusive = true } }

private fun NavHostController.switchTab(graph: Any) {
    val start = this.graph.findStartDestination().id
    navigate(graph) {
        popUpTo(start) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

/** Rute tab hanya membawa transisi dan tumpukan navigasinya; layarnya digambar [TabHost] lewat [TabScreen]. */
private fun NavGraphBuilder.tabGraphs(fades: TabFades) {
    navigation<BerandaGraph>(startDestination = BerandaHome) { composable<BerandaHome> { TabFade(tabIndex(BerandaGraph), fades) } }
    navigation<PetaGraph>(startDestination = PetaHome) { composable<PetaHome> { TabFade(tabIndex(PetaGraph), fades) } }
    navigation<LacakGraph>(startDestination = LacakHome) { composable<LacakHome> { TabFade(tabIndex(LacakGraph), fades) } }
    navigation<GrupGraph>(startDestination = GrupHome) { composable<GrupHome> { TabFade(tabIndex(GrupGraph), fades) } }
    navigation<ProfilGraph>(startDestination = ProfilHome) { composable<ProfilHome> { TabFade(tabIndex(ProfilGraph), fades) } }
}

private fun tabIndex(graph: Any) = tabs.indexOfFirst { it.graph == graph }

private fun NavDestination?.isTabHome() = this != null && tabs.any { hasRoute(it.home) }

@Composable
private fun TabScreen(graph: Any, nav: NavHostController, authViewModel: AuthViewModel, shell: ShellViewModel) {
    when (graph) {
        BerandaGraph -> BerandaScreen(
            onOpen = { link ->
                when (link) {
                    BerandaLink.Profil -> if (authViewModel.state.value.signedIn) nav.switchTab(ProfilGraph) else nav.navigate(Akun)
                    BerandaLink.Akun -> nav.navigate(Akun)
                    BerandaLink.Notifikasi -> nav.navigate(NotifikasiRoute)
                    BerandaLink.SiapNaik -> nav.navigate(SiapNaikRoute)
                    BerandaLink.Lacak -> nav.switchTab(LacakGraph)
                    BerandaLink.Sos -> nav.navigate(SosRoute)
                    BerandaLink.P3k -> nav.navigate(P3kRoute)
                    BerandaLink.Pencapaian -> nav.navigate(PencapaianRoute)
                    BerandaLink.Plus -> nav.navigate(PaywallRoute())
                    BerandaLink.Panduan -> nav.navigate(PanduanPemulaRoute())
                }
            },
            onOpenKartu = { nav.navigate(Kartu(it)) },
            onOpenWeather = { mountainId, trailId -> nav.navigate(CuacaRute(mountainId, trailId)) },
        )
        PetaGraph -> MountainListScreen(onOpen = { nav.navigate(PetaDetail(it)) })
        LacakGraph -> LacakHomeScreen(
            onHiking = { nav.navigate(SiapNaikRoute) },
            onOpenLive = { nav.navigate(LacakLive(it)) },
            onRiwayat = {
                shell.requestHistory(true)
                nav.switchTab(ProfilGraph)
            },
            onAnalytics = { nav.navigate(AnalitikRoute) },
            onRecap = { nav.navigate(RekapRoute) },
            onSignIn = { nav.navigate(Akun) },
            onOpenPaywall = { nav.navigate(PaywallRoute(requireFullSocial = true)) },
        )
        GrupGraph -> SocialScreen(
            onOpenCommunity = { nav.navigate(KomunitasChat(it)) },
            onSignIn = { nav.navigate(Akun) },
            onOpenPaywall = { nav.navigate(PaywallRoute(requireFullSocial = true)) },
            onOpenProfile = { nav.navigate(ProfilPublik(it)) },
            onOpenSettings = { nav.navigate(PengaturanRoute()) },
            onShareJejak = { nav.navigate(JejakBaru(it)) },
            onOpenComments = { nav.navigate(JejakKomentar(it.id, it.authorId)) },
            onOpenMountain = { nav.navigate(PetaDetail(it)) },
        )
        ProfilGraph -> ProfileScreen(
            showHistory = shell.historyRequested.collectAsStateWithLifecycle().value,
            onHistoryShown = { shell.requestHistory(false) },
            onOpen = { link ->
                when (link) {
                    ProfileLink.Akun -> nav.navigate(Akun)
                    ProfileLink.Lacak -> nav.switchTab(LacakGraph)
                    ProfileLink.Teman -> nav.navigate(TemanRoute)
                    ProfileLink.Pencapaian -> nav.navigate(PencapaianRoute)
                    ProfileLink.Plus -> nav.navigate(PaywallRoute())
                    ProfileLink.Langganan -> nav.navigate(KelolaLanggananRoute)
                    ProfileLink.Pengaturan -> nav.navigate(PengaturanRoute())
                    ProfileLink.JejakBaru -> nav.navigate(JejakBaru())
                }
            },
            onOpenSession = { nav.navigate(RiwayatDetail(it)) },
            onOpenMountain = { nav.navigate(PetaDetail(it)) },
            onOpenComments = { nav.navigate(JejakKomentar(it.id, it.authorId)) },
            signIn = {
                val state by authViewModel.state.collectAsStateWithLifecycle()
                SignInButtons(state, authViewModel)
            },
        )
    }
}
