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

#include "Extension.h"

#include <QCommandLineParser>
#include <QGuiApplication>
#include <QHash>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QRegularExpression>
#include <QSet>
#include <QVariantMap>

#include <cstdio>

namespace {
// Function statics: the extensions add themselves from static objects of
// other files, whose order of construction is not defined
QList<Extension *> &registry()
{
    static QList<Extension *> extensions;
    return extensions;
}

QStringList &errors()
{
    static QStringList list;
    return list;
}

// "--name=value" → "name"
QString switchName(const QString &flag)
{
    QString name = flag;
    while (name.startsWith(QLatin1Char('-')))
        name.remove(0, 1);
    return name.section(QLatin1Char('='), 0, 0);
}

QSet<QString> switchNames(const QByteArray &flags)
{
    QSet<QString> names;
    for (const QString &flag : QString::fromLocal8Bit(flags).split(QLatin1Char(' '), Qt::SkipEmptyParts))
        if (flag.startsWith(QLatin1String("--")))
            names.insert(switchName(flag));
    return names;
}
} // namespace

int Extension::runCommand(int, char *[])
{
    return -1;
}

QStringList Extension::chromiumFlags(QSettings &)
{
    return {};
}

void Extension::engineReady(QQmlApplicationEngine &, QSettings &)
{
}

bool Extensions::add(Extension *extension)
{
    const QString name = extension->name();
    QStringList problems;
    static const QRegularExpression validName(QStringLiteral("^[a-z][a-z0-9]*$"));
    if (!validName.match(name).hasMatch())
        problems << QStringLiteral("Extension \"%1\": a name has only lower-case letters and digits").arg(name);
    for (const Extension *other : std::as_const(registry()))
        if (other->name() == name)
            problems << QStringLiteral("Two extensions are named \"%1\"").arg(name);
    // Options of different extensions can then never clash
    const QString prefix = name + QLatin1Char('-');
    for (const QCommandLineOption &option : extension->options())
        for (const QString &optionName : option.names())
            if (!optionName.startsWith(prefix) || optionName.size() == prefix.size())
                problems << QStringLiteral("Extension \"%1\": the option --%2 does not start with --%3")
                                    .arg(name, optionName, prefix);
    if (!problems.isEmpty()) {
        errors() << problems;
        delete extension;
        return false;
    }
    registry().append(extension);
    return true;
}

int Extensions::runCommand(int argc, char *argv[])
{
    for (Extension *extension : std::as_const(registry())) {
        const QString prefix = QLatin1String("--") + extension->name() + QLatin1Char('-');
        for (int i = 1; i < argc; ++i) {
            if (!QString::fromLocal8Bit(argv[i]).startsWith(prefix))
                continue;
            const int code = extension->runCommand(argc, argv);
            if (code >= 0)
                return code;
            break;
        }
    }
    return -1;
}

void Extensions::addOptions(QCommandLineParser &parser)
{
    for (const Extension *extension : std::as_const(registry()))
        parser.addOptions(extension->options());
}

QByteArray Extensions::chromiumFlags(QSettings &settings, const QByteArray &yaycFlags,
                                     const QByteArray &userFlags)
{
    // A repeated switch keeps its last value: Chromium would drop one of them
    // without a word
    const QSet<QString> yayc = switchNames(yaycFlags);
    const QSet<QString> user = switchNames(userFlags);
    QHash<QString, QString> owners;
    QByteArray result = yaycFlags;
    for (Extension *extension : std::as_const(registry())) {
        for (const QString &flag : extension->chromiumFlags(settings)) {
            const QString name = switchName(flag);
            QString owner;
            if (yayc.contains(name))
                owner = QStringLiteral("YAYC");
            else if (user.contains(name))
                owner = QStringLiteral("the user's QTWEBENGINE_CHROMIUM_FLAGS");
            else if (owners.contains(name))
                owner = QStringLiteral("the extension \"%1\"").arg(owners.value(name));
            if (!owner.isEmpty()) {
                errors() << QStringLiteral("Extension \"%1\": --%2 is also set by %3")
                                    .arg(extension->name(), name, owner);
                continue;
            }
            owners.insert(name, extension->name());
            result += ' ' + flag.toLocal8Bit();
        }
    }
    return result + userFlags;
}

void Extensions::engineReady(QQmlApplicationEngine &engine, QSettings &settings)
{
    QVariantList list;
    for (const Extension *extension : std::as_const(registry()))
        list << QVariantMap{{QStringLiteral("name"), extension->name()},
                            {QStringLiteral("displayName"), extension->displayName()},
                            {QStringLiteral("settingsPage"), extension->settingsPage().toString()},
                            {QStringLiteral("overlay"), extension->overlay().toString()}};
    engine.rootContext()->setContextProperty(QStringLiteral("extensions"), list);
    for (Extension *extension : std::as_const(registry()))
        extension->engineReady(engine, settings);
}

bool Extensions::showErrors()
{
    if (errors().isEmpty())
        return false;
    const QString text = errors().join(QLatin1Char('\n'));
    fprintf(stderr, "%s\n", qPrintable(text));
    QQmlApplicationEngine engine;
    engine.setInitialProperties({{QStringLiteral("errors"), text}});
    engine.loadData(R"(
        import QtQuick
        import QtQuick.Controls
        import QtQuick.Layouts
        ApplicationWindow {
            id: errorWindow
            property string errors
            visible: true
            width: 640
            height: 320
            title: "YAYC"
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.bold: true
                    text: "YAYC cannot start: the built-in extensions have errors."
                }
                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    TextArea {
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        text: errorWindow.errors
                    }
                }
                Button {
                    Layout.alignment: Qt.AlignRight
                    text: "Quit"
                    onClicked: Qt.quit()
                }
            }
        }
    )");
    if (!engine.rootObjects().isEmpty())
        QGuiApplication::exec();
    return true;
}
