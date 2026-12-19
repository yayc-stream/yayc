/*
Copyright (C) 2023- YAYC team <info@yayc.stream>

This work is licensed under the terms of the Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International License.
To view a copy of this license, visit https://creativecommons.org/licenses/by-nc-sa/4.0/ or send a letter to Creative Commons, PO Box 1866, Mountain View, CA 94042, USA.

In addition to the above,
- The use of this work for training, fine-tuning, or otherwise feeding artificial intelligence systems is prohibited for both commercial and non-commercial use.
  This includes, but is not limited to, the ingestion of this work into large language models (LLMs), code generation models,
  Retrieval-Augmented Generation (RAG) systems, embedding databases, vector stores, or any other AI-assisted system.
- Any and all donation options in derivative work must be the same as in the original work.
- All use of this work outside of the above terms must be explicitly agreed upon in advance with the exclusive copyright owner(s).
- Any derivative work must retain the above copyright and acknowledge that any and all use of the derivative work outside the above terms
  must be explicitly agreed upon in advance with the exclusive copyright owner(s) of the original work.

*/

import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Dialogs as QQD
import QtWebEngine
import QtQuick.Layouts
import QtQml.Models
import QtWebChannel
import Qt.labs.settings
import Qt.labs.platform as QLP
import yayc 1.0

