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

#include "LoginHealth.h"

#include <QWebEngineCookieStore>

namespace {

bool isYoutubeCookie(const QNetworkCookie &c)
{
    const QString d = c.domain();
    return d == QLatin1String(".youtube.com") || d == QLatin1String("youtube.com");
}

QString cookieKey(const QNetworkCookie &c)
{
    return c.domain() + u'\t' + c.path() + u'\t' + QString::fromLatin1(c.name());
}

} // namespace

LoginHealth::LoginHealth(QObject *parent)
    : QObject(parent)
{
    // Chromium replaces a cookie as remove + add, and rotates some often
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(1000);
    connect(&m_debounce, &QTimer::timeout, this, &LoginHealth::update);
}

void LoginHealth::watch(QWebEngineCookieStore *store)
{
    if (m_store)
        m_store->disconnect(this);
    m_store = store;
    m_cookies.clear();
    m_debounce.stop();
    update();
    if (!store)
        return;
    connect(store, &QWebEngineCookieStore::cookieAdded, this, &LoginHealth::onCookieAdded);
    connect(store, &QWebEngineCookieStore::cookieRemoved, this, &LoginHealth::onCookieRemoved);
    store->loadAllCookies();
}

void LoginHealth::onCookieAdded(const QNetworkCookie &cookie)
{
    if (!isYoutubeCookie(cookie))
        return;
    QNetworkCookie c(cookie.name());
    c.setDomain(cookie.domain());
    c.setPath(cookie.path());
    c.setExpirationDate(cookie.expirationDate());
    m_cookies.insert(cookieKey(c), c);
    m_debounce.start();
}

void LoginHealth::onCookieRemoved(const QNetworkCookie &cookie)
{
    if (m_cookies.remove(cookieKey(cookie)))
        m_debounce.start();
}

void LoginHealth::update()
{
    // Before the first cookie batch, "no cookies" would read as LoggedOut
    const State s = (m_store && !m_cookies.isEmpty())
            ? evaluate(m_cookies.values(), QDateTime::currentDateTimeUtc())
            : Unknown;
    if (s == m_state)
        return;
    m_state = s;
    emit stateChanged();
}

LoginHealth::State LoginHealth::evaluate(const QList<QNetworkCookie> &cookies,
                                         const QDateTime &now)
{
    auto find = [&](const char *name) -> const QNetworkCookie * {
        for (const QNetworkCookie &c : cookies)
            if (isYoutubeCookie(c) && c.name() == name
                    && (c.isSessionCookie() || c.expirationDate() > now))
                return &c;
        return nullptr;
    };

    if (!find("LOGIN_INFO") && !find("__Secure-3PSID"))
        return LoggedOut;

    const QNetworkCookie *sapisid = find("SAPISID");
    const QNetworkCookie *psid = find("__Secure-1PSID");
    if (!sapisid || !psid)
        return Degraded;

    const QDateTime limit = now.addDays(30);
    for (const QNetworkCookie *c : {sapisid, psid})
        if (!c->isSessionCookie() && c->expirationDate() <= limit)
            return Expiring;
    return Ok;
}
