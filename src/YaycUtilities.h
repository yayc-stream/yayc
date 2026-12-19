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

#ifndef YAYCUTILITIES_H
#define YAYCUTILITIES_H

#include <QObject>
#include <QUrl>
#include <QString>
#include <QStringList>
#include <QTcpSocket>
#include <QNetworkAccessManager>
#include <QDateTime>
#include <QPointF>

#include "SiteQuirks.h"
#include "LoginHealth.h"

class QQuickItem;

class YaycUtilities : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString currentLanguage READ currentLanguage WRITE setLanguage NOTIFY languageChanged)
    Q_PROPERTY(QStringList availableLanguages READ availableLanguages CONSTANT)
    Q_PROPERTY(bool keepForegroundIllusion READ keepForegroundIllusion
               WRITE setKeepForegroundIllusion NOTIFY keepForegroundIllusionChanged)
    Q_PROPERTY(bool freezeWebViewHover READ freezeWebViewHover
               WRITE setFreezeWebViewHover NOTIFY freezeWebViewHoverChanged)
    Q_PROPERTY(LoginHealth *loginHealth READ loginHealth CONSTANT)

public:
    // Exit codes
    static constexpr int EXIT_CODE_REBOOT = -123456789;
    static constexpr int EXIT_CODE_ERASE_SETTINGS = -123456788;

    // Global state (initialized in main.cpp)
    static bool isPlasma;
    static QDateTime appstartTS;
    static QString settingsFileToDelete;
    static QString profileToReset;

    explicit YaycUtilities(QObject *parent = nullptr);
    ~YaycUtilities() override;

    // Keeps hover previews playing when focus changes. Leave event is fake:
    //  - WM sends QEvent::Leave on focus loss or desktop switch. Cursor did not move
    //  - Qt Quick makes it a HoverLeave for the hovered item
    //  - QtWebEngine gives it to page as DOM mouseleave, so YouTube stops preview
    bool keepForegroundIllusion() const;
    void setKeepForegroundIllusion(bool enabled);

    // Freezes pointer and focus state of view: all hover events and FocusOut are
    // dropped, so Chromium never learns they changed. Used by preview pinning.
    bool freezeWebViewHover() const;
    void setFreezeWebViewHover(bool enabled);

    bool eventFilter(QObject *watched, QEvent *event) override;

    Q_INVOKABLE QUrl urlWithPosition(const QString &url, const int position) const;
    Q_INVOKABLE void yDebug(const QString &s);
    // Q_INVOKABLE void addRequestInterceptor(QObject *webEngineView);
    // Profile does not take ownership: the interceptor lives here.
    Q_INVOKABLE void installSiteQuirks(QObject *profile);
    // nullptr or an off-the-record profile stops watching.
    Q_INVOKABLE void watchLoginHealth(QObject *profile);
    LoginHealth *loginHealth() const { return m_loginHealth; }

    Q_INVOKABLE static bool isYoutubeVideoUrl(QUrl url);
    Q_INVOKABLE static bool isYoutubeStandardUrl(QUrl url);
    static bool isYoutubeStandardUrl(const QString &url);
    Q_INVOKABLE static bool isYoutubeChannelPage(QUrl url);
    static bool isYoutubeChannelPage(const QString &url);
    Q_INVOKABLE static bool isYoutubeHomepage(QUrl url);
    static bool isYoutubeHomepage(const QString &url);
    Q_INVOKABLE static bool isYoutubeShortsUrl(QUrl url);
    static bool isYoutubeShortsUrl(const QString &url);

    Q_INVOKABLE QString getVideoID(QUrl url) const;
    Q_INVOKABLE QString getVideoID(const QString &key, const QString &sVendor, bool isShorts) const;
    Q_INVOKABLE QString normalizeVideoUrl(QUrl url) const;
    Q_INVOKABLE void resolveAndNormalizeUrl(QUrl url);

    Q_INVOKABLE QString getChangelog();
    Q_INVOKABLE QString getDisclaimer();

    Q_INVOKABLE void checkConnectivity();
    Q_INVOKABLE void getDonateEtag();
    Q_INVOKABLE void getDonateURL();

    Q_INVOKABLE void printSettingsPath();
    Q_INVOKABLE static void copyText(const QString &text);
    Q_INVOKABLE void restartApp(int code);
    Q_INVOKABLE void restartApp();
    Q_INVOKABLE void clearSettings(const QString &settingsUrl);
    // main.cpp resets it after WebEngine is down (resetProfileDir)
    Q_INVOKABLE static void scheduleProfileReset(const QString &profilePath);
    // Deletes data/ and cache/, nothing else: the user picks this path
    static bool resetProfileDir(const QString &profilePath);

    // SIGTERM (pkill, logout) emits quitRequested(), so QML quits cleanly.
    // A second SIGTERM kills at once. Unix only. Call again after Chromium
    // starts: it may reset signal handlers.
    Q_INVOKABLE void watchQuitSignals();

    Q_INVOKABLE bool executableExists(const QString &exe) const;
    Q_INVOKABLE static bool directoryExists(const QString &path);
    Q_INVOKABLE void fetchMissingThumbnails();

    Q_INVOKABLE int compareSemver(const QString &version1, const QString &version2);
    Q_INVOKABLE static void setNetworkProxy(const QString &proxyType,
                                            const QString &proxyHost,
                                            int proxyPort);
    Q_INVOKABLE static void setColorScheme(bool darkMode);

    // Fallback for QtWebEngine builds without the trusted-mouse-injection
    // patch (see WebView.qml's hasTrustedMouseInjection). Only works on
    // Linux: Chromium's renderer lives in a native child window/view on
    // Windows and macOS that a QMouseEvent posted to the QQuickWindow never
    // reaches. No-op on other platforms.
    Q_INVOKABLE void simulateClick(QQuickItem *item, double x, double y);

    // Cursor position in \a item coordinates, or (-1, -1) if cursor is outside.
    // QML cannot use QCursor. Unpin needs this to wake hover again.
    Q_INVOKABLE QPointF cursorPosIn(QQuickItem *item) const;

    Q_INVOKABLE QString languageDisplayName(const QString &lang) const;
    QString currentLanguage() const;
    QStringList availableLanguages() const;
    void setLanguage(const QString &lang);

    static bool isShortVideo(const QString &fkey);
    static void openInBrowser(const QString &key, const QString &extWorkingDirRoot);

signals:
    void languageChanged(const QString &lang);
    void youtubeUrlRequested(const QUrl &url);
    void networkFound();
    void donateETag(const QString &);
    void donateUrl(const QString &);
    void videoUrlResolved(const QString &normalizedUrl);
    void keepForegroundIllusionChanged(bool enabled);
    void freezeWebViewHoverChanged(bool enabled);
    // Left click inside frozen view: QML drops the pin. Click still reaches the page
    // (a press carries its own coordinates, so it lands right). x is in view coordinates.
    void webViewPressedWhileFrozen(qreal x);
    void quitRequested();

public slots:
    void onSocketConnected();
    void onSocketError();
    void onDonateEtagReplyFinished();
    void onDonateReplyFinished();
    void onUrlResolveFinished();

protected:
    QTcpSocket *tcpSocket;
    QNetworkAccessManager m_nam;

private:
    QString m_currentLanguage{"en"};
    mutable QStringList m_availableLanguages;
    bool m_keepForegroundIllusion{false};
    bool m_freezeWebViewHover{false};
    SiteQuirksInterceptor m_siteQuirks;
    LoginHealth *m_loginHealth;
};

#endif // YAYCUTILITIES_H
