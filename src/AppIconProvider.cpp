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

#include "AppIconProvider.h"

AppIconProvider::AppIconProvider(const QColor &tint)
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_tint(tint)
{
}

QImage AppIconProvider::requestImage(const QString &id, QSize *size,
                                     const QSize &/*requestedSize*/)
{
    const QImage image = tint(QImage(QStringLiteral(":/images/%1.png").arg(id)), m_tint,
                              id.endsWith(QLatin1String("-grey")));
    if (size)
        *size = image.size();
    return image;
}

QImage AppIconProvider::tint(const QImage &image, const QColor &color, bool dim)
{
    if (!color.isValid() || image.isNull())
        return image;
    QImage out = image.convertToFormat(QImage::Format_ARGB32);
    const auto value = [](QRgb p) { return qMax(qMax(qRed(p), qGreen(p)), qBlue(p)); };

    // The icon's own range: the grey one has neither black nor white
    int lo = 255;
    int hi = 0;
    for (int y = 0; y < out.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(out.constScanLine(y));
        for (int x = 0; x < out.width(); ++x) {
            if (qAlpha(line[x])) {
                lo = qMin(lo, value(line[x]));
                hi = qMax(hi, value(line[x]));
            }
        }
    }
    const int range = qMax(hi - lo, 1);
    const int div = dim ? 2 : 1;
    const int r = color.red() / div;
    const int g = color.green() / div;
    const int b = color.blue() / div;

    for (int y = 0; y < out.height(); ++y) {
        QRgb *line = reinterpret_cast<QRgb *>(out.scanLine(y));
        for (int x = 0; x < out.width(); ++x) {
            const QRgb p = line[x];
            if (!qAlpha(p))
                continue;
            // 0 = body, range = glyph; anti-aliased edges in between
            const int k = value(p) - lo;
            const auto mix = [&](int c, int own) { return (c * (range - k) + own * k) / range; };
            line[x] = qRgba(mix(r, qRed(p)), mix(g, qGreen(p)), mix(b, qBlue(p)), qAlpha(p));
        }
    }
    return out;
}
