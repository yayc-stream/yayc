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

#include "HomeReview.h"
#include "ThumbnailImageProvider.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QProcessEnvironment>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTemporaryDir>

#include <algorithm>

using namespace HomeReviewData;

namespace {
const QString discardedFileName = QStringLiteral("home-review.jsonl");
constexpr qint64 maxReplyLine = 1 << 20;
constexpr int pauseMinMs = 1000;
constexpr int pauseMaxMs = 3000;
// The command may answer and exit at once: its line can come after the exit
constexpr int lateReplyMs = 1000;

QString text(const QVariantMap &map, const char *key)
{
    return map.value(QLatin1String(key)).toString().trimmed();
}

QString randomToken()
{
    quint32 words[4];
    QRandomGenerator::system()->fillRange(words);
    return QString::fromLatin1(QByteArray(reinterpret_cast<const char *>(words), sizeof words).toHex());
}
} // namespace

QString HomeReviewData::checkItem(const QVariantMap &map, Item *item)
{
    static const QRegularExpression videoId(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
    Item it;
    it.id = text(map, "id");
    it.title = text(map, "title");
    it.channel = text(map, "channel");
    it.channelId = text(map, "channelId");
    it.duration = text(map, "duration");
    it.age = text(map, "age");
    it.thumbnailUrl = text(map, "thumbnailUrl");
    it.hideToken = text(map, "hideToken");
    it.removeToken = text(map, "removeToken");
    if (!videoId.match(it.id).hasMatch())
        return QStringLiteral("no video ID");
    if (it.title.isEmpty())
        return QStringLiteral("no title");
    if (it.hideToken.isEmpty() || it.removeToken.isEmpty())
        return QStringLiteral("no feedback token");
    it.url = QStringLiteral("https://www.youtube.com/watch?v=") + it.id;
    if (item)
        *item = it;
    return {};
}

QByteArray HomeReviewData::manifest(const QList<Item> &items)
{
    QJsonArray list;
    for (const Item &it : items)
        list.append(QJsonObject{{QStringLiteral("id"), it.id},
                                {QStringLiteral("title"), it.title},
                                {QStringLiteral("channel"), it.channel},
                                {QStringLiteral("channelId"), it.channelId},
                                {QStringLiteral("duration"), it.duration},
                                {QStringLiteral("age"), it.age},
                                {QStringLiteral("url"), it.url},
                                {QStringLiteral("thumbnailUrl"), it.thumbnailUrl}});
    return QJsonDocument(QJsonObject{{QStringLiteral("version"), 1}, {QStringLiteral("items"), list}})
            .toJson(QJsonDocument::Indented);
}

QString HomeReviewData::parseReply(const QByteArray &line, const QString &token,
                                   const QSet<QString> &ids, QList<Pick> *picks)
{
    const QJsonDocument doc = QJsonDocument::fromJson(line);
    if (!doc.isObject())
        return QStringLiteral("not a JSON object");
    const QJsonObject reply = doc.object();
    if (reply.value(QLatin1String("version")).toInt() != 1)
        return QStringLiteral("unknown version");
    if (token.isEmpty() || reply.value(QLatin1String("token")).toString() != token)
        return QStringLiteral("wrong token");
    if (!reply.value(QLatin1String("select")).isArray())
        return QStringLiteral("no select list");
    QList<Pick> out;
    QSet<QString> seen;
    for (const QJsonValue &value : reply.value(QLatin1String("select")).toArray()) {
        const QJsonObject pick = value.toObject();
        const QString id = pick.value(QLatin1String("id")).toString();
        if (!ids.contains(id))
            return QStringLiteral("unknown video ID: ") + id.left(20);
        if (seen.contains(id))
            continue;
        seen.insert(id);
        out.append({id, pick.value(QLatin1String("reason")).toString().left(500)});
    }
    *picks = out;
    return {};
}

QList<Discarded> HomeReviewData::readDiscarded(const QByteArray &jsonl)
{
    QList<Discarded> list;
    for (const QByteArray &line : jsonl.split('\n')) {
        const QJsonObject o = QJsonDocument::fromJson(line).object();
        const QString videoId = o.value(QLatin1String("v")).toString();
        if (videoId.isEmpty())
            continue;
        list.append({videoId, o.value(QLatin1String("c")).toString(),
                     qMax(1, o.value(QLatin1String("n")).toInt(1)),
                     o.value(QLatin1String("nc")).toBool()});
    }
    return list;
}

QByteArray HomeReviewData::writeDiscarded(const QList<Discarded> &list)
{
    QByteArray out;
    for (const Discarded &d : list) {
        QJsonObject o{{QStringLiteral("v"), d.videoId},
                      {QStringLiteral("c"), d.channelId},
                      {QStringLiteral("n"), d.seen}};
        if (d.noChannel)
            o.insert(QStringLiteral("nc"), true);
        out += QJsonDocument(o).toJson(QJsonDocument::Compact) + '\n';
    }
    return out;
}

ReplyServer::ReplyServer(const QString &token, const QSet<QString> &ids, QObject *parent)
    : QObject(parent)
    , m_server(new QLocalServer(this))
    , m_token(token)
    , m_ids(ids)
{
    m_server->setSocketOptions(QLocalServer::UserAccessOption);
    connect(m_server, &QLocalServer::newConnection, this, [this]() {
        while (QLocalSocket *socket = m_server->nextPendingConnection()) {
            connect(socket, &QLocalSocket::disconnected, socket, &QObject::deleteLater);
            connect(socket, &QLocalSocket::readyRead, this, [this, socket]() { readLines(socket); });
        }
    });
}

ReplyServer::~ReplyServer() = default;

bool ReplyServer::listen(const QString &name)
{
    QLocalServer::removeServer(name);
    return m_server->listen(name);
}

QString ReplyServer::fullServerName() const
{
    return m_server->fullServerName();
}

void ReplyServer::readLines(QLocalSocket *socket)
{
    while (socket->canReadLine()) {
        const QByteArray line = socket->readLine(maxReplyLine).trimmed();
        if (m_accepted) {
            socket->write(R"({"ok":false,"error":"already answered"})" "\n");
            continue;
        }
        QList<Pick> picks;
        const QString error = parseReply(line, m_token, m_ids, &picks);
        if (!error.isEmpty()) {
            socket->write(QJsonDocument(QJsonObject{{QStringLiteral("ok"), false},
                                                    {QStringLiteral("error"), error}})
                                  .toJson(QJsonDocument::Compact) + '\n');
            continue;
        }
        m_accepted = true;
        socket->write(R"({"ok":true})" "\n");
        socket->flush();
        m_server->close(); // one answer per run
        emit picksReceived(picks);
        return;
    }
    // No line end in sight: not a reply
    if (socket->bytesAvailable() > maxReplyLine)
        socket->abort();
}

HomeReview::HomeReview(ThumbnailImageProvider *images, QObject *parent)
    : QObject(parent)
    , m_images(images)
{
    m_timeout.setSingleShot(true);
    connect(&m_timeout, &QTimer::timeout, this, [this]() {
        if (m_state == Classifying)
            finish(QStringLiteral("failed"), QStringLiteral("no answer from the command in 10 minutes"));
    });
    m_pause.setSingleShot(true);
    connect(&m_pause, &QTimer::timeout, this, &HomeReview::sendNext);
}

HomeReview::~HomeReview()
{
    if (m_process && m_process->state() != QProcess::NotRunning) {
        m_process->kill();
        m_process->waitForFinished(1000);
    }
}

QVariantList HomeReview::picks() const
{
    QVariantList list;
    for (const Pick &p : m_picks) {
        const Item &it = m_items.at(m_index.value(p.id));
        list.append(QVariantMap{{QStringLiteral("id"), p.id},
                                {QStringLiteral("title"), it.title},
                                {QStringLiteral("channel"), it.channel},
                                {QStringLiteral("reason"), p.reason},
                                {QStringLiteral("image"), m_thumbnails.contains(p.id)
                                         ? QStringLiteral("image://homereview/") + p.id : QString()}});
    }
    return list;
}

bool HomeReview::start(const QString &command, bool takesPrompt, const QString &prompt,
                       int target, const QString &profileDir)
{
    if (m_state != Idle || !m_unsupported.isEmpty() || command.isEmpty())
        return false;
    m_command = command;
    m_takesPrompt = takesPrompt;
    m_prompt = takesPrompt ? prompt : QString();
    m_target = qBound(1, target, 1000);
    m_items.clear();
    m_index.clear();
    m_rejected = 0;
    m_thumbnails.clear();
    m_images->clear();
    m_picks.clear();
    m_queue.clear();
    m_done = 0;
    m_total = 0;
    m_discardedChanged = false;
    m_discardedPath = profileDir.isEmpty() ? QString() : QDir(profileDir).filePath(discardedFileName);
    m_discarded.clear();
    if (!m_discardedPath.isEmpty()) {
        QFile file(m_discardedPath);
        if (file.open(QIODevice::ReadOnly))
            m_discarded = readDiscarded(file.readAll());
    }
    setState(Collecting);
    emit collectedChanged();
    emit progressChanged();
    emit picksChanged();
    return true;
}

bool HomeReview::addItem(const QVariantMap &map)
{
    if (!wantsMore())
        return false;
    Item item;
    if (!checkItem(map, &item).isEmpty()) {
        ++m_rejected;
        return false;
    }
    if (m_index.contains(item.id))
        return false;
    m_index.insert(item.id, m_items.size());
    m_items.append(item);
    emit collectedChanged();
    return true;
}

void HomeReview::addThumbnail(const QString &id, const QImage &frame, const QRectF &cssRect,
                              qreal zoom, qreal itemWidth)
{
    if (m_state != Collecting || !m_index.contains(id) || m_thumbnails.contains(id) || frame.isNull()
            || itemWidth <= 0)
        return;
    const qreal scale = zoom * frame.width() / itemWidth;
    const QRect rect = QRectF(cssRect.x() * scale, cssRect.y() * scale,
                              cssRect.width() * scale, cssRect.height() * scale)
                               .toAlignedRect() & frame.rect();
    // Cut by the view's edge: not the whole thumbnail
    if (rect.width() < cssRect.width() * scale * 0.9 || rect.height() < cssRect.height() * scale * 0.9)
        return;
    m_images->insertImage(id, frame.copy(rect).scaledToWidth(qMin(thumbnailWidth, rect.width()),
                                                             Qt::SmoothTransformation));
    m_thumbnails.insert(id);
}

void HomeReview::collectDone()
{
    if (m_state != Collecting)
        return;
    if (m_items.isEmpty() && m_rejected == 0)
        return finish(QStringLiteral("empty"), {});
    // Most videos without what the review needs: YouTube changed its data
    if (m_rejected > m_items.size()) {
        m_unsupported = QStringLiteral("%1 videos in the expected format, %2 not")
                                .arg(m_items.size()).arg(m_rejected);
        return finish(QStringLiteral("unsupported"), m_unsupported);
    }
    for (Discarded &d : m_discarded) {
        if (m_index.contains(d.videoId)) {
            ++d.seen;
            m_discardedChanged = true;
        }
    }
    startCommand();
}

void HomeReview::startCommand()
{
    m_dir = std::make_unique<QTemporaryDir>(QDir::temp().filePath(QStringLiteral("yayc-review-XXXXXX")));
    if (!m_dir->isValid())
        return finish(QStringLiteral("failed"), QStringLiteral("cannot create a temporary directory"));
    const QString manifestPath = m_dir->filePath(QStringLiteral("items.json"));
    QFile file(manifestPath);
    if (!file.open(QIODevice::WriteOnly) || file.write(manifest(m_items)) < 0 || !file.flush())
        return finish(QStringLiteral("failed"), QStringLiteral("cannot write ") + manifestPath);
    file.close();

    const QString token = randomToken();
    auto *reply = new ReplyServer(token, QSet<QString>(m_index.keyBegin(), m_index.keyEnd()), this);
#ifdef Q_OS_WIN
    const QString serverName = QStringLiteral("yayc-review-") + token.left(16);
#else
    const QString serverName = m_dir->filePath(QStringLiteral("reply.sock"));
#endif
    if (!reply->listen(serverName)) {
        delete reply;
        return finish(QStringLiteral("failed"), QStringLiteral("cannot open the reply socket"));
    }
    m_reply = reply;
    connect(reply, &ReplyServer::picksReceived, this, &HomeReview::onPicks);

    auto *process = new QProcess(this);
    m_process = process;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("YAYC_REPLY_SOCKET"), reply->fullServerName());
    env.insert(QStringLiteral("YAYC_REPLY_TOKEN"), token);
    process->setProcessEnvironment(env);
    process->setWorkingDirectory(m_dir->path());
    process->setProcessChannelMode(QProcess::MergedChannels);
    process->setStandardOutputFile(m_dir->filePath(QStringLiteral("log.txt")));
    connect(process, &QProcess::finished, this, &HomeReview::onCommandFinished);
    connect(process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            onCommandFinished();
    });
    QStringList args{manifestPath};
    if (m_takesPrompt)
        args << m_prompt;
    setState(Classifying);
    m_timeout.start(commandTimeoutMs);
    process->start(m_command, args);
}

