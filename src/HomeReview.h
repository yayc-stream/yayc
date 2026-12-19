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

#ifndef HOMEREVIEW_H
#define HOMEREVIEW_H

#include <QHash>
#include <QImage>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QRectF>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariant>

#include <memory>

class QLocalServer;
class QLocalSocket;
class QTemporaryDir;
class ThumbnailImageProvider;

// Home review: an external "list" command picks home suggestions, the user
// confirms, YAYC sends YouTube's own feedback for them. The page work (scroll,
// read, grab, send) is WebView.qml's; this is the state around it.
namespace HomeReviewData {

struct Item {
    QString id;
    QString title;
    QString channel;
    QString channelId;
    QString duration;
    QString age; // as YouTube shows it: "3 days ago", in its UI language
    QString url;
    QString thumbnailUrl;
    QString hideToken;   // "Not interested"
    QString removeToken; // "Don't recommend channel"
};

struct Pick {
    QString id;
    QString reason;
};

// One line of the discarded-videos file
struct Discarded {
    QString videoId;
    QString channelId;
    int seen = 1;            // 1 at removal, +1 each later run that shows it again
    bool noChannel = false;  // "Don't recommend channel" sent too
};

// Empty if the item has what the review needs
QString checkItem(const QVariantMap &map, Item *item);
// What the command gets: no feedback tokens
QByteArray manifest(const QList<Item> &items);
// One reply line. Empty if accepted: picks filled, IDs only from `ids`
QString parseReply(const QByteArray &line, const QString &token, const QSet<QString> &ids,
                   QList<Pick> *picks);
QList<Discarded> readDiscarded(const QByteArray &jsonl);
QByteArray writeDiscarded(const QList<Discarded> &list);

} // namespace HomeReviewData

// The command's way back: one valid message per run, then it stops listening.
// A token, so no other local program can answer for the command
class ReplyServer : public QObject
{
    Q_OBJECT
public:
    ReplyServer(const QString &token, const QSet<QString> &ids, QObject *parent = nullptr);
    ~ReplyServer() override;
    bool listen(const QString &name);
    // For the command: a path on Unix, a pipe name on Windows
    QString fullServerName() const;
    bool accepted() const { return m_accepted; }

signals:
    void picksReceived(const QList<HomeReviewData::Pick> &picks);

private:
    void readLines(QLocalSocket *socket);

    QLocalServer *m_server;
    const QString m_token;
    const QSet<QString> m_ids;
    bool m_accepted{false};
};

class HomeReview : public QObject
{
    Q_OBJECT
    Q_PROPERTY(State state READ state NOTIFY stateChanged)
    // Why the review cannot work with this YouTube page; empty when it can
    Q_PROPERTY(QString unsupported READ unsupported NOTIFY stateChanged)
    Q_PROPERTY(QString prompt READ prompt NOTIFY stateChanged)
    Q_PROPERTY(int collected READ collected NOTIFY collectedChanged)
    Q_PROPERTY(int target READ target NOTIFY collectedChanged)
    Q_PROPERTY(int done READ done NOTIFY progressChanged)
    Q_PROPERTY(int total READ total NOTIFY progressChanged)
    // For the review dialog: id, title, channel, reason, image
    Q_PROPERTY(QVariantList picks READ picks NOTIFY picksChanged)

public:
    enum State { Idle, Collecting, Classifying, Reviewing, Removing };
    Q_ENUM(State)

    static constexpr int commandTimeoutMs = 10 * 60 * 1000;
    static constexpr int thumbnailWidth = 320;

    HomeReview(ThumbnailImageProvider *images, QObject *parent = nullptr);
    ~HomeReview() override;

    State state() const { return m_state; }
    QString unsupported() const { return m_unsupported; }
    QString prompt() const { return m_prompt; }
    int collected() const { return int(m_items.size()); }
    int target() const { return m_target; }
    int done() const { return m_done; }
    int total() const { return m_total; }
    QVariantList picks() const;

    // The steps, called by QML in this order
    Q_INVOKABLE bool start(const QString &command, bool takesPrompt, const QString &prompt,
                           int target, const QString &profileDir);
    // False: not taken (a duplicate, or not in the expected format)
    Q_INVOKABLE bool addItem(const QVariantMap &item);
    Q_INVOKABLE bool wantsMore() const { return m_state == Collecting && collected() < m_target; }
    // frame: a grab of the view, itemWidth wide in item pixels (more on HiDPI);
    // cssRect: page CSS pixels; zoom: the view's zoom factor
    Q_INVOKABLE void addThumbnail(const QString &id, const QImage &frame, const QRectF &cssRect,
                                  qreal zoom, qreal itemWidth);
    Q_INVOKABLE bool hasThumbnail(const QString &id) const { return m_thumbnails.contains(id); }
    Q_INVOKABLE void collectDone();
    // [{id, notInterested, noChannel}] from the review dialog
    Q_INVOKABLE void run(const QVariantList &choices);
    // detail "page: …": the page could not send it (not YouTube any more): a failed run,
    // not a changed YouTube
    Q_INVOKABLE void feedbackDone(bool ok, const QString &detail);
    Q_INVOKABLE void cancel();

signals:
    void stateChanged();
    void collectedChanged();
    void progressChanged();
    void picksChanged();
    void reviewReady();
    // QML sends it from the page, then calls feedbackDone()
    void feedbackRequested(const QString &token);
    // The end of a run, for a toast. outcome: done (detail: how many sent), cancelled,
    // empty, noPicks, failed, unsupported (detail: English, technical)
    void finished(const QString &outcome, const QString &detail);

private:
    void setState(State state);
    void finish(const QString &outcome, const QString &detail);
    void startCommand();
    void onPicks(const QList<HomeReviewData::Pick> &picks);
    void onCommandFinished();
    void sendNext();
    QString logTail() const;
    void saveDiscarded();

    struct Job {
        QString videoId;
        QString token;
        bool noChannel;
    };

    ThumbnailImageProvider *m_images;
    State m_state{Idle};
    QString m_unsupported;
    QString m_command;
    bool m_takesPrompt{false};
    QString m_prompt;
    int m_target{0};
    QString m_discardedPath;
    QList<HomeReviewData::Discarded> m_discarded;
    bool m_discardedChanged{false};
    QList<HomeReviewData::Item> m_items;
    QHash<QString, qsizetype> m_index; // video ID -> m_items
    int m_rejected{0};
    QSet<QString> m_thumbnails;
    QList<HomeReviewData::Pick> m_picks;
    std::unique_ptr<QTemporaryDir> m_dir;
    QPointer<QProcess> m_process;
    QPointer<ReplyServer> m_reply;
    QTimer m_timeout;
    QTimer m_pause;
    QList<Job> m_queue;
    Job m_current;
    int m_done{0};
    int m_total{0};
};

#endif // HOMEREVIEW_H