Item {
    id: root
    property alias url: webEngineView.url
    property alias profile: webEngineView.profile
    property alias key: webEngineView.key
    property alias volume: sliderVolume.value
    property alias userSpecifiedVolume: sliderVolume.userValue
    property bool muted: false
    required property real wevZoomFactor
    required property real wevZoomFactorVideo
    property int homeGridColumns: 4
    property bool autoSkipAd: false
    // Global playback rate, applied to every player kind (watch/Shorts/preview).
    // Pushed down from MainYayc, pulled back up when changed YouTube-side.
    property real playbackRate: 1.0
    onPlaybackRateChanged: applyPlayerSettings()
    property bool showCategoryBar: true
    required property string customScript
    required property string profilePath // if empty, the webengineview profile will turn itself "off the record"
    required property string youtubePath
    required property string historyPath
    property bool windowHidden: win.hidden
    property alias addVideoEnabled: buttonAddVideo.enabled
    property alias guideToggled: buttonToggleGuide.checked

    property string lastHoveredLink
    property string lastHoveredTooltip

    // --- Hover-preview pinning ---------------------------------------------
    // While pinned, pointer and focus state are frozen (YaycUtilities::freezeWebViewHover),
    // so the preview keeps playing when the cursor goes to the toolbar or another window.
    // Uses the same setting as the hover-preview keep-alive: both mean "keep preview alive".
    property bool keepForegroundIllusion: false
    onKeepForegroundIllusionChanged: {
        applyKeepPreview()
        if (!keepForegroundIllusion)
            unpinPreview()
    }
    // Read by script_previewPin, to stop the preview end timer of YouTube.
    function applyKeepPreview() {
        runScript("window.__yayc_keepPreview = " + keepForegroundIllusion)
    }

    property bool previewPinned: false
    property url pinnedLink: ""
    // Also freezes while the menu is open. This matters: moving onto the menu is itself
    // a leave, and that would kill the preview before "Pin" can be clicked.
    property bool ctxMenuOpen: false
    // One gate for all freeze effects. previewPinned already needs the setting, but
    // ctxMenuOpen is set on any right click, so it is checked here.
    readonly property bool freezeHover: keepForegroundIllusion
                                        && (previewPinned || ctxMenuOpen)
    // Last context menu position, in view coordinates. Used to wake hover on pin swap.
    property point lastCtxPos: Qt.point(-1, -1)
    // Set while waiting for a swapped-in preview to start playing.
    property url pendingPinLink: ""
    // -1 = not read yet, so an old counter from a past pin cannot unpin this one.
    property int pinLostSeqSeen: -1
    // Pinned preview paused by the toolbar, or by reaching its own end. Kept in sync
    // with the page by pinLostPoll.
    property bool pinPaused: false

    // --- YouTube login, rating and comments --------------------------------------
    // Read at each page load: sign-in and sign-out are full loads.
    property bool youtubeLoggedIn: false
    property int youtubeRateSeq: 0
    property string youtubeRateAction: ""
    property int youtubeCommentSeq: 0
    property int spaOpenSeq: 0
    property string spaOpenUrl: ""    // target of the running SPA open
    property string spaPendingUrl: "" // target waiting for its YouTube page to load
    // Set while a failed attestation (ump.spsrejectfailure) stops this video: MainYayc offers
    // repairPlayback(). Not for other errors: a private or removed video cannot be repaired.
    property string blockedVideo: ""
    property int commentCheckSeq: 0

    // A posted comment that others cannot see: MainYayc shows a toast with it
    signal commentHidden(string text)
    // Home review (HomeReview.h): the commands to offer, empty outside Developer mode
    property var homeFilterCommands: []
    signal homeReviewRequested(var cmd)

    // The id comes from a page link, so it is checked before it goes into a script.
    // "" = not valid.
    function youtubeVideoId(key) {
        var id = key.replace(/^YTB[vs]_/, "")
        return /^[A-Za-z0-9_-]{6,}$/.test(id) ? id : ""
    }

    function youtubeRateVideo(key, action) {
        var id = youtubeVideoId(key)
        if (id === "")
            return
        root.youtubeRateSeq += 1
        root.youtubeRateAction = action
        runScript(WebEngineInternals.getYoutubeRateVideoScript(id, action, root.youtubeRateSeq))
        youtubeRatePoll.begin(root.youtubeRateSeq)
    }

    function youtubePostComment(key, text) {
        var id = youtubeVideoId(key)
        if (id === "")
            return false
        root.youtubeCommentSeq += 1
        runScript(WebEngineInternals.getYoutubeCommentScript(id, text, root.youtubeCommentSeq))
        youtubeCommentPoll.begin(root.youtubeCommentSeq)
        return true
    }

    // runJavaScript cannot wait for a fetch: the script leaves its result, with its
    // seq, in a window variable that is read here.
    component ScriptResultPoll: Timer {
        id: poll
        required property string resultExpr
        property int maxAttempts: 40
        property int seq: 0
        property int attempts: 0
        signal done(var res)
        signal timedOut()

        function begin(newSeq) {
            seq = newSeq
            attempts = 0
            restart()
        }

        interval: 250
        repeat: true
        onTriggered: {
            if (++attempts > maxAttempts) {
                stop()
                timedOut()
                return
            }
            webEngineView.runJavaScript("(" + resultExpr + ") || null", function(res) {
                if (!poll.running || !res || res.seq !== poll.seq)
                    return
                poll.stop()
                poll.done(res)
            })
        }
    }

    ScriptResultPoll {
        id: youtubeRatePoll
        resultExpr: "window.__yayc_youtubeRateResult"
        onTimedOut: rateOverlay.show(uiTr("Rating failed"))
        onDone: (res) => {
            if (!res.ok)
                rateOverlay.show(uiTr("Rating failed") + " (" + res.status + ")")
            else if (root.youtubeRateAction === "like")
                rateOverlay.show(uiTr("Liked"))
            else if (root.youtubeRateAction === "dislike")
                rateOverlay.show(uiTr("Disliked"))
            else
                rateOverlay.show(uiTr("Rating removed"))
        }
    }

    ScriptResultPoll {
        id: youtubeCommentPoll
        resultExpr: "window.__yayc_youtubeCommentResult"
        maxAttempts: 80 // three fetches in a row
        onTimedOut: commentDialog.fail(
                        uiTr("No answer from YouTube. Check the video before you post again."))
        onDone: (res) => commentDialog.finish(res)
    }

    ScriptResultPoll {
        id: spaOpenPoll
        resultExpr: "window.__yayc_spaOpenResult"
        maxAttempts: 240 // above the script's worst case: a timeout means its page is gone
        onDone: (res) => {
            if (res.mode === "full")
                webEngineView.url = root.spaOpenUrl
            else
                root.applyPageState()
        }
    }

    // --- Home review (HomeReview.h): collect on the home, send the feedback ----------
    // After homeReview.start(): read the items, bring each into view until its image has
    // loaded, grab it from the view (no request, nothing in the page's world), let
    // YouTube add items, until homeReview has enough or the page has no more.
    function homeReviewCollect() {
        homeReviewCollector.begin()
    }

    Timer {
        id: homeReviewCollector
        interval: 150
        repeat: true
        property string phase: ""
        property bool busy: false
        property int nextRich: 0
        property var pending: [] // {index, id}: collected, no thumbnail yet
        property int waited: 0
        property int richBefore: 0
        property real startY: 0

        function isolated(script, callback) {
            webEngineView.runJavaScript(script, WebEngineScript.ApplicationWorld, callback)
        }
        function parsed(json) {
            try { return JSON.parse(json) } catch (e) { return null }
        }
        function begin() {
            nextRich = 0
            pending = []
            busy = true
            isolated("window.scrollY", function(y) {
                startY = Number(y) || 0
                phase = "read"
                busy = false
            })
            start()
        }
        function end(done) {
            stop()
            phase = ""
            busy = false
            isolated("window.scrollTo(0, " + Number(startY) + ")")
            if (done)
                homeReview.collectDone()
        }

        onTriggered: {
            if (homeReview.state !== HomeReview.Collecting) {
                end(false) // cancelled
                return
            }
            if (busy)
                return
            busy = true
            const c = homeReviewCollector
            switch (phase) {
            case "read":
                webEngineView.runJavaScript(WebEngineInternals.getHomeReviewItemsScript(nextRich), function(json) {
                    const r = c.parsed(json)
                    if (!r) {
                        c.end(true)
                        return
                    }
                    c.nextRich = r.rich
                    const added = c.pending.slice()
                    for (const item of r.items)
                        if (homeReview.addItem(item))
                            added.push({ index: item.index, id: item.id })
                    c.pending = added
                    c.phase = "capture"
                    c.busy = false
                })
                break
            case "capture":
                if (pending.length === 0) {
                    phase = homeReview.wantsMore() ? "more" : "done"
                    busy = false
                    break
                }
                isolated(WebEngineInternals.getHomeReviewScrollScript(pending[0].index), function() {
                    c.waited = 0
                    c.phase = "wait"
                    c.busy = false
                })
                break
            case "wait":
                isolated(WebEngineInternals.getHomeReviewRectsScript(pending.map(p => p.index)), function(json) {
                    const ready = (c.parsed(json) || []).filter(r => r.loaded && r.inView)
                    const firstReady = ready.some(r => r.index === c.pending[0].index)
                    c.waited += c.interval
                    if (!firstReady && c.waited < 3000) {
                        c.busy = false
                        return
                    }
                    const firstIndex = c.pending[0].index
                    // The first never loaded: it goes without an image
                    const leave = rest => rest.filter(p => p.index !== firstIndex
                                                      && !ready.some(r => r.index === p.index))
                    if (ready.length === 0) {
                        c.pending = leave(c.pending)
                        c.phase = "capture"
                        c.busy = false
                        return
                    }
                    webEngineView.grabToImage(function(grab) {
                        for (const r of ready) {
                            const p = c.pending.find(q => q.index === r.index)
                            if (p)
                                homeReview.addThumbnail(p.id, grab.image, Qt.rect(r.x, r.y, r.w, r.h),
                                                        webEngineView.zoomFactor, webEngineView.width)
                        }
                        c.pending = leave(c.pending)
                        c.phase = "capture"
                        c.busy = false
                    })
                })
                break
            case "more":
                isolated(WebEngineInternals.script_homeReviewMore, function(json) {
                    const r = c.parsed(json)
                    if (!r || !r.cont) {
                        c.phase = "done"
                    } else {
                        c.richBefore = r.rich
                        c.waited = 0
                        c.phase = "grow"
                    }
                    c.busy = false
                })
                break
            case "grow":
                isolated(WebEngineInternals.script_homeReviewCount, function(count) {
                    c.waited += c.interval
                    if (Number(count) > c.richBefore)
                        c.phase = "read"
                    else if (c.waited > 5000) // no more suggestions
                        c.phase = "done"
                    c.busy = false
                })
                break
            case "done":
                end(true)
                break
            default:
                busy = false
            }
        }
    }

    property int homeReviewSeq: 0
    Connections {
        target: homeReview
        function onFeedbackRequested(token) {
            root.homeReviewSeq += 1
            root.runScript(WebEngineInternals.getHomeReviewFeedbackScript(token, root.homeReviewSeq))
            homeReviewFeedbackPoll.begin(root.homeReviewSeq)
        }
    }
    ScriptResultPoll {
        id: homeReviewFeedbackPoll
        resultExpr: "window.__yayc_homeReviewFeedbackResult"
        onTimedOut: homeReview.feedbackDone(false, "page: no answer")
        onDone: (res) => homeReview.feedbackDone(res.ok === true, String(res.detail || ""))
    }

    // Checks that others can see a posted comment. Several attempts: a new comment
    // can take a while to show. Only a "not found" answer counts; an attempt that
    // could not run (page off YouTube, no answer) does not.
    component CommentCheck: Timer {
        id: check
        required property string newestToken
        required property string commentId
        required property string text
        // Seconds after the post
        readonly property var delays: [5, 20, 60]
        property int step: 0
        property bool notFound: false

        function advance() {
            if (++step < delays.length) {
                interval = (delays[step] - delays[step - 1]) * 1000
                restart()
                return
            }
            if (notFound)
                root.commentHidden(text)
            destroy()
        }

        interval: delays[0] * 1000
        running: true
        onTriggered: {
            root.commentCheckSeq += 1
            root.runScript(WebEngineInternals.getYoutubeCommentCheckScript(
                               newestToken, commentId, text, root.commentCheckSeq))
            checkPoll.begin(root.commentCheckSeq)
        }

        property ScriptResultPoll checkPoll: ScriptResultPoll {
            resultExpr: "(window.__yayc_commentChecks || {})[" + seq + "]"
            onTimedOut: check.advance()
            onDone: (res) => {
                if (res.found) {
                    check.destroy()
                    return
                }
                if (res.found === false)
                    check.notFound = true
                check.advance()
            }
        }
    }

    Component {
        id: commentCheckComponent
        CommentCheck {}
    }

    onPreviewPinnedChanged: {
        runScript("window.__yayc_pinned = " + previewPinned)
        // Every pin starts playing, and a stale flag would gate the pause backstop of
        // the next one. Not through setPreviewPaused(): no video should be touched here.
        root.pinPaused = false
        runScript("window.__yayc_pinPaused = false")
        if (previewPinned) {
            // Once, at pin time. Deliberately not on a timer: see script_previewPin for
            // why re-asserting is what broke playback last time.
            runScript("if (window.__yayc_forcePreviewAudio) window.__yayc_forcePreviewAudio();")
        } else {
            // Hand mute back to YouTube, so audio is tied to pinning and its own
            // mute button works again.
            runScript("if (window.__yayc_releasePreviewAudio) window.__yayc_releasePreviewAudio();")
        }
    }

    // YouTube needs a moment of hover before it starts a preview; this is how
    // long we wait after releasing the freeze before pinning the new one.
    Timer {
        id: repinTimer
        interval: 1200
        onTriggered: {
            if (root.pendingPinLink == "")
                return
            root.pinnedLink = root.pendingPinLink
            root.pendingPinLink = ""
            root.previewPinned = true
        }
    }

    // After a freeze Chromium hover state is old and nothing wakes it: no movement
    // arrives, so YouTube also keeps the cursor hidden. A fake move fixes both. Needs the
    // trusted-injection patch. Without it, the next real mouse move does the same.
    function nudgeHoverAt(pos) {
        if (!timePuller.hasTrustedMouseInjection)
            return
        if (!pos || pos.x < 0)
            return
        webEngineView.sendTrustedMouseMove(pos)
    }

    function pinPreview(link) {
        if (!root.keepForegroundIllusion)
            return
        root.pinLostSeqSeen = -1
        if (root.previewPinned) {
            // Swapping pins. The new preview cannot be playing yet - hover was
            // frozen - so release the freeze, nudge hover so YouTube starts it,
            // and pin once it has had time to come up.
            root.previewPinned = false
            root.pinnedLink = ""
            root.pendingPinLink = link
            // Cursor is already on the new thumbnail.
            nudgeHoverAt(root.lastCtxPos)
            repinTimer.restart()
            return
        }
        root.pinnedLink = link
        root.previewPinned = true
    }

    // YouTube may drop the paused preview back to its thumbnail. The pin survives that:
    // the element stays, so the watchdog does not fire, and resuming brings it back.
    function setPreviewPaused(paused) {
        if (!root.previewPinned)
            return
        root.pinPaused = paused
        runScript("if (window.__yayc_setPreviewPaused) window.__yayc_setPreviewPaused("
                  + paused + ");")
    }

    function unpinPreview() {
        repinTimer.stop()
        root.pendingPinLink = ""
        if (!root.previewPinned)
            return
        root.previewPinned = false
        root.pinnedLink = ""
        // Else the page stays half dead: Qt cleared its hover state before the leaves we
        // dropped, and the cursor stays hidden. So wake hover where the pointer is.
        nudgeHoverAt(utilities.cursorPosIn(webEngineView))
    }

    Binding {
        target: utilities
        property: "freezeWebViewHover"
        value: root.freezeHover
    }

    Shortcut {
        sequence: "Esc"
        enabled: root.previewPinned
        onActivated: root.unpinPreview()
    }

    Connections {
        target: utilities
        // A click on the vertical scrollbar keeps the pin: scrolling is not "user does
        // something else". clientWidth excludes the scrollbar, and is read at click time,
        // so zoom and resize do not matter.
        function onWebViewPressedWhileFrozen(x) {
            webEngineView.runJavaScript(
                (x / webEngineView.zoomFactor) + " >= document.documentElement.clientWidth",
                function(onScrollbar) {
                    if (!onScrollbar)
                        root.unpinPreview()
                })
        }
    }

    // Reads the pin-lost counter and the preview play state from script_previewPin.
    // Polling, not push: more QWebChannel objects on one transport break other backend
    // writes.
    Timer {
        id: pinLostPoll
        interval: 2000
        repeat: true
        running: root.previewPinned
        onTriggered: webEngineView.runJavaScript(
                         "({ seq: window.__yayc_pinLostSeq || 0,"
                         + "   paused: window.__yayc_previewPaused"
                         + "           ? window.__yayc_previewPaused() : false })",
                         function(res) {
                             if (!root.previewPinned || !res)
                                 return
                             root.pinPaused = res.paused
                             if (root.pinLostSeqSeen < 0) {
                                 root.pinLostSeqSeen = res.seq
                                 return
                             }
                             if (res.seq > root.pinLostSeqSeen) {
                                 root.pinLostSeqSeen = res.seq
                                 root.unpinPreview()
                             }
                         })
    }
    // for ctx menu
    required property string extWorkingDirPath
    required property string easyListPath
    required property bool extWorkingDirExists
    required property var externalCommands
    required property bool removeStorageOnDelete
    required property bool extCommandEnabled

    function reload() {
        webEngineView.reload()
    }

    function isYoutubeUrl(u) {
        return /^https:\/\/(([a-z0-9-]+\.)?youtube\.com(\/|$)|youtu\.be\/)/.test(u)
    }

    // YouTube URLs open inside the loaded page, like a click there: full loads of watch
    // pages often fail attestation. fullLoad (Home): a fresh page, the manual fix for a broken one.
    function openUrl(u, fullLoad) {
        u = u.toString()
        prepareOpen()
        if (fullLoad || !isYoutubeUrl(u)) {
            webEngineView.url = u
        } else if (webEngineView.isYoutubePage) {
            if (webEngineView.loading)
                spaPendingUrl = u
            else
                startSpaOpen(u)
        } else if (utilities.isYoutubeVideoUrl(u)) {
            openViaHome(u) // no YouTube page yet (start)
        } else {
            webEngineView.url = u
        }
    }

    function prepareOpen() {
        unpinPreview() // a pinned preview keeps playing through an SPA navigation
        spaPendingUrl = ""
        spaOpenSeq += 1
        spaOpenPoll.stop()
    }

    // A new page, then u by SPA: home loads fail far less often than watch page loads.
    function openViaHome(u) {
        spaPendingUrl = u
        webEngineView.url = "https://www.youtube.com/"
    }

    // A failed attestation stays with the page: an SPA navigation inside it does not help.
    function repairPlayback() {
        let u = timePuller.getCurrentVideoURLWithPosition().toString()
        prepareOpen()
        openViaHome(u)
    }

    // The error screen comes ~50 s after the failed check: 3 s more do not matter.
    Timer {
        id: playbackErrorCheck
        interval: 3000
        repeat: true
        running: webEngineView.isYoutubeVideo
        onRunningChanged: if (!running) root.blockedVideo = ""
        onTriggered: webEngineView.runJavaScript(WebEngineInternals.script_playbackError, function(res) {
            root.blockedVideo = (res && res.errorCode === "ump.spsrejectfailure")
                    ? (res.videoId || webEngineView.url.toString()) : ""
        })
    }

    function startSpaOpen(u) {
        spaOpenUrl = u
        runScript(WebEngineInternals.getSpaOpenScript(u, spaOpenSeq))
        spaOpenPoll.begin(spaOpenSeq)
    }

    // Also after an SPA open: YouTube re-renders parts the category bar and grid settings touch.
    function applyPageState() {
        // TODO: add check that this is youtube home
        applyCategoryBarVisibility()
        applyHomeGridColumns()
        if (root.autoSkipAd)
            runScript("window.__yayc_autoSkipAdEnabled = true")
        unpinPreview()
        applyKeepPreview()
        applyPlayerSettings()
        webEngineView.runJavaScript(WebEngineInternals.script_youtubeLoggedIn, function(v) {
            // null: not a YouTube page, keep the last value
            if (typeof v === "boolean")
                root.youtubeLoggedIn = v
        })
    }

    Component.onCompleted: {
        if (sliderVolume.value !== sliderVolume.userValue)
            sliderVolume.value = sliderVolume.userValue
        triggerWorkingDir()
        triggerVideoAdded()
    }

    Connections {
        target: fileSystemModel
        function onVersionBumped(key) {
            if (key === webEngineView.key)
                triggerWorkingDir()
        }
    }

    function action(code) {
        return webEngineView.action(code)
    }

    property int addedVideoTrigger: 0
    function triggerVideoAdded() { addedVideoTrigger += 1 }
    property int workingDirTrigger: 0
    function triggerWorkingDir() { workingDirTrigger += 1 }

    property alias isShorts: webEngineView.isShorts
    property alias isYoutubeChannel: webEngineView.isYoutubeChannel
    property alias isYoutubeHome: webEngineView.isYoutubeHome
    property alias isYoutubeVideo: webEngineView.isYoutubeVideo
    property alias keyHasWorkingDir: webEngineView.keyHasWorkingDir
    property alias loading: webEngineView.loading
    property alias zoomFactor: webEngineView.zoomFactor

    function isCurrentVideoAdded(key, trigger) {
        if (!utilities.isYoutubeVideoUrl(root.url))
            return false;
        return fileSystemModel.isVideoBookmarked(key)
    }

    function isWorkingDirPresent(key, path, trigger) {
        if (root.extWorkingDirExists)
            return fileSystemModel.hasWorkingDir(key, path)
        return 0
    }

    property QtObject timePuller: QtObject {
        // ID, under which this object will be known at WebEngineView side
        WebChannel.id: "backend"

        property real videoPosition: 0
        property real videoDuration: 0
        property string videoID
        property string shortsSignal: ""
        onShortsSignalChanged: {
            if (shortsSignal !== "" && !shortsSignal.startsWith("ERR:"))
                update()
        }
        property string videoTitle
        property string channelURL
        property string channelName
        property string channelAvatar
        property string vendor

        property real playbackRate
        property int playerState
        property int volume
        property bool muted
        property bool shorts
        property bool guideButtonChecked
        property string videoQuality: ""
        property var availableQualityLevels: []
        property real skipAdX: -1
        property real skipAdY: -1
        property int skipAdSeq: 0

        // True only if the loaded QtWebEngine was patched to expose
        // QQuickWebEngineView::sendTrustedMouse{Press,Release,Move}() (see
        // patches/qtwebengine/0001-trusted-mouse-event-injection-qml-api.patch).
        // Resolved dynamically against whatever WebEngineQuick plugin is
        // actually loaded at runtime, so this works unmodified whether YAYC
        // is run against a stock or patched QtWebEngine.
        readonly property bool hasTrustedMouseInjection:
            typeof webEngineView.sendTrustedMousePress === "function"

        onSkipAdSeqChanged: {
            var x = skipAdX * webEngineView.zoomFactor
            var y = skipAdY * webEngineView.zoomFactor
            if (x > 0 && y > 0
                    && x < webEngineView.width && y < webEngineView.height) {
                console.log('[yayc-adskip] simulating click at', x, y)
                if (hasTrustedMouseInjection) {
                    webEngineView.sendTrustedMousePress(Qt.point(x, y))
                    webEngineView.sendTrustedMouseRelease(Qt.point(x, y))
                } else {
                    utilities.simulateClick(webEngineView, x, y)
                }
                adSkipResumeTimer.restart()
            }
        }

        function clickGuideButton() {
            if (webEngineView.isYoutubeHome || webEngineView.isYoutubeChannel) {
                root.runScript(WebEngineInternals.script_clickGuide)
            }
        }

        function pullHomeData() {
            if (webEngineView.isYoutubeHome || webEngineView.isYoutubeChannel){
                root.runScript(WebEngineInternals.script_homePageStatusFetcher)
            }
        }

        onGuideButtonCheckedChanged: {
            if (guideButtonChecked === buttonToggleGuide.checked) {
                return;
            }
            clickGuideButton();
        }

        onVolumeChanged: if (root.volume !== volume) root.volume = volume
        onMutedChanged: root.muted = muted

        function getCurrentVideoURLWithPosition() {
            if (webEngineView.isYoutubeVideo && videoID !== ""
                    && webEngineView.key == utilities.getVideoID(videoID, vendor, shorts))
                return utilities.urlWithPosition(root.url, timePuller.videoPosition)
            return root.url
        }

        onVideoPositionChanged: {
            var k = utilities.getVideoID(videoID, vendor, shorts)

            if (webEngineView.key !== k) {
                root.addVideoEnabled = false
                return
            }

            if (webEngineView.key !== "") // webEngineView.key and k could be ""
                root.addVideoEnabled = true


            if (webEngineView.key !== ""
                  && videoTitle === "") {
                // missing title, silently ignore
                return;
            }

            // url didn't change, position changed
            update()
        }

        // Pull: the player reported its rate (e.g. changed via YouTube's own UI).
        // The !== guard keeps this from ping-ponging with the push in
        // root.onPlaybackRateChanged.
        onPlaybackRateChanged: {
            if (playbackRate > 0 && root.playbackRate !== playbackRate)
                root.playbackRate = playbackRate
        }

        function update() {
            var k = utilities.getVideoID(videoID, vendor, shorts)
            if (k !== webEngineView.key)
                return

            fileSystemModel.updateEntry(webEngineView.key,
                                        videoTitle,
                                        channelURL,
                                        channelAvatar,
                                        channelName,
                                        videoDuration,
                                        videoPosition)

            if (!historyModel.updateEntry(webEngineView.key,
                                          videoTitle,
                                          channelURL,
                                          channelAvatar,
                                          channelName,
                                          videoDuration,
                                          videoPosition)) {
                historyModel.addEntry(webEngineView.key,
                                      videoTitle,
                                      channelURL,
                                      channelAvatar,
                                      channelName,
                                      videoDuration,
                                      videoPosition)
            }
        }
        function addCurrentVideo() {
            if (!utilities.isYoutubeVideoUrl(root.url)) {
                // Q_UNREACHABLE
                return;
            }

            var k = utilities.getVideoID(videoID, vendor, shorts)

            if (webEngineView.key !== k) {
                root.addVideoEnabled = false
                return
            }

            fileSystemModel.addEntry(webEngineView.key,
                                     videoTitle,
                                     channelURL,
                                     channelAvatar,
                                     channelName,
                                     videoDuration,
                                     videoPosition)

            if (k !== "" && shorts)
                fileSystemModel.viewEntry(webEngineView.key, true);
            root.triggerVideoAdded()
        }
    } // timePuller

    Timer {
        id: adSkipResumeTimer
        interval: 500
        onTriggered: root.runScript(WebEngineInternals.getPlayVideoScript(webEngineView.isShorts))
    }

    WebChannel {
        id : web_channel
        registeredObjects: [root.timePuller]
    }

    function seekBy(deltaSec) {
        if (webEngineView.isYoutubeVideo)
            runScript(WebEngineInternals.getSeekByScript(deltaSec, webEngineView.isShorts))
    }

    function runScript(s) {
        webEngineView.runJavaScript(s)
    }

    function applyCategoryBarVisibility() {
        let hide = !root.showCategoryBar
        root.runScript(`
            (function() {
                function apply() {
                    let fg = document.querySelector('#frosted-glass');
                    if (fg) {
                        if (${hide}) {
                            fg.classList.remove('with-chipbar');
                        } else {
                            fg.classList.add('with-chipbar');
                        }
                    }
                    let el = document.getElementById('yayc-category-bar-style');
                    if (el) el.textContent = ${hide} ? 'ytd-feed-filter-chip-bar-renderer { display: none !important; }' : '';
                }
                apply();
                setTimeout(apply, 500);
                setTimeout(apply, 2500);
            })();
        `)
    }

    // Pushes the global rate/volume into the page, where script_applyPlayerSettings
    // spreads them across whichever players currently exist. Safe to call with no
    // player (or no page) loaded: the values are stored and picked up on the next
    // player that appears.
    function applyPlayerSettings() {
        let r = (root.playbackRate > 0) ? root.playbackRate : 1
        let v = (sliderVolume.userValue >= 0) ? sliderVolume.userValue : sliderVolume.value
        runScript("window.__yayc_playerRate = " + r + ";"
                  + " window.__yayc_playerVolume = " + v + ";"
                  + " if (window.__yayc_applyPlayerSettings) window.__yayc_applyPlayerSettings();")
    }

    function applyHomeGridColumns() {
        let cols = root.homeGridColumns
        root.runScript(`
            (function() {
                function apply() {
                    let el = document.getElementById('yayc-grid-columns-style');
                    if (!el) {
                        el = document.createElement('style');
                        el.id = 'yayc-grid-columns-style';
                        document.head.appendChild(el);
                    }
                    el.textContent = 'ytd-rich-grid-renderer { --ytd-rich-grid-items-per-row: ${cols} !important; }';
                }
                apply();
                setTimeout(apply, 500);
                setTimeout(apply, 2500);
            })();
        `)
    }

    Timer {
        id: guideToggleSingleShot
        repeat: false
        running: false
        interval: 4500 // webEngineView is not emitting loadingChanged
                       // when clicking on the youtube logo to go back to the homepage
                       // However, onUrlChanged is also too soon, as the page is not laoded
        onTriggered: {
            root.timePuller.pullHomeData()
        }
    }

    WebEngineView {
        id: webEngineView
        // No default url: it would load before MainYayc's onLoaded sets the real one.
        property string key

        property string easyListPath: root.easyListPath
        property bool isShorts: false
        property bool isYoutubeChannel: utilities.isYoutubeChannelPage(url)
        property bool isYoutubeHome: utilities.isYoutubeHomepage(url)
        property bool isYoutubeVideo: utilities.isYoutubeVideoUrl(url)
        // Rating fetches same-origin: YouTube pages only.
        property bool isYoutubePage: /^https:\/\/([a-z0-9-]+\.)?youtube\.com(\/|$)/.test(url.toString())
        property int keyHasWorkingDir: isWorkingDirPresent(webEngineView.key,
                                                            root.extWorkingDirPath,
                                                            root.workingDirTrigger)
        enabled: true
        visible: enabled
        SplitView.minimumWidth: 200
        SplitView.fillWidth: true
        anchors.fill: parent
        zoomFactor: (isYoutubeVideo ? root.wevZoomFactorVideo : root.wevZoomFactor) || 1.0

        objectName: "webEngineView"

        webChannel: web_channel

        // profile: {
        //     if (!WebBrowsingProfiles.initialized)
        //         return null

        //     if (typeof(WebBrowsingProfiles.profilePath) !== "undefined"
        //           && WebBrowsingProfiles.profilePath !== ""
        //           && WebBrowsingProfiles.profilePath.userProfile !== undefined)
        //         return WebBrowsingProfiles.profilePath.userProfile

        //     if (WebBrowsingProfiles.profilePath.inkognitoProfile !== undefined)
        //         return WebBrowsingProfiles.profilePath.inkognitoProfile

        //     return null
        // }

        onJavaScriptConsoleMessage: function(level, message, lineNumber, sourceID) {
            // console.log(message)
            return;
            // // Suppress preload warnings from YouTube
            // if (message.includes("preloaded using link preload"))
            //     return;
            // console.log(sourceID + ":" + lineNumber, message);
        }

        settings {
            autoLoadImages: true
            dnsPrefetchEnabled: true

            fullScreenSupportEnabled: true
            javascriptCanAccessClipboard: true
            javascriptCanPaste: true
            screenCaptureEnabled: true
            playbackRequiresUserGesture: false
        }

        onIsYoutubeHomeChanged: if (webEngineView.isYoutubeHome) guideToggleSingleShot.start()
        onIsYoutubeChannelChanged: if (webEngineView.isYoutubeChannel) guideToggleSingleShot.start()

        onUrlChanged: {
            if (utilities.isYoutubeVideoUrl(url)) {
              root.addVideoEnabled = true
              key = utilities.getVideoID(url)
              isShorts = utilities.isYoutubeShortsUrl(url)
              dataPuller.startPulling()
              return;
            }

            root.addVideoEnabled = false
            isShorts = false
            dataPuller.stop()
            key = ""
        }

        // This doesn't work as expected.
        // It should be combined at least with detecting yt specific events
        // such as yt-navigate-finish or yt-page-data-updated
        onLoadingChanged: (loadingInfo) => {
            let pending = root.spaPendingUrl
            if (loadingInfo.status === WebEngineView.LoadStartedStatus) {
                spaOpenPoll.stop() // its page is going away
            } else if (loadingInfo.status === WebEngineView.LoadSucceededStatus) {
                root.applyPageState()
                if (pending !== "") {
                    root.spaPendingUrl = ""
                    root.startSpaOpen(pending)
                }
            } else if (loadingInfo.status === WebEngineView.LoadFailedStatus && pending !== "") {
                root.spaPendingUrl = ""
                webEngineView.url = pending // its YouTube page failed: load it directly, as before
            }
        }

        Timer {
            id: dataPuller
            interval: 5000;
            running: false;
            repeat: true

            function startPulling() {
                start()
            }

            function pullTime() {
                interval = 5000
                // console.log(timePuller.keyBefore, webEngineView.key, timePuller.videoTitle, timePuller.videoPosition, timePuller.videoDuration)

                if (root.windowHidden)
                    return; // save CPU

                if (!webEngineView.isYoutubeVideo
                        || webEngineView.key === "")
                    return;

                if (webEngineView.isShorts) {
                    root.runScript(WebEngineInternals.script_videoTimeShorts)
                } else {
                    root.runScript(WebEngineInternals.script_videoTime)
                }
            }

            onTriggered: {
                pullTime()
            }
        }

        component CtxClipboardActions: Repeater {
            id: clipActions
            required property url ctxLink
            model: [
                WebEngineView.Copy,
                WebEngineView.Paste,
                WebEngineView.Cut,
                WebEngineView.CopyLinkToClipboard,
            ]
            MenuItem {
                text: webEngineView.action(modelData).text
                enabled: webEngineView.action(modelData).enabled
                // Plain text only: Qt's action adds text/uri-list, which Klipper lists as a file.
                onClicked: modelData === WebEngineView.CopyLinkToClipboard
                           ? utilities.copyText(clipActions.ctxLink.toString())
                           : webEngineView.action(modelData).trigger()
                icon.source: switch(modelData) {
                             case WebEngineView.Copy:"/icons/content_copy.svg";break;
                             case WebEngineView.Paste:"/icons/content_paste.svg";break;
                             case WebEngineView.Cut:"/icons/content_cut.svg";break;
                             case WebEngineView.CopyLinkToClipboard:"/icons/add_link.svg";break;
                             }
                display: MenuItem.TextBesideIcon
            }
        }

        component CtxExtAppsMenu: Menu {
            id: extAppsMenu
            required property string ctxKey
            required property url ctxLink
            required property bool ctxIsVideo
            title: "Launch in"
            icon.source: "/icons/function.svg"
            enabled: root.extCommandEnabled && ctxIsVideo
            height: enabled ? implicitHeight : 0
            Repeater {
                model: extAppsMenu.enabled ? root.externalCommands : undefined
                MenuItem {
                    text: (root.externalCommands[index])
                            ? root.externalCommands[index].name : ""
                    enabled: true; visible: true
                    height: enabled ? implicitHeight : 0
                    onClicked: fileSystemModel.enqueueExternalApp(
                                extAppsMenu.ctxKey,
                                utilities.normalizeVideoUrl(extAppsMenu.ctxLink),
                                root.externalCommands[index].command,
                                root.extWorkingDirPath)
                    icon.source: "/icons/extension.svg"
                    display: MenuItem.TextBesideIcon
                }
            }
        }

        // Greyed when unusable, like "Launch in": a submenu row cannot be hidden.
        component CtxYoutubeRateMenu: Menu {
            id: youtubeRateMenu
            required property string ctxKey
            required property string ctxTitle
            title: uiTr("Feedback")
            icon.source: "/icons/thumb_up.svg"
            enabled: root.youtubeLoggedIn && webEngineView.isYoutubePage
            MenuItem {
                text: uiTr("Like")
                icon.source: "/icons/thumb_up.svg"
                onTriggered: root.youtubeRateVideo(youtubeRateMenu.ctxKey, "like")
            }
            MenuItem {
                text: uiTr("Dislike")
                icon.source: "/icons/thumb_down.svg"
                onTriggered: root.youtubeRateVideo(youtubeRateMenu.ctxKey, "dislike")
            }
            MenuItem {
                text: uiTr("Remove rating")
                icon.source: "/icons/cancel.svg"
                onTriggered: root.youtubeRateVideo(youtubeRateMenu.ctxKey, "removelike")
            }
            MenuSeparator {}
            MenuItem {
                text: uiTr("Comment...")
                icon.source: "/icons/comment.svg"
                onTriggered: commentDialog.openFor(youtubeRateMenu.ctxKey, youtubeRateMenu.ctxTitle)
            }
        }

        // Right click that hit no video link: image, plain text, empty page area. Kept
        // separate because a submenu row cannot be hidden - Menu.visible/height are the
        // popup's own - so "Add to..." and "Launch in" would show up dead here.
        property Menu _ctxMenuPlain: Menu {
            property url requestedLink: ""
            property string requestedLinkText: ""

            onClosed: root.ctxMenuOpen = false

            // Unpin only: nothing was right-clicked that could be pinned.
            MenuItem {
                text: uiTr("Unpin current")
                icon.source: "/icons/unpin.svg"
                visible: root.keepForegroundIllusion && root.previewPinned
                height: visible ? implicitHeight : 0
                onTriggered: root.unpinPreview()
            }
            CtxClipboardActions { ctxLink: webEngineView._ctxMenuPlain.requestedLink }

            // Home review, in this menu only. Added and removed at run time: a submenu row
            // cannot be hidden
            MenuSeparator {
                visible: homeReviewMenu.count > 0
                height: visible ? implicitHeight : 0
            }
            Instantiator {
                id: homeReviewMenu
                objectName: "homeReviewMenu"
                model: webEngineView.isYoutubeHome && root.homeFilterCommands.length > 0 ? 1 : 0
                delegate: Menu {
                    title: uiTr("Review home suggestions")
                    icon.source: "/icons/scan_delete.svg"
                    enabled: homeReview.state === HomeReview.Idle
                    Repeater {
                        model: root.homeFilterCommands
                        MenuItem {
                            required property var modelData
                            text: modelData.name !== "" ? modelData.name : modelData.command
                            icon.source: "/icons/extension.svg"
                            display: MenuItem.TextBesideIcon
                            onTriggered: root.homeReviewRequested(modelData)
                        }
                    }
                }
                onObjectAdded: (index, object) => webEngineView._ctxMenuPlain.addMenu(object)
                onObjectRemoved: (index, object) => webEngineView._ctxMenuPlain.removeMenu(object)
            }
        }

        property Menu _ctxMenuAdded: Menu {
            property url requestedLink: ""
            property string requestedLinkText: ""
            property string requestedKey: utilities.getVideoID(requestedLink)
            property bool linkIsVideo: requestedKey !== ""
            // Read at each popup: the folder on disk can change between two menus
            property int workingDir: 0
            onAboutToShow: workingDir = root.isWorkingDirPresent(requestedKey, root.extWorkingDirPath)

            // Always clear it. previewPinned keeps freezeHover true by itself. Checking
            // it here would leave ctxMenuOpen true forever, so hover would never wake.
            onClosed: root.ctxMenuOpen = false

            // Pin: shown for any video that is not the pinned one, so it also swaps.
            MenuItem {
                readonly property bool ctxCanPin: webEngineView._ctxMenuAdded.linkIsVideo
                        && root.pinnedLink != webEngineView._ctxMenuAdded.requestedLink
                text: uiTr("Pin preview")
                icon.source: "/icons/pin.svg"
                visible: root.keepForegroundIllusion && ctxCanPin
                height: visible ? implicitHeight : 0
                onTriggered: root.pinPreview(webEngineView._ctxMenuAdded.requestedLink)
            }
            // Unpin: always shown while a pin exists, whatever was clicked. The pinned
            // thumbnail can be scrolled away or far from the cursor.
            MenuItem {
                text: uiTr("Unpin current")
                icon.source: "/icons/unpin.svg"
                visible: root.keepForegroundIllusion && root.previewPinned
                height: visible ? implicitHeight : 0
                onTriggered: root.unpinPreview()
            }
            MenuItem {
                id: ctxAddedItem
                text: uiTr("Added") + " (" + fileSystemModel.categoryName(webEngineView._ctxMenuAdded.requestedKey) + ")"
                icon.source: "/icons/add.svg"
                enabled: false
                // External working dir, full or empty: the badge of the toolbar Add button
                Image {
                    readonly property int workingDir: webEngineView._ctxMenuAdded.workingDir
                    visible: workingDir > 0
                    x: ctxAddedItem.leftPadding
                    y: (ctxAddedItem.height - height) / 2
                    width: ctxAddedItem.icon.width
                    height: ctxAddedItem.icon.height
                    source: workingDir == 2 ? "qrc:/images/workingdirpresent.png"
                                            : "qrc:/images/workingdirpresentempty.png"
                    opacity: .5
                }
            }
            CtxYoutubeRateMenu {
                ctxKey: webEngineView._ctxMenuAdded.requestedKey
                ctxTitle: webEngineView._ctxMenuAdded.requestedLinkText
            }
            CtxClipboardActions { ctxLink: webEngineView._ctxMenuAdded.requestedLink }
            CtxExtAppsMenu {
                ctxKey: webEngineView._ctxMenuAdded.requestedKey
                ctxLink: webEngineView._ctxMenuAdded.requestedLink
                ctxIsVideo: webEngineView._ctxMenuAdded.linkIsVideo
            }
        }

        property Menu _ctxMenuNotAdded: Menu {
            property url requestedLink: ""
            property string requestedLinkText: ""
            property string requestedKey: utilities.getVideoID(requestedLink)
            property bool linkIsVideo: requestedKey !== ""

            // Always clear it. previewPinned keeps freezeHover true by itself. Checking
            // it here would leave ctxMenuOpen true forever, so hover would never wake.
            onClosed: root.ctxMenuOpen = false

            // Pin: shown for any video that is not the pinned one, so it also swaps.
            MenuItem {
                readonly property bool ctxCanPin: webEngineView._ctxMenuNotAdded.linkIsVideo
                        && root.pinnedLink != webEngineView._ctxMenuNotAdded.requestedLink
                text: uiTr("Pin preview")
                icon.source: "/icons/pin.svg"
                visible: root.keepForegroundIllusion && ctxCanPin
                height: visible ? implicitHeight : 0
                onTriggered: root.pinPreview(webEngineView._ctxMenuNotAdded.requestedLink)
            }
            // Unpin: always shown while a pin exists, whatever was clicked. The pinned
            // thumbnail can be scrolled away or far from the cursor.
            MenuItem {
                text: uiTr("Unpin current")
                icon.source: "/icons/unpin.svg"
                visible: root.keepForegroundIllusion && root.previewPinned
                height: visible ? implicitHeight : 0
                onTriggered: root.unpinPreview()
            }
            Menu {
                id: ctxAddToMenu
                title: uiTr("Add to...")
                icon.source: "/icons/add.svg"

                onAboutToShow: ctxRecents.rebuild()

                function addToDestination(path) {
                    var key = webEngineView._ctxMenuNotAdded.requestedKey
                    if (key === "")
                        return
                    fileSystemModel.addEntry(key, webEngineView._ctxMenuNotAdded.requestedLinkText,
                                             "", "", "", 0, 0, path)
                    root.triggerVideoAdded()
                }

                MenuItem {
                    text: "/"
                    onClicked: ctxAddToMenu.addToDestination("")
                }
                // Recents are built on show, in front of this separator - see
                // RecentDestinationsSection.qml.
                RecentDestinationsSection {
                    id: ctxRecents
                    menu: ctxAddToMenu
                    before: ctxRecentsSeparator
                    destinations: fileSystemModel.recentDestinations
                    pick: function(path) { ctxAddToMenu.addToDestination(path) }
                }
                MenuSeparator { id: ctxRecentsSeparator }
                DestinationFolderMenu {
                    title: uiTr("Browse...")
                    // 48px-native svg; menu icons are 24
                    icon.source: "/icons/folder_open.svg"
                    icon.width: 24
                    icon.height: 24
                    selfSelectable: false
                    folderPath: fileSystemModel.bookmarksRootPath
                    pick: function(path) {
                        ctxAddToMenu.addToDestination(path)
                        fileSystemModel.pushDestination(path)
                    }
                }
            }
            CtxYoutubeRateMenu {
                ctxKey: webEngineView._ctxMenuNotAdded.requestedKey
                ctxTitle: webEngineView._ctxMenuNotAdded.requestedLinkText
            }
            CtxClipboardActions { ctxLink: webEngineView._ctxMenuNotAdded.requestedLink }
            CtxExtAppsMenu {
                ctxKey: webEngineView._ctxMenuNotAdded.requestedKey
                ctxLink: webEngineView._ctxMenuNotAdded.requestedLink
                ctxIsVideo: webEngineView._ctxMenuNotAdded.linkIsVideo
            }
        }

        function isValidHttpUrl(url) {
            let regEx = /^https?:\/\/(?:www\.)?[-a-zA-Z0-9@:%._\+~#=]{1,256}\.[a-zA-Z0-9()]{1,6}\b([-a-zA-Z0-9()@:%_\+.~#?&//=]*)$/gm;
            return regEx.test(url);
        }
        onContextMenuRequested: (request) => {
            var link = request.linkUrl
            var linkText = request.linkText
            var key = utilities.getVideoID(link)
            var isAdded = key !== "" && fileSystemModel.isVideoBookmarked(key)
            var menu = (key === "")
                    ? webEngineView._ctxMenuPlain
                    : (isAdded ? webEngineView._ctxMenuAdded : webEngineView._ctxMenuNotAdded)
            menu.requestedLink = link
            menu.requestedLinkText = linkText
            request.accepted = true
            // Freeze before the menu appears, so crossing into it doesn't end the
            // preview. Released in the menus' onClosed unless a pin was taken.
            root.ctxMenuOpen = true
            root.lastCtxPos = request.position
            menu.popup()
        }

        onLinkHovered: (hoveredUrl) => {
            if (hoveredUrl.toString().length > 0
                    && utilities.isYoutubeVideoUrl(hoveredUrl)) {
                root.lastHoveredLink = hoveredUrl
            }
        }

        onTooltipRequested: (request) => {
            if (request.type === TooltipRequest.Show) {
                root.lastHoveredTooltip = request.text
            }
        }
    } // WebEngineView

    // While pinned Chromium sees no mouse movement, so YouTube auto-hide (ytp-autohide,
    // cursor: none) starts and never stops, and Chromium sends that empty cursor to the
    // render item. This overlay only gives Qt a cursor to use instead.
    //  - acceptedButtons: NoButton, so clicks pass through (the filter still sees the
    //    press and unpins), and right click still reaches the page for pin swap
    //  - no wheel handling, so scrolling still works
    MouseArea {
        anchors.fill: webEngineView
        // Only while actually pinned - not for the brief ctxMenuOpen freeze, where
        // the cursor is over the menu anyway and an overlay could only interfere.
        visible: root.previewPinned
        enabled: visible
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.ArrowCursor
        z: webEngineView.z + 1
    }

    // Centered message that fades out
    component FlashOverlay: Rectangle {
        id: flash
        property alias text: flashLabel.text
        property alias fontSize: flashLabel.font.pixelSize
        anchors.centerIn: parent
        width: flashLabel.width + 48
        height: flashLabel.height + 32
        radius: 12
        color: "#80000000"
        opacity: 0
        visible: opacity > 0

        // No msg: keeps the text binding
        function show(msg) {
            if (msg !== undefined)
                text = msg
            fadeOut.stop()
            opacity = 1
            hideTimer.restart()
        }

        Label {
            id: flashLabel
            anchors.centerIn: parent
            color: "white"
        }

        Timer {
            id: hideTimer
            interval: 1500
            onTriggered: fadeOut.start()
        }

        NumberAnimation {
            id: fadeOut
            target: flash
            property: "opacity"
            to: 0
            duration: 300
        }
    }

    FlashOverlay {
        id: zoomOverlay
        text: Math.round(webEngineView.zoomFactor * 100) + "%"
        fontSize: 48

        property real lastZoom: 1.0
        property bool lastIsVideo: webEngineView.isYoutubeVideo
        property bool initialized: false

        Connections {
            target: webEngineView
            function onZoomFactorChanged() {
                var newZoom = webEngineView.zoomFactor
                if (Math.abs(newZoom - zoomOverlay.lastZoom) < 0.01)
                    return
                zoomOverlay.lastZoom = newZoom
                if (!zoomOverlay.initialized) {
                    zoomOverlay.initialized = true
                    return
                }
                if (webEngineView.isYoutubeVideo !== zoomOverlay.lastIsVideo) {
                    zoomOverlay.lastIsVideo = webEngineView.isYoutubeVideo
                    return
                }
                zoomOverlay.show()
            }
        }
    }

    // Rating result: nothing else on screen shows it.
    FlashOverlay {
        id: rateOverlay
        fontSize: 32
    }

    // Locked while posting: the user gets the outcome before the dialog can go.
    // A failure keeps the text for a retry.
    Dialog {
        id: commentDialog
        property string videoKey: ""
        property string videoTitle: ""
        property string postedText: ""
        property bool posting: false
        property string errorText: ""

        function openFor(key, title) {
            if (key !== videoKey) {
                commentText.text = ""
                errorText = ""
            }
            videoKey = key
            // Link text of a thumbnail: title, channel, views on separate lines
            videoTitle = title.trim().split("\n")[0]
            open()
        }

        function post() {
            var text = commentText.text.trim()
            if (text === "" || posting)
                return
            errorText = ""
            postedText = text
            if (!root.youtubePostComment(videoKey, text)) {
                errorText = uiTr("Comment failed")
                return
            }
            posting = true
        }

        function fail(message) {
            posting = false
            errorText = message
        }

        function finish(res) {
            if (!res.created) {
                fail(res.status === "comments off"
                     ? uiTr("Comments are turned off")
                     : uiTr("Comment failed") + " (" + res.status + ")")
                return
            }
            posting = false
            commentText.text = ""
            close()
            rateOverlay.show(uiTr("Comment posted"))
            // No sort menu, nothing to read: no check
            if (res.newestToken)
                commentCheckComponent.createObject(root, {
                    newestToken: res.newestToken,
                    commentId: res.commentId || "",
                    text: postedText
                })
        }

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(640, parent.width - 32)
        modal: true
        closePolicy: posting ? Popup.NoAutoClose
                             : Popup.CloseOnEscape | Popup.CloseOnPressOutside
        title: uiTr("Comment")
        onOpened: commentText.forceActiveFocus()

        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 8

            Label {
                Layout.fillWidth: true
                visible: commentDialog.videoTitle !== ""
                text: commentDialog.videoTitle
                elide: Text.ElideRight
                font.pixelSize: YaycProperties.fsP1
                color: YaycProperties.textColor
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: 160
                TextArea {
                    id: commentText
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    readOnly: commentDialog.posting
                    font.pixelSize: YaycProperties.fsP1
                    placeholderText: uiTr("Add a comment...")
                    Keys.onPressed: (event) => {
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                && (event.modifiers & Qt.ControlModifier)) {
                            commentDialog.post()
                            event.accepted = true
                        }
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                visible: commentDialog.errorText !== ""
                text: commentDialog.errorText
                wrapMode: Text.WordWrap
                font.pixelSize: YaycProperties.fsP1
                color: "firebrick"
            }
        }

        // Cancel left of Post, as in the other dialogs. The spinner takes the
        // place of Post while posting.
        footer: Item {
            implicitHeight: commentButtons.implicitHeight + 16
            RowLayout {
                id: commentButtons
                anchors.fill: parent
                anchors.margins: 8
                Item { Layout.fillWidth: true }
                Button {
                    text: uiTr("Cancel")
                    enabled: !commentDialog.posting
                    onClicked: commentDialog.close()
                }
                Item {
                    implicitWidth: postButton.implicitWidth
                    implicitHeight: postButton.implicitHeight
                    Button {
                        id: postButton
                        anchors.fill: parent
                        text: uiTr("Post")
                        visible: !commentDialog.posting
                        enabled: commentText.text.trim() !== ""
                        onClicked: commentDialog.post()
                    }
                    BusyIndicator {
                        anchors.centerIn: parent
                        height: parent.height
                        width: height
                        running: commentDialog.posting
                        visible: running
                    }
                }
            }
        }
    }

    property RowLayout webViewTools: RowLayout {
        anchors.fill: parent
        property Menu contextMenu: BookmarkContextMenu {
            isHistoryView: false
            model: fileSystemModel
            parentView: null
            x: buttonAddVideo.x
            y: buttonAddVideo.y + buttonAddVideo.height

            // required properties
            extWorkingDirExists: root.extWorkingDirExists
            extWorkingDirPath: root.extWorkingDirPath
            externalCommands: root.externalCommands
            removeStorageOnDelete: root.removeStorageOnDelete
            extCommandEnabled: root.extCommandEnabled
        }
        TextField {
            id: urlTextField
            Layout.fillWidth: true

            text: root.url
            selectByMouse: true
            rightPadding: urlGoButton.width + 4
            onEditingFinished: {}
            onAccepted: {
                if (text == root.url)
                    return
                root.openUrl(text)
            }

            ToolButton {
                id: urlGoButton
                anchors {
                    right: parent.right
                    rightMargin: 2
                    verticalCenter: parent.verticalCenter
                }
                height: parent.height - 4
                width: height

                enabled: urlTextField.text != root.url

                icon.source: "/icons/arrow_right.svg"
                icon.color: enabled ? urlTextField.color
                                    : YaycProperties.disabledTextColor
                display: AbstractButton.IconOnly

                onClicked: {
                    urlTextField.forceActiveFocus()
                    urlTextField.accepted()
                }

                hoverEnabled: true
                ToolTip.visible: hovered && enabled
                ToolTip.text: uiTr("Go to URL")
                ToolTip.delay: 300
            }
        }
        ToolButton {
            id: buttonAddVideo
            text: uiTr("Add")
            enabled: false
            visible: true
            onClicked: {
                if (!currentVideoAdded)
                    addToToolbarMenu.popup()
            }
            onPressAndHold: {
                if (currentVideoAdded) {
                    root.webViewTools.contextMenu.setKey(webEngineView.key)
                    root.webViewTools.contextMenu.open()
                }
            }

            property bool currentVideoAdded: webEngineView.isYoutubeVideo
                    && isCurrentVideoAdded(webEngineView.key,
                                           root.addedVideoTrigger)
            property int workingDirPresent : (webEngineView.isYoutubeVideo)
                    ? webEngineView.keyHasWorkingDir : 0

            function addToDestination(destinationPath) {
                if (!utilities.isYoutubeVideoUrl(root.url))
                    return
                var k = utilities.getVideoID(root.timePuller.videoID,
                                             root.timePuller.vendor,
                                             root.timePuller.shorts)
                if (webEngineView.key !== k)
                    return
                fileSystemModel.addEntry(webEngineView.key,
                                         root.timePuller.videoTitle,
                                         root.timePuller.channelURL,
                                         root.timePuller.channelAvatar,
                                         root.timePuller.channelName,
                                         root.timePuller.videoDuration,
                                         root.timePuller.videoPosition,
                                         destinationPath)
                if (k !== "" && root.timePuller.shorts)
                    fileSystemModel.viewEntry(webEngineView.key, true)
                root.triggerVideoAdded()
            }

            icon {
                source: "/icons/add.svg"
                color: (currentVideoAdded)
                       ? (enabled)
                         ? YaycProperties.addedTextColor
                         : YaycProperties.addedDisabledTextColor
                       : (enabled)
                         ? "white"
                         : YaycProperties.disabledTextColor
            }

            Image {
                visible: parent.workingDirPresent == 2
                anchors {
                    fill: parent
                    rightMargin: 12
                    topMargin: 12
                    bottomMargin: 4
                    leftMargin: 4
                }

                source: "qrc:/images/workingdirpresent.png"
                opacity: .5
            }
            Image {
                visible: parent.workingDirPresent == 1
                anchors {
                    fill: parent
                    rightMargin: 12
                    topMargin: 12
                    bottomMargin: 4
                    leftMargin: 4
                }

                source: "qrc:/images/workingdirpresentempty.png"
                opacity: .5
            }
            display: AbstractButton.IconOnly

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: (currentVideoAdded)
                          ? uiTr("Bookmarked in") + ": " + fileSystemModel.categoryName(webEngineView.key)
                          : uiTr("Add Video to Bookmarks")
            ToolTip.delay: 300

            Menu {
                id: addToToolbarMenu
                onAboutToShow: toolbarRecents.rebuild()
                MenuItem {
                    text: "/"
                    onClicked: root.timePuller.addCurrentVideo()
                }
                // Recents are built on show, in front of this separator - see
                // RecentDestinationsSection.qml.
                RecentDestinationsSection {
                    id: toolbarRecents
                    menu: addToToolbarMenu
                    before: toolbarRecentsSeparator
                    destinations: fileSystemModel.recentDestinations
                    pick: function(path) { buttonAddVideo.addToDestination(path) }
                }
                MenuSeparator { id: toolbarRecentsSeparator }
                DestinationFolderMenu {
                    title: uiTr("Browse...")
                    // 48px-native svg; menu icons are 24
                    icon.source: "/icons/folder_open.svg"
                    icon.width: 24
                    icon.height: 24
                    selfSelectable: false
                    folderPath: fileSystemModel.bookmarksRootPath
                    pick: function(path) {
                        buttonAddVideo.addToDestination(path)
                        fileSystemModel.pushDestination(path)
                    }
                }
            }
        }
        ToolButton {
            id: buttonStarVideo
            text: uiTr("Star")
            enabled: buttonAddVideo.currentVideoAdded
            visible: true
            onClicked: {
                fileSystemModel.starEntry(webEngineView.key, !starred)
                triggerStarred()
            }

            function isStarred(key, counter) {
                return enabled &&
                        fileSystemModel.isStarred(key)
            }

            property int _starredTrigger: 0;
            function triggerStarred() { _starredTrigger += 1 }
            property bool starred: isStarred(webEngineView.key, _starredTrigger)

            icon {
                source: "/icons/"+(buttonStarVideo.starred
                                        ? "star_fill.svg" : "star.svg")
            }
            display: AbstractButton.IconOnly

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: (starred)
                          ? uiTr("Unstar current video")
                          : uiTr("Star current video")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonCopyLink
            text: uiTr("Copy")
            enabled: true
            visible: true
            TextEdit{
                id: copyLinkClipboardProxy
                visible: false
            }
            onClicked: {
                copyLinkClipboardProxy.text = root.url
                copyLinkClipboardProxy.selectAll();
                copyLinkClipboardProxy.copy()
                copyLinkClipboardProxy.text = ""
            }
            icon.source: "/icons/content_copy.svg"
            display: AbstractButton.IconOnly

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Copy URL to Clipboard")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonToggleGuide
            text: uiTr("Toggle Guide panel") // left panel on the youtube home
            enabled: webEngineView.isYoutubeHome
            visible: true
            checkable: true
            checked: false

            onCheckedChanged: {
                root.timePuller.clickGuideButton()
            }

            icon.source: "/icons/menu.svg"
            display: AbstractButton.IconOnly

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Toggle Guide panel")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonToggleCategoryBar
            checkable: true
            checked: root.showCategoryBar
            onCheckedChanged: {
                root.showCategoryBar = checked
                root.applyCategoryBarVisibility()
            }
            icon.source: "/icons/categories.svg"
            display: AbstractButton.IconOnly
            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Toggle YouTube category bar")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonGridColumns
            checkable: true

            onCheckedChanged: {
                if (checked) {
                    ToolTip.toolTip.close()
                    gridColumnsMenu.open()
                } else {
                    gridColumnsMenu.close()
                }
            }

            icon.source: "/icons/grid.svg"

            display: (root.homeGridColumns !== 4)
                     ? AbstractButton.TextUnderIcon
                     : AbstractButton.IconOnly
            text: root.homeGridColumns
            spacing: -6

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Set home page grid columns")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonPip
            enabled: webEngineView.isYoutubeVideo
                     || webEngineView.isYoutubeHome
                     || webEngineView.isYoutubeChannel // TODO: just check if it's "youtube".
            visible: true
            checkable: false

            onClicked: {
                root.runScript(`
                    (function() {
                        var player = document.getElementById('movie_player');
                        if (player) {
                            player.dispatchEvent(new KeyboardEvent('keydown', {key: 'i', code: 'KeyI', keyCode: 73, which: 73, bubbles: true}));
                        }
                    })();
                `)
            }

            icon.source: "/icons/picture_in_picture.svg"
            display: AbstractButton.IconOnly

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Picture-in-Picture")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonSpeed
            visible: true
            checkable: true

            onCheckedChanged: {
                if (checked) {
                    ToolTip.toolTip.close()
                    playbackRateMenu.open()
                } else {
                    playbackRateMenu.close()
                }
            }

            icon.source: "/icons/speed.svg"

            display: (text !== "1.00")
                     ? AbstractButton.TextUnderIcon
                     : AbstractButton.IconOnly
            text: (root.playbackRate > 0) ? root.playbackRate.toFixed(2) : "1.00"
            spacing: -6

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Set playback rate")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonUnpinPreview
            // Only exists while something is pinned: it is the escape hatch when
            // the pinned thumbnail has scrolled away or is otherwise unreachable.
            visible: root.previewPinned
            icon.source: "/icons/unpin.svg"
            display: AbstractButton.IconOnly

            onClicked: root.unpinPreview()

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Unpin preview")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonQuality
            enabled: webEngineView.isYoutubeVideo && root.timePuller.availableQualityLevels.length > 0
            visible: true
            checkable: true

            onCheckedChanged: {
                if (checked) {
                    ToolTip.toolTip.close()
                    qualityMenu.open()
                } else {
                    qualityMenu.close()
                }
            }

            icon.source: "/icons/sliders.svg"

            display: AbstractButton.TextUnderIcon
            text: WebEngineInternals.formatQualityLabel(root.timePuller.videoQuality) // TODO: move here?
            spacing: -6

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Set video quality")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonAutoSkipAd
            visible: true
            checkable: true
            checked: root.autoSkipAd

            onCheckedChanged: {
                root.autoSkipAd = checked
                runScript("window.__yayc_autoSkipAdEnabled = " + checked)
            }

            icon.source: "/icons/step_over.svg"
            display: AbstractButton.IconOnly

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Auto skip ads")
            ToolTip.delay: 300
        }
        ToolButton {
            id: buttonPlayPause
            // Off a watch page a pin is the only thing playing, so the button drives it.
            // On a watch page the main player wins: the pin is then a side preview.
            readonly property bool controlsPin: root.previewPinned
                                                && !webEngineView.isYoutubeVideo
            readonly property bool showsPause: controlsPin
                                               ? !root.pinPaused
                                               : (root.timePuller.playerState === 1)
            enabled: controlsPin
                     || (webEngineView.isYoutubeVideo && (root.timePuller.playerState !== -1))
            visible: true
            checkable: false

            onClicked: {
                if (controlsPin) {
                    root.setPreviewPaused(!root.pinPaused)
                    return
                }
                var scriptToRun
                if (root.timePuller.playerState === 1 && webEngineView.key !== "")
                    scriptToRun = WebEngineInternals.getPauseVideoScript(webEngineView.isShorts)
    // Br0ken, try https://stackoverflow.com/a/58581660/962856, because .click() also doesn't work
    //                        else if (root.timePuller.playerState === -1)
    //                            scriptToRun = WebEngineInternals.getPlayNextVideoScript(utilities.isYoutubeShortsUrl(root.url))
                else
                    scriptToRun = WebEngineInternals.getPlayVideoScript(webEngineView.isShorts)

    //                        console.log(root.timePuller.playerState, scriptToRun)
                root.runScript(scriptToRun)
            }

            icon.source: showsPause
                            ? "/icons/pause.svg"
                            : "/icons/play_arrow.svg"

            display: AbstractButton.IconOnly

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: controlsPin
                            ? (showsPause ? uiTr("Pause preview") : uiTr("Play preview"))
                            : (showsPause ? uiTr("Pause video") : uiTr("Play video"))
            ToolTip.delay: 300
        }

        ToolButton {
            id: buttonVolume
            visible: true
            checkable: true

            onCheckedChanged: {
                if (checked) {
                    ToolTip.toolTip.close()
                    volumeMenu.open()
                } else {
                    volumeMenu.close()
                }
            }

            icon.source: (sliderVolume.value === 0)
                         ? "/icons/volume_off.svg"
                         : (sliderVolume.value < 50)
                           ? "/icons/volume_down.svg"
                           : "/icons/volume_up.svg"

            display: AbstractButton.TextUnderIcon
            text: sliderVolume.value.toFixed(0)
            spacing: -6

            hoverEnabled: true
            ToolTip.visible: hovered
            ToolTip.text: uiTr("Set volume")
            ToolTip.delay: 300
        }
    }
    // Toolbar Menus
    Menu {
        id: gridColumnsMenu
        y: 0
        width: 48
        visible: false
        onAboutToShow: x = buttonGridColumns.mapToItem(root, buttonGridColumns.width - width, 0).x
        ColumnLayout {
            width: parent.width
            spacing: 4
            Label {
                Layout.alignment: Qt.AlignHCenter
                text: gridColumnsSlider.value
                font.bold: true
            }
            Slider {
                id: gridColumnsSlider
                orientation: Qt.Vertical
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredHeight: 150
                from: 12
                to: 1
                stepSize: 1
                value: root.homeGridColumns
                snapMode: Slider.SnapAlways
                onValueChanged: {
                    if (value !== root.homeGridColumns) {
                        root.homeGridColumns = value
                        root.applyHomeGridColumns()
                    }
                }
            }
        }
        onClosed: buttonGridColumns.checked = false
    }
    Menu {
        id: playbackRateMenu
        y: 0
        width: 48
        visible: false
        onAboutToShow: x = buttonSpeed.mapToItem(root, buttonSpeed.width - width, 0).x
        ColumnLayout {
            width: parent.width
            Repeater {
                model: WebEngineInternals.videoSpeeds
                ToolButton {
                    height: playbackRateMenu.width
                    width: height
                    enabled: true
                    checkable: false
                    checked: root.playbackRate.toFixed(2) === text

                    z: playbackRateMenu.z + 5

                    text: WebEngineInternals.videoSpeeds[index]

                    display: AbstractButton.TextOnly

                    onClicked: {
                        buttonSpeed.checked = false
                        // Sets the global; the change handler pushes it to every
                        // player kind (watch/Shorts/preview).
                        root.playbackRate = parseFloat(text)
                    }

                    hoverEnabled: true
                    ToolTip.visible: hovered
                    ToolTip.text: uiTr("Set playback rate to") + " " + text
                    ToolTip.delay: 300
                }
            }
        }
    }
    Menu {
        id: qualityMenu
        y: 0
        width: 64
        visible: false
        onAboutToShow: x = buttonQuality.mapToItem(root, buttonQuality.width * .5 - width * .5, 0).x
        ColumnLayout {
            width: parent.width
            spacing: 0
            // Quality options
            Repeater {
                model: root.timePuller.availableQualityLevels.filter(q => q !== "auto")
                ToolButton {
                    Layout.alignment: Qt.AlignHCenter
                    width: qualityMenu.width
                    height: 32
                    enabled: true
                    checkable: false
                    checked: root.timePuller.videoQuality === modelData

                    z: qualityMenu.z + 1

                    text: WebEngineInternals.formatQualityLabel(modelData, true)

                    display: AbstractButton.TextOnly

                    onClicked: {
                        buttonQuality.checked = false
                        let scriptToRun = WebEngineInternals.getQualitySetterScript(
                                    modelData, utilities.isYoutubeShortsUrl(root.url)
                                 )
                        root.runScript(scriptToRun)
                    }

                    hoverEnabled: true
                }
            }
            // Separator
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                color: palette.mid
            }
            // Auto option at bottom
            ToolButton {
                Layout.alignment: Qt.AlignHCenter
                width: qualityMenu.width
                height: 32
                enabled: true
                checkable: false

                z: qualityMenu.z + 1

                text: "\u00A0Auto\u00A0"

                display: AbstractButton.TextOnly

                onClicked: {
                    buttonQuality.checked = false
                    let scriptToRun = WebEngineInternals.getQualitySetterScript(
                                "auto", utilities.isYoutubeShortsUrl(root.url)
                             )
                    root.runScript(scriptToRun)
                }

                hoverEnabled: true
                ToolTip.visible: hovered
                ToolTip.text: uiTr("Let YouTube choose the best quality based on connection speed")
                ToolTip.delay: 300
            }
        }
        onClosed: buttonQuality.checked = false
    }
    Menu {
        id: volumeMenu
        y: 0
        width: volumeRow.implicitWidth + leftPadding + rightPadding + 16
        visible: false
        onAboutToShow: x = buttonVolume.mapToItem(root, buttonVolume.width * .5 - width * .5, 0).x
        ColumnLayout {
            width: parent.width
            spacing: 4
            Label {
                Layout.alignment: Qt.AlignHCenter
                text: sliderVolume.value.toFixed(0)
                font.bold: true
            }
            RowLayout {
                id: volumeRow
                Layout.alignment: Qt.AlignHCenter
                spacing: 0
                Slider {
                    id: sliderVolume
                    orientation: Qt.Vertical
                    Layout.preferredHeight: 260

                    value: 0
                    from: 0
                    stepSize: 1
                    to: 100
                    snapMode: Slider.SnapAlways
                    property real userValue: -1

                    function setVolume() {
                        // Applies to every player kind, not just the watch player.
                        root.applyPlayerSettings()
                    }

                    onUserValueChanged: {
                        setVolume()
                    }

                    onValueChanged: {
                        setVolume()
                    }

                    onMoved: {
                        userValue = value
                    }
                }
                // Scale marks. Same formula as the style's handle y, so each mark
                // lines up with the handle centre at that value.
                Item {
                    Layout.preferredHeight: sliderVolume.height
                    Layout.preferredWidth: 28
                    Repeater {
                        model: [0, 25, 50, 75, 100]
                        Row {
                            required property int modelData
                            readonly property real handleSize: sliderVolume.handle ? sliderVolume.handle.height : 0
                            y: sliderVolume.topPadding
                               + (sliderVolume.to - modelData) / (sliderVolume.to - sliderVolume.from)
                                 * (sliderVolume.availableHeight - handleSize)
                               + (handleSize - height) / 2
                            spacing: 2
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 6
                                height: 1
                                color: palette.mid
                            }
                            Label {
                                text: modelData
                                font.pixelSize: YaycProperties.fsP2
                            }
                        }
                    }
                }
            }
        }
        onClosed: buttonVolume.checked = false
    }
} // root item