void HomeReview::onPicks(const QList<Pick> &picks)
{
    if (m_state != Classifying)
        return;
    m_timeout.stop();
    m_picks = picks;
    if (m_picks.isEmpty())
        return finish(QStringLiteral("noPicks"), {});
    emit picksChanged();
    setState(Reviewing);
    emit reviewReady();
}

void HomeReview::onCommandFinished()
{
    if (m_state != Classifying)
        return;
    QTimer::singleShot(lateReplyMs, this, [this]() {
        if (m_state != Classifying)
            return;
        QString detail = QStringLiteral("the command ended without an answer");
        if (m_process && m_process->error() == QProcess::FailedToStart)
            detail = QStringLiteral("the command did not start: ") + m_command;
        const QString tail = logTail();
        finish(QStringLiteral("failed"), tail.isEmpty() ? detail : detail + QLatin1Char('\n') + tail);
    });
}

void HomeReview::run(const QVariantList &choices)
{
    if (m_state != Reviewing)
        return;
    m_queue.clear();
    for (const QVariant &value : choices) {
        const QVariantMap choice = value.toMap();
        const QString id = choice.value(QStringLiteral("id")).toString();
        if (!m_index.contains(id))
            continue;
        const Item &item = m_items.at(m_index.value(id));
        if (choice.value(QStringLiteral("notInterested")).toBool())
            m_queue.append({id, item.hideToken, false});
        if (choice.value(QStringLiteral("noChannel")).toBool())
            m_queue.append({id, item.removeToken, true});
    }
    if (m_queue.isEmpty())
        return finish(QStringLiteral("cancelled"), {});
    m_total = int(m_queue.size());
    m_done = 0;
    setState(Removing);
    emit progressChanged();
    sendNext();
}

