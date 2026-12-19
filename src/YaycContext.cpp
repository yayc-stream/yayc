#include "YaycContext.h"
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlContext>
#include <QDebug>

YaycContext::YaycContext(QQmlEngine &engine, QObject *parent)
    : QObject(parent)
{
    engine.rootContext()->setContextObject(this);
    QJSValue self = engine.newQObject(this);
    QJSValue factory = engine.evaluate(
        "(function(ctx) { return function(key) { return ctx.tr(key); }; })");
    m_trFunc = factory.call({self});
    Q_ASSERT(m_trFunc.isCallable());
}

const QJSValue &YaycContext::getUiTr() const
{
    return m_trFunc;
}

QString YaycContext::tr(const QString &key) const
{
    if (m_language == "en")
        return key;
    return m_strings.value(key, key);
}

void YaycContext::retranslate(const QString &lang)
{
    qDebug() << "[i18n] retranslate:" << lang;
    m_language = lang;
    m_strings.clear();
    if (lang != "en") {
        // YAYC's strings, then each extension's. A key already loaded stays:
        // an extension cannot change YAYC's text
        QStringList files{":/assets/i18n/" + lang + ".json"};
        const QDir extensions(QStringLiteral(":/i18n-ext"));
        for (const QString &name : extensions.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name))
            if (QFile::exists(extensions.filePath(name + '/' + lang + ".json")))
                files << extensions.filePath(name + '/' + lang + ".json");
        for (const QString &path : std::as_const(files)) {
            QFile file(path);
            if (!file.open(QIODevice::ReadOnly)) {
                qDebug() << "[i18n] failed to open" << file.fileName();
                continue;
            }
            const QJsonObject obj = QJsonDocument::fromJson(file.readAll()).object();
            // Untranslated keys are added with "": tr() then falls back to the key
            for (auto it = obj.begin(); it != obj.end(); ++it) {
                const QString value = it.value().toString();
                if (!value.isEmpty() && !m_strings.contains(it.key()))
                    m_strings[it.key()] = value;
            }
        }
        qDebug() << "[i18n] loaded" << m_strings.size() << "strings";
    }
    emit uiTrChanged();
}
