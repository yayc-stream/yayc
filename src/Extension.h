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

#ifndef EXTENSION_H
#define EXTENSION_H

#include <QByteArray>
#include <QCommandLineOption>
#include <QList>
#include <QString>
#include <QStringList>
#include <QUrl>

class QCommandLineParser;
class QQmlApplicationEngine;
class QSettings;

// A feature built in at compile time: one folder linked in extensions/ (yayc.pro).
// Every hook does nothing unless the extension overrides it.
class Extension
{
public:
    virtual ~Extension() = default;

    // Lower-case letters and digits: the prefix of its options, its qrc folders
    // /ext/<name>/ and /i18n-ext/<name>/
    virtual QString name() const = 0;
    // English: QML translates it with uiTr
    virtual QString displayName() const = 0;
    // Every name --<name>-...
    virtual QList<QCommandLineOption> options() const { return {}; }
    // Before the application object, when argv holds one of its options:
    // an exit code, or -1 for the normal start
    virtual int runCommand(int argc, char *argv[]);
    // Chromium reads its flags once, at the first profile
    virtual QStringList chromiumFlags(QSettings &settings);
    virtual void engineReady(QQmlApplicationEngine &engine, QSettings &settings);
    // Settings > Advanced > Extensions > displayName
    virtual QUrl settingsPage() const { return {}; }
    // An item over the main window, e.g. for dialogs
    virtual QUrl overlay() const { return {}; }
};

namespace Extensions {
// Called by YAYC_EXTENSION, before main()
bool add(Extension *extension);
int runCommand(int argc, char *argv[]);
void addOptions(QCommandLineParser &parser);
// YAYC's flags, the extensions', the user's. userFlags starts with a space
QByteArray chromiumFlags(QSettings &settings, const QByteArray &yaycFlags,
                         const QByteArray &userFlags);
// Also the context property "extensions", for the settings pages and overlays
void engineReady(QQmlApplicationEngine &engine, QSettings &settings);
// Mistakes in the extensions: in a window, since a start from a desktop icon
// has no terminal. True if there were any: YAYC then stops
bool showErrors();
}

// In the extension's .cpp, once
#define YAYC_EXTENSION(Class) \
    namespace { const bool yaycExtensionAdded = Extensions::add(new Class); }

#endif // EXTENSION_H
