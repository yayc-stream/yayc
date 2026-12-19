pragma Singleton
import QtQuick
import QtWebEngine
import yayc 1.0

QtObject{
    id: internals

    function getPlayer(isShorts) {
        let res = ""
        if (isShorts) {
//                res += "var ytplayer = document.getElementById('player').getPlayer();
            res += "
var activeShort = document.querySelector('ytd-reel-video-renderer');
var ytplayer = activeShort.querySelector('ytd-player[id=\"player\"]').getPlayer();
"
        } else {
            res += "var ytplayer = document.querySelector('ytd-player').getPlayer();
"
        }
        return res
    }

    property string script_videoTime: "
        var backend;
        new QWebChannel(qt.webChannelTransport, function (channel) {
            backend = channel.objects.backend;
        });
        setTimeout(function() {  //function puller()
                backend.channelURL = document.getElementById('text').firstChild.href;
                backend.channelName = document.getElementById('text').firstChild.text;
                backend.channelAvatar = document.getElementById('owner').firstElementChild.firstElementChild.firstElementChild.firstElementChild.src;

                var ytplayer = document.querySelector('ytd-player').getPlayer();

                backend.videoTitle = ytplayer.getVideoData().title;
                backend.videoDuration = ytplayer.getDuration();
                backend.videoPosition = ytplayer.getCurrentTime();
                backend.playbackRate = ytplayer.getPlaybackRate();
                backend.playerState = ytplayer.getPlayerState();
                backend.volume = ytplayer.getVolume();
                backend.muted = ytplayer.isMuted();
                backend.videoQuality = ytplayer.getPlaybackQuality();
                backend.availableQualityLevels = ytplayer.getAvailableQualityLevels();

                var url = document.getElementsByTagName('ytd-watch-flexy')[0].getAttribute('video-id')
                backend.videoID = url;
                backend.shorts = false;
                backend.vendor = 'YTB';
        }, 100);
        //puller();
    "

    property string script_backend: "
        var backend;
        new QWebChannel(qt.webChannelTransport, function (channel) {
            backend = channel.objects.backend;
        });
    "

    property string script_autoSkipAd: "
        (function() {
            if (window.__yayc_adskip) return;
            window.__yayc_adskip = true;
            console.log('[yayc-adskip] script loaded');
            var backend = null;
            new QWebChannel(qt.webChannelTransport, function(channel) {
                backend = channel.objects.backend;
                console.log('[yayc-adskip] backend connected');
            });
            function trySkip() {
                if (!window.__yayc_autoSkipAdEnabled) return false;
                if (!backend) return false;
                var ad = document.querySelector('.ad-showing');
                if (!ad) return false;
                var btn = document.querySelector('.ytp-skip-ad-button');
                if (!btn || btn.style.display === 'none') return false;
                var rect = btn.getBoundingClientRect();
                if (rect.bottom < 0 || rect.top > window.innerHeight
                    || rect.right < 0 || rect.left > window.innerWidth) {
                    btn.scrollIntoView({block: 'center', behavior: 'instant'});
                    return false;
                }
                var cx = rect.left + rect.width / 2;
                var cy = rect.top + rect.height / 2;
                console.log('[yayc-adskip] requesting skip at ' + cx + ',' + cy);
                backend.skipAdX = cx;
                backend.skipAdY = cy;
                backend.skipAdSeq = (backend.skipAdSeq || 0) + 1;
                return true;
            }
            var obs = new MutationObserver(function() { trySkip(); });
            obs.observe(document.body, { childList: true, subtree: true });
            setInterval(trySkip, 500);
        })();
    "

    // Keeps a pinned preview alive. The Qt filter stops hover events before Chromium,
    // but Chromium also makes its own hover events from geometry (example: on scroll).
    // So block them inside the page too.
    //  - block is wide, not only inside ytd-video-preview: YouTube handlers sit on
    //    parent elements outside it, so a narrow block would miss them
    //  - cost: some page hover states stay stuck while pinned (only visual, temporary)
    property string script_previewPin: "
        (function() {
            if (window.__yayc_pinctl) return;
            window.__yayc_pinctl = true;

            // Preview players found by structure: any ytd-player that is not the watch
            // player and not a Short. Matching by tag ('ytd-video-preview ytd-player')
            // missed music video markup. That broke unmute and made the watchdog unpin
            // at once.
            window.__yayc_previewPlayers = function() {
                var all = document.querySelectorAll('ytd-player');
                var out = [];
                for (var i = 0; i < all.length; ++i) {
                    var p = all[i];
                    if (p.closest && (p.closest('ytd-watch-flexy')
                                      || p.closest('ytd-reel-video-renderer')))
                        continue;
                    out.push(p);
                }
                return out;
            };
            // No QWebChannel here on purpose. More channels on one transport fight over
            // message callbacks ('channel.execCallbacks[message.id] is not a function')
            // and can break other backend writes, like ad-skip. QML polls this counter.
            window.__yayc_pinLostSeq = 0;

            // Play/pause for the pinned preview. The pause backstop below resumes
            // anything YouTube pauses, so a wanted pause needs a flag it honours.
            window.__yayc_pinPaused = false;
            window.__yayc_setPreviewPaused = function(p) {
                window.__yayc_pinPaused = !!p;
                var hosts = window.__yayc_previewPlayers();
                for (var i = 0; i < hosts.length; ++i) {
                    var v = hosts[i].querySelector('video');
                    if (!v) continue;
                    try {
                        if (p) v.pause(); else v.play();
                    } catch (e) {}
                }
            };
            // Real state for the QML poll, so a preview that pauses on its own (end of
            // the clip) still shows the right icon.
            window.__yayc_previewPaused = function() {
                var hosts = window.__yayc_previewPlayers();
                for (var i = 0; i < hosts.length; ++i) {
                    var v = hosts[i].querySelector('video');
                    if (v) return !!v.paused;
                }
                return false;
            };

            function block(e) {
                if (window.__yayc_pinned)
                    e.stopImmediatePropagation();
            }
            // Block enter too, not only leave. On scroll Chromium checks what is under
            // the frozen pointer and sends over/enter there, which started the preview of
            // that thumbnail. Chromium makes these events, so only a page block stops them.
            var types = ['mouseleave', 'mouseout', 'pointerleave', 'pointerout',
                         'mouseover', 'mouseenter', 'pointerover', 'pointerenter',
                         'mousemove', 'pointermove'];
            for (var i = 0; i < types.length; ++i)
                document.addEventListener(types[i], block, true);

            // Right click elsewhere made YouTube close the preview (it reads
            // contextmenu/mousedown as 'user does something else'). Hide it from the page,
            // but do NOT preventDefault: Chromium must still send contextMenuRequested, so
            // our menu opens. Left button stays: it should unpin and navigate.
            function blockRightButton(e) {
                if (!window.__yayc_pinned)
                    return;
                if (e.type === 'contextmenu' || e.button === 2)
                    e.stopImmediatePropagation();
            }
            var rtypes = ['contextmenu', 'mousedown', 'mouseup', 'auxclick',
                          'pointerdown', 'pointerup'];
            for (var j = 0; j < rtypes.length; ++j)
                document.addEventListener(rtypes[j], blockRightButton, true);

            // YouTube ends some previews with a timer: Shorts after 5 s
            // (videoPreviewDurationMs), others at endTimeSeconds. With no pin, YouTube starts
            // the preview again. With a pin, hover is frozen, so the cover comes back.
            // Remove both values from the open action. Without them, YouTube sets no timer.
            //  - capture on document: runs before the ytd-app handler reads the options
            //  - the end of the video itself is not affected
            document.addEventListener('yt-action', function(e) {
                if (!window.__yayc_keepPreview) return;
                var d = e.detail;
                if (!d || d.actionName !== 'yt-open-video-preview-action') return;
                var o = d.args && d.args[0];
                if (!o) return;
                delete o.videoPreviewDurationMs;
                var data = Array.isArray(o.videoPreviewData) ? o.videoPreviewData
                                                             : [o.videoPreviewData];
                for (var k = 0; k < data.length; ++k) {
                    var ep = data[k] && data[k].inlinePlaybackEndpoint
                            && data[k].inlinePlaybackEndpoint.watchEndpoint;
                    if (ep) delete ep.endTimeSeconds;
                }
            }, true);

            // Backstop: whatever route YouTube took to pause it, resume - unless the
            // pause was wanted (__yayc_pinPaused).
            document.addEventListener('pause', function(e) {
                if (!window.__yayc_pinned || window.__yayc_pinPaused) return;
                var v = e.target;
                if (!v || v.tagName !== 'VIDEO' || !v.closest) return;
                // Same structure test as __yayc_previewPlayers.
                if (v.closest('ytd-watch-flexy') || v.closest('ytd-reel-video-renderer'))
                    return;
                try { v.play(); } catch (err) {}
            }, true);

            // Preview audio: unmute once with the real prototype setter, then shadow
            // 'muted' on the element. YouTube writes then hit an empty setter, so the
            // native audio state never changes again.
            //  - no fight: unmute on a timer or on 'volumechange' fought YouTube re-mute,
            //    the player went to buffering, then playback died
            //  - uses the DOM API, not YouTube short names, so base.js rebuilds cannot
            //    break it. Done once per element (__yayc_audioForced)
            window.__yayc_forcePreviewAudio = function() {
                var proto = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'muted');
                if (!proto || !proto.set) return;
                var hosts = window.__yayc_previewPlayers();
                for (var i = 0; i < hosts.length; ++i) {
                    var v = hosts[i].querySelector('video');
                    if (!v || v.__yayc_audioForced) continue;
                    try {
                        proto.set.call(v, false);
                        Object.defineProperty(v, 'muted', {
                            configurable: true,
                            get: function() { return false; },
                            set: function() {}
                        });
                        if (window.__yayc_playerVolume >= 0)
                            v.volume = window.__yayc_playerVolume / 100;
                        v.__yayc_audioForced = true;
                    } catch (e) {}
                }
            };

            // Undo on unpin, so audio belongs to the pin only. YouTube reuses its preview
            // player, so keeping the shadow would make later hovers loud with no pin, and
            // the YouTube mute button would look dead.
            window.__yayc_releasePreviewAudio = function() {
                var proto = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'muted');
                var hosts = window.__yayc_previewPlayers();
                for (var i = 0; i < hosts.length; ++i) {
                    var v = hosts[i].querySelector('video');
                    if (!v || !v.__yayc_audioForced) continue;
                    try {
                        delete v.muted;              // drop the own property, prototype accessor is live again
                        if (proto && proto.set)
                            proto.set.call(v, true); // back to muted, as previews normally are
                        v.__yayc_audioForced = false;
                    } catch (e) {}
                }
            };

            // Preview gone anyway: tell QML to drop the pin, else hover stays frozen with
            // nothing playing. Needs 3 misses in a row, because the player can be missing
            // for a moment while YouTube rebuilds the DOM, and a wrong hit unpins silently.
            var misses = 0;
            setInterval(function() {
                if (!window.__yayc_pinned) { misses = 0; return; }
                var hosts = window.__yayc_previewPlayers();
                var alive = false;
                for (var i = 0; i < hosts.length && !alive; ++i)
                    alive = !!hosts[i].querySelector('video');
                if (alive) { misses = 0; return; }
                if (++misses >= 3) {
                    misses = 0;
                    window.__yayc_pinLostSeq = (window.__yayc_pinLostSeq || 0) + 1;
                }
            }, 1000);
        })();
    "

    // Applies YAYC global rate/volume to every player: watch, active Short, and hover
    // previews (previews have no UI and inherit nothing). Values come from WebView.qml as
    // window globals, in player API scales (rate multiplier, volume 0-100).
    //  - reasserted on mutation, on 'loadeddata' and on a slow interval: preview players are
    //    created and destroyed as the cursor moves and YouTube initialises each with its own
    //    defaults
    //  - __yayc_applyPlayerSettings is exported, so a push takes effect at once
    //  - the other direction is a 'ratechange' listener: a rate set in YouTube's own UI
    //    becomes the new target instead of being reasserted away, and reaches the controls
    //    on the next timePuller pull
    property string script_applyPlayerSettings: "
        (function() {
            if (window.__yayc_playerctl) return;
            window.__yayc_playerctl = true;

            function mains() {
                return [].concat(
                    [].slice.call(document.querySelectorAll('ytd-watch-flexy ytd-player')),
                    [].slice.call(document.querySelectorAll('ytd-reel-video-renderer ytd-player')));
            }

            function collect() {
                // Defined by script_previewPin, so both scripts agree what a preview is.
                // Guard is only for injection order. No tag fallback: tag matching is what
                // missed music video previews.
                var previews = window.__yayc_previewPlayers
                        ? window.__yayc_previewPlayers() : [];
                return mains().concat(previews);
            }

            function applyTo(host) {
                var r = window.__yayc_playerRate;
                var vol = window.__yayc_playerVolume;
                var v = host.querySelector ? host.querySelector('video') : null;

                // Pinned preview with forced audio: set the element directly. The player
                // API is useless here - we unmuted by shadowing 'muted' on the element, so
                // the API still reports isMuted() == true and the mute guard below would
                // skip every volume change (slider looked dead while pinned).
                if (v && v.__yayc_audioForced) {
                    if (r > 0 && v.playbackRate !== r)
                        v.playbackRate = r;
                    if (vol >= 0 && Math.abs(v.volume - vol / 100) > 0.001)
                        v.volume = vol / 100;
                    return;
                }

                var yt = null;
                try { yt = host.getPlayer ? host.getPlayer() : null; } catch (e) { yt = null; }
                if (yt && yt.setPlaybackRate) {
                    // Player API is preferred: YouTube re-asserts its own values
                    // onto the underlying element, but respects the API.
                    try {
                        if (r > 0 && Math.abs(yt.getPlaybackRate() - r) > 0.001)
                            yt.setPlaybackRate(r);
                        // Never unmutes: unmuting without user activation makes
                        // Chromium pause the preview instead of playing it.
                        if (vol >= 0 && !yt.isMuted() && Math.abs(yt.getVolume() - vol) > 0.5)
                            yt.setVolume(vol);
                    } catch (e) {}
                    return;
                }
                if (!v) return;
                if (r > 0 && v.playbackRate !== r)
                    v.playbackRate = r;
                if (vol >= 0 && !v.muted && Math.abs(v.volume - vol / 100) > 0.001)
                    v.volume = vol / 100;
            }

            function applyAll() {
                var l = collect();
                for (var i = 0; i < l.length; ++i)
                    applyTo(l[i]);
            }
            window.__yayc_applyPlayerSettings = applyAll;

            // A source change resets the player to YouTube's own rate: next video, ad start,
            // ad end. Those must be forced back, so ratechange is ignored around them.
            var transitionUntil = 0;
            function noteTransition() { transitionUntil = Date.now() + 2500; }
            document.addEventListener('loadstart', noteTransition, true);
            document.addEventListener('emptied', noteTransition, true);

            // Rate changed on the watch/Shorts player by something other than applyTo():
            // YouTube's speed menu or its < > shortcuts. Our own writes always land on the
            // target, so a rate that ends up away from it can only be external - adopt it,
            // and the QML side picks it up on its next pull.
            document.addEventListener('ratechange', function(e) {
                var v = e.target;
                if (!v || !v.closest || !(v.playbackRate > 0))
                    return;
                if (Date.now() < transitionUntil)
                    return;
                var host = v.closest('ytd-player');
                // Previews get no vote: each starts at YouTube defaults, which would drag the
                // global rate back to 1 every time the cursor crosses a thumbnail.
                if (!host || mains().indexOf(host) < 0)
                    return;
                if (host.querySelector('.ad-showing'))
                    return;
                if (Math.abs(v.playbackRate - window.__yayc_playerRate) > 0.001)
                    window.__yayc_playerRate = v.playbackRate;
            }, true);

            var obs = new MutationObserver(applyAll);
            obs.observe(document.body, { childList: true, subtree: true });
            document.addEventListener('loadeddata', applyAll, true);
            setInterval(applyAll, 1000);
        })();
    "

    property string script_homePageStatusFetcher: "
        var backend;
        new QWebChannel(qt.webChannelTransport, function (channel) {
            backend = channel.objects.backend;
        });
        setTimeout(function() {
            var btn = document.querySelectorAll(
                'button[id=\"button\"][class=\"style-scope yt-icon-button\"][aria-label=\"Guide\"]')[0]

            backend.guideButtonChecked = btn.getAttribute(\"aria-pressed\")
        }, 100);
    "

    property string script_clickGuide: "
        var backend;
        new QWebChannel(qt.webChannelTransport, function (channel) {
            backend = channel.objects.backend;
        });
        setTimeout(function() {
            var btn = document.querySelectorAll(
                'button[id=\"button\"][class=\"style-scope yt-icon-button\"][aria-label=\"Guide\"]')[0]
            btn.click()
            backend.guideButtonChecked = btn.getAttribute(\"aria-pressed\")
        }, 100);
"

    property string script_videoTimeShorts: "
        function __yaycRunShorts(backend) {
            try {
                let activeShort = document.querySelector('ytd-reel-video-renderer');
                let ytplayer = activeShort.querySelector('ytd-player[id=\"player\"]').getPlayer();
                let videoData = ytplayer.getVideoData();
                backend.videoID = videoData.video_id;
                backend.shorts = true;
                backend.vendor = 'YTB';

                // Use ytInitialPlayerResponse for static metadata when video ID matches
                let ipr = (typeof ytInitialPlayerResponse !== 'undefined') ? ytInitialPlayerResponse : null;
                let iprMatch = ipr && ipr.videoDetails && ipr.videoDetails.videoId === videoData.video_id;

                if (iprMatch) {
                    backend.videoTitle = ipr.videoDetails.title;
                    backend.channelName = ipr.videoDetails.author;
                    let mf = ipr.microformat && ipr.microformat.playerMicroformatRenderer;
                    backend.channelURL = mf ? mf.ownerProfileUrl : '';
                } else {
                    // Fallback to DOM when ytInitialPlayerResponse is stale (e.g. after swiping)
                    backend.videoTitle = videoData.title || document.title;
                    backend.channelURL = activeShort.getElementsByClassName('yt-core-attributed-string__link yt-core-attributed-string__link--call-to-action-color yt-core-attributed-string--link-inherit-color')[0].href.replace('/shorts', '');
                    backend.channelName = activeShort.getElementsByClassName('yt-core-attributed-string__link yt-core-attributed-string__link--call-to-action-color yt-core-attributed-string--link-inherit-color')[0].textContent;
                }

                // Avatar not available in ytInitialPlayerResponse, keep DOM
                let avatarEl = activeShort.querySelector('img.ytCoreImageHost.ytSpecAvatarShapeImage')
                              || activeShort.querySelector('.yt-spec-avatar-shape__image.ytCoreImageHost');
                backend.channelAvatar = avatarEl ? avatarEl.src : '';

                // Live playback state from player API
                backend.videoDuration = ytplayer.getDuration();
                backend.videoPosition = ytplayer.getCurrentTime();
                backend.playbackRate = ytplayer.getPlaybackRate();
                backend.playerState = ytplayer.getPlayerState();
                backend.volume = ytplayer.getVolume();
                backend.muted = ytplayer.isMuted();
                backend.videoQuality = ytplayer.getPlaybackQuality();
                backend.availableQualityLevels = ytplayer.getAvailableQualityLevels();
                backend.shortsSignal = videoData.video_id + ':' + ytplayer.getCurrentTime();
            } catch(e) {
                backend.shortsSignal = 'ERR:' + e.message;
            }
        }
        if (window.__yaycBackend) {
            setTimeout(function() { __yaycRunShorts(window.__yaycBackend); }, 100);
        } else {
            new QWebChannel(qt.webChannelTransport, function(channel) {
                window.__yaycBackend = channel.objects.backend;
                setTimeout(function() { __yaycRunShorts(window.__yaycBackend); }, 100);
            });
        }
    "

    // Rate/volume setters used to live here, one player at a time. They were
    // replaced by script_applyPlayerSettings, which addresses every player kind
    // (watch/Shorts/preview) from YAYC's global values.

    function getMutedSetterScript(muted, isShorts) {
        var res = "
        setTimeout(function() {
" + getPlayer(isShorts)

        if (muted) {
            res += "                 ytplayer.mute();
"
        } else {
            res += "                 ytplayer.unMute();
"
        }

        res +=
"       }, 100);
"
        return res;
    }

    readonly property var videoSpeeds: [
        "0.25",
        "0.50",
        "0.75",
        "1.00",
        "1.25",
        "1.50",
        "1.75",
        "2.00"
    ]

    function getPlayVideoScript(isShorts) {
        var res = "
        setTimeout(function() {
" + getPlayer(isShorts) +
"                 ytplayer.playVideo();
    }, 100);
"
        return res;
    }

    function getPlayNextVideoScript(isShorts) {
        var res = "
        setTimeout(function() {
" + getPlayer(isShorts) +
"                 ytplayer.playNextVideo();
    }, 100);
"
        return res;
    }

    function getPauseVideoScript(isShorts) {
        var res = "
        setTimeout(function() {
" + getPlayer(isShorts) +
"                 ytplayer.pauseVideo();
    }, 100);
"
        return res;
    }

    function getSeekByScript(deltaSec, isShorts) {
        var res = "
        setTimeout(function() {
" + getPlayer(isShorts) +
"            var t = ytplayer.getCurrentTime() + " + deltaSec + ";
            ytplayer.seekTo(t, true);
            var mp = document.getElementById('movie_player');
            if (mp && mp.classList.contains('ytp-autohide')) {
                mp.classList.remove('ytp-autohide');
                setTimeout(function() { mp.classList.add('ytp-autohide'); }, 1500);
            }
        }, 100);
"
        return res;
    }

    function getQualitySetterScript(quality, isShorts) {
        var res = "
        setTimeout(function() {
" + getPlayer(isShorts) +
"                 ytplayer.setPlaybackQualityRange('" + quality + "', '" + quality + "');
    }, 100);
"
        return res;
    }

    // The first yt-navigate-finish: YouTube's app takes yt-navigate from now on. The other
    // scripts run Deferred and can miss it.
    property string script_ytReady: "
        window.addEventListener('yt-navigate-finish', function() {
            window.__yayc_ytReady = true;
        }, true);
    "

    // Same document as a click inside the page: the page's PO token minter stays. Result
    // 'full' means nothing was dispatched: the caller loads the URL itself.
    function getSpaOpenScript(url, seq) {
        return "
        (function() {
            var seq = " + seq + ";
            var url = " + JSON.stringify(url) + ";
            window.__yayc_spaOpenSeq = seq;
            function done(mode, status) {
                window.__yayc_spaOpenResult = { seq: seq, mode: mode, status: status };
            }
            function sleep(ms) {
                return new Promise(function(resolve) { setTimeout(resolve, ms); });
            }
            function waitEvent(names, ms) {
                return new Promise(function(resolve) {
                    var timer = setTimeout(function() { finish(false); }, ms);
                    function hit() { finish(true); }
                    function finish(v) {
                        clearTimeout(timer);
                        names.forEach(function(n) { window.removeEventListener(n, hit, true); });
                        resolve(v);
                    }
                    names.forEach(function(n) { window.addEventListener(n, hit, true); });
                });
            }
            async function resolveUrl(u) {
                var res = await fetch('/youtubei/v1/navigation/resolve_url?prettyPrint=false&key='
                                      + ytcfg.get('INNERTUBE_API_KEY'), {
                    method: 'POST',
                    headers: { 'Content-Type': 'application/json' },
                    body: JSON.stringify({ context: ytcfg.get('INNERTUBE_CONTEXT'), url: u }),
                    signal: AbortSignal.timeout(10000)
                });
                if (!res.ok)
                    throw new Error('resolve_url HTTP ' + res.status);
                return (await res.json()).endpoint || null;
            }
            function isYoutubeHost(u) {
                var h = new URL(u).hostname;
                return h === 'youtube.com' || h === 'www.youtube.com' || h === 'm.youtube.com';
            }
            async function run() {
                for (var i = 0; i < 100 && !(window.__yayc_ytReady && window.ytcfg
                                              && document.querySelector('ytd-app')); i++)
                    await sleep(100);
                var app = document.querySelector('ytd-app');
                if (!window.__yayc_ytReady || !window.ytcfg || !app)
                    return done('full', 'page not ready');
                var ep = await resolveUrl(url);
                // youtu.be links resolve to a youtube.com URL first
                if (ep && ep.urlEndpoint && isYoutubeHost(ep.urlEndpoint.url))
                    ep = await resolveUrl(ep.urlEndpoint.url);
                var meta = ep && ep.commandMetadata && ep.commandMetadata.webCommandMetadata;
                var type = (meta && meta.webPageType) || 'none';
                if (type === 'none' || type === 'WEB_PAGE_TYPE_UNKNOWN')
                    return done('full', 'page type ' + type);
                if (window.__yayc_spaOpenSeq !== seq)
                    return;
                var started = waitEvent(['yt-navigate-start', 'yt-navigate-finish',
                                         'yt-page-data-updated'], 8000);
                var finished = waitEvent(['yt-navigate-finish'], 18000);
                app.dispatchEvent(new CustomEvent('yt-navigate',
                    { bubbles: true, composed: true, detail: { endpoint: ep } }));
                if (!(await started))
                    return done('full', 'yt-navigate ignored');
                done('spa', (await finished) ? 'ok' : 'no yt-navigate-finish');
            }
            run().catch(function(e) { done('full', String((e && e.message) || e)); });
        })();
        "
    }

    // Error screen of the main or Shorts player: { videoId, errorCode }, else null.
    // The code tells a failed attestation from a private or removed video.
    property string script_playbackError: "
        (function() {
            var els = document.querySelectorAll('.ytp-error');
            for (var i = 0; i < els.length; i++) {
                var el = els[i];
                if (!el.getClientRects().length || !(el.innerText || '').trim()
                        || el.closest('ytd-video-preview'))
                    continue;
                var res = { videoId: '', errorCode: '' };
                try {
                    var p = el.closest('ytd-player').getPlayer();
                    res.videoId = p.getVideoData().video_id || '';
                    var de = JSON.parse(p.getDebugText(true)).debug_error;
                    if (typeof de === 'string')
                        de = JSON.parse(de);
                    res.errorCode = (de && de.errorCode) || '';
                } catch (e) {}
                return res;
            }
            return null;
        })();
    "

    // YouTube's own login flag. null off YouTube, so the caller keeps its last value.
    property string script_youtubeLoggedIn: "
        (function() {
            var h = location.hostname;
            if (h !== 'youtube.com' && !h.endsWith('.youtube.com'))
                return null;
            var v = (window.ytcfg && window.ytcfg.get) ? window.ytcfg.get('LOGGED_IN') : null;
            return (typeof v === 'boolean') ? v : null;
        })();
    "

    // InnerTube calls as YouTube's own web client makes them, for the scripts below.
    // Same-origin fetch: youtube.com pages only. runJavaScript does not await, so
    // each script leaves its result in a window variable.
    property string js_innertube: "
            function cookie(name) {
                var parts = document.cookie.split('; ');
                for (var i = 0; i < parts.length; i++)
                    if (parts[i].indexOf(name + '=') === 0)
                        return parts[i].substring(name.length + 1);
                return '';
            }
            async function sidHash(scheme, sid, ts) {
                var data = new TextEncoder().encode(ts + ' ' + sid + ' ' + location.origin);
                var buf = await crypto.subtle.digest('SHA-1', data);
                var hex = Array.from(new Uint8Array(buf),
                                     function(b) { return b.toString(16).padStart(2, '0'); }).join('');
                return scheme + ' ' + ts + '_' + hex;
            }
            async function authHeaders(cfg) {
                var sapisid = cookie('SAPISID') || cookie('__Secure-3PAPISID');
                if (!sapisid)
                    throw new Error('no login');
                var ts = Math.floor(Date.now() / 1000);
                var auth = [await sidHash('SAPISIDHASH', sapisid, ts)];
                var p1 = cookie('__Secure-1PAPISID');
                var p3 = cookie('__Secure-3PAPISID');
                if (p1) auth.push(await sidHash('SAPISID1PHASH', p1, ts));
                if (p3) auth.push(await sidHash('SAPISID3PHASH', p3, ts));
                var headers = {
                    'Authorization': auth.join(' '),
                    'X-Origin': location.origin,
                    'X-Goog-AuthUser': String(cfg.get('SESSION_INDEX') || 0)
                };
                var visitor = cfg.get('VISITOR_DATA');
                if (visitor) headers['X-Goog-Visitor-Id'] = visitor;
                // Brand accounts
                var pageId = cfg.get('DELEGATED_SESSION_ID');
                if (pageId) headers['X-Goog-PageId'] = pageId;
                return headers;
            }
            // anonymous: no cookies, no visitor id - what a logged-out viewer gets
            async function innertubePost(path, body, anonymous) {
                var cfg = window.ytcfg;
                if (!cfg || !cfg.get)
                    throw new Error('no ytcfg');
                var headers = anonymous ? {} : await authHeaders(cfg);
                headers['Content-Type'] = 'application/json';
                headers['X-Youtube-Client-Name'] = String(cfg.get('INNERTUBE_CONTEXT_CLIENT_NAME') || 1);
                headers['X-Youtube-Client-Version'] = String(cfg.get('INNERTUBE_CLIENT_VERSION') || '');
                var context = JSON.parse(JSON.stringify(cfg.get('INNERTUBE_CONTEXT') || {}));
                if (anonymous && context.client)
                    delete context.client.visitorData;
                body.context = context;
                return fetch('/youtubei/v1/' + path + '?prettyPrint=false', {
                    method: 'POST',
                    credentials: anonymous ? 'omit' : 'include',
                    headers: headers,
                    body: JSON.stringify(body)
                });
            }
            // Search by key, not by path: YouTube changes its JSON layout often
            function deepFind(node, pred) {
                if (!node || typeof node !== 'object')
                    return null;
                if (pred(node))
                    return node;
                for (var k in node) {
                    var hit = deepFind(node[k], pred);
                    if (hit)
                        return hit;
                }
                return null;
            }
            function errorText(e) {
                return String((e && e.message) || e);
            }
    "

    // The like button's web API. Each action sets a state; none toggles.
    function getYoutubeRateVideoScript(videoId, action, seq) {
        return "
        (function() {
            var seq = " + seq + ";
            var videoId = '" + videoId + "';
            var action = '" + action + "';
            function done(ok, status) {
                window.__yayc_youtubeRateResult = { seq: seq, ok: ok, status: status };
            }
" + js_innertube + "
            async function run() {
                var res = await innertubePost('like/' + action, { target: { videoId: videoId } });
                done(res.ok, res.status);
            }
            run().catch(function(e) { done(false, errorText(e)); });
        })();
        "
    }

    // Posts a top-level comment the way the comment box does: the watch data gives the
    // comments section, its first page gives the box's createCommentParams.
    // Result: created, or why not (status). Not created means nothing was posted.
    function getYoutubeCommentScript(videoId, text, seq) {
        return "
        (function() {
            var seq = " + seq + ";
            var videoId = '" + videoId + "';
            var text = " + JSON.stringify(text) + ";
            function done(r) {
                r.seq = seq;
                window.__yayc_youtubeCommentResult = r;
            }
" + js_innertube + "
            async function postJson(path, body) {
                var res = await innertubePost(path, body);
                if (!res.ok) {
                    var msg = '';
                    try { msg = ((await res.json()).error || {}).message || ''; } catch (e) {}
                    throw new Error('HTTP ' + res.status + (msg ? ': ' + msg.substring(0, 120) : ''));
                }
                return res.json();
            }
            function token(node) {
                var hit = deepFind(node, function(n) {
                    return n.continuationCommand && n.continuationCommand.token;
                });
                return hit ? hit.continuationCommand.token : '';
            }
            async function run() {
                var watch = await postJson('next', { videoId: videoId });
                var section = deepFind(watch, function(n) {
                    return n.sectionIdentifier === 'comment-item-section';
                }) || deepFind(watch, function(n) {
                    return n.panelIdentifier === 'engagement-panel-comments-section';
                });
                if (!section) {
                    done({ created: false, status: 'no comments section' });
                    return;
                }
                // Comments off: the section holds a message, no continuation
                var first = token(section);
                if (!first) {
                    done({ created: false, status: 'comments off' });
                    return;
                }
                var page = await postJson('next', { continuation: first });
                var box = deepFind(page, function(n) {
                    return n.createCommentEndpoint && n.createCommentEndpoint.createCommentParams;
                });
                if (!box) {
                    done({ created: false, status: 'no comment box' });
                    return;
                }
                // Sort menu: Top, then Newest first. The check reads the newest
                var sort = deepFind(page, function(n) {
                    return n.sortFilterSubMenuRenderer;
                });
                var items = sort ? (sort.sortFilterSubMenuRenderer.subMenuItems || []) : [];
                var newestToken = items.length > 1 ? token(items[1]) : '';
                var reply = await postJson('comment/create_comment', {
                    createCommentParams: box.createCommentEndpoint.createCommentParams,
                    commentText: text
                });
                var status = reply.actionResult && reply.actionResult.status;
                if (status && status !== 'STATUS_SUCCEEDED') {
                    done({ created: false, status: status });
                    return;
                }
                var id = deepFind(reply, function(n) {
                    return typeof n.commentId === 'string';
                });
                done({ created: true, status: status || '',
                       commentId: id ? id.commentId : '', newestToken: newestToken });
            }
            run().catch(function(e) { done({ created: false, status: errorText(e) }); });
        })();
        "
    }

    // A posted comment can still be hidden from others (e.g. a failed bot check).
    // Reads the newest comments as a logged-out viewer: found, or not.
    // The author's own session would always show it.
    function getYoutubeCommentCheckScript(newestToken, commentId, text, seq) {
        return "
        (function() {
            var seq = " + seq + ";
            var newestToken = " + JSON.stringify(newestToken) + ";
            var commentId = " + JSON.stringify(commentId) + ";
            var text = " + JSON.stringify(text) + ";
            window.__yayc_commentChecks = window.__yayc_commentChecks || {};
            function done(r) {
                r.seq = seq;
                window.__yayc_commentChecks[seq] = r;
            }
" + js_innertube + "
            // Old layout: runs of text; new layout: content
            function hasText(n) {
                if (n.content === text)
                    return true;
                return Array.isArray(n.runs) && n.runs.map(function(r) {
                    return r.text;
                }).join('') === text;
            }
            async function run() {
                var h = location.hostname;
                if (h !== 'youtube.com' && !h.endsWith('.youtube.com')) {
                    done({ error: 'not youtube' });
                    return;
                }
                var res = await innertubePost('next', { continuation: newestToken }, true);
                if (!res.ok) {
                    done({ error: 'HTTP ' + res.status });
                    return;
                }
                var page = await res.json();
                var hit = commentId
                        ? deepFind(page, function(n) { return n.commentId === commentId; })
                        : deepFind(page, hasText);
                done({ found: !!hit });
            }
            run().catch(function(e) { done({ error: errorText(e) }); });
        })();
        "
    }

    // --- Home review (HomeReview.h) ------------------------------------------------
    // Page world: an item's data is a signal of its element (componentProps.data()),
    // set by YouTube's own scripts, so only that world sees it. Reads only.
    // Rich grid items from fromIndex: the video ones, as HomeReview::addItem wants them.
    // Menu entries by icon name: their text is in the UI language.
    function getHomeReviewItemsScript(fromIndex) {
        return "
        (function() {
            var rich = document.querySelectorAll('ytd-rich-grid-renderer #contents > ytd-rich-item-renderer');
            var out = { rich: rich.length, items: [] };
            function get(o, path) {
                for (var i = 0; i < path.length && o; i++)
                    o = o[path[i]];
                return o;
            }
            function channelOf(part) {
                var runs = get(part, ['text', 'commandRuns']) || [];
                for (var i = 0; i < runs.length; i++) {
                    var b = get(runs[i], ['onTap', 'innertubeCommand', 'browseEndpoint', 'browseId']);
                    if (b)
                        return b;
                }
                return '';
            }
            function token(items, iconName) {
                for (var i = 0; i < items.length; i++) {
                    var v = items[i][Object.keys(items[i])[0]];
                    if (get(v, ['leadingImage', 'sources', 0, 'clientResource', 'imageName']) === iconName)
                        return get(v, ['rendererContext', 'commandContext', 'onTap', 'innertubeCommand',
                                       'feedbackEndpoint', 'feedbackToken']) || '';
                }
                return '';
            }
            for (var i = " + Number(fromIndex) + "; i < rich.length; i++) {
                var props = rich[i].componentProps;
                var data = props && typeof props.data === 'function' ? props.data() : null;
                var l = get(data, ['content', 'lockupViewModel']);
                if (!l || l.contentType !== 'LOCKUP_CONTENT_TYPE_VIDEO')
                    continue;
                var m = get(l, ['metadata', 'lockupMetadataViewModel']) || {};
                var parts = [];
                (get(m, ['metadata', 'contentMetadataViewModel', 'metadataRows']) || []).forEach(function(r) {
                    (r.metadataParts || []).forEach(function(p) { parts.push(p); });
                });
                var channelPart = parts.filter(function(p) { return channelOf(p) !== ''; })[0];
                var others = parts.filter(function(p) { return p !== channelPart; });
                var badges = [];
                (get(l, ['contentImage', 'thumbnailViewModel', 'overlays']) || []).forEach(function(o) {
                    (get(o, ['thumbnailBottomOverlayViewModel', 'badges']) || []).forEach(function(b) { badges.push(b); });
                });
                var duration = badges.map(function(b) { return get(b, ['thumbnailBadgeViewModel', 'text']); })
                                     .filter(Boolean)[0] || '';
                var menu = get(m, ['menuButton', 'buttonViewModel', 'onTap', 'innertubeCommand', 'showSheetCommand',
                                   'panelLoadingStrategy', 'inlineContent', 'sheetViewModel', 'content',
                                   'listViewModel', 'listItems']) || [];
                out.items.push({
                    index: i,
                    id: l.contentId || '',
                    title: get(m, ['title', 'content']) || '',
                    channel: channelPart ? get(channelPart, ['text', 'content']) : get(parts[0], ['text', 'content']) || '',
                    channelId: get(m, ['image', 'decoratedAvatarViewModel', 'rendererContext', 'commandContext', 'onTap',
                                       'innertubeCommand', 'browseEndpoint', 'browseId'])
                               || (channelPart ? channelOf(channelPart) : ''),
                    duration: duration,
                    // Views, then age; a live stream has only its viewers
                    age: others.length >= 2 ? get(others[others.length - 1], ['text', 'content']) || '' : '',
                    thumbnailUrl: get(l, ['contentImage', 'thumbnailViewModel', 'image', 'sources', 0, 'url']) || '',
                    hideToken: token(menu, 'HIDE'),
                    removeToken: token(menu, 'REMOVE')
                });
            }
            return JSON.stringify(out);
        })();
        "
    }

    // Isolated world: scroll and geometry only, unseen by YouTube's scripts
    function getHomeReviewScrollScript(index) {
        return "
        (function() {
            var e = document.querySelectorAll('ytd-rich-grid-renderer #contents > ytd-rich-item-renderer')[" + Number(index) + "];
            if (!e)
                return false;
            e.scrollIntoView({ block: 'center' });
            return true;
        })();
        "
    }

    // A thumbnail counts once its image has loaded and it is wholly in view
    function getHomeReviewRectsScript(indices) {
        return "
        (function() {
            var rich = document.querySelectorAll('ytd-rich-grid-renderer #contents > ytd-rich-item-renderer');
            var out = [];
            " + JSON.stringify(indices.map(Number)) + ".forEach(function(i) {
                var img = rich[i] && rich[i].querySelector('yt-thumbnail-view-model img');
                if (!img)
                    return;
                var r = img.getBoundingClientRect();
                out.push({ index: i, x: r.left, y: r.top, w: r.width, h: r.height,
                           loaded: img.complete && img.naturalWidth > 0,
                           inView: r.width > 0 && r.top >= 0 && r.left >= 0
                                   && r.bottom <= window.innerHeight && r.right <= window.innerWidth });
            });
            return JSON.stringify(out);
        })();
        "
    }

    // Bring the continuation into view: YouTube then adds items
    property string script_homeReviewMore: "
        (function() {
            var rich = document.querySelectorAll('ytd-rich-grid-renderer #contents > ytd-rich-item-renderer').length;
            var cont = document.querySelector('ytd-rich-grid-renderer #contents > ytd-continuation-item-renderer');
            if (cont)
                cont.scrollIntoView({ block: 'end' });
            return JSON.stringify({ rich: rich, cont: !!cont });
        })();
    "
    property string script_homeReviewCount: "
        document.querySelectorAll('ytd-rich-grid-renderer #contents > ytd-rich-item-renderer').length;
    "

    // Page world: the request YouTube's own menu sends. Result: isProcessed, or why not
    // ("page: …" when the page cannot send it at all)
    function getHomeReviewFeedbackScript(token, seq) {
        return "
        (function() {
            var seq = " + Number(seq) + ";
            var token = " + JSON.stringify(token) + ";
            function done(ok, detail) {
                window.__yayc_homeReviewFeedbackResult = { seq: seq, ok: ok, detail: detail };
            }
            if (!window.ytcfg || !window.ytcfg.get) {
                done(false, 'page: not a YouTube page');
                return;
            }
" + js_innertube + "
            async function run() {
                var res = await innertubePost('feedback', { feedbackTokens: [token],
                                                            isFeedbackTokenUnencrypted: false,
                                                            shouldMerge: false });
                if (!res.ok) {
                    done(false, 'HTTP ' + res.status);
                    return;
                }
                var json = await res.json();
                var r = json && json.feedbackResponses && json.feedbackResponses[0];
                done(!!r && r.isProcessed === true, r ? 'isProcessed ' + r.isProcessed : 'no feedbackResponses');
            }
            run().catch(function(e) { done(false, 'page: ' + errorText(e)); });
        })();
        "
    }

    function formatQualityLabel(quality, pad) {
        var labels = {
            "highres": "4320p",
            "hd2880": "2880p",
            "hd2160": "2160p",
            "hd1440": "1440p",
            "hd1080": "1080p",
            "hd720": "720p",
            "large": "480p",
            "medium": "360p",
            "small": "240p",
            "tiny": "144p",
            "auto": "Auto"
        }
        var label = labels[quality] || quality
        if (pad) {
            // Pad to 5 chars (length of "1080p") using non-breaking spaces
            while (label.length < 5) {
                label = "\u00A0" + label + "\u00A0"
            }
        }
        return label
    }
}
