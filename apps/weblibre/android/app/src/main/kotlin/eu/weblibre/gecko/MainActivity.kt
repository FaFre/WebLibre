/*
 * Copyright (c) 2024-2025 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
package eu.weblibre.gecko

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.ActionMode
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentManager
import eu.weblibre.flutter_mozilla_components.FlutterEngineCoordinator
import eu.weblibre.flutter_mozilla_components.HomePressDispatcher
import eu.weblibre.flutter_mozilla_components.dispatchWebAuthnResult
import eu.weblibre.flutter_mozilla_components.feature.TextSelectionTracker
import eu.weblibre.flutter_mozilla_components.lock.BrowserLockCover
import eu.weblibre.flutter_mozilla_components.services.MediaTabSwitchIntents
import eu.weblibre.flutter_mozilla_components.startup.LaunchTrust
import eu.weblibre.flutter_mozilla_components.startup.StartupIntentBroker
import eu.weblibre.flutter_mozilla_components.startup.StartupPaths
import eu.weblibre.simple_intent_receiver.IntentApprovals
import eu.weblibre.simple_intent_receiver.IntentCallerResolver
import eu.weblibre.simple_intent_receiver.IntentReceiverHost
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class MainActivity : FlutterFragmentActivity(), IntentReceiverHost {
    companion object {
        private const val TAG = "MainActivity"

        /** Marks the intent [checkAndExitPiP] sends to itself. */
        private const val EXTRA_EXIT_PIP = "eu.weblibre.gecko.EXIT_PIP"

        private const val STATE_INTENT_PROCESS = "eu.weblibre.gecko.INTENT_PROCESS"
        private val intentProcessId = UUID.randomUUID().toString()
    }

    private val TRIM_MEMORY_CHANNEL = "eu.weblibre.flutter_mozilla_components/trim_memory"
    private val ACTIVITY_CHANNEL = "eu.weblibre.gecko/activity"
    private val NAVIGATION_BAR_CHANNEL = "eu.weblibre.gecko/navigation_bar"
    private val ENGINE_ID = FlutterEngineCoordinator.ENGINE_ID
    private var trimMemoryChannel: MethodChannel? = null
    private var navigationBarChannel: MethodChannel? = null
    private var lastNavigationBarLayout: NavigationBarLayout? = null
    private val contentLocation = IntArray(2)

    override var isRestoredLaunch: Boolean = false
        private set

    private fun engineTag(engine: FlutterEngine?): String {
        return engine?.let { "0x${System.identityHashCode(it).toString(16)}" } ?: "null"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        Log.d(TAG, "onCreate: savedInstanceState=${savedInstanceState != null}, " +
            "cachedEngine=${engineTag(FlutterEngineCache.getInstance().get(ENGINE_ID))}")

        // Flutter attaches plugins inside super.onCreate. Suppress only a launch
        // already seen in this process, including when its engine was replaced:
        // the plugin's undelivered backlog survives that replacement. After
        // process death there is no backlog, so Android's launch must be taken.
        isRestoredLaunch = savedInstanceState?.getString(STATE_INTENT_PROCESS) == intentProcessId
        // A media notification tap the activity is restored or relaunched
        // with is that old tap again: the app opens as itself instead of
        // switching to its tab once more (#738). Android keeps its own copy of
        // the intent for the next relaunch; only this activity's changes.
        if (MediaTabSwitchIntents.isReplayedTap(
                intent,
                restored = savedInstanceState != null,
            )
        ) {
            intent = Intent(intent).setAction(Intent.ACTION_MAIN)
        }
        keepFlutterViewFocusHighlightOff()
        super.onCreate(null)

        enableTransparentSystemBars()
        watchNavigationBarLayout()
        BrowserLockCover.attach(this)

        // Restored straight into a pinned task (e.g. the process was killed while in PiP).
        checkAndExitPiP()
    }

    /**
     * Switches Android's default focus highlight off for the [FlutterView] the
     * moment its fragment has created it, which is before it is attached and so
     * before it can gain focus.
     *
     * The highlight is a translucent wash over the whole window. A hardware
     * keyboard or D-pad (focus outside touch mode) makes the view take focus on
     * a cold launch, and the flag only takes effect on the *next* focus change:
     * setting it after the first gain, for example once Gecko attaches, leaves
     * the wash in place. All of the app's UI is drawn by Flutter, so it is
     * never wanted. Registered before `super.onCreate`, which is what adds the
     * fragment.
     */
    private fun keepFlutterViewFocusHighlightOff() {
        supportFragmentManager.registerFragmentLifecycleCallbacks(
            object : FragmentManager.FragmentLifecycleCallbacks() {
                override fun onFragmentViewCreated(
                    fm: FragmentManager,
                    f: Fragment,
                    v: View,
                    savedInstanceState: Bundle?,
                ) {
                    findFlutterView(v)?.defaultFocusHighlightEnabled = false
                }
            },
            false,
        )
    }

    private fun findFlutterView(view: View): FlutterView? {
        if (view is FlutterView) return view
        if (view !is ViewGroup) return null
        for (index in 0 until view.childCount) {
            findFlutterView(view.getChildAt(index))?.let { return it }
        }
        return null
    }

    /**
     * A locked profile's window is covered from the moment it goes out of sight
     * until Dart has drawn its lock decision; see [BrowserLockCover].
     */
    override fun onStart() {
        super.onStart()
        BrowserLockCover.onStart(this)
    }

    override fun onStop() {
        BrowserLockCover.onStop(this)
        super.onStop()
    }

    /** Keys go nowhere while the window is covered, as touches do not. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (BrowserLockCover.consumesKey(this, event)) return true
        return super.dispatchKeyEvent(event)
    }

    /**
     * Draws the Flutter UI behind both system bars on every Android version, not
     * only where Android 15 enforces it. Flutter paints the inset regions itself
     * (`BrowserSystemBars`) and drives the icon brightness, so the bars must be
     * fully transparent: without this, Android 14 and older keep FlutterActivity's
     * translucent status-bar scrim and an opaque black navigation bar, whose icons
     * the light theme then renders dark-on-black (#651).
     *
     * Runs after `super.onCreate`, which is where Flutter installs that scrim.
     *
     * Not `ComponentActivity.enableEdgeToEdge`: it also sets the icons' brightness,
     * from the system's theme, and since androidx.activity 1.13 again on every
     * configuration change (a rotation, the system turning dark). Flutter sends its
     * own only when that changed, so with an app theme other than the system's the
     * icons stayed invisible until the app was left and opened again.
     */
    private fun enableTransparentSystemBars() {
        // Turns contrast enforcement off as well, which would lay a translucent scrim
        // over three-button navigation: Flutter keeps content clear of the buttons
        // itself (`NavigationBarProtection`).
        WindowCompat.enableEdgeToEdge(window)
    }

    /**
     * How the navigation bar sits relative to the Flutter UI, as Dart's
     * `navigationBarLayoutControllerProvider` receives it.
     *
     * @property outsideFlutter see [isNavigationBarOutsideFlutter].
     * @property buttonsAtBottom the bar along the bottom edge holds navigation
     * buttons rather than a gesture handle. Ordinary screens then end above it
     * (`NavigationBarProtection`): the bar is transparent, and text scrolled under
     * it would run into the buttons (#651).
     */
    private data class NavigationBarLayout(
        val outsideFlutter: Boolean,
        val buttonsAtBottom: Boolean,
    ) {
        fun toMap(): Map<String, Boolean> = mapOf(
            "outsideFlutter" to outsideFlutter,
            "buttonsAtBottom" to buttonsAtBottom,
        )
    }

    /**
     * Returns null while the keyboard is up: a decor that pads for the IME opens
     * a bottom gap that says nothing about the bar. The last layout stands until
     * the keyboard closes.
     */
    private fun measureNavigationBarLayout(): NavigationBarLayout? {
        val decor = window.decorView
        val insets = ViewCompat.getRootWindowInsets(decor)
            ?: return NavigationBarLayout(outsideFlutter = false, buttonsAtBottom = false)
        if (insets.isVisible(WindowInsetsCompat.Type.ime())) return null
        val bar = insets.getInsets(WindowInsetsCompat.Type.navigationBars())
        // A gesture handle takes no taps, so only buttons leave tappable-element
        // insets at the bottom. Before Android 10 these equal the system bar
        // insets, and every navigation bar there has buttons.
        val tappable = insets.getInsets(WindowInsetsCompat.Type.tappableElement())

        return NavigationBarLayout(
            outsideFlutter = isNavigationBarOutsideFlutter(decor, bar),
            buttonsAtBottom = bar.bottom > 0 && tappable.bottom > 0,
        )
    }

    /**
     * Whether the navigation bar lies outside the Flutter UI. Before Android 11,
     * Flutter's resume reset laid the content out above a three-button navigation
     * bar ([onPostResume] now undoes it), so the transparent bar showed the window
     * background, which follows the system theme instead of the app's (#657). Kept
     * for a window that still ends above the bar: Flutter then gives the bar a
     * color of its own (`BrowserSystemBars`, `NavigationBarStyle`).
     *
     * This compares the content view (which hosts the FlutterView) with the
     * decor view rather than reading Flutter's padding, which merges display
     * cutout and waterfall insets in. A gap counts only on an edge where the
     * navigation bar actually is, so cutout or caption padding on another edge
     * doesn't.
     */
    private fun isNavigationBarOutsideFlutter(decor: View, bar: Insets): Boolean {
        val content = findViewById<View>(android.R.id.content) ?: return false
        if (content.width == 0 || content.height == 0) return false

        content.getLocationInWindow(contentLocation)
        val left = contentLocation[0]
        val right = left + content.width
        val bottom = contentLocation[1] + content.height
        return (bar.left > 0 && left > 0) ||
            (bar.right > 0 && right < decor.width) ||
            (bar.bottom > 0 && bottom < decor.height)
    }

    /**
     * A global layout listener rather than one on the content view: a 90° to 270°
     * rotation moves the bar to the other side without changing the content's
     * size or its bounds within its parent, and only the window position shows it.
     */
    private fun watchNavigationBarLayout() {
        window.decorView.viewTreeObserver.addOnGlobalLayoutListener {
            val layout = measureNavigationBarLayout() ?: return@addOnGlobalLayoutListener
            if (layout != lastNavigationBarLayout) {
                lastNavigationBarLayout = layout
                navigationBarChannel?.invokeMethod("layoutChanged", layout.toMap())
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(STATE_INTENT_PROCESS, intentProcessId)
    }

    override fun onNewIntent(intent: Intent) {
        if (intent.hasExtra(EXTRA_EXIT_PIP)) {
            // Our own intent from checkAndExitPiP, delivered back here because
            // FLAG_ACTIVITY_REORDER_TO_FRONT re-delivers to a singleTask activity. It carries
            // nothing for Flutter to handle, and acting on it again would recurse.
            return
        }

        // Before Flutter sees it. An intent that arrives while the picker is up,
        // while maintenance owns the process, or while a restart is tearing it
        // down reaches a Dart side with no listeners — the plugin sends it over
        // Pigeon and the message goes nowhere. The broker takes those and hands
        // them over once the app exists.
        //
        // Deliberately returning without `super`: once the broker owns delivery,
        // letting the plugin send it as well is how a silent drop becomes a
        // duplicate open.
        //
        // Guarded on `shouldTake()` rather than letting `takeIfUndeliverable`
        // decide, because everything below it has to happen *only* on the queueing
        // path: it redeems a one-shot token, which the plugin must still find on
        // the ordinary path a moment later.
        if (StartupIntentBroker.shouldTake() && queueLaunch(intent)) {
            Log.d(TAG, "Queued ${intent.action} until a profile is committed")
            checkAndExitPiP()
            return
        }

        super.onNewIntent(intent)

        checkAndExitPiP()
    }

    /** The browser fragment's WebAuthn result; everything else is the plugins'. */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (supportFragmentManager.dispatchWebAuthnResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    /**
     * Hands [intent] to the broker with everything the plugin would have resolved.
     *
     * Both halves have to be settled here, because a queued launch never reaches
     * the plugin and nothing downstream can work them out afterwards:
     *
     * - **Who sent it.** `getReferrer()` answers about the activity running when it
     *   is asked, so a queued launch that did not write down its caller comes back
     *   looking internal — and internal is precisely what the gatekeeper never
     *   prompts about.
     * - **Whether the user already approved it.** A "Allow once" relaunch carries a
     *   one-shot token that makes the caller count as internal. Left unredeemed,
     *   the replay arrives naming the sending package, meets that package's block
     *   policy, and is dropped — the one launch the user explicitly allowed.
     *
     * The token is redeemed before the queue write and put back if the broker
     * declines after all, so it is never spent on a launch nobody delivers.
     *
     * - **What kind of launch it is.** A queued entry's classification is the only
     *   channel by which a replayed launch can still name a profile: the Dart side
     *   is forbidden from deriving one from raw intent extras, precisely because
     *   `pwa_profile_uuid` is an extra any app on the device can forge. Queued with
     *   the default `UNKNOWN`, a pinned PWA that reached us during the picker or
     *   maintenance came back indistinguishable from an anonymous deep link, and
     *   nothing downstream could tell it had ever been trusted. [LaunchTrust] is
     *   the same validation `IntentReceiverActivity` runs, so a forged extra gets
     *   no more here than it does there.
     */
    private fun queueLaunch(intent: Intent): Boolean {
        val approval = IntentApprovals.consume(applicationContext, intent)

        // A copy: the original still goes to `super` when this declines, and it
        // has to reach the plugin with its extras untouched.
        val queueable = IntentApprovals.applyTo(Intent(intent), approval)

        // Classified from the intent as it will be queued, so the approval the
        // user just granted is part of what is being described.
        val descriptor = LaunchTrust.classify(applicationContext, queueable)

        val queued = StartupIntentBroker.takeIfUndeliverable(
            context = applicationContext,
            paths = StartupPaths(applicationContext),
            intent = queueable,
            classification = descriptor.classification,
            trustedProfileId = descriptor.trustedProfileId,
            callerPackage = {
                if (approval != null) {
                    null
                } else {
                    IntentCallerResolver.resolve(applicationContext, this, intent)
                }
            },
        )

        if (!queued) {
            approval?.let { IntentApprovals.restore(applicationContext, it) }
        }

        return queued
    }

    /**
     * A picture-in-picture window cannot show a newly opened page, so an intent arriving
     * while we are in PiP has to pull the task back to the foreground first.
     */
    private fun checkAndExitPiP() {
        if (isInPictureInPictureMode) {
            moveTaskToBack(false)
            startActivity(
                Intent(this, MainActivity::class.java)
                    .setFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
                    .putExtra(EXTRA_EXIT_PIP, true)
            )
        }
    }

    override fun onUserLeaveHint() {
        if (HomePressDispatcher.onUserLeaveHint(this)) {
            return
        }

        super.onUserLeaveHint()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        trimMemoryChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TRIM_MEMORY_CHANNEL)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ACTIVITY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "moveTaskToBack" -> {
                    moveTaskToBack(true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        navigationBarChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NAVIGATION_BAR_CHANNEL,
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getLayout" -> result.success(
                        (
                            measureNavigationBarLayout()
                                ?: lastNavigationBarLayout
                                ?: NavigationBarLayout(outsideFlutter = false, buttonsAtBottom = false)
                        ).toMap()
                    )
                    else -> result.notImplemented()
                }
            }
        }
    }

    /**
     * The engine outlives this activity ([shouldDestroyEngineWithHost]), so the
     * handler, which measures this activity's views, has to go with it. Until the
     * next activity configures the engine, Dart's query fails and it keeps its
     * last value; that activity's first layout pushes the current one.
     */
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        navigationBarChannel?.setMethodCallHandler(null)
        navigationBarChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * Undoes the system UI reset Flutter performs on every resume. With no
     * `SystemUiMode` set from Dart, its PlatformPlugin replaces the decor's
     * legacy visibility flags with `LAYOUT_STABLE | LAYOUT_FULLSCREEN`. Before
     * Android 11, edge-to-edge ([enableTransparentSystemBars]) is those flags
     * plus `LAYOUT_HIDE_NAVIGATION`, and the light bar icons and immersive mode
     * are legacy flags too: the reset laid the UI out above three-button
     * navigation, leaving the bar to show the window instead of the app (#657).
     * Android 11 and later keep all of them outside these flags.
     *
     * The flags are taken just before the reset, so they are whatever was last
     * asked for, by this activity or by Dart's overlay style.
     */
    @Suppress("DEPRECATION")
    override fun onPostResume() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            super.onPostResume()
            return
        }

        val decor = window.decorView
        val visibility = decor.systemUiVisibility
        super.onPostResume()
        decor.systemUiVisibility = visibility
    }

    /**
     * GeckoView's selection toolbar is an action mode started on this window
     * (`BasicSelectionActionDelegate` → `Activity.startActionMode`). Reporting
     * it is what lets the touch pipeline tell a selection-handle drag apart
     * from a swipe. See [TextSelectionTracker] and
     * https://github.com/FaFre/WebLibre/issues/578.
     */
    override fun onActionModeStarted(mode: ActionMode?) {
        super.onActionModeStarted(mode)
        TextSelectionTracker.onActionModeStarted()
    }

    override fun onActionModeFinished(mode: ActionMode?) {
        super.onActionModeFinished(mode)
        TextSelectionTracker.onActionModeFinished()
    }

    override fun onPause() {
        Log.d(TAG, "onPause")
        super.onPause()
    }

    override fun onDestroy() {
        Log.d(TAG, "onDestroy: isFinishing=$isFinishing, " +
            "cachedEngine=${engineTag(FlutterEngineCache.getInstance().get(ENGINE_ID))}")
        super.onDestroy()

        // The selection toolbar dies with this window, but detaching the decor
        // only dismisses a floating mode's toolbar without finishing the mode,
        // so its finish never reaches onActionModeFinished. The process-wide
        // tracker would stay stuck true for the next activity, silently
        // disabling gestures and toolbar auto-hide. Not on resume: a pause
        // (a translucent activity on top, a split-screen focus change) only
        // hides the toolbar, and the mode that survives it reports no new start.
        TextSelectionTracker.reset()
        BrowserLockCover.detach(this)

        if (!isFinishing) {
            Log.d(TAG, "onDestroy: system-initiated destroy, clearing stale engine")
            FlutterEngineCoordinator.discard()
        }
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        trimMemoryChannel?.invokeMethod("onTrimMemory", level)
    }

    /**
     * The engine is owned by [FlutterEngineCoordinator], not by this activity: a
     * headless launch (a Custom Tab or PWA into a proxied container) can have
     * started the app half before any activity existed, and this attaches to
     * that same engine rather than standing up a second one.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        FlutterEngineCoordinator.obtain(context)

    override fun shouldDestroyEngineWithHost(): Boolean {
        return false // Keep engine alive when activity is destroyed
    }
}
