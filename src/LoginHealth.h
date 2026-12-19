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

#ifndef LOGINHEALTH_H
#define LOGINHEALTH_H

#include <QDateTime>
#include <QObject>
#include <QHash>
#include <QList>
#include <QNetworkCookie>
#include <QPointer>
#include <QTimer>

class QWebEngineCookieStore;

// YouTube can drop its 1P session cookies yet still look logged in: hover
// previews then fail (ump.spsrejectfailure), and only a new sign-in fixes it.
// Cookie values are never kept.
class LoginHealth : public QObject
{
    Q_OBJECT
    Q_PROPERTY(State state READ state NOTIFY stateChanged)

public:
    enum State { Unknown, LoggedOut, Degraded, Expiring, Ok };
    Q_ENUM(State)

    explicit LoginHealth(QObject *parent = nullptr);

    State state() const { return m_state; }

    // Persistent stores only; nullptr stops watching.
    void watch(QWebEngineCookieStore *store);

    // The state rules. Pure, so tests need no web engine.
    static State evaluate(const QList<QNetworkCookie> &cookies, const QDateTime &now);

signals:
    void stateChanged();

private:
    void onCookieAdded(const QNetworkCookie &cookie);
    void onCookieRemoved(const QNetworkCookie &cookie);
    void update();

    QPointer<QWebEngineCookieStore> m_store;
    QHash<QString, QNetworkCookie> m_cookies; // valueless copies
    QTimer m_debounce;
    State m_state{Unknown};
};

#endif // LOGINHEALTH_H