void HomeReview::sendNext()
{
    if (m_state != Removing)
        return;
    if (m_queue.isEmpty())
        return finish(QStringLiteral("done"), QString::number(m_done));
    m_current = m_queue.takeFirst();
    emit feedbackRequested(m_current.token);
}

void HomeReview::feedbackDone(bool ok, const QString &detail)
{
    if (m_state != Removing)
        return;
    if (!ok) {
        if (detail.startsWith(QLatin1String("page: ")))
            return finish(QStringLiteral("failed"), detail.mid(6));
        m_unsupported = QStringLiteral("YouTube's answer to a feedback request: ") + detail;
        return finish(QStringLiteral("unsupported"), m_unsupported);
    }
    ++m_done;
    emit progressChanged();
    const Item &item = m_items.at(m_index.value(m_current.videoId));
    auto it = std::find_if(m_discarded.begin(), m_discarded.end(),
                           [&](const Discarded &d) { return d.videoId == item.id; });
    if (it == m_discarded.end())
        m_discarded.append({item.id, item.channelId, 1, m_current.noChannel});
    else if (m_current.noChannel)
        it->noChannel = true;
    m_discardedChanged = true;
    if (m_queue.isEmpty())
        return finish(QStringLiteral("done"), QString::number(m_done));
    m_pause.start(QRandomGenerator::global()->bounded(pauseMinMs, pauseMaxMs + 1));
}

