QT += quick core gui network widgets
QT += quickcontrols2
QT += webchannel qml
QT += webenginecore webenginewidgets webenginequick webenginequickdelegatesqml
QT += core5compat

CONFIG += c++20
CONFIG += qtquickcompiler
macos {
    CONFIG += universal
    QMAKE_APPLE_DEVICE_ARCHS = arm64 x86_64
}
win32 {
    RC_ICONS = assets/images/app.ico
}
#unix:!android: CONFIG += use_lld_linker # fix for QTBUG-80964

#No debug output in release mode
CONFIG(release, debug|release) {
    DEFINES += QT_NO_DEBUG_OUTPUT
    message("Building in RELEASE mode")
} else {
    message("Building in DEBUG mode")
}

SOURCES += \
        src/main.cpp \
        src/Platform.cpp \
        src/VideoMetadata.cpp \
        src/ChannelMetadata.cpp \
        src/NoDirSortProxyModel.cpp \
        src/FileSystemModel.cpp \
        src/ThumbnailFetcher.cpp \
        src/RequestInterceptor.cpp \
        src/SiteQuirks.cpp \
        src/LoginHealth.cpp \
        src/YaycUtilities.cpp \
        src/qqmlsettings.cpp \
        src/YaycContext.cpp \
        src/UpdateManager.cpp \
        src/UpdateFetcher.cpp \
        src/UpdateConfig.cpp \
        src/UpdateInstall.cpp \
        src/UpdateWindows.cpp \
        src/UpdateLinux.cpp \
        src/SingleInstance.cpp \
        src/AppIconProvider.cpp \
        src/Extension.cpp \
        src/HomeReview.cpp

HEADERS += \
        src/Platform.h \
        src/VideoMetadata.h \
        src/ChannelMetadata.h \
        src/ThumbnailImageProvider.h \
        src/EmptyIconProvider.h \
        src/NoDirSortProxyModel.h \
        src/FileSystemModel.h \
        src/ThumbnailFetcher.h \
        src/RequestInterceptor.h \
        src/SiteQuirks.h \
        src/LoginHealth.h \
        src/YaycUtilities.h \
        src/KeyInterceptor.h \
        src/qqmlsettings.h \
        src/YaycContext.h \
        src/UpdateManager.h \
        src/UpdateFetcher.h \
        src/UpdateConfig.h \
        src/UpdateInstall.h \
        src/UpdateWindows.h \
        src/UpdateLinux.h \
        src/SingleInstance.h \
        src/AppIconProvider.h \
        src/Extension.h \
        src/HomeReview.h

# Update test bench only (DEFINES+=YAYC_TEST_BUILD), never in release packaging:
# local release server, external control socket
contains(DEFINES, YAYC_TEST_BUILD) {
    SOURCES += src/TestControl.cpp
    HEADERS += src/TestControl.h
}

# Release builds only: the files the package ships. An update carries
# every other file of the install dir (user data) into the new version
!isEmpty(YAYC_MANIFEST) {
    MANIFEST_NAME = $$basename(YAYC_MANIFEST)
    !equals(MANIFEST_NAME, yayc-manifest.txt): \
        error("YAYC_MANIFEST must name a file called yayc-manifest.txt")
    manifest.files = $$YAYC_MANIFEST
    manifest.base = $$dirname(YAYC_MANIFEST)
    manifest.prefix = /
    RESOURCES += manifest
}

qml.files = $$files($$PWD/src/qml/*.qml)
qml.base = $$PWD/src/qml
qml.prefix = /

RESOURCES += qml

images.files =  $$files($$PWD/assets/images/*.png) \
                $$files($$PWD/assets/images/*.svg) \
                $$files($$PWD/assets/images/*.webp) \
                $$files($$PWD/assets/images/*.gif)
images.base = $$PWD/assets/
images.prefix = /

RESOURCES += images

doc.files =  $$files($$PWD/assets/doc/*.png)
doc.base = $$PWD/assets/doc/
doc.prefix = /doc

RESOURCES += doc

fonts.files = $$files($$PWD/assets/fonts/*.*)
fonts.base = $$PWD/assets/
fonts.prefix = /

RESOURCES += fonts

# ToDo: merge with images
icons.files = $$files($$PWD/assets/icons/*.*)
icons.base = $$PWD/assets/
icons.prefix = /

RESOURCES += icons

changelog.files = $$PWD/CHANGELOG.md
changelog.base = $$PWD/
changelog.prefix = /

RESOURCES += changelog

disclaimer.files = $$PWD/DISCLAIMER.md
disclaimer.base = $$PWD/
disclaimer.prefix = /

RESOURCES += disclaimer

i18n.files = $$files($$PWD/assets/i18n/*.json)
i18n.base = $$PWD/
i18n.prefix = /

RESOURCES += i18n

OTHER_FILES += LICENSE APPVERSION DONATE\
               $$files($$PWD/*.md, false)\
               $$files($$PWD/tests/*, true)

APPVERSION = "$$cat($$PWD/APPVERSION)"

DEFINES += "APPVERSION=\"$$APPVERSION\""

# Extensions (src/Extension.h): one folder link each in extensions/, kept out
# of git, with one .pri. Link the folder, not the .pri: through a file link
# $$PWD is extensions/ and the .pri's own paths break
EXT_DIRS = $$files($$PWD/extensions/*)
for(d, EXT_DIRS) {
    EXT_PRI = $$files($$d/*.pri)
    for(f, EXT_PRI): include($$f)
}
CI_ENV = $$(CI)
!isEmpty(CI_ENV):!isEmpty(EXT_DIRS): error("Extensions are never built in CI: $$EXT_DIRS")
# A .pri adds its name if it takes a QtWebEngine resource that has one owner
# (a port, the request interceptor, the cookie filter, the web channel)
count(YAYC_ENGINE_EXTENSIONS, 1, >): \
    error("Only one extension may take an exclusive QtWebEngine resource: $$YAYC_ENGINE_EXTENSIONS")

#SOURCES +=  src/third_party/ad-block/ad_block_client.cc \
#            src/third_party/ad-block/no_fingerprint_domain.cc \
#            src/third_party/ad-block/filter.cc \
#            src/third_party/ad-block/protocol.cc \
#            src/third_party/ad-block/context_domain.cc \
#            src/third_party/ad-block/cosmetic_filter.cc \
#            src/third_party/bloom-filter-cpp/BloomFilter.cpp \
#            src/third_party/hashset-cpp/hash_set.cc \
#            src/third_party/hashset-cpp/hashFn.cc

#HEADERS = src/third_party/ad-block/ad_block_client.h