void HomeReview::cancel()
{
    if (m_state != Idle)
        finish(QStringLiteral("cancelled"), {});
}

void HomeReview::setState(State state)
{
    if (m_state == state)
        return;
    m_state = state;
    emit stateChanged();
}

void HomeReview::finish(const QString &outcome, const QString &detail)
{
    m_timeout.stop();
    m_pause.stop();
    if (m_process) {
        m_process->disconnect(this);
        if (m_process->state() != QProcess::NotRunning) {
            m_process->kill();
            m_process->waitForFinished(1000);
        }
        m_process->deleteLater();
    }
    if (m_reply)
        m_reply->deleteLater();
    saveDiscarded();
    m_dir.reset();
    m_queue.clear();
    m_picks.clear();
    m_thumbnails.clear();
    m_images->clear();
    emit picksChanged();
    setState(Idle);
    emit finished(outcome, detail);
}

QString HomeReview::logTail() const
{
    if (!m_dir)
        return {};
    QFile file(m_dir->filePath(QStringLiteral("log.txt")));
    if (!file.open(QIODevice::ReadOnly))
        return {};
    if (file.size() > 4096)
        file.seek(file.size() - 4096);
    const QStringList lines = QString::fromUtf8(file.readAll()).trimmed().split(QLatin1Char('\n'));
    return lines.mid(qMax(0, int(lines.size()) - 10)).join(QLatin1Char('\n'));
}

void HomeReview::saveDiscarded()
{
    if (m_discardedPath.isEmpty() || !m_discardedChanged)
        return;
    m_discardedChanged = false;
    QSaveFile file(m_discardedPath);
    if (file.open(QIODevice::WriteOnly) && file.write(writeDiscarded(m_discarded)) >= 0)
        file.commit();
}
