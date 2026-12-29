/*
 * Copyright (C) 2009, 2012 Matthew Gates
 * Copyright (C) 2015 Nick Fedoseev (Iridium flares)
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Suite 500, Boston, MA  02110-1335, USA.
 */

#include "StelProjector.hpp"
#include "StelPainter.hpp"
#include "StelApp.hpp"
#include "StelLocaleMgr.hpp"
#include "StelCore.hpp"
#include "StelGui.hpp"
#include "StelGuiItems.hpp"
#include "StelLocation.hpp"
#include "StelObjectMgr.hpp"
#include "StelModuleMgr.hpp"
#include "StelFileMgr.hpp"
#include "StelTextureMgr.hpp"
#include "Satellites.hpp"
#include "OhosStartupChoreography.hpp"
#include "Satellite.hpp"
#include "SatellitesListModel.hpp"
#include "Planet.hpp"
#include "SolarSystem.hpp"
#include "StelJsonParser.hpp"
#include "SatellitesDialog.hpp"
#include "LabelMgr.hpp"
#include "StelTranslator.hpp"
#include "StelProgressController.hpp"
#include "StelUtils.hpp"
#include "StelActionMgr.hpp"
#include "StelSkyDrawer.hpp"
#include "StelMovementMgr.hpp"
#include "StarMgr.hpp"
#include "StelMainView.hpp"
#include "MarkerVisibility.hpp"
#include <algorithm>

#if USE_BUNDLED_QTCOMPRESS
#include "external/qtcompress/qzipreader.h"
#else
#include <private/qzipreader_p.h>
#endif

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QMessageBox>
#include <QCryptographicHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QKeyEvent>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QDebug>
#include <QFileInfo>
#include <QFile>
#include <QSaveFile>
#include <QFont>
#include <QPointer>
#include <QTimer>
#include <memory>
#include <QTimeZone>
#include <QVariantMap>
#include <QVariant>
#include <QDir>
#include <QTemporaryFile>
#include <QRegularExpression>
#include <QBuffer>
#include <cmath>
#include <exception>
#if (QT_VERSION>=QT_VERSION_CHECK(6,0,0))
#include <QtConcurrent>
#endif

namespace
{

QString normalizeSatelliteSearch(const QString& value)
{
	const QString folded = value.normalized(QString::NormalizationForm_KC).toCaseFolded();
	QString normalized;
	normalized.reserve(folded.size());
	for (const QChar ch : folded)
	{
		if (ch.isPunct() || ch.isSymbol() || ch.isSpace())
			continue;
		normalized.append(ch);
	}
	return normalized;
}

bool satelliteMatchesExactNormalized(const Satellite& satellite, const QString& normalizedQuery)
{
	if (normalizedQuery.isEmpty())
		return false;

	if (normalizeSatelliteSearch(satellite.getID()) == normalizedQuery
		|| normalizeSatelliteSearch(satellite.getEnglishName()) == normalizedQuery
		|| normalizeSatelliteSearch(satellite.getNameI18n()) == normalizedQuery)
		return true;
	if (satellite.isStationComplexPrimary() && !satellite.getStationComplexName().isEmpty()
		&& normalizeSatelliteSearch(satellite.getStationComplexName()) == normalizedQuery)
		return true;

	const QString englishName = satellite.getEnglishName().toUpper();
	if (satellite.isStationComplexPrimary()
		&& (englishName.startsWith(QStringLiteral("ISS")) || englishName.contains(QStringLiteral("ZARYA"))))
	{
		if (normalizedQuery == QStringLiteral("iss")
			|| normalizedQuery == QStringLiteral("国际空间站")
			|| normalizedQuery == QStringLiteral("internationalspacestation")
			|| normalizedQuery == QStringLiteral("国际太空站"))
			return true;
	}
	if (satellite.isStationComplexPrimary()
		&& (englishName.startsWith(QStringLiteral("CSS (")) || englishName.startsWith(QStringLiteral("CSS-"))
			|| englishName == QLatin1String("CSS") || englishName.contains(QStringLiteral("TIANGONG"))
			|| englishName.contains(QStringLiteral("TIANHE"))))
	{
		if (normalizedQuery == QStringLiteral("天宫")
			|| normalizedQuery == QStringLiteral("中国空间站")
			|| normalizedQuery == QStringLiteral("css")
			|| normalizedQuery == QStringLiteral("tiangong")
			|| normalizedQuery == QStringLiteral("chinaspacestation")
			|| normalizedQuery == QStringLiteral("tianhe"))
			return true;
	}
	return false;
}

bool satelliteMatchesSearch(const Satellite& satellite, const QString& query)
{
	const QString normalizedQuery = normalizeSatelliteSearch(query);
	if (normalizedQuery.isEmpty())
		return true;

	QStringList names = {
		satellite.getID(), satellite.getEnglishName(), satellite.getNameI18n(),
		satellite.getOwnerCode(), satellite.getOwnerLabel(true), satellite.getOwnerLabel(false),
		satellite.getCraftTypeLabel(true), satellite.getCraftTypeLabel(false),
		satellite.getLaunchSiteLabel(true)
	};
	if (satellite.isStationComplexPrimary() && !satellite.getStationComplexName().isEmpty())
		names.append(satellite.getStationComplexName());
	for (const QString& name : names)
	{
		const QString normalizedName = normalizeSatelliteSearch(name);
		if (normalizedName == normalizedQuery || normalizedName.contains(normalizedQuery))
			return true;
	}

	const QString englishName = satellite.getEnglishName().toUpper();
	const QString normalizedEnglishName = normalizeSatelliteSearch(englishName);
	if (englishName.startsWith(QStringLiteral("ISS")) || englishName.contains(QStringLiteral("ZARYA")) || englishName.contains(QStringLiteral("NAUKA")))
	{
		return normalizedQuery == QStringLiteral("iss")
			|| normalizedQuery.contains(QStringLiteral("国际空间站"))
			|| normalizedQuery.contains(QStringLiteral("internationalspacestation"))
			|| normalizedQuery.contains(QStringLiteral("国际太空站"));
	}
	if (englishName.startsWith(QStringLiteral("CSS (")) || englishName.startsWith(QStringLiteral("CSS-"))
		|| englishName == QLatin1String("CSS") || englishName.contains(QStringLiteral("TIANGONG"))
		|| englishName.contains(QStringLiteral("TIANHE")) || englishName.contains(QStringLiteral("WENTIAN"))
		|| englishName.contains(QStringLiteral("MENGTIAN")))
	{
		return normalizedQuery.contains(QStringLiteral("天宫"))
			|| normalizedQuery.contains(QStringLiteral("中国空间站"))
			|| normalizedQuery.contains(QStringLiteral("css"))
			|| normalizedQuery.contains(QStringLiteral("tiangong"))
			|| normalizedQuery.contains(QStringLiteral("chinaspacestation"))
			|| normalizedQuery.contains(QStringLiteral("tianhe"))
			|| normalizedQuery.contains(QStringLiteral("wentian"))
			|| normalizedQuery.contains(QStringLiteral("mengtian"))
			|| normalizedQuery.contains(QStringLiteral("问天"))
			|| normalizedQuery.contains(QStringLiteral("梦天"));
	}
	static const QList<QPair<QString, QString>> localizedAliases = {
		{QStringLiteral("STARLINK"), QStringLiteral("星链")},
		{QStringLiteral("BEIDOU"), QStringLiteral("北斗")},
		{QStringLiteral("TIANLIAN"), QStringLiteral("天链")},
		{QStringLiteral("TIANTONG"), QStringLiteral("天通")},
		{QStringLiteral("FENGYUN"), QStringLiteral("风云")},
		{QStringLiteral("YAOGAN"), QStringLiteral("遥感")},
		{QStringLiteral("GAOFEN"), QStringLiteral("高分")},
		{QStringLiteral("SHIJIAN"), QStringLiteral("实践")},
		{QStringLiteral("SHIYAN"), QStringLiteral("试验")},
		{QStringLiteral("ZIYUAN"), QStringLiteral("资源")},
		{QStringLiteral("JILIN"), QStringLiteral("吉林一号")},
		{QStringLiteral("GLONASS"), QStringLiteral("格洛纳斯")},
		{QStringLiteral("GALILEO"), QStringLiteral("伽利略")},
		{QStringLiteral("IRIDIUM"), QStringLiteral("铱星")},
		{QStringLiteral("GLOBALSTAR"), QStringLiteral("全球星")},
		{QStringLiteral("INTELSAT"), QStringLiteral("国际通信卫星")},
		{QStringLiteral("GONETS"), QStringLiteral("戈涅斯")},
		{QStringLiteral("COSMOS"), QStringLiteral("宇宙号")},
		{QStringLiteral("QZSS"), QStringLiteral("准天顶")}
	};
	for (const auto& alias : localizedAliases)
	{
		if (!englishName.contains(alias.first))
			continue;
		const QString& normalizedAlias = alias.second;
		if (normalizedQuery == normalizedAlias)
			return true;
		if (normalizedQuery.startsWith(normalizedAlias)
			&& normalizedEnglishName.contains(normalizedQuery.mid(normalizedAlias.size())))
			return true;
	}
	return false;
}

static constexpr qint64 satelliteUpdateMaxBytes = 32 * 1024 * 1024;
static constexpr qint64 satelliteManifestMaxBytes = 1024 * 1024;
static constexpr qint64 satelliteManifestMaxAgeSeconds = 12 * 60 * 60;

static bool isSatelliteMirror(const QUrl& url)
{
	return url.scheme() == QStringLiteral("https") && url.host() == QStringLiteral("skyinstrument.cn")
		&& (url.path() == QStringLiteral("/v1/catalogs/satellites")
			|| url.path().startsWith(QStringLiteral("/v1/catalogs/satellites/")));
}

static bool isSatelliteMirrorAccelerationEnabled()
{
#if defined(__OHOS__)
	return StelApp::getInstance().getSettings()->value("Satellites/mirror_acceleration_enabled", true).toBool();
#else
	return StelApp::getInstance().getSettings()->value("Satellites/mirror_acceleration_enabled", false).toBool();
#endif
}

// Transparent transport-layer mirror accelerator for known CelesTrak GP CSV group feeds.
// Never mutates saved user configuration; non-CelesTrak custom URLs always pass through untouched.
static QUrl resolveSatelliteMirrorUrl(const QUrl& url)
{
	if (!url.host().endsWith(QStringLiteral("celestrak.org"), Qt::CaseInsensitive))
		return url;
	static const QRegularExpression groupRE(QStringLiteral("GROUP=([A-Za-z0-9\\-]+)"),
		QRegularExpression::CaseInsensitiveOption);
	const QRegularExpressionMatch match = groupRE.match(url.toString(QUrl::None));
	if (!match.hasMatch())
		return url;
	return QUrl(QStringLiteral("https://skyinstrument.cn/v1/catalogs/satellites/%1.csv").arg(match.captured(1)));
}

static QDateTime satelliteManifestDate(const QJsonValue& value)
{
	const QString text = value.toString();
	if (!text.endsWith(QLatin1Char('Z'))
		&& !text.contains(QRegularExpression(QStringLiteral("[+-][0-9]{2}:[0-9]{2}$")))) return {};
	return QDateTime::fromString(text, Qt::ISODateWithMs);
}

static QHash<QString, QByteArray> loadCachedSatelliteMirrorSha256()
{
	QHash<QString, QByteArray> out;
	const QByteArray raw = StelApp::getInstance().getSettings()->value("Satellites/mirror_source_sha256").toString().toUtf8();
	if (raw.isEmpty()) return out;
	const QJsonDocument doc = QJsonDocument::fromJson(raw);
	if (!doc.isObject()) return out;
	const QJsonObject obj = doc.object();
	for (auto it = obj.constBegin(); it != obj.constEnd(); ++it)
	{
		const QByteArray digest = it.value().toString().toLatin1().toLower();
		if (digest.size() == 64) out.insert(it.key(), digest);
	}
	return out;
}

static void saveCachedSatelliteMirrorSha256(const QHash<QString, QByteArray>& hashes)
{
	QJsonObject obj;
	for (auto it = hashes.constBegin(); it != hashes.constEnd(); ++it)
		obj.insert(it.key(), QString::fromLatin1(it.value()));
	QSettings* settings = StelApp::getInstance().getSettings();
	settings->setValue("Satellites/mirror_source_sha256",
		QString::fromUtf8(QJsonDocument(obj).toJson(QJsonDocument::Compact)));
	settings->sync();
}

static void applySatelliteManifest(const QByteArray& payload, TleSourceList& sources, const QDateTime& now)
{
	for (TleSource& source : sources)
	{
		source.mirrorStatus = isSatelliteMirror(source.url) ? QStringLiteral("unavailable") : QString();
		source.mirrorSha256.clear();
		source.mirrorBytes = 0;
		source.skippedUnchanged = false;
	}
	if (payload.isEmpty() || payload.size() > satelliteManifestMaxBytes) return;
	const QJsonDocument document = QJsonDocument::fromJson(payload);
	if (!document.isObject()) return;
	const QJsonObject manifest = document.object();
	const QDateTime generatedAt = satelliteManifestDate(manifest.value("generatedAt"));
	if (!generatedAt.isValid() || generatedAt > now.addSecs(300)
		|| generatedAt.secsTo(now) > satelliteManifestMaxAgeSeconds || !manifest.value("sources").isArray()) return;
	QHash<QString, QJsonObject> entries;
	QSet<QString> duplicatePaths;
	for (const QJsonValue& value : manifest.value("sources").toArray())
	{
		if (!value.isObject()) continue;
		const QJsonObject entry = value.toObject();
		const QString path = entry.value("path").toString();
		if (entries.contains(path)) duplicatePaths.insert(path);
		entries.insert(path, entry);
	}
	for (TleSource& source : sources)
	{
		if (source.mirrorStatus.isEmpty() || !source.url.userInfo().isEmpty() || source.url.hasQuery()
			|| source.url.hasFragment() || source.url.port(443) != 443
			|| source.url.adjusted(QUrl::NormalizePathSegments).path() != source.url.path()
			|| duplicatePaths.contains(source.url.path())) continue;
		const QJsonObject entry = entries.value(source.url.path());
		const QString status = entry.value("status").toString();
		if ((status != QStringLiteral("fresh") && status != QStringLiteral("stale"))
			|| !entry.value("available").isBool() || !entry.value("available").toBool()
			|| !entry.value("ok").isBool() || entry.value("ok").toBool() != (status == QStringLiteral("fresh"))
			|| !entry.value("stale").isBool() || entry.value("stale").toBool() != (status == QStringLiteral("stale"))) continue;
		const double bytes = entry.value("bytes").toDouble(-1);
		const QString digest = entry.value("sha256").toString();
		if (!entry.value("bytes").isDouble() || bytes <= 0 || bytes > satelliteUpdateMaxBytes || std::floor(bytes) != bytes
			|| !QRegularExpression(QStringLiteral("^[0-9a-fA-F]{64}$")).match(digest).hasMatch()) continue;
		const QDateTime lastSuccessAt = satelliteManifestDate(entry.value("lastSuccessAt"));
		if (status == QStringLiteral("fresh") && (!lastSuccessAt.isValid() || lastSuccessAt > now.addSecs(300))) continue;
		source.mirrorStatus = status == QStringLiteral("fresh") && lastSuccessAt.secsTo(now) > satelliteManifestMaxAgeSeconds
			? QStringLiteral("stale") : status;
		source.mirrorBytes = static_cast<qint64>(bytes);
		source.mirrorSha256 = digest.toLatin1().toLower();
	}
}

static bool satelliteMirrorPayloadValid(const TleSource& source, const QByteArray& payload)
{
	return source.mirrorStatus.isEmpty() || ((source.mirrorStatus == QStringLiteral("fresh") || source.mirrorStatus == QStringLiteral("stale"))
		&& payload.size() == source.mirrorBytes
		&& QCryptographicHash::hash(payload, QCryptographicHash::Sha256).toHex() == source.mirrorSha256);
}

QByteArray unzipData(const QByteArray& fd)
{
	QTemporaryFile zip;
	if (!zip.open())
	{
		qWarning() << "[Satellites] Unable to open a temporary file";
		return fd;
	}

	// qWarning() << "[Satellites] Processing a ZIP archive...";
	zip.write(fd);
	zip.close();
	QString archive = zip.fileName();
	QByteArray data;

#if USE_BUNDLED_QTCOMPRESS
	Stel::QZipReader reader(archive);
	if (reader.status() != Stel::QZipReader::NoError)
#else
	QZipReader reader(archive);
	if (reader.status() != QZipReader::NoError)
#endif
	{
		qWarning() << "[Satellites] Unable to open as a ZIP archive";
		return fd;
	}
	for (const auto& info : reader.fileInfoList())
	{
		// qWarning() << "[Satellites] Processing:" << info.filePath;
		if (info.isFile)
		{
			if (info.size < 0 || info.size > satelliteUpdateMaxBytes - data.size()) return {};
			data.append(reader.fileData(info.filePath));
			if (data.size() > satelliteUpdateMaxBytes) return {};
		}
	}
	return data;
}

struct SatCsvEntry
{
	QString object_id;
	QString epoch;
	double mean_motion;
	double eccentricity;
	double inclination;
	double ra_of_asc_node;
	double arg_of_pericenter;
	double mean_anomaly;
	int ephemeris_type;
	QString classification_type;
	int element_set_no;
	int rev_at_epoch;
	double bstar;
	double mean_motion_dot;
	double mean_motion_ddot;
};

void addTleChecksum(QString& line)
{
	int sum = 0;
	for (const auto c : line)
	{
		const auto u = c.unicode();
		if ('0' <= u && u <= '9')
			sum += u - '0';
		else if (u == '-')
			sum += 1;
	}
	line += QString::number(sum % 10);
}

QString formatTleEpoch(const QString& epochFromCSV)
{
	// The expected format is QDateTime's "yyyy-MM-ddTHH:mm:ss.z", followed by 3 digits of microseconds.
	// But parsing this using QDateTime::fromString() is awfully slow (more than 70× slower than this code).
	if (epochFromCSV.size() != 26 ||
	    epochFromCSV[4] != '-' ||
	    epochFromCSV[7] != '-' ||
	    epochFromCSV[10] != 'T' ||
	    epochFromCSV[13] != ':' ||
	    epochFromCSV[16] != ':' ||
	    epochFromCSV[19] != '.')
	{
		return {};
	}
	bool yOK = false, mthOK = false, dOK = false, hOK = false, minOK = false, sOK = false, usOK = false;
	const auto year = epochFromCSV.mid(0, 4).toUInt(&yOK);
	const auto month = epochFromCSV.mid(5, 2).toUInt(&mthOK);
	const auto day = epochFromCSV.mid(8, 2).toUInt(&dOK);
	const auto hour = epochFromCSV.mid(11, 2).toUInt(&hOK);
	const auto minute = epochFromCSV.mid(14, 2).toUInt(&minOK);
	const auto second = epochFromCSV.mid(17, 2).toUInt(&sOK);
	const auto microsecond = epochFromCSV.mid(20, 6).toUInt(&usOK);
	if (!yOK|| !mthOK|| !dOK|| !hOK|| !minOK|| !sOK|| !usOK) return {};

	const QDate date(year, month, day);
	const QTime time(hour, minute, second, microsecond / 1000);
	if (!date.isValid() || !time.isValid()) return {};

	const auto usecSinceMidnight = qint64(time.msecsSinceStartOfDay()) * 1000 + microsecond % 1000;
	const auto diffInDays = date.dayOfYear() + usecSinceMidnight / 86400e6;
	const auto res = QString("%1%2").arg(year % 100, 2, 10, QLatin1Char('0'))
	                                .arg(diffInDays, 12, 'f', 8, QLatin1Char('0'));
	return res;
}

// These are given at https://celestrak.org/NORAD/documentation/tle-fmt.php
const QString TLE_LINE1_TEMPLATE = "1 NNNNNU NNNNNAAA NNNNN.NNNNNNNN +.NNNNNNNN +NNNNN-N +NNNNN-N N NNNNN";
const QString TLE_LINE2_TEMPLATE = "2 NNNNN NNN.NNNN NNN.NNNN NNNNNNN NNN.NNNN NNN.NNNN NN.NNNNNNNNNNNNNN";

bool tleLineValid(const QString& line, const QString& lineTemplate)
{
	if (line.size() != lineTemplate.size()) return false;

	for (int n = 0; n < lineTemplate.size(); ++n)
	{
		const auto c = line[n].unicode();
		const auto t = lineTemplate[n].unicode();
		if (t == 'A' || t == 'U')
			continue;
		if (t == 'N')
		{
			if(c != ' ' && !('0' <= c && c <= '9'))
				return false;
		}
		else if (t == '+' || t == '-')
		{
			if (c != '+' && c != '-' && c != ' ')
				return false;
		}
		else if (t != c)
		{
			return false;
		}
	}
	return true;
}

static double satelliteTleEpoch(const QString& first)
{
	bool yearOk = false, dayOk = false;
	const int shortYear = first.mid(18, 2).toInt(&yearOk);
	const double day = first.mid(20, 12).toDouble(&dayOk);
	const int year = shortYear < 57 ? 2000 + shortYear : 1900 + shortYear;
	if (!yearOk || !dayOk || !std::isfinite(day) || day < 1.0 || day >= (QDate::isLeapYear(year) ? 367.0 : 366.0)) return 0.0;
	return QDate(year, 1, 1).toJulianDay() + day - 1.0;
}

static void mergeSatelliteTle(TleDataHash& records, const TleData& incoming)
{
	if (!records.contains(incoming.id))
	{
		records.insert(incoming.id, incoming);
		return;
	}
	TleData& current = records[incoming.id];
	const bool addThis = current.addThis || incoming.addThis;
	if (satelliteTleEpoch(incoming.first) > satelliteTleEpoch(current.first)) current = incoming;
	current.addThis = addThis;
}

bool tlePairValid(QString first, QString second)
{
	if (first.size() != 69 || second.size() != 69 || first.mid(2, 5) != second.mid(2, 5)) return false;
	for (const QString& line : {first, second})
	{
		int checksum = 0;
		for (int index = 0; index < 68; ++index)
		{
			if (line[index].isDigit()) checksum += line[index].digitValue();
			else if (line[index] == QLatin1Char('-')) ++checksum;
		}
		if (!line[68].isDigit() || checksum % 10 != line[68].digitValue()) return false;
	}
	static const QRegularExpression idPattern(QStringLiteral("^(?:[0-9]{1,5}|[A-HJ-NP-Z][0-9]{4})$"));
	if (!idPattern.match(first.mid(2, 5).trimmed()).hasMatch()) return false;
	first.replace(2, 5, "00000");
	second.replace(2, 5, "00000");
	if (first[33] == QLatin1Char('0')) first[33] = QLatin1Char(' ');
	if (!tleLineValid(first, TLE_LINE1_TEMPLATE) || !tleLineValid(second, TLE_LINE2_TEMPLATE)) return false;
	if (satelliteTleEpoch(first) == 0.0) return false;
	for (int offset : {17, 34, 43})
	{
		bool angleOk = false;
		const double angle = second.mid(offset, 8).toDouble(&angleOk);
		if (!angleOk || !std::isfinite(angle) || angle < 0.0 || angle >= 360.0) return false;
	}
	bool epochOk = false, motionOk = false, inclinationOk = false, eccentricityOk = false;
	const double epochDay = first.mid(20, 12).toDouble(&epochOk);
	const double motion = second.mid(52, 11).toDouble(&motionOk);
	const double inclination = second.mid(8, 8).toDouble(&inclinationOk);
	const double eccentricity = ("0." + second.mid(26, 7)).toDouble(&eccentricityOk);
	return epochOk && motionOk && inclinationOk && eccentricityOk
		&& std::isfinite(epochDay) && epochDay >= 1.0 && epochDay < 367.0
		&& std::isfinite(motion) && motion > 0.0 && motion < 20.0
		&& std::isfinite(inclination) && inclination >= 0.0 && inclination <= 180.0
		&& std::isfinite(eccentricity) && eccentricity >= 0.0 && eccentricity < 1.0;
}

#define TLE_POS_MUST_BE_AT(line,tleLineNum,N) { if (line.size() != N) { warn( \
	QString("Invalid TLE line %1 is being generated for CSV data").arg(tleLineNum), \
	QString("Current length must be %1, but is %2.\nCurrent incomplete line: \"%3\"").arg(N).arg(line.size()).arg(line)); \
	return {}; } }
#define TLE_POS_MUST_BE_LE(line,tleLineNum,N) { if (line.size() > N) { warn( \
	QString("Invalid TLE line %1 is being generated for CSV data").arg(tleLineNum), \
	QString("Current length must be <=%1, but is %2.\nCurrent incomplete line: \"%3\"").arg(N).arg(line.size()).arg(line)); \
	return {}; } }

QString generateTleLine1(const SatCsvEntry& data,
                         const std::function<void(const QString&,const QString&)>& warn)
{
	QString line = L1S("1 00000");
	if (data.classification_type.size() == 1)
	{
		line += data.classification_type;
	}
	else
	{
		warn("Bad classification type", "not one character. Assuming Unknown.");
		line += 'U';
	}
	line += ' ';

	auto object_id = data.object_id;
	if (object_id.isEmpty())
		object_id = "    -    ";
	if (object_id.size() < 6)
	{
		warn("Bad object id",
		     QString("too short: %1 chars. Skipping the object.").arg(object_id.size()));
		return {};
	}
	// Skip the '-' in the object_id, and omit first two digits of the year
	line += object_id[2];
	line += object_id[3];
	line += object_id.mid(5, 6);
	TLE_POS_MUST_BE_LE(line,1, 17);
	line.resize(18, QLatin1Char(' ')); // pad to the next field
	const auto epochStr = formatTleEpoch(data.epoch);
	if (epochStr.isEmpty())
	{
		warn("Bad epoch", "failed to parse it according to the standard format");
	}
	line += epochStr;
	TLE_POS_MUST_BE_AT(line,1, 32);
	line += ' ';

	auto meanMotionDotStr = QString("%1 ").arg(data.mean_motion_dot, 11, 'f', 8, QLatin1Char(' '));
	meanMotionDotStr.replace("0.", ".");
	line += meanMotionDotStr;
	TLE_POS_MUST_BE_AT(line,1, 44);

	auto meanMotionDDotStr = QString("%1 ").arg(data.mean_motion_ddot * 10, 11, 'e', 4);
	meanMotionDDotStr.replace(".", "")
	                 .replace("e+00", "+0")
	                 .replace("e-0", "-")
	                 .replace("e+0", "+");
	line += meanMotionDDotStr;
	TLE_POS_MUST_BE_AT(line,1, 53);

	auto bstarStr = QString("%1 ").arg(data.bstar * 10, 11, 'e', 4);
	bstarStr.replace(".", "")
	        .replace("e+00", "+0")
	        .replace("e-0", "-")
	        .replace("e+0", "+");
	line += bstarStr;
	TLE_POS_MUST_BE_AT(line,1, 62);

	if (data.ephemeris_type > 9)
	{
		warn("Bad ephemeris type", "must be single-digit, but isn't. Skipping this object");
		return {};
	}
	line += QString::number(data.ephemeris_type);
	TLE_POS_MUST_BE_AT(line,1, 63);
	line += ' ';

	if (data.element_set_no > 9999)
	{
		warn("Bad element set number type",
		     QString("%1 > 999. Skipping this object").arg(data.ephemeris_type));
		return {};
	}
	line += QString("%1").arg(data.element_set_no, 4);
	TLE_POS_MUST_BE_AT(line,1, 68);

	addTleChecksum(line);
	TLE_POS_MUST_BE_AT(line,1, 69);

	if (!tleLineValid(line, TLE_LINE1_TEMPLATE))
	{
		warn("Invalid TLE generated", QString("the following line doesn't match the template: \"%1\"").arg(line));
		return {};
	}

	return line;
}

QString generateTleLine2(const SatCsvEntry& data,
                         const std::function<void(const QString&,const QString&)>& warn)
{
	QString line = L1S("2 00000 ");
	line += QString("%1 ").arg(data.inclination, 8, 'f', 4);
	TLE_POS_MUST_BE_AT(line,2, 17);

	line += QString("%1 ").arg(data.ra_of_asc_node, 8, 'f', 4);
	TLE_POS_MUST_BE_AT(line,2, 26);

	line += QString("%1 ").arg(data.eccentricity, 8, 'f', 7).replace("0.", "");
	TLE_POS_MUST_BE_AT(line,2, 34);

	line += QString("%1 ").arg(data.arg_of_pericenter, 8, 'f', 4);
	TLE_POS_MUST_BE_AT(line,2, 43);

	line += QString("%1 ").arg(data.mean_anomaly, 8, 'f', 4);
	TLE_POS_MUST_BE_AT(line,2, 52);

	line += QString("%1").arg(data.mean_motion, 11, 'f', 8);
	TLE_POS_MUST_BE_AT(line,2, 63);

	line += QString("%1").arg(data.rev_at_epoch, 5);
	TLE_POS_MUST_BE_AT(line,2, 68);

	addTleChecksum(line);
	TLE_POS_MUST_BE_AT(line,2, 69);

	if (!tleLineValid(line, TLE_LINE2_TEMPLATE))
	{
		warn("Invalid TLE generated", QString("the following line doesn't match the template: \"%1\"").arg(line));
		return {};
	}

	return line;
}

#undef TLE_POS_MUST_BE_AT
#undef TLE_POS_MUST_BE_LE

}

StelModule* SatellitesStelPluginInterface::getStelModule() const
{
	return new Satellites();
}

StelPluginInfo SatellitesStelPluginInterface::getPluginInfo() const
{
	// Allow to load the resources when used as a static plugin
	Q_INIT_RESOURCE(Satellites);

	StelPluginInfo info;
	info.id = "Satellites";
	info.displayedName = N_("Satellites");
	info.authors = "Matthew Gates, Jose Luis Canales";
	info.contact = STELLARIUM_DEV_URL;
	info.description = N_("Prediction of artificial satellite positions in Earth orbit based on NORAD TLE data");
	info.version = SATELLITES_PLUGIN_VERSION;
	info.license = SATELLITES_PLUGIN_LICENSE;
	return info;
}

// WARNING! Update also the version number in resources/satellites.json,
// otherwise the local copy of that file will be overwritten every time
// Stellarium starts. (Less of a problem if it manages to get one update.)
QString Satellites::SatellitesCatalogVersion = "0.12.0";

Satellites::Satellites()
	: satelliteListModel(nullptr)
	, toolbarButton(nullptr)
	, earth(nullptr)
	, defaultHintColor(0.7f, 0.7f, 0.7f)
	, updateState(CompleteNoUpdates)
	, downloadMgr(nullptr)
	, progressBar(nullptr)
	, numberDownloadsComplete(0)
	, updateTimer(nullptr)
	, updatesEnabled(false)
	, autoAddEnabled(false)
	, autoRemoveEnabled(false)
	, autoDisplayEnabled(true)
	, updateFrequencyHours(2)
	, showDownloadErrorWarningBox(true)
	, weHadAnErrorDuringLastUpdate(false)
	, flagUmbraVisible(false)
	, flagUmbraAtFixedAltitude(false)
	, umbraColor(1.0f, 0.0f, 0.0f)
	, fixedUmbraAltitude(1000.0)
	, flagPenumbraVisible(false)
	, penumbraColor(1.0f, 0.0f, 0.0f)
	, lastSelectedSatellite(QString())
	#if(SATELLITES_PLUGIN_IRIDIUM == 1)
	, iridiumFlaresPredictionDepth(7)
	#endif
{
	setObjectName("Satellites");
#ifndef NO_GUI
	configDialog = new SatellitesDialog();
#endif
}

void Satellites::deinit()
{
	Satellite::hintTexture.clear();
	texPointer.clear();
	texCross.clear();
}

Satellites::~Satellites()
{
#ifndef NO_GUI
	delete configDialog;
#endif
}


void Satellites::init()
{
	QSettings* conf = StelApp::getInstance().getSettings();

	try
	{
		// TODO: Compatibility with installation-dir modules? --BM
		// It seems that the original code couldn't handle them either.
		QString dirPath = StelFileMgr::getUserDir() + "/modules/Satellites";
		// TODO: Ideally, this should return a QDir object
		StelFileMgr::makeSureDirExistsAndIsWritable(dirPath);
		dataDir.setPath(dirPath);

		// load standard magnitudes and RCS data for satellites
		loadExtraData();

		// If no settings in the main config file, create with defaults
		if (!conf->childGroups().contains("Satellites"))
		{
			//qDebug() << "Satellites: created section in config file.";
			restoreDefaultSettings();
			restoreDefaultTleSources();
			conf->setValue("Satellites/ohos_sat_default_sources_seeded", true);
		}
#if defined(__OHOS__)
		else if (!conf->contains("Satellites/tle_sources/size")
		         && !conf->contains("Satellites/tle_url0")
		         && !conf->value("Satellites/ohos_sat_default_sources_seeded", false).toBool())
		{
			// default_cfg.ini ships a stub [Satellites] section (updates_enabled = false), which
			// previously caused the block above to skip restoreDefaultTleSources() on fresh installs.
			// Seed the default TLE sources once and clear any stale failure backoff so the first
			// automatic refresh succeeds instead of failing with "No update sources are defined!".
			qInfo() << "[Satellites] seeding default TLE sources for initial [Satellites] section";
			restoreDefaultTleSources();
			conf->setValue("Satellites/ohos_sat_default_sources_seeded", true);
			conf->remove("Satellites/next_automatic_update_attempt");
		}
#endif

		// populate settings from main config file.
		loadSettings();

		// absolute file name for inner catalogue of the satellites
		catalogPath = dataDir.absoluteFilePath("satellites.json");

		// Load and find resources used in the plugin
		texPointer = StelApp::getInstance().getTextureManager().createTexture(StelFileMgr::getInstallationDir()+"/textures/pointeur5.png");
		texCross = StelApp::getInstance().getTextureManager().createTexture(StelFileMgr::getInstallationDir()+"/textures/cross.png");
		auto& texMgr = StelApp::getInstance().getTextureManager();
		Satellite::hintTexture = texMgr.createTexture(":/satellites/hint.png");
		Satellite::hintTextures[Satellite::IconGeneric]       = Satellite::hintTexture;
		Satellite::hintTextures[Satellite::IconStation]       = texMgr.createTexture(":/satellites/hint_station.png");
		Satellite::hintTextures[Satellite::IconTelescope]     = texMgr.createTexture(":/satellites/hint_telescope.png");
		Satellite::hintTextures[Satellite::IconConstellation] = texMgr.createTexture(":/satellites/hint_constellation.png");
		Satellite::hintTextures[Satellite::IconGeo]           = texMgr.createTexture(":/satellites/hint_geo.png");
		Satellite::hintTextures[Satellite::IconRocketBody]    = texMgr.createTexture(":/satellites/hint_rocket.png");
		Satellite::hintTextures[Satellite::IconDebris]        = texMgr.createTexture(":/satellites/hint_debris.png");
		Satellite::hintTextures[Satellite::IconDerelict]      = texMgr.createTexture(":/satellites/hint_derelict.png");

		// key bindings and other actions		
		QString satGroup = N_("Satellites");
		addAction("actionShow_Satellite_Hints", satGroup, N_("Artificial satellites"), "flagHintsVisible", "Ctrl+Z");
		addAction("actionShow_Satellite_Labels", satGroup, N_("Satellite labels"), "flagLabelsVisible", "Alt+Shift+Z");
#ifndef NO_GUI
		addAction("actionShow_Satellite_ConfigDialog_Global", satGroup, N_("Show settings dialog"), configDialog, "visible", "Alt+Z");

		// Gui toolbar button
		StelGui* gui = dynamic_cast<StelGui*>(StelApp::getInstance().getGui());
		if (gui)
		{
			toolbarButton = new StelButton(nullptr,
						       QPixmap(":/satellites/bt_satellites_on.png"),
						       QPixmap(":/satellites/bt_satellites_off.png"),
						       QPixmap(":/graphicGui/miscGlow32x32.png"),
						       "actionShow_Satellite_Hints",
						       false,
						       "actionShow_Satellite_ConfigDialog_Global");
			gui->getButtonBar()->addButton(toolbarButton, "065-pluginsGroup");
		}
#endif
	}
	catch (std::runtime_error &e)
	{
		qWarning() << "[Satellites] init error: " << e.what();
		return;
	}
	// If the json file does not already exist, create it from the resource in the Qt resource.
	// Parse the catalogue once here and reuse the map below: the installed file can hold tens
	// of thousands of TLE records, and the previous code re-parsed it up to five times during
	// startup (format check, version check, offline-snapshot checks and loadCatalog()).
	QVariantMap catalogMap;
	if(QFileInfo::exists(catalogPath))
	{
		if (!parseCatalogFile(catalogPath, catalogMap) || catalogVersionOf(catalogMap) != SatellitesCatalogVersion)
		{
			displayMessage(q_("The old satellites.json file is no longer compatible - using default file"), "#bb0000");
			restoreDefaultCatalog();
			parseCatalogFile(catalogPath, catalogMap);
		}
	}
	else
	{
		qInfo().noquote() << "[Satellites] satellites.json does not exist - copying default file to " << QDir::toNativeSeparators(catalogPath);
		restoreDefaultCatalog();
		parseCatalogFile(catalogPath, catalogMap);
	}

#ifdef STELLARIUM_OHOS_OFFLINE
	QFile bundledCatalog(":/satellites/satellites.json");
	if (bundledCatalog.open(QIODevice::ReadOnly))
	{
		try
		{
			const QVariantMap bundledMap = StelJsonParser::parse(&bundledCatalog).toMap();
			const QString bundledSnapshot = bundledMap.value("offlineSnapshot").toString();
			const QString installedSnapshot = catalogMap.value("offlineSnapshot").toString();
			if (!bundledSnapshot.isEmpty() && bundledSnapshot != installedSnapshot)
			{
				qInfo().noquote() << "[Satellites] installing bundled offline snapshot" << bundledSnapshot
				                    << "over" << (installedSnapshot.isEmpty() ? QStringLiteral("legacy catalogue") : installedSnapshot);
				if (saveDataMap(bundledMap, catalogPath))
					catalogMap = bundledMap;
				else
					qWarning() << "[Satellites] failed to install bundled offline snapshot";
			}
			if (!bundledSnapshot.isEmpty() && catalogMap.value("offlineSnapshot").toString() == bundledSnapshot)
				setLastUpdate(QDateTime::fromString(bundledSnapshot, Qt::ISODate));
			QVariantMap installedRecords = catalogMap.value("satellites").toMap();
			const QVariantMap bundledRecords = bundledMap.value("satellites").toMap();
			const auto epoch = [](const QVariantMap& record) {
				const QString line = record.value("tle1").toString();
				bool yearOk = false;
				bool dayOk = false;
				int year = line.mid(18, 2).toInt(&yearOk);
				const double day = line.mid(20, 12).toDouble(&dayOk);
				year += year < 57 ? 2000 : 1900;
				if (!yearOk || !dayOk || day < 1. || day >= QDate(year, 12, 31).dayOfYear() + 1.) return 0.;
				return QDate(year, 1, 1).toJulianDay() - 0.5 + day - 1.;
			};
			int refreshed = 0;
			for (auto entry = bundledRecords.constBegin(); entry != bundledRecords.constEnd(); ++entry)
			{
				if (!installedRecords.contains(entry.key())) continue;
				QVariantMap installed = installedRecords.value(entry.key()).toMap();
				const QVariantMap bundled = entry.value().toMap();
				if (installed.value("userDefined").toBool() || epoch(bundled) <= epoch(installed)) continue;
				installed["tle1"] = bundled.value("tle1");
				installed["tle2"] = bundled.value("tle2");
				if (bundled.contains("lastUpdated")) installed["lastUpdated"] = bundled.value("lastUpdated");
				installedRecords[entry.key()] = installed;
				++refreshed;
			}
			if (refreshed > 0)
			{
				catalogMap["satellites"] = installedRecords;
				qInfo() << "[Satellites] merging newer bundled TLE records:" << refreshed;
				if (!saveDataMap(catalogMap, catalogPath)) qWarning() << "[Satellites] TLE merge failed";
			}
		}
		catch (std::runtime_error &e)
		{
			qWarning() << "[Satellites] cannot inspect bundled offline snapshot:" << e.what();
		}
	}
#endif

	qInfo().noquote() << "[Satellites] loading catalogue file:" << QDir::toNativeSeparators(catalogPath);

	// create satellites according to content of satellites.json file. The map was parsed
	// once above and kept in sync with every rewrite, so no second file read is needed.
	setDataMap(catalogMap);
	// If no online update has ever succeeded yet (fresh install or upgrading from a broken
	// empty-source install where lastUpdate fell back to 2001/2015), seed lastUpdate from
	// the catalog's offlineSnapshot timestamp so isValidRangeDates(core) is immediately true
	// for the bundled 3,100+ satellites while still triggering the normal background refresh
	// whenever the snapshot is older than updateFrequencyHours.
	if (!lastUpdate.first.isValid() || lastUpdate.first.date().year() <= 2015)
	{
		QDateTime snapshotDt;
		const QStringList candidates = { catalogPath, QStringLiteral(":/satellites/satellites.json") };
		for (const QString& candidate : candidates)
		{
			QFile f(candidate);
			if (!f.open(QIODevice::ReadOnly)) continue;
			const QByteArray head = f.read(2048);
			static const QRegularExpression snapRE(QStringLiteral("\"offlineSnapshot\"\\s*:\\s*\"([^\"]+)\""));
			const QRegularExpressionMatch m = snapRE.match(QString::fromUtf8(head));
			if (m.hasMatch())
			{
				snapshotDt = QDateTime::fromString(m.captured(1), Qt::ISODateWithMs);
				if (!snapshotDt.isValid())
					snapshotDt = QDateTime::fromString(m.captured(1), Qt::ISODate);
				if (snapshotDt.isValid()) break;
			}
		}
		if (snapshotDt.isValid())
		{
			qInfo().noquote() << "[Satellites] initializing lastUpdate from bundled catalog snapshot:" << snapshotDt.toUTC().toString(Qt::ISODate);
			setLastUpdate(snapshotDt);
		}
	}
	// create list of "supergroups" for satellites
	createSuperGroupsList();

	updateState = CompleteNoUpdates;
	connect(this, &Satellites::updateStateChanged, this, [this](UpdateState state) {
		if (state == Updating) return;
		if (state == CompleteNoUpdates)
			markLastUpdate();
		QSettings* settings = StelApp::getInstance().getSettings();
		settings->setValue("Satellites/last_check_at", QDateTime::currentDateTimeUtc().toString(Qt::ISODateWithMs));
		settings->setValue("Satellites/last_check_result", static_cast<int>(state));
		settings->sync();
	});
#ifndef STELLARIUM_OHOS_OFFLINE
	// Set up download manager and the update schedule.
	downloadMgr = new QNetworkAccessManager(this);
	connect(downloadMgr, &QNetworkAccessManager::finished, this, &Satellites::saveDownloadedUpdate);
	updateTimer = new QTimer(this);
	updateTimer->setSingleShot(false);   // recurring check for update
	updateTimer->setInterval(13000);     // check once every 13 seconds to see if it is time for an update
	connect(updateTimer, &QTimer::timeout, this, &Satellites::checkForUpdate);
	updateTimer->start();
	// Background refresh for SATCAT metadata (owner/launch site/type/date) & launch enrichment (vehicle/mission/operator)
	QTimer::singleShot(6000, this, [this]() { refreshOnlineMetadata(false); });
#else
	qInfo() << "[Satellites] HarmonyOS offline build: online TLE updates are disabled.";
#endif

	SolarSystem* ssystem = GETSTELMODULE(SolarSystem);
	earth = ssystem->getEarth();
	sun = ssystem->getSun();
	// reloadPlanets() recreates Earth/Sun and leaves the PlanetP values cached
	// below pointing at the old objects. Refresh them when the reload signal
	// is emitted instead of resolving the bodies on every frame.
	connect(ssystem, &SolarSystem::solarSystemDataReloaded, this, &Satellites::refreshSolarSystemPointers);
	GETSTELMODULE(StelObjectMgr)->registerStelObjectMgr(this);

	// Handle changes to the observer location or wide range of dates:
	StelCore* core = StelApp::getInstance().getCore();
	connect(core, &StelCore::locationChanged, this, &Satellites::updateObserverLocation);
	connect(core, &StelCore::configurationDataSaved, this, &Satellites::saveSettings);
	connect(&StelApp::getInstance(), SIGNAL(languageChanged()), this, SLOT(translateData()));

	connect(this, &Satellites::satSelectionChanged, this, &Satellites::changeSelectedSatellite);

	bindingGroups();
}

void Satellites::setLastUpdate(QDateTime last)
{
	lastUpdate.first = last.toUTC();
	lastUpdate.second = StelUtils::qDateTimeToJd(lastUpdate.first);
}
void Satellites::setLastUpdate(double last)
{
	lastUpdate.second = last;
	lastUpdate.first = StelUtils::jdToQDateTime(lastUpdate.second, Qt::UTC);
}

void Satellites::translateData()
{
	bindingGroups();
#if defined(__OHOS__)
	// Chunk 3,000+ satellite locale recomputations across frames to avoid stalling the star map on language switch.
	static quint64 s_satTranslateEpoch = 0;
	const quint64 epoch = ++s_satTranslateEpoch;
	if (satellites.isEmpty())
		return;
	auto satCopy = std::make_shared<QList<SatelliteP>>(satellites);
	auto cursor = std::make_shared<qsizetype>(0);
	auto timer = new QTimer(this);
	timer->setInterval(16);
	connect(timer, &QTimer::timeout, this, [satCopy, cursor, timer, epoch]() {
		if (epoch != s_satTranslateEpoch)
		{
			timer->stop();
			timer->deleteLater();
			return;
		}
		const qsizetype total = satCopy->size();
		const qsizetype end = qMin(total, *cursor + static_cast<qsizetype>(250));
		for (qsizetype idx = *cursor; idx < end; ++idx)
		{
			const SatelliteP& sat = satCopy->at(idx);
			if (sat && sat->initialized)
				sat->recomputeSatData();
		}
		*cursor = end;
		if (*cursor >= total)
		{
			timer->stop();
			timer->deleteLater();
		}
	});
	timer->start();
#else
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat->initialized)
			sat->recomputeSatData();
	}
#endif
}

void Satellites::updateSatellitesVisibility()
{
	if (getFlagHintsVisible())
		setFlagHintsVisible(false);
}

void Satellites::bindingGroups()
{
	StelActionMgr* actionMgr = StelApp::getInstance().getStelActionManager();
	QStringList groups = getGroupIdList();
	QString satGroup = N_("Satellites");
	QString showSatGroup = q_("Show satellites from the group");
	QString hideSatGroup = q_("Hide satellites from the group");
	for (auto constIterator = groups.constBegin(); constIterator != groups.constEnd(); ++constIterator)
	{
		QString groupId = (*constIterator).toLocal8Bit().constData();
		QString actionShowName = QString("actionShow_Satellite_Group_%1").arg(groupId);
		QString actionShowDescription = QString("%1 \"%2\"").arg(showSatGroup, q_(groupId));
		StelAction* actionShow = actionMgr->findAction(actionShowName);
		if (actionShow)
			actionMgr->findAction(actionShowName)->setText(actionShowDescription);
		else
			addAction(actionShowName, satGroup, actionShowDescription, this, [=](){setSatGroupVisible(groupId, true);});

		QString actionHideName = QString("actionHide_Satellite_Group_%1").arg(groupId);
		QString actionHideDescription = QString("%1 \"%2\"").arg(hideSatGroup, q_(groupId));
		StelAction* actionHide = actionMgr->findAction(actionHideName);
		if (actionHide)
			actionMgr->findAction(actionHideName)->setText(actionHideDescription);
		else
			addAction(actionHideName, satGroup, actionHideDescription, this, [=](){setSatGroupVisible(groupId, false);});
	}
}

void Satellites::setSatGroupVisible(const QString& groupId, bool visible)
{
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat->initialized && sat->groups.contains(groupId))
		{
			SatFlags flags = sat->getFlags();
			visible ? flags |= SatDisplayed : flags &= ~SatDisplayed;
			sat->setFlags(flags);
		}
	}
	emit satGroupVisibleChanged();
}

bool Satellites::backupCatalog(bool deleteOriginal)
{
	QFile old(catalogPath);
	if (!old.exists())
	{
		qWarning() << "[Satellites] no file to backup";
		return false;
	}

	QString backupPath = catalogPath + ".old";
	if (QFileInfo::exists(backupPath))
		QFile(backupPath).remove();

	if (old.copy(backupPath))
	{
		if (deleteOriginal)
		{
			if (!old.remove())
			{
				qWarning() << "[Satellites] Unable to remove old catalogue file!";
				return false;
			}
		}
	}
	else
	{
		qWarning() << "[Satellites] Failed to back up catalogue file as"
			   << QDir::toNativeSeparators(backupPath);
		return false;
	}
	return true;
}

double Satellites::getCallOrder(StelModuleActionName actionName) const
{
	if (actionName==StelModule::ActionDraw)
		return StelApp::getInstance().getModuleMgr().getModule("SolarSystem")->getCallOrder(actionName)+1.;
	return 0;
}

QList<StelObjectP> Satellites::searchAround(const Vec3d& av, double limitFov, const StelCore* core) const
{
	QList<StelObjectP> result;
	if (!hintFader)
		return result;

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
		return result;

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return result;

	Vec3d v(av);
	v.normalize();
	// Slightly widen touch/click capture cone only when the OHOS marker layer is active.
	const double effectiveFov = Satellite::markerLayerEnabled ? qMin(limitFov * 1.45, 12.0) : limitFov;
	const double cosLimFov = cos(effectiveFov * M_PI/180.);
	Vec3d equPos;

	const QList<StelObjectP> selected = GETSTELMODULE(StelObjectMgr)->getSelectedObject("Satellite");
	const QString selectedId = selected.isEmpty() ? QString() : selected.first()->getID();

	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->displayed && sat->orbitValid)
		{
			if (sat->isStationComplexMember() && sat->id != selectedId)
				continue;
			if (!Satellite::showDebrisFlag && sat->isDebrisOrRocketBody() && sat->id != selectedId)
				continue;
			// In iconic mode, only pick icons that are actually visible after screen decluttering
			// so culled background satellites never steal taps from visible icons or stars.
			if (Satellite::iconicModeFlag && !sat->lastFrameOnScreen && sat->id != selectedId)
				continue;
			equPos = sat->XYZ;
			equPos.normalize();
			if (equPos[0]*v[0] + equPos[1]*v[1] + equPos[2]*v[2]>=cosLimFov)
			{
				result.append(qSharedPointerCast<StelObject>(sat));
			}
		}
	}
	return result;
}

StelObjectP Satellites::searchByNameI18n(const QString& nameI18n) const
{
	if (!hintFader)
		return nullptr;

	StelCore* core = StelApp::getInstance().getCore();

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
		return nullptr;

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return nullptr;
	
	QString objw = nameI18n.toUpper();
	
	StelObjectP result = searchByNoradNumber(objw);
	if (result)
		return result;

	result = searchByInternationalDesignator(objw);
	if (result)
		return result;

	// Fast zero-allocation exact match pass first (prevents scanning 18k+ satellites
	// with normalization and guarantees exact names never lose to aliases).
	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->displayed)
		{
			if (sat->getNameI18n().compare(nameI18n, Qt::CaseInsensitive) == 0
				|| sat->getEnglishName().compare(nameI18n, Qt::CaseInsensitive) == 0
				|| (sat->isStationComplexPrimary() && !sat->getStationComplexName().isEmpty()
					&& sat->getStationComplexName().compare(nameI18n, Qt::CaseInsensitive) == 0))
				return qSharedPointerCast<StelObject>(sat);
		}
	}

	const QString normalizedQuery = normalizeSatelliteSearch(nameI18n);
	if (normalizedQuery.isEmpty())
		return nullptr;
	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->displayed)
		{
			if (satelliteMatchesExactNormalized(*sat, normalizedQuery))
				return qSharedPointerCast<StelObject>(sat);
		}
	}

	return nullptr;
}

StelObjectP Satellites::searchByName(const QString& englishName) const
{
	if (!hintFader)
		return nullptr;

	StelCore* core = StelApp::getInstance().getCore();

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
		return nullptr;

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return nullptr;

	QString objw = englishName.toUpper();
	
	StelObjectP result = searchByNoradNumber(objw);
	if (result)
		return result;
	
	result = searchByInternationalDesignator(objw);
	if (result)
		return result;

	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->displayed)
		{
			if (sat->getEnglishName().compare(englishName, Qt::CaseInsensitive) == 0
				|| sat->getNameI18n().compare(englishName, Qt::CaseInsensitive) == 0
				|| (sat->isStationComplexPrimary() && !sat->getStationComplexName().isEmpty()
					&& sat->getStationComplexName().compare(englishName, Qt::CaseInsensitive) == 0))
				return qSharedPointerCast<StelObject>(sat);
		}
	}

	const QString normalizedQuery = normalizeSatelliteSearch(englishName);
	if (normalizedQuery.isEmpty())
		return nullptr;
	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->displayed)
		{
			if (satelliteMatchesExactNormalized(*sat, normalizedQuery))
				return qSharedPointerCast<StelObject>(sat);
		}
	}

	return nullptr;
}

StelObjectP Satellites::searchByID(const QString &id) const
{
	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->getID() == id)
		{
			return qSharedPointerCast<StelObject>(sat);
		}
	}

	return nullptr;
}

StelObjectP Satellites::searchByNoradNumber(const QString &noradNumber) const
{
	if (!hintFader)
		return nullptr;

	StelCore* core = StelApp::getInstance().getCore();

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
		return nullptr;

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return nullptr;
	
	// If the search string is a catalogue number...
	static const QRegularExpression regExp("^(NORAD)\\s*(\\d+)\\s*$");
	QRegularExpressionMatch match=regExp.match(noradNumber);
	if (match.hasMatch())
	{
		QString numberString = match.captured(2);
		
		for (const auto& sat : satellites)
		{
			if (sat->initialized && sat->displayed)
			{
				if (sat->getCatalogNumberString() == numberString)
					return qSharedPointerCast<StelObject>(sat);
			}
		}
	}
	
	return StelObjectP();
}

StelObjectP Satellites::searchByInternationalDesignator(const QString &intlDesignator) const
{
	if (!hintFader)
		return nullptr;

	StelCore* core = StelApp::getInstance().getCore();

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
		return nullptr;

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return nullptr;

	// If the search string is an international designator...
	static const QRegularExpression regExp("^(\\d+)-(\\w*)\\s*$");
	QRegularExpressionMatch match=regExp.match(intlDesignator);
	if (match.hasMatch())
	{
		QString designator = QString("%1-%2").arg(match.captured(1), match.captured(2));

		for (const auto& sat : satellites)
		{
			if (sat->initialized && sat->displayed)
			{
				if (sat->getInternationalDesignator() == designator)
					return qSharedPointerCast<StelObject>(sat);
			}
		}
	}

	return StelObjectP();
}


QVector<QPair<QString,StelObjectP>> Satellites::listMatchingObjects(const QString& objPrefix, int maxNbItem, bool useStartOfWords) const
{
	QVector<QPair<QString,StelObjectP>> result;
	if (!hintFader || maxNbItem <= 0)
		return result;

	StelCore* core = StelApp::getInstance().getCore();

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
		return result;

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return result;

	QString objw = objPrefix.toUpper();

	QString numberPrefix;
	static const QRegularExpression regExp("^(NORAD)\\s*(\\d+)\\s*$");
	QRegularExpressionMatch match=regExp.match(objw);
	if (match.hasMatch())
	{
		QString numberString = match.captured(2);
		bool ok;
		/* int number = */ numberString.toInt(&ok);
		if (ok)
			numberPrefix = numberString;
	}

	QString designatorPrefix;
	static const QRegularExpression regExp2("^(\\d+)-(\\w*)\\s*$");
	QRegularExpressionMatch match2=regExp2.match(objw);
	if (match2.hasMatch())
		designatorPrefix = QString("%1-%2").arg(match2.captured(1), match2.captured(2));

	QVector<QPair<QString,StelObjectP>> names;
	for (const auto& sobj : satellites)
	{
		if (!sobj->initialized || !sobj->displayed)
			continue;

		names.append({sobj->getNameI18n(), StelObjectP(sobj)});
		names.append({sobj->getEnglishName(), StelObjectP(sobj)});
		if (!numberPrefix.isEmpty() && sobj->getCatalogNumberString().startsWith(numberPrefix))
			names.append({QString("NORAD %1").arg(sobj->getCatalogNumberString()), StelObjectP(sobj)});
		if (!designatorPrefix.isEmpty() && sobj->getInternationalDesignator().startsWith(designatorPrefix))
			names.append({sobj->getInternationalDesignator(), StelObjectP(sobj)});
	}

	QString fullMatchName;
	StelObjectP fullMatchP;
	for (const auto& [name,obj] : std::as_const(names))
	{
		if (!matchObjectName(name, objPrefix, useStartOfWords))
			continue;

		if (name==objPrefix)
		{
			fullMatchName = name;
			fullMatchP = obj;
		}
		else
			result.append({name, obj});

		if (result.size() >= maxNbItem)
			break;
	}

	std::sort(result.begin(), result.end(), [](auto& a, auto& b){ return a.first < b.first; });
	if (!fullMatchName.isEmpty())
		result.prepend({fullMatchName, fullMatchP});

	return result;
}

QVector<QPair<QString,StelObjectP>> Satellites::listAllObjects(bool inEnglish) const
{
	QVector<QPair<QString,StelObjectP>> result;

	if (!hintFader)
		return result;

	StelCore* core = StelApp::getInstance().getCore();

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
		return result;

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return result;

	return listAllObjectsForCatalog(inEnglish);
}

QVector<QPair<QString,StelObjectP>> Satellites::listAllObjectsForCatalog(bool inEnglish) const
{
	QVector<QPair<QString,StelObjectP>> result;

	for (const auto& sat : satellites)
	{
		if (inEnglish)
			result.append({sat->getEnglishName(), StelObjectP(sat)});
		else
			result.append({sat->getNameI18n(), StelObjectP(sat)});
	}
	return result;
}

bool Satellites::configureGui(bool show)
{
#ifdef NO_GUI
	return false;
#else
	if (show)
		configDialog->setVisible(true);
	return true;
#endif
}

void Satellites::restoreDefaults(void)
{
	restoreDefaultSettings();
	restoreDefaultTleSources();
	restoreDefaultCatalog();	
	loadCatalog();
	loadSettings();
}

#if defined(__OHOS__)
// Restore previously auto-rewritten skyinstrument.cn CSV mirror URLs back to canonical
// upstream CelesTrak URLs (one-time migration) so user-visible source lists stay truthful.
static QString canonicalizeLegacyMirrorSourceUrl(const QString& url)
{
	static const QRegularExpression mirrorRE(
		QStringLiteral("^https://skyinstrument\\.cn/v1/catalogs/satellites/([A-Za-z0-9\\-]+)\\.csv$"),
		QRegularExpression::CaseInsensitiveOption);
	const QRegularExpressionMatch match = mirrorRE.match(url.trimmed());
	if (!match.hasMatch())
		return url;
	return QStringLiteral("https://celestrak.org/NORAD/elements/gp.php?GROUP=%1&FORMAT=CSV").arg(match.captured(1));
}
#endif

void Satellites::restoreDefaultTleSources()
{
	// Format: group name, auto-add flag
	const QMap<QString, bool> celestrak = {
	        // Special-Interest Satellites
	        { "last-30-days", false }, { "stations", true }, { "visual", true  }, { "active", false }, { "analyst", false },
	        // Weather & Earth Resources Satellites
	        { "weather", false }, { "resource", false }, { "sarsat", false }, { "dmc", false }, { "tdrss", false },
	        { "argos", false }, { "planet", false }, { "spire", false },
	        // Communications Satellites
	        { "geo", false }, { "intelsat", false }, { "eutelsat", false }, { "starlink", true  },  { "qianfan", false }, 
	        { "kuiper", false }, { "orbcomm", false }, { "amateur", true  }, { "x-comm", false }, { "ses", false }, 
	        { "telesat", false }, { "oneweb", true  }, { "hulianwang", false }, { "iridium-NEXT", false }, { "globalstar", false }, 
	        { "satnogs", false }, { "other-comm", false },
	        // Navigation Satellites
	        { "gnss", true  }, { "gps-ops", true  }, { "galileo", true  }, { "glo-ops", true  }, { "beidou", true  }, { "sbas", false },
	        // Scientific Satellites
	        { "science", true  }, { "geodetic", false },{ "engineering", false }, { "education", false },
	        // Miscellaneous Satellites
	        { "military", false }, { "radar", false }, { "cubesat", false }
	};
	// Details: https://celestrak.org/NORAD/documentation/gp-data-formats.php
	QString celestrackBaseURL = "https://celestrak.org/NORAD/elements/gp.php?GROUP=%1&FORMAT=CSV";
	QStringList urls;
	// Keep official upstream CelesTrak URLs in saved configuration; when domestic mirror acceleration
	// is enabled, updateFromOnlineSources() transparently routes them via skyinstrument.cn at request time.
	for (auto group = celestrak.begin(); group != celestrak.end(); ++group)
	{
		QString url = celestrackBaseURL.arg(group.key());
#if defined(__OHOS__)
		// 随包核心四组 + 近期发射源（last-30-days）默认勾选，其余分组留给用户按需开启。
		const bool ohosDefaultOn = group.key() == QStringLiteral("last-30-days") ||
			group.key() == QStringLiteral("stations") ||
			group.key() == QStringLiteral("visual") ||
			group.key() == QStringLiteral("active") ||
			group.key() == QStringLiteral("satnogs");
#else
		const bool ohosDefaultOn = false;
#endif
		if (group.value() || ohosDefaultOn) // Auto-add ON!
			urls << QString("1,%1").arg(url);
		else
			urls << url;
	}
#if !defined(__OHOS__)
	// Other sources and supplemental data from Celestrack
	urls << "https://www.amsat.org/amsat/ftp/keps/current/nasabare.txt"
	      << "https://mmccants.org/tles/classfd.zip";
#endif

	saveTleSources(urls);
}

void Satellites::restoreDefaultSettings()
{
	QSettings* conf = StelApp::getInstance().getSettings();
	conf->beginGroup("Satellites");

	// delete all existing Satellite settings...
	conf->remove("");

	conf->setValue("show_satellite_hints", true);
#if defined(__OHOS__)
	conf->setValue("show_satellite_labels", true);
#else
	conf->setValue("show_satellite_labels", false);
#endif
#if defined(STELLARIUM_OHOS_OFFLINE)
	conf->setValue("updates_enabled", false);
#else
	conf->setValue("updates_enabled", true);
#endif
	conf->setValue("auto_add_enabled", true);
	conf->setValue("auto_remove_enabled", true);
	conf->setValue("hint_color", "0.7,0.7,0.7");
	conf->setValue("invisible_satellite_color", "0.2,0.2,0.2");
	conf->setValue("transit_satellite_color", "0.0,0.0,0.0");
	conf->setValue("hint_font_size", 10);
#if defined(__OHOS__)
	conf->setValue("mirror_acceleration_enabled", true);
	conf->setValue("update_frequency_hours", 2);
#else
	conf->setValue("update_frequency_hours", 72);
#endif
#if defined(__OHOS__)
	conf->setValue("orbit_line_flag", true);
	conf->setValue("orbit_line_segments", 180);
	conf->setValue("orbit_fade_segments", 6);
	conf->setValue("orbit_segment_duration", 6);
	conf->setValue("marker_layer", true);
	conf->setValue("station_complexes", true);
#else
	conf->setValue("orbit_line_flag", false);
	conf->setValue("orbit_line_segments", 90);
	conf->setValue("orbit_fade_segments", 5);
	conf->setValue("orbit_segment_duration", 20);
	conf->setValue("marker_layer", false);
	conf->setValue("station_complexes", false);
#endif
	conf->setValue("valid_epoch_age", 30);
	conf->setValue("iconic_mode_enabled", false);
	conf->setValue("hide_invisible_satellites", false);
	conf->setValue("show_debris", true);
	conf->setValue("colored_invisible_satellites", true);
	conf->setValue("umbra_flag", false);
	conf->setValue("umbra_fixed_altitude_flag", false);
	conf->setValue("umbra_color", "1.0,0.0,0.0");
	conf->setValue("umbra_fixed_altitude", 1000.0);
	conf->setValue("penumbra_flag", false);
	conf->setValue("penumbra_color", "1.0,0.0,0.0");
	conf->setValue("cf_magnitude_flag", false);
	conf->setValue("cf_apogee_flag", false);
	conf->setValue("cf_apogee_min", 20000.);
	conf->setValue("cf_apogee_max", 55000.);
	conf->setValue("cf_perigee_flag", false);
	conf->setValue("cf_perigee_min", 200.);
	conf->setValue("cf_perigee_max", 1500.);
	conf->setValue("cf_eccentricity_flag", false);
	conf->setValue("cf_eccentricity_min", 0.3);
	conf->setValue("cf_eccentricity_max", 0.9);
	conf->setValue("cf_period_flag", false);
	conf->setValue("cf_period_min", 0.);
	conf->setValue("cf_period_max", 150.);
	conf->setValue("cf_inclination_flag", false);
	conf->setValue("cf_inclination_min", 120.);
	conf->setValue("cf_inclination_max", 180.);
	conf->setValue("cf_rcs_flag", false);
	conf->setValue("cf_rcs_min", 0.1);
	conf->setValue("cf_rcs_max", 100.);
	conf->setValue("vf_altitude_flag", false);
	conf->setValue("vf_altitude_min", 200.);
	conf->setValue("vf_altitude_max", 1500.);
	
	conf->endGroup(); // saveTleSources() opens it for itself
}

void Satellites::restoreDefaultCatalog()
{
	if (QFileInfo::exists(catalogPath))
		backupCatalog(true);

	QFile src(":/satellites/satellites.json");
	bool copied = false;
	QByteArray payload;
	if (src.open(QIODevice::ReadOnly))
	{
		payload = src.readAll();
		src.close();
	}
	if (!payload.isEmpty())
	{
		// Avoid QFile::copy() from Qt resources on HarmonyOS API 24 where sandboxed
		// resource-to-file copy can fail silently; write the bytes directly instead.
		QDir().mkpath(QFileInfo(catalogPath).absolutePath());
		QSaveFile dest(catalogPath);
		if (dest.open(QIODevice::WriteOnly) && dest.write(payload) == payload.size() && dest.commit())
		{
			copied = true;
		}
		else
		{
			dest.cancelWriting();
			QFile fallback(catalogPath);
			if (fallback.open(QIODevice::WriteOnly | QIODevice::Truncate) && fallback.write(payload) == payload.size())
			{
				fallback.flush();
				fallback.close();
				copied = true;
			}
		}
	}
	if (!copied)
	{
		qWarning() << "[Satellites] cannot copy json resource to " + QDir::toNativeSeparators(catalogPath);
	}
	else
	{
		qDebug() << "[Satellites] copied default satellites.json to " << QDir::toNativeSeparators(catalogPath);
		QFile dest(catalogPath);
		dest.setPermissions(dest.permissions() | QFile::WriteOwner);

		// Prefer the bundled catalog's offlineSnapshot timestamp so isValidRangeDates()
		// stays valid immediately on fresh installs (rather than failing with 2015+5y=2020),
		// while still allowing the normal online refresh timer to run when older than updateFrequencyHours.
		StelApp::getInstance().getSettings()->remove("Satellites/last_update");
		QDateTime snapshotDt;
		static const QRegularExpression snapRE(QStringLiteral("\"offlineSnapshot\"\\s*:\\s*\"([^\"]+)\""));
		const QRegularExpressionMatch m = snapRE.match(QString::fromUtf8(payload.left(2048)));
		if (m.hasMatch())
		{
			snapshotDt = QDateTime::fromString(m.captured(1), Qt::ISODateWithMs);
			if (!snapshotDt.isValid())
				snapshotDt = QDateTime::fromString(m.captured(1), Qt::ISODate);
		}
		setLastUpdate(snapshotDt.isValid() ? snapshotDt : QDateTime::fromString("2015-05-01T12:00:00", Qt::ISODate));
	}
}

void Satellites::loadSettings()
{
	QSettings* conf = StelApp::getInstance().getSettings();
	conf->beginGroup("Satellites");

	// Load update sources list...
	updateUrls.clear();
	
	// Backward compatibility: try to detect and read an old-style array.
	// TODO: Assume that the user hasn't modified their conf in a stupid way?
//	if (conf->contains("tle_url0")) // This can skip some operations...
	static const QRegularExpression keyRE("^tle_url\\d+$");
	QStringList urls;
	bool urlWasUpdated = false;
	for (const auto& key : conf->childKeys())
	{
		if (keyRE.match(key).hasMatch())
		{
			QString url = conf->value(key).toString();
			conf->remove(key); // Delete old-style keys
			if (url.isEmpty())
				continue;

			// celestrak.com moved to celestrak.org
			if (url.contains("celestrak.com", Qt::CaseInsensitive))
			{
				url.replace("celestrak.com", "celestrak.org", Qt::CaseInsensitive);
				urlWasUpdated = true;
			}

			// simple text files are removed
			if (url.contains("celestrak.org", Qt::CaseInsensitive) && url.endsWith(".txt", Qt::CaseInsensitive))
			{
				url.replace("NORAD/elements/", "NORAD/elements/gp.php?GROUP=", Qt::CaseInsensitive);
				url.replace(".txt", "&FORMAT=CSV", Qt::CaseInsensitive);
				urlWasUpdated = true;
			}

			// replace obsolete TLE entry from older installations
			if (url.contains("celestrak.org", Qt::CaseInsensitive) && url.contains("&FORMAT=TLE", Qt::CaseInsensitive))
			{
				url.replace("&FORMAT=TLE", "&FORMAT=CSV", Qt::CaseInsensitive);
				urlWasUpdated = true;
			}

			urls << url;
		}
	}
	// If any have been read, save them in the new format.
	if (!urls.isEmpty())
	{
		conf->endGroup();
		setTleSources(urls);		
		if (urlWasUpdated)
		{
			saveTleSources(urls);
			qWarning() << "[Satellites] updated an old-style array of TLE sources";
		}
		conf->beginGroup("Satellites");
	}
	else
	{
		int size = conf->beginReadArray("tle_sources");
		bool urlWasUpdated = false;
		for (int i = 0; i < size; i++)
		{
			conf->setArrayIndex(i);
			QString url = conf->value("url").toString();
			if (!url.isEmpty())
			{
				// celestrak.com moved to celestrak.org
				if (url.contains("celestrak.com", Qt::CaseInsensitive))
				{
					url.replace("celestrak.com", "celestrak.org", Qt::CaseInsensitive);
					urlWasUpdated = true;
				}

				// simple text files are removed
				if (url.contains("celestrak.org", Qt::CaseInsensitive) && url.endsWith(".txt", Qt::CaseInsensitive))
				{
					url.replace("NORAD/elements/", "NORAD/elements/gp.php?GROUP=", Qt::CaseInsensitive);
					url.replace(".txt", "&FORMAT=CSV", Qt::CaseInsensitive);
					urlWasUpdated = true;
				}

				// replace obsolete TLE entry from older installations
				if (url.contains("celestrak.org", Qt::CaseInsensitive) && url.contains("&FORMAT=TLE", Qt::CaseInsensitive))
				{
					url.replace("&FORMAT=TLE", "&FORMAT=CSV", Qt::CaseInsensitive);
					urlWasUpdated = true;
				}

				if (conf->value("add_new").toBool())
					url.prepend("1,");
				updateUrls.append(url);
			}
		}
		conf->endArray();
		if (urlWasUpdated)
		{
			conf->endGroup();
			saveTleSources(updateUrls);
			qWarning() << "[Satellites] updated list of TLE sources";
			conf->beginGroup("Satellites");
		}
	}

#if defined(__OHOS__)
	// One-time migration: restore previously auto-rewritten skyinstrument.cn CSV mirror URLs
	// back to official CelesTrak upstream URLs (mirror routing now happens transparently at request
	// time via mirror_acceleration_enabled). Never overwrites or deletes user-added custom sources.
	if (!conf->value("ohos_tle_sources_official_v1", false).toBool())
	{
		QStringList migrated;
		bool changed = false;
		for (const QString& entry : updateUrls)
		{
			const bool autoAdd = entry.startsWith(QStringLiteral("1,"));
			const QString url = autoAdd ? entry.mid(2) : entry;
			const QString official = canonicalizeLegacyMirrorSourceUrl(url);
			if (official != url)
				changed = true;
			migrated << (autoAdd ? QStringLiteral("1,") + official : official);
		}
		if (changed)
		{
			updateUrls = migrated;
			conf->endGroup();
			saveTleSources(migrated);
			qInfo() << "[Satellites] restored official CelesTrak source URLs (transparent mirror acceleration active)";
			conf->beginGroup("Satellites");
		}
		if (!conf->contains("mirror_acceleration_enabled"))
			conf->setValue("mirror_acceleration_enabled", true);
		conf->setValue("ohos_tle_sources_official_v1", true);
	}
	// One-time migration: enable CelesTrak last-30-days feed by default on HarmonyOS
	// so newly launched satellites automatically appear under "近期发射" on existing installs.
	if (!conf->value("ohos_sat_recent_source_enabled", false).toBool())
	{
		bool changed = false;
		bool found = false;
		QStringList migrated;
		for (const QString& entry : std::as_const(updateUrls))
		{
			if (entry.contains(QStringLiteral("GROUP=last-30-days"), Qt::CaseInsensitive)
			    || entry.contains(QStringLiteral("/last-30-days.csv"), Qt::CaseInsensitive))
			{
				found = true;
				if (!entry.startsWith(QStringLiteral("1,")))
				{
					QString cleanUrl = entry;
					if (cleanUrl.startsWith(QStringLiteral("0,")))
						cleanUrl.remove(0, 2);
					migrated << (QStringLiteral("1,") + cleanUrl);
					changed = true;
					continue;
				}
			}
			migrated << entry;
		}
		if (!found)
		{
			migrated.prepend(QStringLiteral("1,https://celestrak.org/NORAD/elements/gp.php?GROUP=last-30-days&FORMAT=CSV"));
			changed = true;
		}
		if (changed)
		{
			updateUrls = migrated;
			conf->endGroup();
			saveTleSources(migrated);
			qInfo() << "[Satellites] enabled last-30-days TLE source by default on HarmonyOS";
			conf->beginGroup("Satellites");
			conf->remove("next_automatic_update_attempt");
			const QDateTime savedLast = QDateTime::fromString(conf->value("last_update").toString(), Qt::ISODate);
			if (savedLast.isValid() && savedLast.secsTo(QDateTime::currentDateTimeUtc()) < 3 * 3600)
			{
				conf->setValue("last_update", QDateTime::currentDateTimeUtc().addSecs(-3 * 3600).toString(Qt::ISODate));
			}
		}
		conf->setValue("ohos_sat_recent_source_enabled", true);
	}
#endif
	
	// NOTE: Providing default values AND using restoreDefaultSettings() to create the section seems redundant. --BM 
	
	// updater related settings...
#if defined(__OHOS__)
	updateFrequencyHours = qMax(2, conf->value("update_frequency_hours", 2).toInt());
#else
	updateFrequencyHours = qMax(2, conf->value("update_frequency_hours", 72).toInt());
#endif
	// last update default is the first Towel Day.  <3 DA
	setLastUpdate(QDateTime::fromString(conf->value("last_update", "2001-05-25T12:00:00").toString(), Qt::ISODate));
	nextAutomaticUpdateAttempt = QDateTime::fromString(conf->value("next_automatic_update_attempt").toString(), Qt::ISODate);
	setFlagHintsVisible(conf->value("show_satellite_hints", true).toBool());
#if defined(__OHOS__)
	const bool satUxV2Migrated = conf->value("ohos_sat_ux_v2_migrated", false).toBool();
	Satellite::showLabels = conf->value("show_satellite_labels", true).toBool();
#else
	Satellite::showLabels = conf->value("show_satellite_labels", false).toBool();
#endif
#if defined(STELLARIUM_OHOS_OFFLINE)
	updatesEnabled = false;
#elif defined(__OHOS__)
	updatesEnabled = conf->value("updates_enabled", true).toBool();
	if (!conf->value("ohos_sat_update_2h_migrated", false).toBool())
	{
		if (updateFrequencyHours >= 72 || updateFrequencyHours <= 0)
			updateFrequencyHours = 2;
		updatesEnabled = true;
		conf->setValue("update_frequency_hours", updateFrequencyHours);
		conf->setValue("updates_enabled", true);
		conf->setValue("ohos_sat_update_2h_migrated", true);
	}
#else
	updatesEnabled = conf->value("updates_enabled", true).toBool();
#endif
	autoAddEnabled = conf->value("auto_add_enabled", true).toBool();
	autoRemoveEnabled = conf->value("auto_remove_enabled", true).toBool();
	autoDisplayEnabled = conf->value("auto_display_enabled", true).toBool();
#if(SATELLITES_PLUGIN_IRIDIUM == 1)
	iridiumFlaresPredictionDepth = conf->value("flares_prediction_depth", 7).toInt();
#endif

	// Get a font for labels
	labelFontSize = conf->value("hint_font_size", 10).toInt();

	// orbit drawing params
#if defined(__OHOS__)
	Satellite::orbitLinesFlag = conf->value("orbit_line_flag", true).toBool();
	Satellite::orbitLineSegments = conf->value("orbit_line_segments", 180).toInt();
	Satellite::orbitLineFadeSegments = conf->value("orbit_fade_segments", 6).toInt();
	Satellite::orbitLineSegmentDuration = conf->value("orbit_segment_duration", 6).toInt();
	if (!satUxV2Migrated)
	{
		// One-time upgrade for existing installs whose legacy config persisted labels=false / orbit_line_flag=false.
		Satellite::showLabels = true;
		Satellite::orbitLinesFlag = true;
		Satellite::orbitLineSegments = qMax(Satellite::orbitLineSegments, 180);
		Satellite::orbitLineSegmentDuration = qMin(Satellite::orbitLineSegmentDuration, 6);
		conf->setValue("show_satellite_labels", true);
		conf->setValue("orbit_line_flag", true);
		conf->setValue("orbit_line_segments", Satellite::orbitLineSegments);
		conf->setValue("orbit_segment_duration", Satellite::orbitLineSegmentDuration);
		conf->setValue("ohos_sat_ux_v2_migrated", true);
	}
#else
	Satellite::orbitLinesFlag = conf->value("orbit_line_flag", false).toBool();
	Satellite::orbitLineSegments = conf->value("orbit_line_segments", 180).toInt();
	Satellite::orbitLineFadeSegments = conf->value("orbit_fade_segments", 5).toInt();
	Satellite::orbitLineSegmentDuration = conf->value("orbit_segment_duration", 5).toInt();
#endif
#if defined(__OHOS__)
	Satellite::markerLayerEnabled = conf->value("marker_layer", true).toBool();
	Satellite::stationComplexesEnabled = conf->value("station_complexes", true).toBool();
#else
	Satellite::markerLayerEnabled = conf->value("marker_layer", false).toBool();
	Satellite::stationComplexesEnabled = conf->value("station_complexes", false).toBool();
#endif
	Satellite::orbitLineThickness = conf->value("orbit_line_thickness", 1).toInt();
	setInvisibleSatelliteColor(Vec3f(conf->value("invisible_satellite_color", "0.2,0.2,0.2").toString()));
	setTransitSatelliteColor(Vec3f(conf->value("transit_satellite_color", "0.0,0.0,0.0").toString()));
	Satellite::timeRateLimit = conf->value("time_rate_limit", 0.1).toDouble();
	Satellite::tleEpochAge = conf->value("valid_epoch_age", 30).toInt();

	// umbra/penumbra
	setFlagUmbraVisible(conf->value("umbra_flag", false).toBool());
	setFlagUmbraAtFixedAltitude(conf->value("umbra_fixed_altitude_flag", false).toBool());
	setUmbraColor(Vec3f(conf->value("umbra_color", "1.0,0.0,0.0").toString()));
	setUmbraAltitude(conf->value("umbra_fixed_altitude", 1000.0).toDouble());
	setFlagPenumbraVisible(conf->value("penumbra_flag", false).toBool());
	setPenumbraColor(Vec3f(conf->value("penumbra_color", "1.0,0.0,0.0").toString()));

	// iconic mode
	setFlagIconicMode(conf->value("iconic_mode_enabled", false).toBool());
	setFlagHideInvisible(conf->value("hide_invisible_satellites", false).toBool());
	setFlagShowDebris(conf->value("show_debris", true).toBool());
	setFlagColoredInvisible(conf->value("colored_invisible_satellites", true).toBool());

	// custom filter
	setFlagCFKnownStdMagnitude(conf->value("cf_magnitude_flag", false).toBool());
	setFlagCFApogee(conf->value("cf_apogee_flag", false).toBool());
	setMinCFApogee(conf->value("cf_apogee_min", 20000.).toDouble());
	setMaxCFApogee(conf->value("cf_apogee_max", 55000.).toDouble());
	setFlagCFPerigee(conf->value("cf_perigee_flag", false).toBool());
	setMinCFPerigee(conf->value("cf_perigee_min", 200.).toDouble());
	setMaxCFPerigee(conf->value("cf_perigee_max", 1500.).toDouble());
	setFlagCFEccentricity(conf->value("cf_eccentricity_flag", false).toBool());
	setMinCFEccentricity(conf->value("cf_eccentricity_min", 0.3).toDouble());
	setMaxCFEccentricity(conf->value("cf_eccentricity_max", 0.9).toDouble());
	setFlagCFPeriod(conf->value("cf_period_flag", false).toBool());
	setMinCFPeriod(conf->value("cf_period_min", 0.).toDouble());
	setMaxCFPeriod(conf->value("cf_period_max", 150.).toDouble());
	setFlagCFInclination(conf->value("cf_inclination_flag", false).toBool());
	setMinCFInclination(conf->value("cf_inclination_min", 120.).toDouble());
	setMaxCFInclination(conf->value("cf_inclination_max", 180.).toDouble());
	setFlagCFRCS(conf->value("cf_rcs_flag", false).toBool());
	setMinCFRCS(conf->value("cf_rcs_min", 0.1).toDouble());
	setMaxCFRCS(conf->value("cf_rcs_max", 100.).toDouble());

	// visual filter
	setFlagVFAltitude(conf->value("vf_altitude_flag", false).toBool());
	setMinVFAltitude(conf->value("vf_altitude_min", 200.).toDouble());
	setMaxVFAltitude(conf->value("vf_altitude_max", 500.).toDouble());
	setFlagVFMagnitude(conf->value("vf_magnitude_flag", false).toBool());
	setMinVFMagnitude(conf->value("vf_magnitude_min", 8.).toDouble());
	setMaxVFMagnitude(conf->value("vf_magnitude_max", -8.).toDouble());

	// custom filter
	setFlagCFKnownStdMagnitude(conf->value("cf_magnitude_flag", false).toBool());
	setFlagCFApogee(conf->value("cf_apogee_flag", false).toBool());
	setMinCFApogee(conf->value("cf_apogee_min", 20000.).toDouble());
	setMaxCFApogee(conf->value("cf_apogee_max", 55000.).toDouble());
	setFlagCFPerigee(conf->value("cf_perigee_flag", false).toBool());
	setMinCFPerigee(conf->value("cf_perigee_min", 200.).toDouble());
	setMaxCFPerigee(conf->value("cf_perigee_max", 1500.).toDouble());
	setFlagCFEccentricity(conf->value("cf_eccentricity_flag", false).toBool());
	setMinCFEccentricity(conf->value("cf_eccentricity_min", 0.3).toDouble());
	setMaxCFEccentricity(conf->value("cf_eccentricity_max", 0.9).toDouble());
	setFlagCFPeriod(conf->value("cf_period_flag", false).toBool());
	setMinCFPeriod(conf->value("cf_period_min", 0.).toDouble());
	setMaxCFPeriod(conf->value("cf_period_max", 150.).toDouble());
	setFlagCFInclination(conf->value("cf_inclination_flag", false).toBool());
	setMinCFInclination(conf->value("cf_inclination_min", 120.).toDouble());
	setMaxCFInclination(conf->value("cf_inclination_max", 180.).toDouble());
	setFlagCFRCS(conf->value("cf_rcs_flag", false).toBool());
	setMinCFRCS(conf->value("cf_rcs_min", 0.1).toDouble());
	setMaxCFRCS(conf->value("cf_rcs_max", 100.).toDouble());

	conf->endGroup();
}

void Satellites::saveSettingsToConfig()
{
	QSettings* conf = StelApp::getInstance().getSettings();
	conf->beginGroup("Satellites");

	// updater related settings...
	conf->setValue("update_frequency_hours", updateFrequencyHours);
	conf->setValue("show_satellite_hints", getFlagHintsVisible());
	conf->setValue("show_satellite_labels", Satellite::showLabels);
	conf->setValue("updates_enabled", updatesEnabled );
	conf->setValue("auto_add_enabled", autoAddEnabled);
	conf->setValue("auto_remove_enabled", autoRemoveEnabled);
	conf->setValue("auto_display_enabled", autoDisplayEnabled);
#if(SATELLITES_PLUGIN_IRIDIUM == 1)
	conf->setValue("flares_prediction_depth", iridiumFlaresPredictionDepth);
#endif

	// Get a font for labels
	conf->setValue("hint_font_size", labelFontSize);

	// orbit drawing params
	conf->setValue("orbit_line_flag", Satellite::orbitLinesFlag);
	conf->setValue("orbit_line_segments", Satellite::orbitLineSegments);
	conf->setValue("orbit_fade_segments", Satellite::orbitLineFadeSegments);
	conf->setValue("orbit_segment_duration", Satellite::orbitLineSegmentDuration);
	conf->setValue("orbit_line_thickness", Satellite::orbitLineThickness);
	conf->setValue("marker_layer", Satellite::markerLayerEnabled);
	conf->setValue("station_complexes", Satellite::stationComplexesEnabled);

	conf->setValue("valid_epoch_age", Satellite::tleEpochAge);

	// umbra/penumbra
	conf->setValue("umbra_flag", getFlagUmbraVisible());
	conf->setValue("umbra_fixed_altitude_flag", getFlagUmbraAtFixedAltitude());
	conf->setValue("umbra_color", getUmbraColor().toStr());
	conf->setValue("umbra_fixed_altitude", getUmbraAltitude());
	conf->setValue("penumbra_flag", getFlagPenumbraVisible());
	conf->setValue("penumbra_color", getPenumbraColor().toStr());

	// iconic mode
	conf->setValue("iconic_mode_enabled", getFlagIconicMode());
	conf->setValue("hide_invisible_satellites", getFlagHideInvisible());
	conf->setValue("show_debris", getFlagShowDebris());
	conf->setValue("colored_invisible_satellites", getFlagColoredInvisible());

	// custom filter
	conf->setValue("cf_magnitude_flag", getFlagCFKnownStdMagnitude());
	conf->setValue("cf_apogee_flag", getFlagCFApogee());
	conf->setValue("cf_apogee_min", getMinCFApogee());
	conf->setValue("cf_apogee_max", getMaxCFApogee());
	conf->setValue("cf_perigee_flag", getFlagCFPerigee());
	conf->setValue("cf_perigee_min", getMinCFPerigee());
	conf->setValue("cf_perigee_max", getMaxCFPerigee());
	conf->setValue("cf_eccentricity_flag", getFlagCFEccentricity());
	conf->setValue("cf_eccentricity_min", getMinCFEccentricity());
	conf->setValue("cf_eccentricity_max", getMaxCFEccentricity());
	conf->setValue("cf_period_flag", getFlagCFPeriod());
	conf->setValue("cf_period_min", getMinCFPeriod());
	conf->setValue("cf_period_max", getMaxCFPeriod());
	conf->setValue("cf_inclination_flag", getFlagCFInclination());
	conf->setValue("cf_inclination_min", getMinCFInclination());
	conf->setValue("cf_inclination_max", getMaxCFInclination());
	conf->setValue("cf_rcs_flag", getFlagCFRCS());
	conf->setValue("cf_rcs_min", getMinCFRCS());
	conf->setValue("cf_rcs_max", getMaxCFRCS());

	// visual filter
	conf->setValue("vf_altitude_flag", getFlagVFAltitude());
	conf->setValue("vf_altitude_min", getMinVFAltitude());
	conf->setValue("vf_altitude_max", getMaxVFAltitude());
	conf->setValue("vf_magnitude_flag", getFlagVFMagnitude());
	conf->setValue("vf_magnitude_min", getMinVFMagnitude());
	conf->setValue("vf_magnitude_max", getMaxVFMagnitude());

	// custom filter
	conf->setValue("cf_magnitude_flag", getFlagCFKnownStdMagnitude());
	conf->setValue("cf_apogee_flag", getFlagCFApogee());
	conf->setValue("cf_apogee_min", getMinCFApogee());
	conf->setValue("cf_apogee_max", getMaxCFApogee());
	conf->setValue("cf_perigee_flag", getFlagCFPerigee());
	conf->setValue("cf_perigee_min", getMinCFPerigee());
	conf->setValue("cf_perigee_max", getMaxCFPerigee());
	conf->setValue("cf_eccentricity_flag", getFlagCFEccentricity());
	conf->setValue("cf_eccentricity_min", getMinCFEccentricity());
	conf->setValue("cf_eccentricity_max", getMaxCFEccentricity());
	conf->setValue("cf_period_flag", getFlagCFPeriod());
	conf->setValue("cf_period_min", getMinCFPeriod());
	conf->setValue("cf_period_max", getMaxCFPeriod());
	conf->setValue("cf_inclination_flag", getFlagCFInclination());
	conf->setValue("cf_inclination_min", getMinCFInclination());
	conf->setValue("cf_inclination_max", getMaxCFInclination());
	conf->setValue("cf_rcs_flag", getFlagCFRCS());
	conf->setValue("cf_rcs_min", getMinCFRCS());
	conf->setValue("cf_rcs_max", getMaxCFRCS());

	conf->endGroup();
	
	// Update sources...
	saveTleSources(updateUrls);
	conf->sync();
}

Vec3f Satellites::getInvisibleSatelliteColor()
{
	return Satellite::invisibleSatelliteColor;
}

void Satellites::setInvisibleSatelliteColor(const Vec3f &c)
{
	Satellite::invisibleSatelliteColor = c;
	emit invisibleSatelliteColorChanged(c);
}

Vec3f Satellites::getTransitSatelliteColor()
{
	return Satellite::transitSatelliteColor;
}

void Satellites::setTransitSatelliteColor(const Vec3f &c)
{
	Satellite::transitSatelliteColor = c;
	emit transitSatelliteColorChanged(c);
}

void Satellites::loadCatalog()
{
	setDataMap(loadDataMap());
}

const QString Satellites::readCatalogVersion()
{
	QVariantMap map;
	if (!parseCatalogFile(catalogPath, map))
		return QStringLiteral("unknown");
	return catalogVersionOf(map);
}

QString Satellites::catalogVersionOf(const QVariantMap& map)
{
	QString jsonVersion("unknown");
	if (map.contains("version"))
	{
		QString version = map.value("version").toString();
		static const QRegularExpression vRx("(\\d+\\.\\d+\\.\\d+)");
		QRegularExpressionMatch match=vRx.match(version);
		if (match.hasMatch())
			jsonVersion = match.captured(1);
	}
	else if (map.contains("creator"))
	{
		QString creator = map.value("creator").toString();
		static const QRegularExpression vRx(".*(\\d+\\.\\d+\\.\\d+).*");
		QRegularExpressionMatch match=vRx.match(creator);
		if (match.hasMatch())
			jsonVersion = match.captured(1);
	}

	//qDebug() << "[Satellites] catalogue version from file:" << jsonVersion;
	return jsonVersion;
}

bool Satellites::saveDataMap(const QVariantMap& map, QString path)
{
	if (path.isEmpty())
		path = catalogPath;

	QSaveFile jsonFile(path);
	jsonFile.setDirectWriteFallback(false);

	if (!jsonFile.open(QIODevice::WriteOnly))
	{
		qWarning() << "[Satellites] cannot open for writing:" << QDir::toNativeSeparators(path);
		return false;
	}
	try
	{
		const QByteArray contents = StelJsonParser::write(map);
		if (contents.isEmpty() || jsonFile.write(contents) != contents.size())
		{
			jsonFile.cancelWriting();
			qWarning() << "[Satellites] catalog write failed:" << jsonFile.errorString();
			return false;
		}
		if (!jsonFile.commit())
		{
			qWarning() << "[Satellites] catalog commit failed:" << jsonFile.errorString();
			return false;
		}
	}
	catch (const std::exception& error)
	{
		jsonFile.cancelWriting();
		qWarning() << "[Satellites] catalog serialization failed:" << error.what();
		return false;
	}
	return true;
}

QVariantMap Satellites::loadDataMap(QString path)
{
	if (path.isEmpty())
		path = catalogPath;

	QVariantMap map;
	parseCatalogFile(path, map);
	return map;
}

bool Satellites::parseCatalogFile(const QString& path, QVariantMap& map)
{
	map.clear();
	QFile jsonFile(path);
	if (!jsonFile.open(QIODevice::ReadOnly))
	{
		qWarning() << "[Satellites] cannot open " << QDir::toNativeSeparators(path);
		return false;
	}
	try
	{
		map = StelJsonParser::parse(&jsonFile).toMap();
		jsonFile.close();
	}
	catch (std::runtime_error &e)
	{
		qDebug() << "[Satellites] File format is wrong! Error: " << e.what();
		return false;
	}
	return true;
}

void Satellites::setDataMap(const QVariantMap& map)
{
	QVariantList defaultHintColorMap;
	defaultHintColorMap << defaultHintColor[0] << defaultHintColor[1] << defaultHintColor[2];

	if (map.contains("hintColor"))
	{
		defaultHintColorMap = map.value("hintColor").toList();
		defaultHintColor.set(defaultHintColorMap.at(0).toFloat(), defaultHintColorMap.at(1).toFloat(), defaultHintColorMap.at(2).toFloat());
	}

	if (satelliteListModel)
		satelliteListModel->beginSatellitesChange();
	
	satellites.clear();
	groups.clear();
	QVariantMap satMap = map.value("satellites").toMap();
	QMap<QString, QVariant>::const_iterator smit=satMap.constBegin();
	int yielded = 0;
	while (smit != satMap.constEnd())
	{
		QVariantMap satData = smit.value().toMap();

		if (!satData.contains("hintColor"))
			satData["hintColor"] = defaultHintColorMap;

		if (!satData.contains("orbitColor"))
			satData["orbitColor"] = satData["hintColor"];

		if (!satData.contains("infoColor"))
			satData["infoColor"] = satData["hintColor"];

		QString satID = smit.key();
		int sid = satID.toInt();
		if (sid==0) // the ID contains Alpha-5 propagator
		{
			// Decoding Alpha-5 propagator
			sid = decodeSatIDFromAlpha5(satID).toInt();
			satID = QString("%1").arg(sid);
			// Let's use hook for TLE data with Alpha-5 propagator as for CSV data
			satData["tle1"] = satData["tle1"].toString().replace(2, 5, "00000");
			satData["tle2"] = satData["tle2"].toString().replace(2, 5, "00000");
		}

		if (!satData.contains("stdMag") && qsMagList.contains(sid))
			satData["stdMag"] = qsMagList[sid];

		if (!satData.contains("rcs") && rcsList.contains(sid))
			satData["rcs"] = rcsList[sid];

		SatelliteP sat(new Satellite(satID, satData));
		if (sat->initialized)
		{
			satellites.append(sat);
			groups.unite(sat->groups);			
		}
		smit++;
		// 协作式让出（方案 1）：启动期同步构造 1.8 万颗卫星时，周期性处理事件
		// 可让 OHOS 业务线程判活任务得到执行；加载内容、顺序与结果完全不变。
		if ((++yielded % 512) == 0)
			QCoreApplication::processEvents(QEventLoop::ExcludeUserInputEvents);
	}
	std::sort(satellites.begin(), satellites.end());
	refreshStationComplexes();
	
	if (satelliteListModel)
		satelliteListModel->endSatellitesChange();
}

QVariantMap Satellites::createDataMap(void)
{
	QVariantMap map;
	QVariantList defHintCol;
	defHintCol << Satellite::roundToDp(defaultHintColor[0],3)
		   << Satellite::roundToDp(defaultHintColor[1],3)
		   << Satellite::roundToDp(defaultHintColor[2],3);

	map["creator"] = QString("Satellites plugin version %1").arg(SATELLITES_PLUGIN_VERSION);
	map["version"] = QString("%1").arg(SatellitesCatalogVersion);
	map["hintColor"] = defHintCol;
	map["shortName"] = "satellite orbital data";
	QVariantMap sats;
	for (const auto& sat : std::as_const(satellites))
	{
		QVariantMap satMap = sat->getMap();

		if (satMap["orbitColor"] == satMap["hintColor"])
			satMap.remove("orbitColor");

		if (satMap["hintColor"].toList() == defHintCol)
			satMap.remove("hintColor");

		if (satMap["infoColor"].toList() == defHintCol)
			satMap.remove("infoColor");

		if (satMap["stdMag"].toFloat() > 98.f)
			satMap.remove("stdMag");

		if (satMap["rcs"].toFloat() < 0.f)
			satMap.remove("rcs");

		if (satMap["status"].toInt() == Satellite::StatusUnknown)
			satMap.remove("status");

		sats[sat->id] = satMap;		
	}
	map["satellites"] = sats;
	return map;
}

void Satellites::markLastUpdate()
{
	setLastUpdate(QDateTime::currentDateTime());
	QSettings* conf = StelApp::getInstance().getSettings();
	conf->setValue("Satellites/last_update", lastUpdate.first.toString(Qt::ISODate));
}

QSet<QString> Satellites::getGroups() const
{
	return groups;
}

QStringList Satellites::getGroupIdList() const
{
	QStringList groupList(groups.values());
	groupList.sort();
	return groupList;
}

void Satellites::addGroup(const QString& groupId)
{
	if (groupId.isEmpty())
		return;
	groups.insert(groupId);
}

QHash<QString,QString> Satellites::getSatellites(const QString& group, Status vis) const
{
	QHash<QString,QString> result;

	for (const auto& sat : satellites)
	{
		if (sat->initialized)
		{
			if ((group.isEmpty() || sat->groups.contains(group)) && ! result.contains(sat->id))
			{
				if (vis==Both ||
				   (vis==Visible && sat->displayed) ||
				   (vis==NotVisible && !sat->displayed) ||
				   (vis==OrbitError && !sat->orbitValid) ||
				   (vis==NewlyAdded && sat->isNew()))
					result.insert(sat->id, sat->name);
			}
		}
	}
	return result;
}

SatellitesListModel* Satellites::getSatellitesListModel()
{
	if (!satelliteListModel)
		satelliteListModel = new SatellitesListModel(&satellites, this);
	return satelliteListModel;
}

namespace {

bool isStationComplexExcludedName(const QString& enUpper)
{
	return enUpper.contains(QLatin1String("DEB"))
		|| enUpper.contains(QLatin1String("R/B"))
		|| enUpper.contains(QLatin1String("OBJECT"))
		|| enUpper.contains(QLatin1String("FRAGMENT"))
		|| enUpper.contains(QLatin1String("SHROUD"))
		|| enUpper.contains(QLatin1String("COVER"))
		|| enUpper.contains(QLatin1String("CAMERA"))
		|| enUpper.contains(QLatin1String("CUBE"));
}

int stationComplexRoleOrder(const SatelliteP& sat)
{
	if (!sat)
		return 99;
	if (sat->isStationComplexPrimary())
		return 0;
	const QString role = sat->getStationComplexRole();
	if (role == QStringLiteral("实验舱") || role == QStringLiteral("服务舱"))
		return 1;
	if (role == QStringLiteral("节点/气闸舱") || role == QStringLiteral("组合体舱段"))
		return 2;
	if (role == QStringLiteral("载人飞船"))
		return 3;
	if (role == QStringLiteral("货运飞船"))
		return 4;
	return 5;
}

} // namespace

void Satellites::refreshStationComplexes()
{
	for (const SatelliteP& sat : std::as_const(satellites))
	{
		if (sat.isNull())
			continue;
		sat->stationComplexId.clear();
		sat->stationComplexName.clear();
		sat->stationComplexParentId.clear();
		sat->stationComplexRole.clear();
	}

	auto getPeriodMin = [](const SatelliteP& sat) -> double {
		if (sat.isNull() || !sat->pSatWrapper)
			return 0.0;
		const double period = sat->pSatWrapper->getOrbitalPeriod();
		return std::isfinite(period) && period > 0.0 ? period : 0.0;
	};

	const SatelliteP issPrimary = getById(QStringLiteral("25544"));
	if (!issPrimary.isNull() && issPrimary->initialized)
	{
		const double issInc = issPrimary->inclination;
		const double issPeriod = getPeriodMin(issPrimary);
		issPrimary->stationComplexId = QStringLiteral("iss");
		issPrimary->stationComplexName = QStringLiteral("国际空间站组合体");
		issPrimary->stationComplexRole = QStringLiteral("核心舱 · 主站");

		if (issPeriod > 0.0)
		{
			for (const SatelliteP& sat : std::as_const(satellites))
			{
				if (sat.isNull() || !sat->initialized || sat->id == issPrimary->id)
					continue;
				const QString en = sat->name.trimmed().toUpper();
				if (isStationComplexExcludedName(en))
					continue;
				const double period = getPeriodMin(sat);
				if (period <= 0.0)
					continue;
				const double incDiff = qAbs(sat->inclination - issInc);
				const double perDiff = qAbs(period - issPeriod);
				QString role;
				if (incDiff < 0.35 && perDiff < 0.80)
				{
					if (sat->id == QLatin1String("49044") || en.contains(QLatin1String("NAUKA")))
						role = QStringLiteral("实验舱");
					else if (sat->id == QLatin1String("36086") || en.contains(QLatin1String("POISK"))
						|| en.contains(QLatin1String("PRICHAL")) || en.contains(QLatin1String("RASSVET"))
						|| en.contains(QLatin1String("PIRS")))
						role = QStringLiteral("节点/气闸舱");
					else if (en.contains(QLatin1String("ZVEZDA")))
						role = QStringLiteral("服务舱");
					else if (en.startsWith(QLatin1String("ISS (")) || en.startsWith(QLatin1String("ISS-")))
						role = QStringLiteral("组合体舱段");
				}
				if (role.isEmpty() && incDiff < 0.25 && perDiff < 0.45)
				{
					if (en.contains(QLatin1String("SOYUZ")) || en.contains(QLatin1String("CREW DRAGON"))
						|| en.contains(QLatin1String("STARLINER")))
						role = QStringLiteral("载人飞船");
					else if (en.contains(QLatin1String("PROGRESS")) || en.contains(QLatin1String("CYGNUS"))
						|| en.contains(QLatin1String("HTV"))
						|| (en.contains(QLatin1String("DRAGON")) && !en.contains(QLatin1String("CREW"))))
						role = QStringLiteral("货运飞船");
				}
				if (!role.isEmpty())
				{
					sat->stationComplexId = QStringLiteral("iss");
					sat->stationComplexName = QStringLiteral("国际空间站组合体");
					sat->stationComplexParentId = issPrimary->id;
					sat->stationComplexRole = role;
				}
			}
		}
	}

	const SatelliteP cssPrimary = getById(QStringLiteral("48274"));
	if (!cssPrimary.isNull() && cssPrimary->initialized)
	{
		const double cssInc = cssPrimary->inclination;
		const double cssPeriod = getPeriodMin(cssPrimary);
		cssPrimary->stationComplexId = QStringLiteral("css");
		cssPrimary->stationComplexName = QStringLiteral("天宫空间站组合体");
		cssPrimary->stationComplexRole = QStringLiteral("核心舱 · 主站");

		if (cssPeriod > 0.0)
		{
			for (const SatelliteP& sat : std::as_const(satellites))
			{
				if (sat.isNull() || !sat->initialized || sat->id == cssPrimary->id || !sat->stationComplexId.isEmpty())
					continue;
				const QString en = sat->name.trimmed().toUpper();
				if (isStationComplexExcludedName(en))
					continue;
				const double period = getPeriodMin(sat);
				if (period <= 0.0)
					continue;
				const double incDiff = qAbs(sat->inclination - cssInc);
				const double perDiff = qAbs(period - cssPeriod);
				QString role;
				if (incDiff < 0.35 && perDiff < 0.80)
				{
					if (sat->id == QLatin1String("53239") || sat->id == QLatin1String("54216")
						|| en.contains(QLatin1String("WENTIAN")) || en.contains(QLatin1String("MENGTIAN")))
						role = QStringLiteral("实验舱");
					else if (en.startsWith(QLatin1String("CSS (")) || en.startsWith(QLatin1String("CSS-")))
						role = QStringLiteral("组合体舱段");
				}
				if (role.isEmpty() && incDiff < 0.25 && perDiff < 0.45)
				{
					if (en.contains(QLatin1String("SHENZHOU")) || en.contains(QLatin1String("MENGZHOU")))
						role = QStringLiteral("载人飞船");
					else if (en.contains(QLatin1String("TIANZHOU")))
						role = QStringLiteral("货运飞船");
				}
				if (!role.isEmpty())
				{
					sat->stationComplexId = QStringLiteral("css");
					sat->stationComplexName = QStringLiteral("天宫空间站组合体");
					sat->stationComplexParentId = cssPrimary->id;
					sat->stationComplexRole = role;
				}
			}
		}
	}
}

QVariantMap Satellites::getStationComplexInfo(const QString& satId) const
{
	QVariantMap info;
	const SatelliteP target = getById(satId);
	if (target.isNull() || !target->initialized || target->stationComplexId.isEmpty())
		return info;

	const QString complexId = target->stationComplexId;
	QVector<SatelliteP> groupMembers;
	SatelliteP primary;
	for (const SatelliteP& sat : satellites)
	{
		if (sat.isNull() || !sat->initialized || sat->stationComplexId != complexId)
			continue;
		groupMembers.append(sat);
		if (sat->isStationComplexPrimary())
			primary = sat;
	}
	if (primary.isNull() || groupMembers.size() <= 1)
		return info;

	std::sort(groupMembers.begin(), groupMembers.end(), [](const SatelliteP& a, const SatelliteP& b) {
		const int ra = stationComplexRoleOrder(a);
		const int rb = stationComplexRoleOrder(b);
		if (ra != rb)
			return ra < rb;
		if (ra >= 3)
			return a->id.toInt() > b->id.toInt();
		return a->id.toInt() < b->id.toInt();
	});

	const double currentJD = StelApp::getInstance().getCore()->getJD();
	QVariantList memberList;
	memberList.reserve(groupMembers.size());
	for (const SatelliteP& m : groupMembers)
	{
		QVariantMap entry;
		entry.insert(QStringLiteral("id"), m->id);
		entry.insert(QStringLiteral("name"), m->getNameI18n());
		entry.insert(QStringLiteral("englishName"), m->name);
		entry.insert(QStringLiteral("roleLabel"), m->stationComplexRole);
		entry.insert(QStringLiteral("isPrimary"), m->isStationComplexPrimary());
		entry.insert(QStringLiteral("displayed"), m->displayed);
		entry.insert(QStringLiteral("outdated"), qAbs(currentJD - m->tleEpochJD) > Satellite::tleEpochAge);
		memberList.append(entry);
	}

	info.insert(QStringLiteral("complexId"), complexId);
	info.insert(QStringLiteral("complexName"), target->stationComplexName);
	info.insert(QStringLiteral("primaryId"), primary->id);
	info.insert(QStringLiteral("primaryName"), primary->getNameI18n());
	info.insert(QStringLiteral("primaryEnglishName"), primary->name);
	info.insert(QStringLiteral("isPrimary"), target->isStationComplexPrimary());
	info.insert(QStringLiteral("roleLabel"), target->stationComplexRole);
	info.insert(QStringLiteral("memberCount"), memberList.size());
	info.insert(QStringLiteral("members"), memberList);
	return info;
}

QVariantMap Satellites::getCatalogSummary(const QString& group, const QString& query, int limit) const
{
	QVariantMap summary;
	QVariantList priorityItems;
	QVariantList regularItems;
	QDateTime newestUpdate;
	int count = 0;
	int outdatedCount = 0;
	int matchedCount = 0;
	const QString normalizedQuery = query.trimmed();
	const double currentJD = StelApp::getInstance().getCore()->getJD();

	const bool chinaFilter = (group == QLatin1String("china"));
	const bool recentFilter = (group == QLatin1String("recent") || group == QLatin1String("last-30-days"));
	const bool zhUi = StelApp::getInstance().getLocaleMgr().getAppLanguage().startsWith(QLatin1String("zh"), Qt::CaseInsensitive);

	auto matchesGroup = [&](const Satellite& s) -> bool {
		if (group.isEmpty()) return true;
		if (chinaFilter) return s.isChineseSpacecraft();
		if (recentFilter) return s.isRecentlyLaunched(currentJD, 30);
		return s.groups.contains(group);
	};

	QSet<QString> activePrimaries;
	QHash<QString, QString> primaryNames;
	for (const SatelliteP& sat : satellites)
	{
		if (sat.isNull() || !sat->initialized || !sat->isStationComplexPrimary())
			continue;
		primaryNames.insert(sat->id, sat->getNameI18n());
		if (matchesGroup(*sat))
			activePrimaries.insert(sat->id);
	}

	for (const SatelliteP& satellite : satellites)
	{
		if (satellite.isNull() || !satellite->initialized)
			continue;

		count++;
		const QDateTime lastUpdated = satellite->lastUpdated;
		if (lastUpdated.isValid() && (!newestUpdate.isValid() || lastUpdated > newestUpdate))
			newestUpdate = lastUpdated;

		const bool outdated = qAbs(currentJD - satellite->tleEpochJD) > Satellite::tleEpochAge;
		if (outdated)
			outdatedCount++;
		if (!matchesGroup(*satellite))
			continue;

		// When browsing without a search query, fold docked modules & visiting spacecraft
		// into their primary station row whenever the primary station is present in this group.
		if (normalizedQuery.isEmpty()
			&& satellite->isStationComplexMember()
			&& activePrimaries.contains(satellite->stationComplexParentId))
			continue;

		const bool matches = satelliteMatchesSearch(*satellite, normalizedQuery);
		if (!matches)
			continue;

		matchedCount++;
		const bool isPriorityPrimary = normalizedQuery.isEmpty() && !recentFilter && satellite->isStationComplexPrimary();
		const int collectCap = recentFilter ? qMax(limit * 4, 200) : limit;
		if (!isPriorityPrimary && regularItems.size() >= collectCap)
			continue;

		QVariantMap item;
		item.insert("id", satellite->id);
		item.insert("name", satellite->getNameI18n());
		item.insert("englishName", satellite->name);
		item.insert("displayed", satellite->displayed);
		item.insert("outdated", outdated);
		item.insert("orbitValid", satellite->orbitValid);
		item.insert("propagationStatus", satellite->propagationStatus);
		item.insert("tleAgeDays", currentJD - satellite->tleEpochJD);
		item.insert("tleEpoch", satellite->tleEpoch);
		item.insert("lastUpdated", lastUpdated.toUTC().toString(Qt::ISODate));
		if (satellite->orbitValid) item.insert("heightKm", satellite->height);
		const QString ownerShort = satellite->getOwnerShortLabel(zhUi);
		if (!ownerShort.isEmpty())
		{
			item.insert("ownerShort", ownerShort);
			item.insert("owner", satellite->getOwnerLabel(zhUi));
			item.insert("ownerCode", satellite->getOwnerCode());
		}
		item.insert("craftType", satellite->getCraftTypeLabel(zhUi));
		item.insert("craftArchetype", satellite->getCraftArchetypeKey());
		const QString regime = satellite->getOrbitRegimeLabel(zhUi);
		if (!regime.isEmpty())
			item.insert("orbitRegime", regime);
		const QString launchSite = satellite->getLaunchSiteLabel(zhUi);
		if (!launchSite.isEmpty())
			item.insert("launchSite", launchSite);
		const int launchAge = satellite->getLaunchAgeDays(currentJD);
		if (launchAge >= 0 && launchAge <= 30)
			item.insert("launchAgeDays", launchAge);
		if (satellite->isRecentlyLaunched(currentJD, 14))
			item.insert("recentLaunch", true);

		if (satellite->isStationComplexPrimary())
		{
			const QVariantMap cinfo = getStationComplexInfo(satellite->id);
			if (!cinfo.isEmpty())
			{
				item.insert("complexId", cinfo.value("complexId"));
				item.insert("complexName", cinfo.value("complexName"));
				item.insert("complexRole", cinfo.value("roleLabel"));
				item.insert("complexCount", cinfo.value("memberCount"));
				item.insert("complexMembers", cinfo.value("members"));
			}
		}
		else if (satellite->isStationComplexMember())
		{
			item.insert("complexId", satellite->stationComplexId);
			item.insert("complexName", satellite->stationComplexName);
			item.insert("complexRole", satellite->stationComplexRole);
			item.insert("complexParentId", satellite->stationComplexParentId);
			item.insert("complexParentName", primaryNames.value(satellite->stationComplexParentId));
		}
		else
		{
			const QString deployedFrom = satellite->getDeployedFromI18n();
			if (!deployedFrom.isEmpty())
			{
				item.insert("deployedFrom", deployedFrom);
				const QString deploymentDate = satellite->getDeploymentDate();
				if (!deploymentDate.isEmpty())
					item.insert("deploymentDate", deploymentDate);
			}
		}

		if (isPriorityPrimary)
			priorityItems.append(item);
		else
			regularItems.append(item);
	}

	std::sort(priorityItems.begin(), priorityItems.end(), [](const QVariant& a, const QVariant& b) {
		const QString idA = a.toMap().value(QStringLiteral("id")).toString();
		const QString idB = b.toMap().value(QStringLiteral("id")).toString();
		const int rankA = (idA == QLatin1String("48274")) ? 0 : ((idA == QLatin1String("25544")) ? 1 : 2);
		const int rankB = (idB == QLatin1String("48274")) ? 0 : ((idB == QLatin1String("25544")) ? 1 : 2);
		if (rankA != rankB) return rankA < rankB;
		return idA < idB;
	});

	if (recentFilter && regularItems.size() > 1)
	{
		std::sort(regularItems.begin(), regularItems.end(), [](const QVariant& a, const QVariant& b) {
			const QVariantMap ma = a.toMap();
			const QVariantMap mb = b.toMap();
			const int ageA = ma.contains(QStringLiteral("launchAgeDays")) ? ma.value(QStringLiteral("launchAgeDays")).toInt() : 9999;
			const int ageB = mb.contains(QStringLiteral("launchAgeDays")) ? mb.value(QStringLiteral("launchAgeDays")).toInt() : 9999;
			if (ageA != ageB) return ageA < ageB;
			return ma.value(QStringLiteral("id")).toInt() > mb.value(QStringLiteral("id")).toInt();
		});
	}

	QVariantList items;
	items.reserve(qMin(limit, priorityItems.size() + regularItems.size()));
	for (const QVariant& item : priorityItems)
	{
		if (items.size() >= limit) break;
		items.append(item);
	}
	for (const QVariant& item : regularItems)
	{
		if (items.size() >= limit) break;
		items.append(item);
	}

	summary.insert("count", count);
	summary.insert("newestUpdate", newestUpdate.toUTC().toString(Qt::ISODate));
	summary.insert("outdatedCount", outdatedCount);
	summary.insert("matchedCount", matchedCount);
	summary.insert("items", items);
	return summary;
}

SatelliteP Satellites::getById(const QString& id) const
{
	for (const auto& sat : replaySatellites)
	{
		if (sat->initialized && sat->id == id)
			return sat;
	}
	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->id == id)
			return sat;
	}
	return SatelliteP();
}

QString Satellites::setReplaySatellite(const QString& name, const QString& tle1, const QString& tle2,
	double jd, const StelLocation& location)
{
	clearReplaySatellite();
	const QString first = tle1.trimmed();
	const QString second = tle2.trimmed();
	if (first.isEmpty() || second.isEmpty())
		return QString();

	// Synthetic id: never collides with a NORAD number and never enters the catalogue.
	const QString id = QStringLiteral("REPLAY-%1").arg(QDateTime::currentMSecsSinceEpoch());
	QVariantMap properties;
	properties.insert(QStringLiteral("name"),
		name.trimmed().isEmpty() ? QStringLiteral("Replay satellite") : name.trimmed());
	properties.insert(QStringLiteral("tle1"), first);
	properties.insert(QStringLiteral("tle2"), second);
	properties.insert(QStringLiteral("visible"), true);
	properties.insert(QStringLiteral("orbitVisible"), true);
	QVariantList hintColor;
	hintColor << defaultHintColor[0] << defaultHintColor[1] << defaultHintColor[2];
	properties.insert(QStringLiteral("hintColor"), hintColor);

	SatelliteP sat(new Satellite(id, properties));
	if (!sat->initialized)
		return QString();
	// The recorded TLE may place the satellite below the historical horizon after
	// propagation drift; keep the replay arc visible for the demonstration.
	sat->setForceVisibleOrbit(true);
	replaySatellites.append(sat);
	replayJD = jd;
	replayLocation = location;
	return id;
}

void Satellites::clearReplaySatellite()
{
	if (replaySatellites.isEmpty())
		return;
	if (StelObjectMgr* objectMgr = GETSTELMODULE(StelObjectMgr))
	{
		const QList<StelObjectP> selected = objectMgr->getSelectedObject(QStringLiteral("Satellite"));
		for (const StelObjectP& object : selected)
		{
			for (const SatelliteP& replay : std::as_const(replaySatellites))
			{
				if (object.data() == replay.data())
				{
					objectMgr->unSelect();
					break;
				}
			}
		}
	}
	replaySatellites.clear();
	replayJD = 0.0;
	replayLocation = StelLocation();
}

bool Satellites::replayContextChanged(const StelCore* core) const
{
	if (replaySatellites.isEmpty() || core == nullptr)
		return false;
	// A replay is only meaningful while the clock is paused at the recorded JD
	// and the observer stays at the recorded location.
	if (qAbs(core->getTimeRate()) > 1.0e-6)
		return true;
	if (qAbs(core->getJD() - replayJD) > 1.0e-6)
		return true;
	const StelLocation& current = core->getCurrentLocation();
	return current.planetName != replayLocation.planetName ||
		qAbs(current.getLatitude() - replayLocation.getLatitude()) > 1.0e-6 ||
		qAbs(current.getLongitude() - replayLocation.getLongitude()) > 1.0e-6 ||
		current.altitude != replayLocation.altitude;
}

SatelliteP Satellites::getReplaySatellite() const
{
	return replaySatellites.isEmpty() ? SatelliteP() : replaySatellites.first();
}

QStringList Satellites::listAllIds() const
{
	QStringList result;
	for (const auto& sat : satellites)
	{
		if (sat->initialized)
			result.append(sat->id);
	}
	return result;
}

bool Satellites::add(const TleData& tleData)
{
	// More validation?
	if (tleData.id.isEmpty() || tleData.name.isEmpty() || tleData.first.isEmpty() || tleData.second.isEmpty())
		return false;

	// Duplicates check
	if (searchByID(tleData.id)!=nullptr)
		return false;

	QVariantList hintColor;
	hintColor << defaultHintColor[0] << defaultHintColor[1] << defaultHintColor[2];
	
	QVariantMap satProperties;
	satProperties.insert("name", tleData.name);
	satProperties.insert("tle1", tleData.first);
	satProperties.insert("tle2", tleData.second);
	satProperties.insert("hintColor", hintColor);	
	satProperties.insert("visible", autoDisplayEnabled);
	satProperties.insert("orbitVisible", false);

	QPair<double, double> stdMagRCS = getStdMagRCS(tleData);
	if (stdMagRCS.first < 99.)
		satProperties.insert("stdMag", stdMagRCS.first);
	if (stdMagRCS.second > 0.)
		satProperties.insert("rcs", stdMagRCS.second);

	if (tleData.status != Satellite::StatusUnknown)
		satProperties.insert("status", tleData.status);

	// Add the description for newly added satellites	
	QString description = getSatelliteDescription(tleData.id.toInt());
	if (!satProperties.contains("description") && !description.isEmpty())
		satProperties.insert("description", description);

	QVariantList groupList =  satProperties.value("groups", QVariantList()).toList();
	if (groupList.isEmpty())
	{
		// Guessing the groups for newly added satellites only
		QStringList satGroups = guessGroups(tleData);
		if (!satGroups.isEmpty())
		{
			satProperties.insert("groups", satGroups);
			for (const auto& str : std::as_const(satGroups))
			{
				if (!getGroupIdList().contains(str))
					addGroup(str);
			}
		}
	}

	const QList<CommLink> comms = getCommunicationData(tleData);
	if (!comms.isEmpty())
	{
		QVariantList communications;
		for (const auto& comm : comms)
		{
			QVariantMap commData;
			commData.insert("frequency", comm.frequency);
			commData.insert("description", comm.description);
			if (!comm.modulation.isEmpty()) // can be empty
				commData.insert("modulation", comm.modulation);

			communications.append(commData);
		}
		satProperties.insert("comms", communications);
	}
	
	SatelliteP sat(new Satellite(tleData.id, satProperties));
	if (sat->initialized)
	{
		qDebug() << "[Satellites] satellite added:" << tleData.id << tleData.name;
		satellites.append(sat);
		sat->setNew();		
		return true;
	}
	return false;
}

QString Satellites::getSatelliteDescription(int satID)
{
	// Format: NORAD (SATCAT) ID, description
	const QMap<int, QString> descriptions = {
		// TRANSLATORS: Satellite description. "Hubble" is a person's name.
		{ 20580, N_("The Hubble Space Telescope") },
		// TRANSLATORS: Satellite description.
		{ 25544, N_("The International Space Station") },
		// TRANSLATORS: Satellite description.
		{ 25867, N_("The Chandra X-ray Observatory") },
		// TRANSLATORS: Satellite description.
		{ 25989, N_("X-ray Multi-Mirror Mission") },
		// TRANSLATORS: Satellite description.
		{ 27370, N_("Reuven Ramaty High Energy Solar Spectroscopic Imager") },
		// TRANSLATORS: Satellite description.
		{ 27540, N_("International Gamma-Ray Astrophysics Laboratory") },
		// TRANSLATORS: Satellite description.
		{ 27843, N_("The Microvariability and Oscillations of Stars telescope") },
		// TRANSLATORS: Satellite description.
		{ 28485, N_("Neil Gehrels Swift Observatory (Swift Gamma-Ray Burst Explorer)") },
		// TRANSLATORS: Satellite description.
		{ 31135, N_("Astro‐Rivelatore Gamma a Immagini Leggero") },
		// TRANSLATORS: Satellite description.
		{ 33053, N_("Fermi Gamma-ray Space Telescope") },
		// TRANSLATORS: Satellite description.
		{ 36119, N_("Wide-field Infrared Survey Explorer") },
		// TRANSLATORS: Satellite description.
		{ 36577, N_("Interplanetary Kite-craft Accelerated by Radiation Of the Sun") },
		// TRANSLATORS: Satellite description.
		{ 37755, N_("The russian space radio telescope RadioAstron") },
		// TRANSLATORS: Satellite description.
		{ 38358, N_("Nuclear Spectroscopic Telescope Array") },
		// TRANSLATORS: Satellite description.
		{ 39089, N_("Near Earth Object Surveillance Satellite") },
		// TRANSLATORS: Satellite description.
		{ 39197, N_("The Interface Region Imaging Spectrograph") },
		// TRANSLATORS: Satellite description.
		{ 39253, N_("The Spectroscopic Planet Observatory for Recognition of Interaction of Atmosphere") },
		// TRANSLATORS: Satellite description.
		{ 41173, N_("The Dark Matter Particle Explorer") },
		// TRANSLATORS: Satellite description.
		{ 42758, N_("Hard X-ray Modulation Telescope") },
		// TRANSLATORS: Satellite description.
		{ 43020, N_("Arcsecond Space Telescope Enabling Research in Astrophysics") },
		// TRANSLATORS: Satellite description.
		{ 43435, N_("Transiting Exoplanet Survey Satellite") },
		// TRANSLATORS: Satellite description.
		{ 44432, N_("Spectrum-X-Gamma") },
		// TRANSLATORS: Satellite description.
		{ 44874, N_("Characterising Exoplanets Satellite") },
		// TRANSLATORS: Satellite description.
		{ 48274, N_("Tiangong space station (Chinese large modular space station)") },
		// TRANSLATORS: Satellite description.
		{ 49954, N_("Imaging X-ray Polarimetry Explorer") },
		// TRANSLATORS: Satellite description. "James Webb" is a person's name.
		{ 50463, N_("James Webb Space Telescope") }
	};
	return descriptions.value(satID, QString());
}

QPair<double, double> Satellites::getStdMagRCS(const TleData& tleData)
{
	QPair<double, double> result;
	double stdMag = 99., RCS = -1.;
	int sid = tleData.id.toInt();
	if (qsMagList.contains(sid))
		stdMag = qsMagList[sid];
	if (rcsList.contains(sid))
		RCS = rcsList[sid];

	// special case: chinese space station / CSS (TIANHE1)
	if (sid==48274 && stdMag > 90.)
		stdMag = 0.87; // see details: http://www.satobs.org/seesat/Aug-2022/0030.html

	// special case: starlink satellites; details: http://satobs.org/seesat/Apr-2020/0174.html
	if (!qsMagList.contains(sid) && !rcsList.contains(sid) && tleData.name.startsWith("STARLINK"))
	{
		RCS = 22.68; // Starlink's solar array is 8.1 x 2.8 metres.
		// Source: Anthony Mallama. Starlink Satellite Brightness -- Characterized From 100,000 Visible Light Magnitudes; https://arxiv.org/abs/2111.09735
		if (tleData.name.contains("VISORSAT", Qt::CaseInsensitive))
			stdMag = 7.21; // stdMag=6.84 previously: https://arxiv.org/abs/2109.07345
		else
			stdMag = 5.89;
	}

	// special case: oneweb satellites
	// Source: Anthony Mallama. OneWeb Satellite Brightness -- Characterized From 80,000 Visible Light Magnitudes; https://arxiv.org/pdf/2203.05513.pdf
	if (!qsMagList.contains(sid) && tleData.name.startsWith("ONEWEB"))
		stdMag = 7.05;

	result.first	= stdMag;
	result.second	= RCS;
	return result;
}

QList<CommLink> Satellites::getCommunicationData(const QString &id)
{
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat->initialized && sat->getID() == id)
			return sat->comms;
	}
	return QList<CommLink>();
}

QList<CommLink> Satellites::getCommunicationData(const TleData& tleData)
{
	QList<CommLink> comms;

	// Communication data for individual satellites
	QVariantMap communications = satComms.value(tleData.id.toInt(), QVariantMap());
	if (!communications.isEmpty())
	{
		for (const auto& comm : communications.value("comms").toList())
		{
			CommLink c;
			QVariantMap commMap = comm.toMap();
			c.frequency = commMap.value("frequency").toDouble();
			c.description = commMap.value("description").toString();
			if (commMap.contains("modulation")) // can be empty
				c.modulation = commMap.value("modulation").toString();
			comms.append(c);
		}
	}

	// Communication data for groups of satellites
	const QMap<QString, QString> startsWith = {
		{ "GPS",		"gps" },
		{ "BEIDOU",	"beidou" },
		{ "IRNSS",	"irnss" },
		{ "ORBCOMM",	"orbcomm" },
		{ "TEVEL",	"tevel" },
		{ "QZS",		"qzss" },
		{ "FORMOSAT",	"formosat" },
		{ "FOSSASAT",	"fossasat"},
		{ "NETSAT",	"netsat" },
		{ "GONETS-M",	"gonets" },
		{ "SOYUZ-MS",	"soyuz-ms" },
		{ "PROGRESS-MS","progress-ms" },
		{ "IRIDIUM",	"iridium" },
		{ "STARLINK",	"starlink" },
		{ "NOAA",	"noaa" },
		{ "METEOR 1",	"meteor-1" },
		{ "METEOR 3",	"meteor-2" },
		{ "METEOR 2",	"meteor-3" },
		{ "METEOR M",	"meteor-m" },
		{ "METEOR-M",	"meteor-m" },
		{ "METOP",	"metop" },
		{ "BEESAT",	"beesat" },
		{ "UMBRA",	"umbra" },
		{ "BLACKJACK",	"blackjack" },
		{ "S-NET",	"s-net" },
		{ "ION SCV",	"ion-scv" },
		{ "ASTROCAST-",	"astrocast" },
		{ "VR3X",	"vr3x" },
		{ "RASSVET",	"rassvet" },
		{ "PICO-1A",	"pico-1a" },
		{ "GLOBALSTAR",	"globalstar" },
		{ "STRATOSAT",	"stratosat" },
		{ "COSMO-SKYMED", "cosmo-skymed" },
		{ "QIANFAN",	"qianfan" },
		{ "HULIANWANG",	"hulianwang" },
		{ "KUIPER",	"kuiper" },
		{ "YAMAL",	"yamal" }
	};

	QStringList groups;
	for (auto& satgr: startsWith.keys())
	{
		if (tleData.name.startsWith(satgr))
			groups << startsWith.value(satgr);
	}

	if (tleData.name.startsWith("COSMOS") && tleData.name.contains("("))
		groups << "glonass";

	if (tleData.name.startsWith("GSAT") && (tleData.name.contains("PRN") || tleData.name.contains("GALILEO")))
		groups << "galileo";

	for (const auto& name : std::as_const(groups))
	{
		communications.clear();
		communications = groupComms.value(name, QVariantMap());
		if (!communications.isEmpty())
		{
			for (const auto& comm : communications.value("comms").toList())
			{
				CommLink c;
				QVariantMap commMap = comm.toMap();
				c.frequency = commMap.value("frequency").toDouble();
				c.description = commMap.value("description").toString();
				if (commMap.contains("modulation")) // can be empty
					c.modulation = commMap.value("modulation").toString();
				comms.append(c);
			}
		}
	}

	return comms;
}

QStringList Satellites::guessGroups(const TleData& tleData)
{
	QStringList satGroups;
	// Special case: ISS
	if (tleData.id == "25544" || tleData.id == "49044")
	{
		satGroups.append("stations");
		satGroups.append("scientific");
		satGroups.append("amateur");
		satGroups.append("visual");
		satGroups.append("tdrss");
	}

	// Guessing the groups from the names of satellites
	if (tleData.name.startsWith("STARLINK"))
	{
		satGroups.append("starlink");
		satGroups.append("communications");
	}
	if (tleData.name.startsWith("IRIDIUM"))
	{
		QStringList d = tleData.name.split(" ");
		if (d.at(1).toInt()>=100)
			satGroups.append("iridium-NEXT");
		else
			satGroups.append("iridium");
		satGroups.append("communications");
	}
	if (tleData.name.startsWith("FLOCK") || tleData.name.startsWith("SKYSAT"))
		satGroups.append("earth resources");
	if (tleData.name.startsWith("ONEWEB"))
	{
		satGroups.append("oneweb");
		satGroups.append("communications");
	}
	if (tleData.name.startsWith("LEMUR"))
	{
		satGroups.append("spire");
		satGroups.append("earth resources");
	}
	if (tleData.name.startsWith("GPS"))
	{
		satGroups.append("gps");
		satGroups.append("gnss");
		satGroups.append("navigation");
	}
	if (tleData.name.startsWith("IRNSS"))
	{
		satGroups.append("irnss");
		satGroups.append("navigation");
	}
	if (tleData.name.startsWith("QZS"))
	{
		satGroups.append("qzss");
	}
	if (tleData.name.startsWith("TDRS"))
	{
		satGroups.append("tdrss");
		satGroups.append("communications");
		satGroups.append("geostationary");
	}
	if (tleData.name.startsWith("BEIDOU"))
	{
		satGroups.append("beidou");
		satGroups.append("gnss");
		satGroups.append("navigation");
	}
	if (tleData.name.startsWith("COSMOS"))
	{
		satGroups.append("cosmos");
		if (tleData.name.contains("("))
		{
			satGroups.append("glonass");
			satGroups.append("gnss");
			satGroups.append("navigation");
		}
	}
	if (tleData.name.startsWith("GSAT") && (tleData.name.contains("PRN") || tleData.name.contains("GALILEO")))
	{
		satGroups.append("galileo");
		satGroups.append("gnss");
		satGroups.append("navigation");
	}
	if (tleData.name.startsWith("GONETS-M") || tleData.name.startsWith("INTELSAT") || tleData.name.startsWith("GLOBALSTAR") || tleData.name.startsWith("ORBCOMM") || tleData.name.startsWith("GORIZONT") || tleData.name.startsWith("RADUGA") || tleData.name.startsWith("MOLNIYA") || tleData.name.startsWith("DIRECTV") || tleData.name.startsWith("CHINASAT") || tleData.name.startsWith("YAMAL"))
	{
		QString satName = tleData.name.split(" ").at(0).toLower();
		if (satName.contains("-"))
			satName = satName.split("-").at(0);
		satGroups.append(satName);
		satGroups.append("communications");
		if (satName.startsWith("INTELSAT") || satName.startsWith("RADUGA") || satName.startsWith("GORIZONT") || satName.startsWith("DIRECTV") || satName.startsWith("CHINASAT") || satName.startsWith("YAMAL"))
			satGroups.append("geostationary");
		if (satName.startsWith("INTELSAT") || satName.startsWith("DIRECTV") || satName.startsWith("YAMAL"))
			satGroups.append("tv");
	}
	if (tleData.name.contains(" DEB"))
		satGroups.append("debris");
	if (tleData.name.startsWith("SOYUZ-MS"))
		satGroups.append("crewed");
	if (tleData.name.startsWith("PROGRESS-MS") || tleData.name.startsWith("CYGNUS NG"))
		satGroups.append("resupply");
	if (tleData.name.startsWith("QIANFAN"))
	{
		satGroups.append("qianfan");
		satGroups.append("communications");
		satGroups.append("scientific");
	}
	if (tleData.name.startsWith("HULIANWANG"))
	{
		satGroups.append("hulianwang");
		satGroups.append("communications");
	}
	if (tleData.name.startsWith("KUIPER"))
	{
		satGroups.append("kuiper");
		satGroups.append("communications");
	}

	// Guessing the groups from CelesTrak's groups (a "supergroups")
	if (tleData.sourceURL.contains("celestrak.org", Qt::CaseInsensitive))
	{
		// add groups, based on CelesTrak's groups
		QString groupName;
		if (tleData.sourceURL.contains(".txt", Qt::CaseInsensitive))
			groupName = QUrl(tleData.sourceURL).fileName().toLower().replace(".txt", "");
		else
		{
			// New format of source: https://celestrak.org/NORAD/documentation/gp-data-formats.php
			groupName = QUrl(tleData.sourceURL).query().toLower().split("&").filter("group=").join("").replace("group=", "");
		}
		groupName.remove("gp.php");
		if (!satGroups.contains(groupName) && !groupName.isEmpty())
			satGroups.append(groupName);

		// add "supergroups", based on CelesTrak's groups
		QStringList superGroup = satSuperGroupsMap.values(groupName);
		if (!superGroup.isEmpty())
		{
			for (int i=0; i<superGroup.size(); i++)
			{
				QString groupId = superGroup.at(i).toLocal8Bit().constData();
				if (!satGroups.contains(groupId))
					satGroups.append(groupId);
			}
		}
	}

	return satGroups;
}

void Satellites::add(const TleDataList& newSatellites)
{
	if (satelliteListModel)
		satelliteListModel->beginSatellitesChange();
	
	int numAdded = 0;
	for (const auto& tleSet : newSatellites)
	{
		if (add(tleSet))
		{
			numAdded++;
		}
	}
	if (numAdded > 0)
		std::sort(satellites.begin(), satellites.end());
	refreshStationComplexes();
	
	if (satelliteListModel)
		satelliteListModel->endSatellitesChange();
	
	qDebug() << "[Satellites] "
		 << newSatellites.count() << "satellites proposed for addition, "
		 << numAdded << " added, "
		 << satellites.count() << " total after the operation.";
}

void Satellites::remove(const QStringList& idList)
{
	if (satelliteListModel)
		satelliteListModel->beginSatellitesChange();
	
	removeWithoutModelReset(idList);

	if (satelliteListModel)
		satelliteListModel->endSatellitesChange();
}

int Satellites::removeWithoutModelReset(const QStringList& idList)
{
	StelObjectMgr* objMgr = GETSTELMODULE(StelObjectMgr);
	int numRemoved = 0;
	for (int i = 0; i < satellites.size(); i++)
	{
		const SatelliteP& sat = satellites.at(i);
		if (idList.contains(sat->id))
		{
			QList<StelObjectP> selected = objMgr->getSelectedObject("Satellite");
			if (selected.contains(sat.staticCast<StelObject>()))
				objMgr->unSelect();

			qDebug() << "Satellite removed:" << sat->id << sat->name;
			satellites.removeAt(i);
			i--; //Compensate for the change in the array's indexing
			numRemoved++;
		}
	}
	// As the satellite list is kept sorted, no need for re-sorting.
	if (numRemoved > 0)
		refreshStationComplexes();

	qDebug() << "[Satellites] "
		 << idList.count() << "satellites proposed for removal, "
		 << numRemoved << " removed, "
		 << satellites.count() << " remain.";
	return numRemoved;
}

int Satellites::getSecondsToUpdate(void)
{
	QDateTime nextUpdate = lastUpdate.first.addSecs(updateFrequencyHours * 3600);
	if (nextAutomaticUpdateAttempt.isValid() && nextAutomaticUpdateAttempt > nextUpdate)
		nextUpdate = nextAutomaticUpdateAttempt;
	return QDateTime::currentDateTime().secsTo(nextUpdate);
}

void Satellites::setTleSources(const QStringList &tleSources)
{
	updateUrls = tleSources;
	saveTleSources(updateUrls);
}

void Satellites::saveTleSources(const QStringList& urls)
{
	QSettings* conf = StelApp::getInstance().getSettings();
	conf->beginGroup("Satellites");

	// clear old source list
	conf->remove("tle_sources");

	int index = 0;
	conf->beginWriteArray("tle_sources");
	for (auto url : urls)
	{
		conf->setArrayIndex(index++);
		if (url.startsWith("1,"))
		{
			conf->setValue("add_new", true);
			url.remove(0, 2);
		}
		else if (url.startsWith("0,"))
			url.remove(0, 2);
		conf->setValue("url", url);
	}
	conf->endArray();

	conf->endGroup();
}

bool Satellites::getFlagLabelsVisible()
{
	return Satellite::showLabels;
}

void Satellites::setUpdatesEnabled(bool enabled)
{
#ifdef STELLARIUM_OHOS_OFFLINE
	Q_UNUSED(enabled)
	if (updatesEnabled)
	{
		updatesEnabled = false;
		emit updatesEnabledChanged(false);
		emit settingsChanged();
	}
	return;
#else
	if (enabled != updatesEnabled)
	{
		updatesEnabled = enabled;
		emit settingsChanged();
		emit updatesEnabledChanged(enabled);
	}
#endif
}

void Satellites::setAutoAddEnabled(bool enabled)
{
	if (autoAddEnabled != enabled)
	{
		autoAddEnabled = enabled;
		emit autoAddEnabledChanged(enabled);
		emit settingsChanged();
	}
}

void Satellites::setAutoRemoveEnabled(bool enabled)
{
	if (autoRemoveEnabled != enabled)
	{
		autoRemoveEnabled = enabled;
		emit autoRemoveEnabledChanged(enabled);
		emit settingsChanged();
	}
}

void Satellites::setAutoDisplayEnabled(bool enabled)
{
	if (autoDisplayEnabled != enabled)
	{
		autoDisplayEnabled = enabled;
		emit autoDisplayEnabledChanged(enabled);
		emit settingsChanged();
	}
}

bool Satellites::getFlagIconicMode()
{
	return Satellite::iconicModeFlag;
}

void Satellites::setFlagIconicMode(bool b)
{
	if (Satellite::iconicModeFlag != b)
	{
		Satellite::iconicModeFlag = b;
		emit settingsChanged();
		emit flagIconicModeChanged(b);
	}
}

bool Satellites::getFlagHideInvisible()
{
	return Satellite::hideInvisibleSatellitesFlag;
}

void Satellites::setFlagHideInvisible(bool b)
{
	if (Satellite::hideInvisibleSatellitesFlag != b)
	{
		Satellite::hideInvisibleSatellitesFlag = b;
		emit settingsChanged();
		emit flagHideInvisibleChanged(b);
	}
}

bool Satellites::getFlagShowDebris()
{
	return Satellite::showDebrisFlag;
}

void Satellites::setFlagShowDebris(bool b)
{
	if (Satellite::showDebrisFlag != b)
	{
		Satellite::showDebrisFlag = b;
		emit settingsChanged();
		emit flagShowDebrisChanged(b);
	}
}

bool Satellites::getFlagColoredInvisible()
{
	return Satellite::coloredInvisibleSatellitesFlag;
}

void Satellites::setFlagColoredInvisible(bool b)
{
	if (Satellite::coloredInvisibleSatellitesFlag != b)
	{
		Satellite::coloredInvisibleSatellitesFlag = b;
		emit settingsChanged();
		emit flagColoredInvisibleChanged(b);
	}
}

void Satellites::setFlagHintsVisible(bool b)
{
	if (hintFader != b)
	{
		hintFader = b;
		emit settingsChanged(); // GZ IS THIS REQUIRED/USEFUL??
		emit flagHintsVisibleChanged(b);
		emit StelApp::getInstance().getCore()->updateSearchLists();
	}
}

void Satellites::setFlagLabelsVisible(bool b)
{
	if (Satellite::showLabels != b)
	{
		Satellite::showLabels = b;
		emit settingsChanged(); // GZ IS THIS REQUIRED/USEFUL??
		emit flagLabelsVisibleChanged(b);
	}
}

void Satellites::setFlagUmbraVisible(bool b)
{
	if (flagUmbraVisible != b)
	{
		flagUmbraVisible = b;
		emit settingsChanged(); // GZ IS THIS REQUIRED/USEFUL??
		emit flagUmbraVisibleChanged(b);
	}
}

void Satellites::setFlagUmbraAtFixedAltitude(bool b)
{
	if (flagUmbraAtFixedAltitude != b)
	{
		flagUmbraAtFixedAltitude = b;
		emit settingsChanged(); // GZ IS THIS REQUIRED/USEFUL??
		emit flagUmbraAtFixedAltitudeChanged(b);
	}
}

void Satellites::setUmbraColor(const Vec3f &c)
{
	umbraColor = c;
	emit umbraColorChanged(c);
}

void Satellites::setUmbraAltitude(double d)
{
	fixedUmbraAltitude = d;
	emit umbraAltitudeChanged(d);
}

void Satellites::setFlagPenumbraVisible(bool b)
{
	if (flagPenumbraVisible != b)
	{
		flagPenumbraVisible = b;
		emit settingsChanged(); // GZ IS THIS REQUIRED/USEFUL??
		emit flagPenumbraVisibleChanged(b);
	}
}

void Satellites::setPenumbraColor(const Vec3f &c)
{
	penumbraColor = c;
	emit penumbraColorChanged(c);
}

void Satellites::setFlagCFKnownStdMagnitude(bool b)
{
	if (Satellite::flagCFKnownStdMagnitude != b)
	{
		Satellite::flagCFKnownStdMagnitude = b;
		emit customFilterChanged();
		emit flagCFKnownStdMagnitudeChanged(b);
	}
}

void Satellites::setFlagCFApogee(bool b)
{
	if (Satellite::flagCFApogee != b)
	{
		Satellite::flagCFApogee = b;
		emit customFilterChanged();
		emit flagCFApogeeChanged(b);
	}
}

void Satellites::setMinCFApogee(double v)
{
	Satellite::minCFApogee = v;
	emit customFilterChanged();
	emit minCFApogeeChanged(v);
}

void Satellites::setMaxCFApogee(double v)
{
	Satellite::maxCFApogee = v;
	emit customFilterChanged();
	emit maxCFApogeeChanged(v);
}

void Satellites::setFlagCFPerigee(bool b)
{
	if (Satellite::flagCFPerigee != b)
	{
		Satellite::flagCFPerigee = b;
		emit customFilterChanged();
		emit flagCFPerigeeChanged(b);
	}
}

void Satellites::setMinCFPerigee(double v)
{
	Satellite::minCFPerigee = v;
	emit customFilterChanged();
	emit minCFPerigeeChanged(v);
}

void Satellites::setMaxCFPerigee(double v)
{
	Satellite::maxCFPerigee = v;
	emit customFilterChanged();
	emit maxCFPerigeeChanged(v);
}

void Satellites::setFlagVFAltitude(bool b)
{
	if (Satellite::flagVFAltitude != b)
	{
		Satellite::flagVFAltitude = b;
		emit flagVFAltitudeChanged(b);
	}
}

void Satellites::setMinVFAltitude(double v)
{
	Satellite::minVFAltitude = v;
	emit minVFAltitudeChanged(v);
}

void Satellites::setMaxVFAltitude(double v)
{
	Satellite::maxVFAltitude = v;
	emit maxVFAltitudeChanged(v);
}

void Satellites::setFlagVFMagnitude(bool b)
{
	if (Satellite::flagVFMagnitude != b)
	{
		Satellite::flagVFMagnitude = b;
		emit flagVFMagnitudeChanged(b);
	}
}

void Satellites::setMinVFMagnitude(double v)
{
	Satellite::minVFMagnitude = v;
	emit minVFMagnitudeChanged(v);
}

void Satellites::setMaxVFMagnitude(double v)
{
	Satellite::maxVFMagnitude = v;
	emit maxVFMagnitudeChanged(v);
}

void Satellites::setFlagCFEccentricity(bool b)
{
	if (Satellite::flagCFEccentricity != b)
	{
		Satellite::flagCFEccentricity = b;
		emit customFilterChanged();
		emit flagCFEccentricityChanged(b);
	}
}

void Satellites::setMinCFEccentricity(double v)
{
	Satellite::minCFEccentricity = v;
	emit customFilterChanged();
	emit minCFEccentricityChanged(v);
}

void Satellites::setMaxCFEccentricity(double v)
{
	Satellite::maxCFEccentricity = v;
	emit customFilterChanged();
	emit maxCFEccentricityChanged(v);
}

void Satellites::setFlagCFPeriod(bool b)
{
	if (Satellite::flagCFPeriod != b)
	{
		Satellite::flagCFPeriod = b;
		emit customFilterChanged();
		emit flagCFPeriodChanged(b);
	}
}

void Satellites::setMinCFPeriod(double v)
{
	Satellite::minCFPeriod = v;
	emit customFilterChanged();
	emit minCFPeriodChanged(v);
}

void Satellites::setMaxCFPeriod(double v)
{
	Satellite::maxCFPeriod = v;
	emit customFilterChanged();
	emit maxCFPeriodChanged(v);
}

void Satellites::setFlagCFInclination(bool b)
{
	if (Satellite::flagCFInclination != b)
	{
		Satellite::flagCFInclination = b;
		emit customFilterChanged();
		emit flagCFInclinationChanged(b);
	}
}

void Satellites::setMinCFInclination(double v)
{
	Satellite::minCFInclination = v;
	emit customFilterChanged();
	emit minCFInclinationChanged(v);
}

void Satellites::setMaxCFInclination(double v)
{
	Satellite::maxCFInclination = v;
	emit customFilterChanged();
	emit maxCFInclinationChanged(v);
}

void Satellites::setFlagCFRCS(bool b)
{
	if (Satellite::flagCFRCS != b)
	{
		Satellite::flagCFRCS = b;
		emit customFilterChanged();
		emit flagCFRCSChanged(b);
	}
}

void Satellites::setMinCFRCS(double v)
{
	Satellite::minCFRCS = v;
	emit customFilterChanged();
	emit minCFRCSChanged(v);
}

void Satellites::setMaxCFRCS(double v)
{
	Satellite::maxCFRCS = v;
	emit customFilterChanged();
	emit maxCFRCSChanged(v);
}

void Satellites::setLabelFontSize(int size)
{
	if (labelFontSize != size)
	{
		labelFontSize = size;
		emit labelFontSizeChanged(size);
		emit settingsChanged();
	}
}

void Satellites::setOrbitLineSegments(int s)
{
	if (s != Satellite::orbitLineSegments)
	{
		Satellite::orbitLineSegments=s;
		emit orbitLineSegmentsChanged(s);
		recalculateOrbitLines();
	}
}

void Satellites::setOrbitLineFadeSegments(int s)
{
	if (s != Satellite::orbitLineFadeSegments)
	{
		Satellite::orbitLineFadeSegments=s;
		emit orbitLineFadeSegmentsChanged(s);
		recalculateOrbitLines();
	}
}

void Satellites::setOrbitLineThickness(int s)
{
	if (s != Satellite::orbitLineThickness)
	{
		Satellite::orbitLineThickness=s;
		emit orbitLineThicknessChanged(s);
		recalculateOrbitLines();
	}
}

void Satellites::setOrbitLineSegmentDuration(int s)
{
	if (s != Satellite::orbitLineSegmentDuration)
	{
		Satellite::orbitLineSegmentDuration=s;
		emit orbitLineSegmentDurationChanged(s);
		recalculateOrbitLines();
	}
}

void Satellites::setTleEpochAgeDays(int age)
{
	if (age != Satellite::tleEpochAge)
	{
		Satellite::tleEpochAge=age;
		emit tleEpochAgeDaysChanged(age);
	}
}

void Satellites::setUpdateFrequencyHours(int hours)
{
	hours = qMax(2, hours); // Since 2026, Celestrak requires 2-hour minimum!

	if (updateFrequencyHours != hours)
	{
		updateFrequencyHours = hours;
		emit updateFrequencyHoursChanged(hours);
		emit settingsChanged();
	}
}

void Satellites::checkForUpdate(void)
{
#if defined(STELLARIUM_OHOS_OFFLINE)
	// 离线包不联网；联网包按 update_frequency_hours 自动刷新（默认 72 小时）。
	return;
#else
	if (updatesEnabled && (updateState != Updating)
	    && (!nextAutomaticUpdateAttempt.isValid() || nextAutomaticUpdateAttempt <= QDateTime::currentDateTime())
	    && (lastUpdate.first.addSecs(updateFrequencyHours * 3600) <= QDateTime::currentDateTime()))
	{
		scheduledUpdate = true;
		updateFromOnlineSources();
		scheduledUpdate = false;
	}
	else if (updatesEnabled && !metadataRefreshInFlight)
	{
		// Keep OEM (3h TTL) and SATCAT/docking enrichment (6h TTL) fresh during long sessions
		// even when the TLE update interval is 72h; memory-gated to check local mtime at most every 30 min.
		const QDateTime nowUtc = QDateTime::currentDateTimeUtc();
		if (!lastMetadataPollCheckUtc.isValid() || lastMetadataPollCheckUtc.secsTo(nowUtc) >= 1800)
		{
			lastMetadataPollCheckUtc = nowUtc;
			refreshOnlineMetadata(false);
		}
	}
#endif
}

void Satellites::disableHttp2ForCelestrak(QNetworkRequest& request)
{
	const QString host = request.url().host();
	if (host != QLatin1String("celestrak.org") && host != QLatin1String("www.celestrak.org") &&
	    host != QLatin1String("celestrak.com") && host != QLatin1String("www.celestrak.com"))
		return;

	qDebug() << "[Satellites] Disabling the use of HTTP/2 for Celestrak";
	// Use Qt's HTTP/1.1 queue to limit concurrent CelesTrak downloads
	// and prevent "the stream is no longer needed" errors.
#if QT_VERSION < QT_VERSION_CHECK(5, 15, 0)
	request.setAttribute(QNetworkRequest::HTTP2AllowedAttribute, false);
#else
	request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
#endif
}

// This is called from saveDownloadedUpdate() when a reply contains an error.
// 2026: Celestrak is very picky and bans users who update too often. We must show their errors.
// See https://celestrak.org/NORAD/documentation/gp-data-formats.php#update
void Satellites::handleErrorReply(QNetworkReply* reply)
{
	const int httpCode = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
	const QString urlStr = reply->url().toDisplayString();
	const bool isCelestrak = urlStr.startsWith("https://celestrak.org/NORAD/elements/gp.php", Qt::CaseInsensitive);
	QString message = QString(q_("This source of satellite orbital elements has replied:") +
			" " + reply->url().toString(QUrl::RemoveUserInfo) + ". " + q_("Error") +
			" " + QString(qt_getEnumName(reply->error())) + ": " + reply->errorString() +
			" " + q_("You may have to fix a bad URL (e.g. 'reset to defaults')."));
	if (QList<int>({301, 401, 403, 404, 500}).contains(httpCode) && isCelestrak)
	{
		message.append(" " + q_("This warning is from Celestrak: you MUST wait 2 hours before retrying, else you may be banned from Celestrak!") +
			                 " " + q_("See logfile for more details."));

		qWarning() << "[Satellites] download problem. Please see https://celestrak.org/NORAD/documentation/gp-data-formats.php";
	}
	if (showDownloadErrorWarningBox)
	{
		// deactivate this panel for this update cycle.
		showDownloadErrorWarningBox = false;
#if defined(__OHOS__)
		// HarmonyOS has no blocking Qt message boxes on this path; surface the failure in logs
		// and through updateStateChanged()/mirror status instead.
		qWarning().noquote() << "[Satellites]" << message;
#else
		QMessageBox::warning(&StelMainView::getInstance(), q_("Please read carefully!"), message, QMessageBox::Ok);
#endif
	}
}

void Satellites::updateFromOnlineSources()
{
#ifdef STELLARIUM_OHOS_OFFLINE
	qWarning() << "[Satellites] Online TLE updates are unavailable in the HarmonyOS offline build.";
	emit updateStateChanged(OtherError);
	return;
#else
	weHadAnErrorDuringLastUpdate = false;
	showDownloadErrorWarningBox = true;
	if (updateState != Updating)
	{
		nextAutomaticUpdateAttempt = QDateTime::currentDateTime().addSecs(30 * 60);
		QSettings* settings = StelApp::getInstance().getSettings();
		settings->setValue("Satellites/next_automatic_update_attempt", nextAutomaticUpdateAttempt.toString(Qt::ISODate));
		settings->sync();
	}
	// never update TLE's for any date before Oct 4, 1957, 19:28:34GMT ;-)
	if (StelApp::getInstance().getCore()->getJD()<2436116.3115)
	{
		updateState = OtherError;
		emit updateStateChanged(updateState);
		return;
	}

	if (updateState==Satellites::Updating)
	{
		qWarning() << "[Satellites] Internet update already in progress!";
		return;
	}
	else
	{
		qDebug() << "[Satellites] starting Internet update...";
	}

	// Setting lastUpdate should be done only when the update is finished. -BM

	// TODO: Perhaps tie the emptiness of updateUrls to updatesEnabled... --BM
	if (updateUrls.isEmpty())
	{
		qWarning() << "[Satellites] update failed."
		           << "No update sources are defined!";
		
		updateState = OtherError;
		emit updateStateChanged(OtherError);
		emit tleUpdateComplete(0, satellites.count(), 0, 0, 0);
		return;
	}

	updateState = Satellites::Updating;
	emit updateStateChanged(updateState);
	refreshOnlineMetadata(!scheduledUpdate);
	updateSources.clear();
	numberDownloadsComplete = 0;

	if (!scheduledUpdate)
	{
		if (progressBar==nullptr)
			progressBar = StelApp::getInstance().addProgressBar();
		progressBar->setValue(0);
		progressBar->setRange(0, updateUrls.size());
		progressBar->setFormat(QString("%1 %v/%m").arg(q_("Loading TLE")));
	}

	const bool mirrorAccel = isSatelliteMirrorAccelerationEnabled();
	for (auto url : std::as_const(updateUrls))
	{
		TleSource source;
		source.file = nullptr;
		source.addNew = false;
		if (url.startsWith("1,"))
		{
			// Also prevents inconsistent behaviour if the user toggles the flag
			// while an update is in progress.
			source.addNew = autoAddEnabled;
			url.remove(0, 2);
		}
		else if (url.startsWith("0,"))
			url.remove(0, 2);
		
		source.url.setUrl(url);
		if (!source.url.isValid() || source.url.isRelative() || source.url.isEmpty())
		{
			updateSources.clear();
			if (progressBar) StelApp::getInstance().removeProgressBar(progressBar);
			progressBar = nullptr;
			updateState = OtherError;
			emit updateStateChanged(updateState);
			return;
		}
		if (mirrorAccel)
			source.url = resolveSatelliteMirrorUrl(source.url);
		updateSources.append(source);
	}
	bool needsManifest = false;
	for (const TleSource& source : std::as_const(updateSources))
		needsManifest = needsManifest || isSatelliteMirror(source.url);
	if (needsManifest)
	{
		QNetworkRequest request(QUrl(QStringLiteral("https://skyinstrument.cn/v1/manifest.json")));
		request.setTransferTimeout(15000);
		request.setRawHeader("User-Agent", StelUtils::getUserAgentString().toUtf8());
		request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
		request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
		request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
		request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
		request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
		QNetworkReply* reply = downloadMgr->get(request);
		reply->setProperty("satelliteManifest", true);
		reply->setProperty("satelliteScheduledUpdate", scheduledUpdate);
		reply->setReadBufferSize(satelliteManifestMaxBytes + 1);
		connect(reply, &QNetworkReply::readyRead, reply, [reply]() {
			QByteArray payload = reply->property("manifestPayload").toByteArray();
			payload.append(reply->read(satelliteManifestMaxBytes + 1 - payload.size()));
			reply->setProperty("manifestPayload", payload);
			if (payload.size() > satelliteManifestMaxBytes) reply->abort();
		});
		connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 received, qint64 total) {
			if (received > satelliteManifestMaxBytes || total > satelliteManifestMaxBytes) reply->abort();
		});
		QTimer::singleShot(15000, reply, [reply]() { if (!reply->isFinished()) reply->abort(); });
	}
	else
	{
		saveMirrorSummary();
		startSourceDownloads();
	}
#endif
}

void Satellites::saveMirrorSummary()
{
	QString status;
	QStringList staleSources, unavailableSources;
	for (const TleSource& source : std::as_const(updateSources))
	{
		if (source.mirrorStatus.isEmpty()) continue;
		if (status.isEmpty()) status = QStringLiteral("fresh");
		if (source.mirrorStatus == QStringLiteral("stale")) staleSources.append(source.url.toString(QUrl::RemoveUserInfo));
		if (source.mirrorStatus == QStringLiteral("unavailable")) unavailableSources.append(source.url.toString(QUrl::RemoveUserInfo));
	}
	staleSources.removeDuplicates();
	unavailableSources.removeDuplicates();
	if (!staleSources.isEmpty()) status = QStringLiteral("stale");
	if (!unavailableSources.isEmpty()) status = QStringLiteral("unavailable");
	QSettings* settings = StelApp::getInstance().getSettings();
	settings->setValue("Satellites/mirror_status", status);
	settings->setValue("Satellites/mirror_stale_sources", QString::fromUtf8(QJsonDocument(QJsonArray::fromStringList(staleSources)).toJson(QJsonDocument::Compact)).replace(QLatin1Char('#'), QStringLiteral("\\u0023")));
	settings->setValue("Satellites/mirror_unavailable_sources", QString::fromUtf8(QJsonDocument(QJsonArray::fromStringList(unavailableSources)).toJson(QJsonDocument::Compact)).replace(QLatin1Char('#'), QStringLiteral("\\u0023")));
	if (status.isEmpty()) settings->setValue("Satellites/mirror_checked_at", QString());
	settings->sync();
}

void Satellites::startSourceDownloads()
{
	nextDownloadIndex = 0;
	activeDownloadCount = 0;
	pumpSourceDownloads();
	finishDownloadBatch();
}

void Satellites::pumpSourceDownloads()
{
	// Keep at most 6 concurrent HTTP requests in flight so per-request
	// timeouts do not burn down while queued behind 40+ mirror files.
	static constexpr int maxConcurrentDownloads = 6;
	while (activeDownloadCount < maxConcurrentDownloads && nextDownloadIndex < updateSources.size())
	{
		const int index = nextDownloadIndex++;
		const TleSource& source = updateSources.at(index);
		if (source.mirrorStatus == QStringLiteral("unavailable") || source.skippedUnchanged)
		{
			++numberDownloadsComplete;
			continue;
		}
		QNetworkRequest request(source.url);
		request.setTransferTimeout(30000);
		request.setRawHeader("User-Agent", StelUtils::getUserAgentString().toUtf8());
		disableHttp2ForCelestrak(request);
		if (!source.mirrorStatus.isEmpty())
		{
			request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
			request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
			request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
			request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
		}
		QNetworkReply* reply = downloadMgr->get(request);
		reply->setProperty("satelliteSourceIndex", index);
		++activeDownloadCount;
		connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 received, qint64 total) {
			if (received > satelliteUpdateMaxBytes || total > satelliteUpdateMaxBytes) reply->abort();
		});
		QTimer::singleShot(60000, reply, [reply]() { if (!reply->isFinished()) reply->abort(); });
	}
}

void Satellites::saveDownloadedUpdate(QNetworkReply* reply)
{
	reply->deleteLater();
	if (reply->property("satelliteManifest").toBool())
	{
		QByteArray payload = reply->property("manifestPayload").toByteArray();
		payload.append(reply->read(satelliteManifestMaxBytes + 1 - payload.size()));
		if (reply->error() != QNetworkReply::NoError || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 200) payload.clear();
		const QDateTime now = QDateTime::currentDateTimeUtc();
		applySatelliteManifest(payload, updateSources, now);
		if (reply->property("satelliteScheduledUpdate").toBool())
		{
			const QHash<QString, QByteArray> cachedHashes = loadCachedSatelliteMirrorSha256();
			for (TleSource& source : updateSources)
			{
				if (!source.mirrorSha256.isEmpty()
					&& (source.mirrorStatus == QStringLiteral("fresh") || source.mirrorStatus == QStringLiteral("stale"))
					&& cachedHashes.value(source.url.path()) == source.mirrorSha256)
				{
					source.skippedUnchanged = true;
				}
			}
		}
		StelApp::getInstance().getSettings()->setValue("Satellites/mirror_checked_at", now.toString(Qt::ISODateWithMs));
		saveMirrorSummary();
		startSourceDownloads();
		return;
	}
	bool indexOk = false;
	const int sourceIndex = reply->property("satelliteSourceIndex").toInt(&indexOk);
	if (!indexOk || sourceIndex < 0 || sourceIndex >= updateSources.size()) return;
	TleSource& source = updateSources[sourceIndex];
	QByteArray fd;
	if (reply->bytesAvailable() <= satelliteUpdateMaxBytes) fd = reply->readAll();
	const bool mirrorValid = satelliteMirrorPayloadValid(source, fd)
		&& (source.mirrorStatus.isEmpty() || reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200);
	if (!mirrorValid && reply->error() == QNetworkReply::NoError)
		qWarning() << "[Satellites] Mirror response rejected: HTTP status, byte count or SHA256 does not match the manifest.";
	// check the download worked, and save the data to file if this is the case.
	if (reply->error() == QNetworkReply::NoError && !fd.isEmpty() && mirrorValid)
	{
		// download completed successfully.
		QString name = QString("tle%1.txt").arg(numberDownloadsComplete);
		QString path = dataDir.absoluteFilePath(name);
		// QFile as a child object to the plugin to ease memory management
		QFile* tmpFile = new QFile(path, this);
		if (tmpFile->exists())
			tmpFile->remove();

		if (tmpFile->open(QIODevice::WriteOnly))
		{
			// qWarning() << "[Satellites] Processing an URL:" << reply->url().toString();
			if (reply->url().toString().contains(".zip", Qt::CaseInsensitive))
				fd = unzipData(fd);
			const bool written = !fd.isEmpty() && tmpFile->write(fd) == fd.size() && tmpFile->flush();
			tmpFile->close();
			
			if (written)
			{
				source.file = tmpFile;
				tmpFile = nullptr;
			}
			if (tmpFile) // Something strange just happened...
				delete tmpFile; // ...so we have to clean.
		}
		else
		{
			qWarning() << "[Satellites] cannot save update file:"
			           << tmpFile->error()
			           << tmpFile->errorString();
			delete tmpFile;
		}
	}
	else
	{
		qWarning().nospace() << "[Satellites] FAILED to download " << reply->url().toString(QUrl::RemoveUserInfo) << ". Error " << reply->error() << ": " << reply->errorString();
		weHadAnErrorDuringLastUpdate = true;
		if (reply->error() != QNetworkReply::NoError)
			handleErrorReply(reply);
	}

	if (!source.file && !source.mirrorStatus.isEmpty()) source.mirrorStatus = QStringLiteral("unavailable");
	if (activeDownloadCount > 0) --activeDownloadCount;
	numberDownloadsComplete++;
	pumpSourceDownloads();
	finishDownloadBatch();
}

void Satellites::finishDownloadBatch()
{
	if (progressBar)
		progressBar->setValue(numberDownloadsComplete);

	// Check if all files have been downloaded.
	// TODO: It's better to keep track of the network requests themselves. --BM
	if (numberDownloadsComplete < updateSources.size())
		return;

	if (progressBar)
	{
		StelApp::getInstance().removeProgressBar(progressBar);
		progressBar = nullptr;
	}

	// All files have been downloaded, finish the update
	TleDataHash newData;
	bool complete = !updateSources.isEmpty();
	int skippedUnchangedCount = 0;
	QHash<QString, QByteArray> cachedHashes = loadCachedSatelliteMirrorSha256();
	bool hashesDirty = false;
	for (int i = 0; i < updateSources.count(); i++)
	{
		if (updateSources[i].skippedUnchanged)
		{
			++skippedUnchangedCount;
			continue;
		}
		if (!updateSources[i].mirrorStatus.isEmpty() && updateSources[i].mirrorStatus != QStringLiteral("fresh")) complete = false;
		if (!updateSources[i].file)
		{
			complete = false;
			weHadAnErrorDuringLastUpdate = true;
			continue;
		}
		if (updateSources[i].file->open(QFile::ReadOnly|QFile::Text))
		{
			parseDataFile(*updateSources[i].file, newData, updateSources[i].addNew, updateSources[i].url.toString(QUrl::None));
			const bool parsedOk = updateSources[i].file->property("tleParseComplete").toBool();
			complete = parsedOk && complete;
			if (!parsedOk)
				weHadAnErrorDuringLastUpdate = true;
			if (!parsedOk && !updateSources[i].mirrorStatus.isEmpty())
				updateSources[i].mirrorStatus = QStringLiteral("unavailable");
			else if (parsedOk && !updateSources[i].mirrorSha256.isEmpty())
			{
				if (cachedHashes.value(updateSources[i].url.path()) != updateSources[i].mirrorSha256)
				{
					cachedHashes.insert(updateSources[i].url.path(), updateSources[i].mirrorSha256);
					hashesDirty = true;
				}
			}
			updateSources[i].file->close();
		}
		else
		{
			complete = false;
			weHadAnErrorDuringLastUpdate = true;
			if (!updateSources[i].mirrorStatus.isEmpty()) updateSources[i].mirrorStatus = QStringLiteral("unavailable");
		}
		updateSources[i].file->remove();
		delete updateSources[i].file;
		updateSources[i].file = nullptr;
	}
	if (hashesDirty)
		saveCachedSatelliteMirrorSha256(cachedHashes);
	saveMirrorSummary();
	updateSources.clear();
	if (!newData.isEmpty())
	{
		updateSatellites(newData, complete);
	}
	else if (skippedUnchangedCount > 0)
	{
		updateState = CompleteNoUpdates;
		emit updateStateChanged(updateState);
		emit tleUpdateComplete(0, satellites.count(), 0, 0, 0);
	}
	else
	{
		updateState = DownloadError;
		emit updateStateChanged(updateState);
	}
	// and re-arm the Celestrak warning panel
	showDownloadErrorWarningBox = true;
}

void Satellites::updateObserverLocation(const StelLocation &loc)
{
	Q_UNUSED(loc)
	forceFullUpdate = true;
	motionTrailActivity = 0.0;
	motionTrailIdleSec = 0.0;
	smoothedTimeVelSecPerSec = 0.0;
	timeStepIdleSec = 0.0;
	gSatWrapper::resetObserverCache();
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat)
		{
			sat->clearMotionTrail();
			sat->recalculateOrbitLines();
		}
	}
}

void Satellites::setFlagOrbitLines(bool b)
{
	Satellite::orbitLinesFlag = b;
}

bool Satellites::getFlagOrbitLines()
{
	return Satellite::orbitLinesFlag;
}

void Satellites::setFlagMarkerLayer(bool b)
{
	if (Satellite::markerLayerEnabled == b)
		return;
	Satellite::markerLayerEnabled = b;
	emit flagMarkerLayerChanged(b);
}

void Satellites::setFlagStationComplexes(bool b)
{
	if (Satellite::stationComplexesEnabled == b)
		return;
	Satellite::stationComplexesEnabled = b;
	refreshStationComplexes();
	emit flagStationComplexesChanged(b);
}

void Satellites::recalculateOrbitLines(void)
{
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat->initialized && sat->displayed && sat->shouldDisplayOrbit())
			sat->recalculateOrbitLines();
	}
}

void Satellites::displayMessage(const QString& message, const QString &hexColor)
{
	messageIDs << GETSTELMODULE(LabelMgr)->labelScreen(message, 30, 30 + (20*messageIDs.count()), true, 16, hexColor, false, 9000);
}


void Satellites::saveCatalog(const QString &path)
{
	if (!saveDataMap(createDataMap(), path))
	{
		updateState = OtherError;
		emit updateStateChanged(updateState);
	}
}

void Satellites::updateFromFiles(const QStringList &paths, bool deleteFiles)
{
	if (updateState == Updating) return;
	updateState = Updating;
	emit updateStateChanged(updateState);
	// Container for the new data.
	TleDataHash newTleSets;
	bool complete = !paths.isEmpty();
	for (const auto& tleFilePath : paths)
	{
		QFile tleFile(tleFilePath);
		if (tleFile.open(QIODevice::ReadOnly|QIODevice::Text))
		{
			parseDataFile(tleFile, newTleSets, true);
			complete = tleFile.property("tleParseComplete").toBool() && complete;
			tleFile.close();
		}
		else complete = false;
	}	
	if (!complete)
	{
		updateState = OtherError;
		emit updateStateChanged(updateState);
		return;
	}
	weHadAnErrorDuringLastUpdate = false; // reset, assuming a case when an online update has failed, and user calls update from local files instead.
	updateSatellites(newTleSets);
	if (deleteFiles && (updateState == CompleteUpdates || updateState == CompleteNoUpdates))
		for (const QString& path : paths) QFile::remove(path);
}

void Satellites::updateSatellites(TleDataHash& newTleSets, bool complete)
{
	if (newTleSets.isEmpty())
	{
		updateState = OtherError;
		emit updateStateChanged(updateState);
		return;
	}
	const QDateTime refreshedAt = QDateTime::currentDateTimeUtc();
	QVariantMap candidate = createDataMap();
	QVariantMap records = candidate.value("satellites").toMap();
	QList<SatelliteP> additions;
	QSet<QString> changedIds;
	int updatedCount = 0;
	int addedCount = 0;
	int missingCount = 0;
	for (const auto& sat : std::as_const(satellites))
		if (!sat->userDefined && !newTleSets.contains(sat->id)) ++missingCount;
	for (auto entry = newTleSets.constBegin(); entry != newTleSets.constEnd(); ++entry)
	{
		const TleData& data = entry.value();
		const bool existing = records.contains(entry.key());
		QVariantMap record = records.value(entry.key()).toMap();
		if (record.value("userDefined").toBool() || (!existing && !data.addThis)) continue;
		if (data.id != entry.key() || data.name.isEmpty() || data.first.isEmpty() || data.second.isEmpty())
		{
			updateState = OtherError;
			emit updateStateChanged(updateState);
			return;
		}
		if (existing && satelliteTleEpoch(data.first) <= satelliteTleEpoch(record.value("tle1").toString())) continue;
		const bool changed = !existing || record.value("tle1").toString() != data.first
			|| record.value("tle2").toString() != data.second || record.value("name").toString() != data.name
			|| record.value("status", Satellite::StatusUnknown).toInt() != data.status;
		if (!changed) continue;
		record["name"] = data.name;
		record["tle1"] = data.first;
		record["tle2"] = data.second;
		record["status"] = data.status;
		record["lastUpdated"] = refreshedAt.toString(Qt::ISODate);
		if (!existing)
		{
			record["visible"] = autoDisplayEnabled;
			record["orbitVisible"] = false;
			record["hintColor"] = QVariantList{defaultHintColor[0], defaultHintColor[1], defaultHintColor[2]};
			record["groups"] = guessGroups(data);
			record["description"] = getSatelliteDescription(data.id.toInt());
		}
		QStringList recordGroups = record.value("groups").toStringList();
		recordGroups.removeAll("non-operational");
		if (data.status == Satellite::StatusNonoperational) recordGroups.append("non-operational");
		record["groups"] = recordGroups;
		const QPair<double, double> photometry = getStdMagRCS(data);
		if (photometry.first < 99.) record["stdMag"] = photometry.first;
		if (photometry.second > 0.) record["rcs"] = photometry.second;
		const QList<CommLink> communications = getCommunicationData(data);
		if (!communications.isEmpty())
		{
			QVariantList links;
			for (const CommLink& link : communications)
			{
				QVariantMap item;
				item["frequency"] = link.frequency;
				item["modulation"] = link.modulation;
				item["description"] = link.description;
				links.append(item);
			}
			record["comms"] = links;
		}
		if (!existing)
		{
			SatelliteP added(new Satellite(data.id, record));
			if (!added->initialized)
			{
				updateState = OtherError;
				emit updateStateChanged(updateState);
				return;
			}
			additions.append(added);
		}
		records[entry.key()] = record;
		changedIds.insert(entry.key());
		if (existing) ++updatedCount;
		else ++addedCount;
	}
	candidate["satellites"] = records;
	if ((updatedCount > 0 || addedCount > 0) && !saveDataMap(candidate))
	{
		updateState = OtherError;
		emit updateStateChanged(updateState);
		return;
	}
	if (satelliteListModel) satelliteListModel->beginSatellitesChange();
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat->userDefined || !changedIds.contains(sat->id)) continue;
		const QVariantMap record = records.value(sat->id).toMap();
		const TleData& data = newTleSets[sat->id];
		if (sat->tleElements.first != data.first || sat->tleElements.second != data.second)
			sat->setNewTleElements(data.first, data.second);
		sat->name = data.name;
		sat->status = data.status;
		sat->lastUpdated = QDateTime::fromString(record.value("lastUpdated").toString(), Qt::ISODate);
		sat->stdMag = record.value("stdMag", sat->stdMag).toDouble();
		sat->RCS = record.value("rcs", sat->RCS).toDouble();
		const QList<CommLink> communications = getCommunicationData(data);
		if (!communications.isEmpty()) sat->comms = communications;
		sat->groups.clear();
		for (const QString& group : record.value("groups").toStringList()) sat->groups.insert(group);
		groups.unite(sat->groups);
	}
	for (const SatelliteP& added : std::as_const(additions))
	{
		satellites.append(added);
		added->setNew();
		groups.unite(added->groups);
	}
	if (addedCount) std::sort(satellites.begin(), satellites.end());
	refreshStationComplexes();
	if (satelliteListModel) satelliteListModel->endSatellitesChange();
	markLastUpdate();
	updateState = updatedCount > 0 || addedCount > 0 ? CompleteUpdates : CompleteNoUpdates;
	if (!complete) updateState = CompletePartial;
	emit updateStateChanged(updateState);
	emit tleUpdateComplete(updatedCount, satellites.count(), addedCount, missingCount, 0);
	weHadAnErrorDuringLastUpdate = false; // reset for next update cycle
}


static bool parseSatelliteCsvLine(const QString& line, QStringList& fields)
{
	fields.clear();
	QString field;
	bool quoted = false;
	bool closedQuote = false;
	for (int index = 0; index < line.size(); ++index)
	{
		const QChar character = line[index];
		if (quoted)
		{
			if (character == QLatin1Char('"'))
			{
				if (index + 1 < line.size() && line[index + 1] == QLatin1Char('"'))
				{
					field += character;
					++index;
				}
				else
				{
					quoted = false;
					closedQuote = true;
				}
			}
			else field += character;
		}
		else if (character == QLatin1Char(','))
		{
			fields.append(field);
			field.clear();
			closedQuote = false;
		}
		else if (character == QLatin1Char('"'))
		{
			if (!field.isEmpty() || closedQuote) return false;
			quoted = true;
		}
		else
		{
			if (closedQuote) return false;
			field += character;
		}
	}
	if (quoted) return false;
	fields.append(field);
	return true;
}

bool Satellites::parseDataFile(QFile& openFile, TleDataHash& tleList, bool addFlagValue, const QString &tleURL)
{
	openFile.setProperty("tleParseComplete", false);
	if (!openFile.isOpen() || !openFile.isReadable() || openFile.size() > satelliteUpdateMaxBytes) return false;
	TleDataHash parsed;
	QString line = QString::fromUtf8(openFile.readLine(4097));
	if (line.startsWith(QChar(0xFEFF))) line.remove(0, 1);
	if (line.contains("invalid query", Qt::CaseInsensitive) || line.contains("error", Qt::CaseInsensitive))
		qWarning() << "[Satellites] Skipping parsing file" << openFile.fileName() << "due error:" << line;
	else
	{
		openFile.setProperty("tleParseComplete", true);
		QStringList firstLineEntries;
		const bool csvHeaderValid = parseSatelliteCsvLine(line.trimmed(), firstLineEntries);
		if (firstLineEntries.contains(L1S("ARG_OF_PERICENTER")) &&
		    firstLineEntries.contains(L1S("MEAN_MOTION_DDOT")))
		{
			// Two rather long names from the CSV header are present,
			// we must be handling a CSV file rather than TLE.
			if (!csvHeaderValid) openFile.setProperty("tleParseComplete", false);
			else parseCsvFile(openFile, firstLineEntries, parsed, addFlagValue, tleURL);
		}
		else
		{
			if (!openFile.seek(0)) openFile.setProperty("tleParseComplete", false);
			else parseTleFile(openFile, parsed, addFlagValue, tleURL);
		}	
	}
	if (parsed.isEmpty() || openFile.error() != QFileDevice::NoError)
		openFile.setProperty("tleParseComplete", false);
	if (!openFile.property("tleParseComplete").toBool()) return false;
	for (auto entry = parsed.constBegin(); entry != parsed.constEnd(); ++entry)
		mergeSatelliteTle(tleList, entry.value());
	return true;
}

bool Satellites::parseTleFile(QFile& openFile, TleDataHash& tleList, bool addFlagValue, const QString &tleURL)
{
	if (!openFile.isOpen() || !openFile.isReadable())
		return false;
	
	// Code mostly re-used from updateFromFiles()
	int lineNumber = 0;
	TleData lastData{};
	lastData.status = Satellite::StatusUnknown;
	bool parsedElements = false;

	// Celestrak's "status code" list
	const QMap<QString, Satellite::OptStatus> satOpStatusMap = {
		{ "+", Satellite::StatusOperational },
		{ "-", Satellite::StatusNonoperational },
		{ "P", Satellite::StatusPartiallyOperational },
		{ "B", Satellite::StatusStandby },
		{ "S", Satellite::StatusSpare },
		{ "X", Satellite::StatusExtendedMission },
		{ "D", Satellite::StatusDecayed },
		{ "?", Satellite::StatusUnknown }
	};
	
	while (!openFile.atEnd())
	{
		QString line = QString::fromUtf8(openFile.readLine(4097)).trimmed();
		if (lineNumber == 0 && line.startsWith(QChar(0xFEFF))) line.remove(0, 1);
		if (line.size() > 4096) { openFile.setProperty("tleParseComplete", false); return parsedElements; }
		++lineNumber;
		if (line.isEmpty()) continue;
		if (line.length() < 65) // this is title line
		{
			if (!lastData.name.isEmpty() || !lastData.first.isEmpty()) openFile.setProperty("tleParseComplete", false);
			// New entry in the list, so reset all fields
			lastData = TleData();
			lastData.status = Satellite::StatusUnknown;
			lastData.addThis = addFlagValue;
			lastData.sourceURL = tleURL;
			
			// The thing in square brackets after the name is actually
			// Celestrak's "status code". Parse it!
			static const QRegularExpression statusRx("\\s*\\[(\\D{1})\\]\\s*$", QRegularExpression::InvertedGreedinessOption );
			QRegularExpressionMatch match;
			if (line.indexOf(statusRx, 0, &match)>-1)
				lastData.status = satOpStatusMap.value(match.captured(1).toUpper(), Satellite::StatusUnknown);

			//TODO: We need to think of some kind of escaping these
			//characters in the JSON parser. --BM
			static const QRegularExpression statusCodeRx("\\s*\\[([^\\]])*\\]\\s*$");
			line.replace(statusCodeRx,"");  // remove "status code" from name
			static const QRegularExpression reL0("^[0] ");
			line.replace(reL0,"");  // remove "leading zero" from name (example: TLE from )
			lastData.name = line.trimmed(); // remove "extra spaces" from name
		}
		else
		{
			// TODO: Yet another place suitable for a standard TLE regex. --BM
			static const QRegularExpression reL1("^1 .*");
			static const QRegularExpression reL2("^2 .*");
			if (reL1.match(line).hasMatch())
			{
				if (!lastData.first.isEmpty()) openFile.setProperty("tleParseComplete", false);
				lastData.first = line;
				lastData.addThis = addFlagValue;
				lastData.sourceURL = tleURL;
				if (lastData.name.isEmpty()) lastData.name = "NORAD " + line.mid(2, 5);
			}
			else if (reL2.match(line).hasMatch())
			{
				lastData.second = line;
				if (!tlePairValid(lastData.first, lastData.second))
				{
					openFile.setProperty("tleParseComplete", false);
					return parsedElements;
				}
				// The Satellite Catalogue Number is the second number
				// on the second line.
				QString id = getSatIdFromLine2(line);
				if (id.isEmpty())
				{
					openFile.setProperty("tleParseComplete", false);
					qDebug() << "[Satellites] failed to extract SatId from \"" << line << "\"";
					continue;
				}
				lastData.id = id;
				
				if (id.toInt()>=100000)
				{
					// Let's use hook for TLE data with Alpha-5 propagator as for CSV data
					lastData.first.replace(2, 5, "00000");
					lastData.second.replace(2, 5, "00000");
				}
				
				// This is the second line and there will be no more,
				// so if everything is OK, save the elements.
				if (!lastData.name.isEmpty() && !lastData.first.isEmpty())
				{
					parsedElements = true;
					mergeSatelliteTle(tleList, lastData);
				}
				lastData = TleData();
				lastData.status = Satellite::StatusUnknown;
			}
			else
			{
				openFile.setProperty("tleParseComplete", false);
				qWarning().nospace() << "[Satellites] unprocessed line " << lineNumber << " in file "
					<< QDir::toNativeSeparators(openFile.fileName()) << ": " << line;
			}
		}
	}
	if (!lastData.name.isEmpty() || !lastData.first.isEmpty()) openFile.setProperty("tleParseComplete", false);
	return parsedElements;
}

bool Satellites::parseCsvFile(QFile& openFile, const QStringList& headerEntries, TleDataHash& tleList,
                              bool addFlagValue, const QString &tleURL)
{
	if (!openFile.isOpen() || !openFile.isReadable())
		return false;

	int OBJECT_NAME = -1;
	int OBJECT_ID = -1;
	int EPOCH = -1;
	int MEAN_MOTION = -1;
	int ECCENTRICITY = -1;
	int INCLINATION = -1;
	int RA_OF_ASC_NODE = -1;
	int ARG_OF_PERICENTER = -1;
	int MEAN_ANOMALY = -1;
	int EPHEMERIS_TYPE = -1;
	int CLASSIFICATION_TYPE = -1;
	int NORAD_CAT_ID = -1;
	int ELEMENT_SET_NO = -1;
	int REV_AT_EPOCH = -1;
	int BSTAR = -1;
	int MEAN_MOTION_DOT = -1;
	int MEAN_MOTION_DDOT = -1;
	const auto warn = [&openFile,&tleURL,&headerEntries](const QString& what, const QString& why, const QStringList& lineEntries)
	{
		openFile.setProperty("tleParseComplete", false);
		qWarning().noquote().nospace() << what << " in " << tleURL << ": " << why;
		qWarning() << "Header entries:" << headerEntries;
		if (!lineEntries.isEmpty())
			qWarning() << "Line entries:" << lineEntries;
	};
	for (int idx = 0; idx < headerEntries.size(); ++idx)
	{
		const auto& name = headerEntries[idx];
		if (name == L1S("OBJECT_NAME")) OBJECT_NAME = idx;
		if (name == L1S("OBJECT_ID")) OBJECT_ID = idx;
		if (name == L1S("EPOCH")) EPOCH = idx;
		if (name == L1S("MEAN_MOTION")) MEAN_MOTION = idx;
		if (name == L1S("ECCENTRICITY")) ECCENTRICITY = idx;
		if (name == L1S("INCLINATION")) INCLINATION = idx;
		if (name == L1S("RA_OF_ASC_NODE")) RA_OF_ASC_NODE = idx;
		if (name == L1S("ARG_OF_PERICENTER")) ARG_OF_PERICENTER = idx;
		if (name == L1S("MEAN_ANOMALY")) MEAN_ANOMALY = idx;
		if (name == L1S("EPHEMERIS_TYPE")) EPHEMERIS_TYPE = idx;
		if (name == L1S("CLASSIFICATION_TYPE")) CLASSIFICATION_TYPE = idx;
		if (name == L1S("NORAD_CAT_ID")) NORAD_CAT_ID = idx;
		if (name == L1S("ELEMENT_SET_NO")) ELEMENT_SET_NO = idx;
		if (name == L1S("REV_AT_EPOCH")) REV_AT_EPOCH = idx;
		if (name == L1S("BSTAR")) BSTAR = idx;
		if (name == L1S("MEAN_MOTION_DOT")) MEAN_MOTION_DOT = idx;
		if (name == L1S("MEAN_MOTION_DDOT")) MEAN_MOTION_DDOT = idx;
	}
	if (OBJECT_NAME < 0 || OBJECT_ID < 0 || EPOCH < 0 ||
	    MEAN_MOTION < 0 || ECCENTRICITY < 0 || INCLINATION < 0 ||
	    RA_OF_ASC_NODE < 0 || ARG_OF_PERICENTER < 0 || MEAN_ANOMALY < 0 ||
	    EPHEMERIS_TYPE < 0 || CLASSIFICATION_TYPE < 0 || NORAD_CAT_ID < 0 ||
	    ELEMENT_SET_NO < 0 || REV_AT_EPOCH < 0 || BSTAR < 0 ||
	    MEAN_MOTION_DOT < 0 || MEAN_MOTION_DDOT < 0)
	{
		warn("Bad satellite CSV header", "not all required fields are present", {});
		return false;
	}

	bool parsedElements = false;
	while (!openFile.atEnd())
	{
		const QString line = QString::fromUtf8(openFile.readLine(4097)).trimmed();
		if (line.size() > 4096) { openFile.setProperty("tleParseComplete", false); return parsedElements; }
		if (line.isEmpty()) continue;
		QStringList lineEntries;
		if (!parseSatelliteCsvLine(line, lineEntries))
		{
			warn("Bad CSV line", "invalid quoting", lineEntries);
			continue;
		}
		const auto warnAboutLine = [&warn, &lineEntries](const QString& what, const QString& why)
		{
			warn(what, why, lineEntries);
		};
		if (lineEntries.size() != headerEntries.size())
		{
			warnAboutLine("Bad CSV line",
			              QString("number of entries %1  doesn't match number of header entries %2")
			                      .arg(lineEntries.size()).arg(headerEntries.size()));
			continue;
		}
		TleData data{};
		data.addThis = addFlagValue;
		data.sourceURL = tleURL;
		data.name = lineEntries[OBJECT_NAME];
		bool ok = false;
		data.id = lineEntries[NORAD_CAT_ID];
		const uint noradId = data.id.toUInt(&ok);
		if (!ok || noradId == 0 || data.name.trimmed().isEmpty())
		{
			warnAboutLine("Bad CSV line", "failed to parse NORAD id of the object");
			continue;
		}
		data.id = QString::number(noradId);

		// Now generate a TLE from the CSV fields, except the NORAD id
		// will be zeroed out, because it may be longer than 5 digits.
		SatCsvEntry entry;
		bool mmOK = false, eccOK = false, incOK = false, raaOK = false, aopOK = false, maOK = false;
		bool etOK = false, esnOK = false, raeOK = false, bsOK = false, mmdOK = false, mmddOK = false;
		entry.object_id           = lineEntries[OBJECT_ID].trimmed();
		entry.epoch               = lineEntries[EPOCH].trimmed();
		entry.mean_motion         = lineEntries[MEAN_MOTION].trimmed().toDouble(&mmOK);
		entry.eccentricity        = lineEntries[ECCENTRICITY].trimmed().toDouble(&eccOK);
		entry.inclination         = lineEntries[INCLINATION].trimmed().toDouble(&incOK);
		entry.ra_of_asc_node      = lineEntries[RA_OF_ASC_NODE].trimmed().toDouble(&raaOK);
		entry.arg_of_pericenter   = lineEntries[ARG_OF_PERICENTER].trimmed().toDouble(&aopOK);
		entry.mean_anomaly        = lineEntries[MEAN_ANOMALY].trimmed().toDouble(&maOK);
		entry.ephemeris_type      = lineEntries[EPHEMERIS_TYPE].trimmed().toUInt(&etOK);
		entry.classification_type = lineEntries[CLASSIFICATION_TYPE].trimmed();
		entry.element_set_no      = lineEntries[ELEMENT_SET_NO].trimmed().toUInt(&esnOK);
		entry.rev_at_epoch        = lineEntries[REV_AT_EPOCH].trimmed().toUInt(&raeOK);
		entry.bstar               = lineEntries[BSTAR].trimmed().toDouble(&bsOK);
		entry.mean_motion_dot     = lineEntries[MEAN_MOTION_DOT].trimmed().toDouble(&mmdOK);
		entry.mean_motion_ddot    = lineEntries[MEAN_MOTION_DDOT].trimmed().toDouble(&mmddOK);
		if (!(mmOK && eccOK && incOK && raaOK && aopOK && maOK && etOK && esnOK && raeOK && bsOK && mmdOK && mmddOK))
		{
			warnAboutLine("Bad CSV line", "not all numbers are parsable");
			continue;
		}
		if (!std::isfinite(entry.bstar) || !std::isfinite(entry.mean_motion_dot) || !std::isfinite(entry.mean_motion_ddot)
			|| !std::isfinite(entry.mean_motion) || !std::isfinite(entry.eccentricity) || !std::isfinite(entry.inclination)
			|| !std::isfinite(entry.ra_of_asc_node) || !std::isfinite(entry.arg_of_pericenter) || !std::isfinite(entry.mean_anomaly)
			|| entry.ra_of_asc_node < 0 || entry.ra_of_asc_node >= 360 || entry.arg_of_pericenter < 0 || entry.arg_of_pericenter >= 360
			|| entry.mean_anomaly < 0 || entry.mean_anomaly >= 360)
		{
			warnAboutLine("Bad CSV orbit", "non-finite or out-of-range elements");
			continue;
		}

		data.first = generateTleLine1(entry, warnAboutLine);
		if (data.first.isEmpty()) continue;

		data.second = generateTleLine2(entry, warnAboutLine);
		if (data.second.isEmpty()) continue;
		if (!tlePairValid(data.first, data.second))
		{
			warnAboutLine("Bad CSV orbit", "generated elements are invalid");
			continue;
		}

		parsedElements = true;
		mergeSatelliteTle(tleList, data);
	}
	return parsedElements;
}

QString Satellites::decodeSatIDFromAlpha5(QString& satId)
{
	const QMap<QString, QString> alpha5 = {
	        { "A", "10" }, { "B", "11" }, { "C", "12" }, { "D", "13" }, { "E", "14" }, { "F", "15" }, { "G", "16" }, { "H", "17" },
	        { "J", "18" }, { "K", "19" }, { "L", "20" }, { "M", "21" }, { "N", "22" }, { "P", "23" }, { "Q", "24" }, { "R", "25" },
	        { "S", "26" }, { "T", "27" }, { "U", "28" }, { "V", "29" }, { "W", "30" }, { "X", "31" }, { "Y", "32" }, { "Z", "33" }
	};

	// Decoding Alpha-5 Propagator (compatible with CSV)
	static const QRegularExpression a5Rx("^[A-Z]\\B");
	QRegularExpressionMatch alpha5Match=a5Rx.match(satId);
	if (alpha5Match.hasMatch())
	{
		QString chr = alpha5Match.captured(0);
		satId.replace(chr, alpha5.value(chr));
	}
	
	return satId;
}

QString Satellites::getSatIdFromLine2(const QString& line)
{
	if (line.isEmpty() || line.size()<10)
		return QString();
	
	QString id = line.mid(2, 5).trimmed();

	// Strip any leading zeros as they should be unique ints as strings.
	static const QRegularExpression re("^[0]*\\B");
	id.remove(re);

	// Check wrong chars of Alpha-5 Propagator
	static const QRegularExpression rx("^[OI]\\B");
	QRegularExpressionMatch wrongMatch = rx.match(id);
	if (wrongMatch.hasMatch())
		return QString();

	// Decoding Alpha-5 Propagator (compatible with CSV)
	id = decodeSatIDFromAlpha5(id);

	return id;
}

void Satellites::loadExtraData()
{
	// regular expression to find the comments and empty lines
	static const QRegularExpression commentRx("^(\\s*#.*|\\s*)$");

	// Details: https://github.com/Stellarium/stellarium-data/tree/master/satellites
	QFile satFile(":/satellites/satellites.dat");
	qsMagList.clear();
	rcsList.clear();

	if (satFile.open(QIODevice::ReadOnly))
	{
		QByteArray data = StelUtils::uncompress(satFile);
		satFile.close();

		QBuffer buf(&data);
		buf.open(QIODevice::ReadOnly);
		while (!buf.atEnd())
		{
			QString line = QString::fromUtf8(buf.readLine());

			// Skip comments
			if (commentRx.match(line).hasMatch())
				continue;

			QStringList list = line.split("\t");
			int noradID = list.at(0).trimmed().toInt();
			QString smag = list.at(1).trimmed();
			if (!smag.isEmpty())
				qsMagList.insert(noradID, smag.toDouble());

			QString srcs = list.at(2).trimmed();
			if (!srcs.isEmpty())
				rcsList.insert(noradID, srcs.toDouble());
		}
	}

	// Load compact CelesTrak SATCAT metadata (prefers live-refreshed cache, falls back to bundled)
	loadSatcatMeta();
	// Load recent launch vehicle / mission / operator enrichment (prefers live-refreshed cache, falls back to bundled)
	loadLaunchEnrichment();
	// Load space station docking / upcoming departure events (prefers live-refreshed cache, falls back to bundled)
	loadDockingEvents();
	// Load official space station CCSDS OEM high-precision ephemerides (local cache only, refreshed online after startup)
	loadStationOemCatalog();

	QFile commFile(":/satellites/communications.json");
	if (commFile.open(QFile::ReadOnly))
	{
		satComms.clear();
		groupComms.clear();
		QVariantMap commMap = StelJsonParser::parse(&commFile).toMap();
		commFile.close();

		// Communications data for individual satellites
		QVariantMap satellitesCommLink = commMap.value("satellites").toMap();
		QMap<QString, QVariant>::const_iterator cit=satellitesCommLink.constBegin();
		while (cit != satellitesCommLink.constEnd())
		{
			satComms.insert(cit.key().toInt(), cit.value().toMap());
			cit++;
		}
		// Communications data for groups of satellites
		QVariantMap groupsCommLink = commMap.value("groups").toMap();
		QMap<QString, QVariant>::const_iterator grit=groupsCommLink.constBegin();
		while (grit != groupsCommLink.constEnd())
		{
			groupComms.insert(grit.key(), grit.value().toMap());
			grit++;
		}
	}
}

void Satellites::loadSatcatMeta()
{
	const QString cachedPath = dataDir.absoluteFilePath(QStringLiteral("satcat_meta.dat"));
	const QStringList candidates = { cachedPath, QStringLiteral(":/satellites/satcat_meta.dat") };

	for (const QString& path : candidates)
	{
		QFile metaFile(path);
		if (!metaFile.open(QIODevice::ReadOnly))
			continue;
		const QByteArray data = StelUtils::uncompress(metaFile);
		metaFile.close();
		if (data.size() < 10000)
			continue;

		QHash<int, Satellite::SatcatEntry> parsed;
		parsed.reserve(38000);
		const char* ptr = data.constData();
		const char* end = ptr + data.size();
		while (ptr < end)
		{
			const char* nl = static_cast<const char*>(memchr(ptr, '\n', static_cast<size_t>(end - ptr)));
			const char* lineEnd = nl ? nl : end;
			if (lineEnd > ptr && *(lineEnd - 1) == '\r')
				--lineEnd;
			const QByteArray line = QByteArray::fromRawData(ptr, static_cast<int>(lineEnd - ptr));
			ptr = nl ? (nl + 1) : end;
			if (line.isEmpty() || line.at(0) == '#')
				continue;
			const QList<QByteArray> cols = line.split('\t');
			if (cols.size() < 2)
				continue;
			bool ok = false;
			const int noradID = cols.at(0).toInt(&ok);
			if (!ok || noradID <= 0)
				continue;
			Satellite::SatcatEntry entry;
			entry.ownerCode = QString::fromLatin1(cols.at(1));
			if (cols.size() > 2) entry.launchSiteCode = QString::fromLatin1(cols.at(2));
			if (cols.size() > 3) entry.objectType     = QString::fromLatin1(cols.at(3));
			if (cols.size() > 4) entry.launchDate     = QString::fromLatin1(cols.at(4));
			if (cols.size() > 5) entry.opsStatus      = QString::fromLatin1(cols.at(5));
			parsed.insert(noradID, entry);
		}
		if (parsed.size() >= 1000)
		{
			Satellite::satcatMeta = std::move(parsed);
			qInfo().noquote() << "[Satellites] loaded SATCAT metadata entries:" << Satellite::satcatMeta.size()
			                  << "from" << (path.startsWith(QLatin1Char(':')) ? QStringLiteral("bundled") : QStringLiteral("cache"));
			return;
		}
	}
}

void Satellites::loadLaunchEnrichment()
{
	const QString cachedPath = dataDir.absoluteFilePath(QStringLiteral("launch_enrichment.json"));
	const QStringList candidates = { cachedPath, QStringLiteral(":/satellites/launch_enrichment.json") };

	for (const QString& path : candidates)
	{
		QFile file(path);
		if (!file.open(QIODevice::ReadOnly))
			continue;
		const QByteArray raw = file.readAll();
		file.close();
		QJsonParseError err;
		const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
		if (err.error != QJsonParseError::NoError || !doc.isObject())
			continue;
		const QJsonObject byDateSite = doc.object().value(QStringLiteral("byDateSite")).toObject();
		if (byDateSite.isEmpty())
			continue;

		QHash<QString, Satellite::LaunchEnrichmentEntry> parsed;
		parsed.reserve(byDateSite.size());
		for (auto it = byDateSite.constBegin(); it != byDateSite.constEnd(); ++it)
		{
			const QJsonObject obj = it.value().toObject();
			Satellite::LaunchEnrichmentEntry entry;
			entry.vehicleZh  = obj.value(QStringLiteral("vehicle")).toString().trimmed();
			entry.vehicleEn  = obj.value(QStringLiteral("vehicleEn")).toString().trimmed();
			entry.mission    = obj.value(QStringLiteral("mission")).toString().trimmed();
			entry.operatorZh = obj.value(QStringLiteral("operator")).toString().trimmed();
			entry.operatorEn = obj.value(QStringLiteral("operatorEn")).toString().trimmed();
			if (!entry.vehicleZh.isEmpty() || !entry.vehicleEn.isEmpty() || !entry.mission.isEmpty() || !entry.operatorZh.isEmpty())
				parsed.insert(it.key(), entry);
		}
		if (!parsed.isEmpty())
		{
			Satellite::launchEnrichmentMap = std::move(parsed);
			qInfo().noquote() << "[Satellites] loaded launch enrichment entries:" << Satellite::launchEnrichmentMap.size()
			                  << "from" << (path.startsWith(QLatin1Char(':')) ? QStringLiteral("bundled") : QStringLiteral("cache"));
			return;
		}
	}
}

void Satellites::loadDockingEvents()
{
	const QString cachedPath = dataDir.absoluteFilePath(QStringLiteral("docking_events.json"));
	const QStringList candidates = { cachedPath, QStringLiteral(":/satellites/docking_events.json") };

	for (const QString& path : candidates)
	{
		QFile file(path);
		if (!file.open(QIODevice::ReadOnly))
			continue;
		const QByteArray raw = file.readAll();
		file.close();
		QJsonParseError err;
		const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
		if (err.error != QJsonParseError::NoError || !doc.isObject())
			continue;
		const QJsonArray events = doc.object().value(QStringLiteral("events")).toArray();
		if (!events.isEmpty())
		{
			Satellite::dockingEventsCache = events;
			qInfo().noquote() << "[Satellites] loaded docking events:" << events.size()
			                  << "from" << (path.startsWith(QLatin1Char(':')) ? QStringLiteral("bundled") : QStringLiteral("cache"));
			return;
		}
	}
}

void Satellites::rebuildEffectiveOemTracks()
{
	QHash<QString, StationOemTrackP> merged = serverOemTracks;
	for (auto it = userOemTracks.constBegin(); it != userOemTracks.constEnd(); ++it)
		merged.insert(it.key(), it.value()); // user-imported OEM always takes precedence over server mirror
	Satellite::stationOemTracks = std::move(merged);
	++oemCatalogEpoch;
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat)
			sat->applyExternalMetadata();
	}
	forceFullUpdate = true;
}

bool Satellites::saveUserOemCatalog() const
{
	const QString userPath = dataDir.absoluteFilePath(QStringLiteral("user_oem.json"));
	if (userOemTracks.isEmpty())
	{
		if (QFile::exists(userPath))
			QFile::remove(userPath);
		return true;
	}
	const QByteArray payload = StationOemEphemeris::serializeCatalogJson(userOemTracks);
	QSaveFile out(userPath);
	if (!out.open(QIODevice::WriteOnly))
		return false;
	if (out.write(payload) != payload.size())
		return false;
	return out.commit();
}

void Satellites::loadStationOemCatalog()
{
	const QString serverPath = dataDir.absoluteFilePath(QStringLiteral("stations_oem.json"));
	QFile serverFile(serverPath);
	if (serverFile.open(QIODevice::ReadOnly))
	{
		auto parsed = StationOemEphemeris::parseCatalogJson(serverFile.readAll());
		serverFile.close();
		if (!parsed.isEmpty())
			serverOemTracks = std::move(parsed);
	}

	const QString userPath = dataDir.absoluteFilePath(QStringLiteral("user_oem.json"));
	QFile userFile(userPath);
	if (userFile.open(QIODevice::ReadOnly))
	{
		auto parsedUser = StationOemEphemeris::parseCatalogJson(userFile.readAll());
		userFile.close();
		userOemTracks = std::move(parsedUser);
	}

	rebuildEffectiveOemTracks();
	if (!Satellite::stationOemTracks.isEmpty())
	{
		qInfo().noquote() << "[Satellites] loaded station OEM tracks:" << Satellite::stationOemTracks.size()
		                  << "keys:" << Satellite::stationOemTracks.keys().join(QLatin1Char(','))
		                  << "(user:" << userOemTracks.size() << "server:" << serverOemTracks.size() << ")";
	}
}

bool Satellites::importOemFromFile(const QString& filePath, const QString& explicitNoradId, QVariantMap& reportOut)
{
	reportOut.clear();
	const QFileInfo fi(filePath);
	if (!fi.exists() || !fi.isFile() || !fi.isReadable())
	{
		reportOut.insert(QStringLiteral("error"), QStringLiteral("无法读取所选 OEM 文件"));
		return false;
	}
	if (fi.size() <= 0 || fi.size() > 16 * 1024 * 1024)
	{
		reportOut.insert(QStringLiteral("error"), QStringLiteral("OEM 文件为空或超过 16 MB 上限"));
		return false;
	}
	QFile f(fi.absoluteFilePath());
	if (!f.open(QIODevice::ReadOnly))
	{
		reportOut.insert(QStringLiteral("error"), QStringLiteral("打开 OEM 文件失败"));
		return false;
	}
	const QByteArray rawBytes = f.readAll();
	f.close();

	StationOemParseResult parsed = StationOemEphemeris::parseRawOemBytes(rawBytes, fi.fileName());
	if (!parsed.ok || !parsed.track)
	{
		reportOut.insert(QStringLiteral("error"), parsed.error.isEmpty() ? QStringLiteral("OEM 文件解析失败") : parsed.error);
		return false;
	}

	// Resolve target satellite in catalog
	SatelliteP matchedSat;
	const QString cleanExplicit = explicitNoradId.trimmed();
	if (!cleanExplicit.isEmpty())
	{
		for (const auto& sat : std::as_const(satellites))
		{
			if (sat && sat->getCatalogNumberString() == cleanExplicit)
			{
				matchedSat = sat;
				break;
			}
		}
		if (!matchedSat)
		{
			reportOut.insert(QStringLiteral("error"),
				QStringLiteral("当前卫星目录中未找到 NORAD 编号 %1，请先导入对应 TLE 或检查编号").arg(cleanExplicit));
			return false;
		}
	}
	else
	{
		const QString objIdNorm = StationOemEphemeris::normalizeCosparId(parsed.track->objectId);
		const QString objNameUp = parsed.track->name.trimmed().toUpper();
		const QString fileUp = fi.fileName().toUpper();

		// 1) Known space station aliases
		QString aliasNorad;
		if (objIdNorm == QLatin1String("1998-067A") || objIdNorm == QLatin1String("25544")
		    || objNameUp == QLatin1String("ISS") || objNameUp.startsWith(QLatin1String("ISS ("))
		    || objNameUp == QLatin1String("ZARYA"))
		{
			aliasNorad = QStringLiteral("25544");
		}
		else if (objIdNorm == QLatin1String("2021-035A") || objIdNorm == QLatin1String("48274")
		    || objIdNorm == QLatin1String("CSS") || objNameUp == QLatin1String("KJZ")
		    || objNameUp == QLatin1String("CSS") || objNameUp.startsWith(QLatin1String("CSS ("))
		    || objNameUp.contains(QLatin1String("TIANHE")) || objNameUp.contains(QLatin1String("TIANGONG")))
		{
			aliasNorad = QStringLiteral("48274");
		}

		auto findByNorad = [&](const QString& nid) -> SatelliteP {
			for (const auto& sat : std::as_const(satellites))
			{
				if (sat && sat->getCatalogNumberString() == nid)
					return sat;
			}
			return SatelliteP();
		};

		if (!aliasNorad.isEmpty())
			matchedSat = findByNorad(aliasNorad);

		// 2) Match OBJECT_ID against NORAD ID or normalized COSPAR international designator
		if (!matchedSat && !objIdNorm.isEmpty())
		{
			matchedSat = findByNorad(objIdNorm);
			if (!matchedSat)
			{
				for (const auto& sat : std::as_const(satellites))
				{
					if (sat && StationOemEphemeris::normalizeCosparId(sat->getInternationalDesignator()) == objIdNorm)
					{
						matchedSat = sat;
						break;
					}
				}
			}
		}

		// 3) Match OBJECT_NAME against satellite English name (exact, then prefix)
		if (!matchedSat && !objNameUp.isEmpty())
		{
			for (const auto& sat : std::as_const(satellites))
			{
				if (sat && sat->getEnglishName().trimmed().toUpper() == objNameUp)
				{
					matchedSat = sat;
					break;
				}
			}
			if (!matchedSat && objNameUp.size() >= 3)
			{
				for (const auto& sat : std::as_const(satellites))
				{
					if (sat && sat->getEnglishName().trimmed().toUpper().startsWith(objNameUp))
					{
						matchedSat = sat;
						break;
					}
				}
			}
		}

		// 4) Filename NORAD / station hint fallback
		if (!matchedSat)
		{
			if (fileUp.contains(QLatin1String("CSS_OEM")) || fileUp.contains(QLatin1String("TIANHE")))
				matchedSat = findByNorad(QStringLiteral("48274"));
			else if (fileUp.contains(QLatin1String("ISS.OEM")) || fileUp.contains(QLatin1String("ISS_OEM")))
				matchedSat = findByNorad(QStringLiteral("25544"));
			else
			{
				static const QRegularExpression kNoradFileRe(QStringLiteral("(?:^|[^0-9])(\\d{5,6})(?:[^0-9]|$)"));
				const QRegularExpressionMatch m = kNoradFileRe.match(fi.baseName());
				if (m.hasMatch())
					matchedSat = findByNorad(m.captured(1));
			}
		}

		if (!matchedSat)
		{
			reportOut.insert(QStringLiteral("error"),
				QStringLiteral("未能自动匹配目录中的卫星（OBJECT_NAME=%1, OBJECT_ID=%2），请在上方填写目标 NORAD 编号后重试")
					.arg(parsed.track->name.isEmpty() ? QStringLiteral("空") : parsed.track->name,
					     parsed.track->objectId.isEmpty() ? QStringLiteral("空") : parsed.track->objectId));
			return false;
		}
	}

	parsed.track->noradId = matchedSat->getCatalogNumberString();
	parsed.track->name = matchedSat->getEnglishName();
	userOemTracks.insert(parsed.track->noradId, parsed.track);
	if (!saveUserOemCatalog())
	{
		reportOut.insert(QStringLiteral("error"), QStringLiteral("保存本地 OEM 缓存失败"));
		return false;
	}
	rebuildEffectiveOemTracks();

	reportOut.insert(QStringLiteral("noradId"), parsed.track->noradId);
	reportOut.insert(QStringLiteral("name"), parsed.track->name);
	reportOut.insert(QStringLiteral("nameI18n"), matchedSat->getNameI18n());
	reportOut.insert(QStringLiteral("source"), parsed.track->source);
	reportOut.insert(QStringLiteral("originalFrame"), parsed.track->originalFrame);
	reportOut.insert(QStringLiteral("originalTimeSystem"), parsed.track->originalTimeSystem);
	reportOut.insert(QStringLiteral("segments"), parsed.track->segments.size());
	reportOut.insert(QStringLiteral("points"), parsed.track->totalPoints());
	reportOut.insert(QStringLiteral("validFromUtc"), StationOemEphemeris::formatUtcTimestamp(parsed.track->validFromJd));
	reportOut.insert(QStringLiteral("validUntilUtc"), StationOemEphemeris::formatUtcTimestamp(parsed.track->validUntilJd));
	reportOut.insert(QStringLiteral("warnings"), parsed.warnings);
	qInfo().noquote() << "[Satellites] imported user OEM for NORAD" << parsed.track->noradId
	                  << parsed.track->name << "frame:" << parsed.track->originalFrame
	                  << "ts:" << parsed.track->originalTimeSystem
	                  << "segs:" << parsed.track->segments.size() << "pts:" << parsed.track->totalPoints();
	return true;
}

bool Satellites::removeUserOem(const QString& noradId)
{
	const QString key = noradId.trimmed();
	if (key.isEmpty() || !userOemTracks.contains(key))
		return false;
	userOemTracks.remove(key);
	saveUserOemCatalog();
	rebuildEffectiveOemTracks();
	qInfo().noquote() << "[Satellites] removed user OEM for NORAD" << key;
	return true;
}

QVariantList Satellites::listActiveOemTracks() const
{
	QVariantList out;
	const StelCore* core = StelApp::getInstance().getCore();
	const double nowJd = core ? core->getJD() : 0.0;
	QStringList keys = Satellite::stationOemTracks.keys();
	keys.sort();
	for (const QString& nid : keys)
	{
		const StationOemTrackP track = Satellite::stationOemTracks.value(nid);
		if (!track || !track->isValid())
			continue;
		QString nameI18n = track->name;
		for (const auto& sat : std::as_const(satellites))
		{
			if (sat && sat->getCatalogNumberString() == nid)
			{
				nameI18n = sat->getNameI18n();
				break;
			}
		}
		QVariantMap item;
		item.insert(QStringLiteral("noradId"), nid);
		item.insert(QStringLiteral("name"), track->name);
		item.insert(QStringLiteral("nameI18n"), nameI18n);
		item.insert(QStringLiteral("source"), track->source);
		item.insert(QStringLiteral("originalFrame"), track->originalFrame.isEmpty() ? QStringLiteral("EME2000") : track->originalFrame);
		item.insert(QStringLiteral("originalTimeSystem"), track->originalTimeSystem.isEmpty() ? QStringLiteral("UTC") : track->originalTimeSystem);
		item.insert(QStringLiteral("userImported"), track->userImported);
		item.insert(QStringLiteral("hasServerFallback"), serverOemTracks.contains(nid));
		item.insert(QStringLiteral("segments"), track->segments.size());
		item.insert(QStringLiteral("points"), track->totalPoints());
		item.insert(QStringLiteral("validFromUtc"), StationOemEphemeris::formatUtcTimestamp(track->validFromJd));
		item.insert(QStringLiteral("validUntilUtc"), StationOemEphemeris::formatUtcTimestamp(track->validUntilJd));
		item.insert(QStringLiteral("activeNow"), nowJd > 2400000.0 && track->coversJd(nowJd));
		item.insert(QStringLiteral("warnings"), track->warnings);
		out.append(item);
	}
	return out;
}

void Satellites::refreshOnlineMetadata(bool force)
{
#ifdef STELLARIUM_OHOS_OFFLINE
	Q_UNUSED(force);
	return;
#else
	if (metadataRefreshInFlight)
		return;
	if (!isSatelliteMirrorAccelerationEnabled())
		return;
	if (!updatesEnabled && !force)
		return;

	const QDateTime now = QDateTime::currentDateTimeUtc();
	const qint64 maxAgeSecs = 6 * 3600;
	const qint64 oemMaxAgeSecs = 3 * 3600;
	const QString satcatPath = dataDir.absoluteFilePath(QStringLiteral("satcat_meta.dat"));
	const QString enrichPath = dataDir.absoluteFilePath(QStringLiteral("launch_enrichment.json"));
	const QString dockingPath = dataDir.absoluteFilePath(QStringLiteral("docking_events.json"));
	const QString oemPath = dataDir.absoluteFilePath(QStringLiteral("stations_oem.json"));

	auto needsFetch = [&](const QString& path, qint64 minBytes, qint64 ttlSecs) -> bool {
		if (force) return true;
		const QFileInfo fi(path);
		if (!fi.exists() || fi.size() < minBytes) return true;
		return fi.lastModified().toUTC().secsTo(now) >= ttlSecs;
	};

	const bool needSatcat = needsFetch(satcatPath, 30000, maxAgeSecs);
	const bool needEnrich = needsFetch(enrichPath, 200, maxAgeSecs);
	const bool needDocking = needsFetch(dockingPath, 200, maxAgeSecs);
	const bool needOem = needsFetch(oemPath, 200, oemMaxAgeSecs);
	if (!needSatcat && !needEnrich && !needDocking && !needOem)
		return;

	if (!metadataNetMgr)
		metadataNetMgr = new QNetworkAccessManager(this);

	metadataRefreshInFlight = true;
	auto pending = std::make_shared<int>((needSatcat ? 1 : 0) + (needEnrich ? 1 : 0) + (needDocking ? 1 : 0) + (needOem ? 1 : 0));
	auto anyUpdated = std::make_shared<bool>(false);
	QPointer<Satellites> self(this);

	auto finishOne = [self, pending, anyUpdated]() {
		if (!self) return;
		if (--(*pending) <= 0)
		{
			self->metadataRefreshInFlight = false;
			if (*anyUpdated)
			{
				for (const auto& sat : std::as_const(self->satellites))
				{
					if (sat)
						sat->applyExternalMetadata();
				}
				self->forceFullUpdate = true;
				qInfo() << "[Satellites] refreshed online metadata and re-applied to" << self->satellites.size() << "satellites";
			}
		}
	};

	// assetKind: 0=satcat gzip, 1=launch_enrichment json, 2=docking_events json, 3=stations_oem json
	auto fetchAsset = [&](const QString& urlStr, const QString& destPath, int assetKind) {
		QNetworkRequest req((QUrl(urlStr)));
		req.setTransferTimeout(20000);
		req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
		req.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
		req.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
		req.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
		req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
		const QFileInfo existingFi(destPath);
		if (!force && existingFi.exists() && existingFi.size() > 0)
		{
			const QDateTime mtimeUtc = existingFi.lastModified().toUTC();
			if (mtimeUtc.isValid())
			{
				const QString httpDate = QLocale::c().toString(mtimeUtc, QStringLiteral("ddd, dd MMM yyyy HH:mm:ss")) + QStringLiteral(" GMT");
				req.setRawHeader("If-Modified-Since", httpDate.toLatin1());
			}
		}
		QNetworkReply* reply = metadataNetMgr->get(req);
		connect(reply, &QNetworkReply::finished, this, [self, reply, destPath, assetKind, anyUpdated, finishOne]() {
			reply->deleteLater();
			if (!self) return;
			const int httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
			if (reply->error() == QNetworkReply::NoError && httpStatus == 304)
			{
				// Unchanged on server: refresh local mtime so we don't re-poll before the next TTL window.
				QFile touchFile(destPath);
				if (touchFile.open(QIODevice::ReadWrite | QIODevice::ExistingOnly))
				{
					touchFile.setFileTime(QDateTime::currentDateTimeUtc(), QFileDevice::FileModificationTime);
					touchFile.close();
				}
				finishOne();
				return;
			}
			if (reply->error() == QNetworkReply::NoError && httpStatus == 200)
			{
				const QByteArray payload = reply->readAll();
				bool valid = false;
				if (assetKind == 0)
				{
					valid = payload.size() > 30000 && payload.size() < 2 * 1024 * 1024
						&& static_cast<unsigned char>(payload.at(0)) == 0x1f
						&& static_cast<unsigned char>(payload.at(1)) == 0x8b;
				}
				else if (assetKind == 1)
				{
					if (payload.size() > 100 && payload.size() < 2 * 1024 * 1024)
					{
						QJsonParseError err;
						const QJsonDocument doc = QJsonDocument::fromJson(payload, &err);
						valid = (err.error == QJsonParseError::NoError && doc.isObject()
							&& doc.object().value(QStringLiteral("byDateSite")).isObject());
					}
				}
				else if (assetKind == 2)
				{
					if (payload.size() > 100 && payload.size() < 2 * 1024 * 1024)
					{
						QJsonParseError err;
						const QJsonDocument doc = QJsonDocument::fromJson(payload, &err);
						valid = (err.error == QJsonParseError::NoError && doc.isObject()
							&& doc.object().value(QStringLiteral("events")).isArray());
					}
				}
				else if (assetKind == 3)
				{
					if (payload.size() > 200 && payload.size() < 4 * 1024 * 1024)
					{
						QJsonParseError err;
						const QJsonDocument doc = QJsonDocument::fromJson(payload, &err);
						valid = (err.error == QJsonParseError::NoError && doc.isObject()
							&& !doc.object().value(QStringLiteral("objects")).toArray().isEmpty());
					}
				}
				if (valid)
				{
					QSaveFile out(destPath);
					if (out.open(QIODevice::WriteOnly) && out.write(payload) == payload.size() && out.commit())
					{
						if (assetKind == 0)
							self->loadSatcatMeta();
						else if (assetKind == 1)
							self->loadLaunchEnrichment();
						else if (assetKind == 2)
							self->loadDockingEvents();
						else if (assetKind == 3)
							self->loadStationOemCatalog();
						*anyUpdated = true;
					}
				}
				else
				{
					qWarning() << "[Satellites] rejected invalid online metadata payload from" << reply->url().toString() << "size:" << payload.size();
				}
			}
			else
			{
				qDebug() << "[Satellites] online metadata fetch skipped/failed:" << reply->url().toString() << "http:" << httpStatus << reply->errorString();
			}
			finishOne();
		});
	};

	if (needSatcat)
		fetchAsset(QStringLiteral("https://skyinstrument.cn/v1/catalogs/satellites/satcat_meta.dat"), satcatPath, 0);
	if (needEnrich)
		fetchAsset(QStringLiteral("https://skyinstrument.cn/v1/catalogs/satellites/launch_enrichment.json"), enrichPath, 1);
	if (needDocking)
		fetchAsset(QStringLiteral("https://skyinstrument.cn/v1/catalogs/satellites/docking_events.json"), dockingPath, 2);
	if (needOem)
		fetchAsset(QStringLiteral("https://skyinstrument.cn/v1/catalogs/satellites/stations_oem.json"), oemPath, 3);
#endif
}

void Satellites::update(double deltaTime)
{
	// The transient replay is bound to the recorded JD/location. Drop it as soon
	// as the user resumes time or leaves that observer context, even when the
	// satellite layer is currently hidden.
	if (replayContextChanged(StelApp::getInstance().getCore()))
		clearReplaySatellite();

	// Separated because first test should be very fast.
	if (!hintFader && hintFader.getInterstate() <= 0.f)
	{
		forceFullUpdate = true;
		return;
	}

	static const StelCore *core = StelApp::getInstance().getCore();

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
	{
		forceFullUpdate = true;
		return;
	}

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
		return;

	hintFader.update(static_cast<int>(deltaTime*1000));
	const double JD=core->getJD();
	const QList<StelObjectP> selected = GETSTELMODULE(StelObjectMgr)->getSelectedObject("Satellite");
	const Satellite* selectedSat = selected.isEmpty() ? nullptr : static_cast<const Satellite*>(selected.first().data());
	const double dtSec = qBound(0.001, deltaTime, 0.12);
#if defined(__OHOS__)
	for (const auto& sat : std::as_const(satellites))
	{
		const bool wasPreview = sat->orbitPreview;
		sat->orbitPreview = !selected.isEmpty() && selected.first().data() == sat.data();
		if (sat->orbitDisplayed)
			sat->orbitExpandProgress = 1.0f;
		else if (sat->orbitPreview)
		{
			// Seed an immediate visual impulse on the first frame of selection so the
			// orbit arc visibly emerges right away, then sweeps out crisply in ~220ms.
			const float baseProgress = (!wasPreview && sat->orbitExpandProgress < 0.14f)
				? 0.14f
				: sat->orbitExpandProgress;
			sat->orbitExpandProgress = qMin(1.0f, baseProgress + static_cast<float>(dtSec / 0.24));
		}
		else if (sat->orbitExpandProgress > 0.f)
			sat->orbitExpandProgress = qMax(0.0f, sat->orbitExpandProgress - static_cast<float>(dtSec / 0.38));
	}
#endif

	// Precompute unit Sun direction once per frame for all Satellite::update() calls.
	if (sun)
	{
		Vec3d sunDir = sun->getJ2000EquatorialPos(core);
		const double sunNorm = sunDir.norm();
		if (sunNorm > 0.)
		{
			Satellite::frameSunUnitJ2000 = sunDir / sunNorm;
			Satellite::frameSunUnitValid = true;
		}
		else
		{
			Satellite::frameSunUnitValid = false;
		}
	}
	else
	{
		Satellite::frameSunUnitValid = false;
	}

#if !defined(__OHOS__)
	const quint32 tick = updateFrameCounter++;
#endif
	const double dJD = JD - lastUpdateJD;
	const double signedRateX = (dJD * 86400.0) / dtSec;
	const double absRateX = std::fabs(signedRateX);
	const double coreRateX = core->getTimeRate() * 86400.0;
	const bool timeScrubJump = std::abs(dJD) > (5.0 / 86400.0)
		|| qAbs(core->getTimeRate()) > (10.0 / 86400.0);

	// Track smooth signed simulated time velocity with a 95ms grace window to absorb
	// asynchronous 16ms UI wheel ticks without stuttering or frame-to-frame dropouts.
	if (std::fabs(dJD) > 0.015)
	{
		// Large single-frame calendar teleport: clear streak activity immediately
		motionTrailActivity = 0.0;
		motionTrailIdleSec = 0.0;
		smoothedTimeVelSecPerSec = 0.0;
		timeStepIdleSec = 0.0;
	}
	else if (absRateX > 16.0 || std::fabs(coreRateX) > 16.0)
	{
		motionTrailIdleSec = 0.0;
		timeStepIdleSec = 0.0;
		const double instSignedRate = (absRateX >= std::fabs(coreRateX)) ? signedRateX : coreRateX;
		const double effRate = std::fabs(instSignedRate);
		const double velAttack = 1.0 - std::exp(-dtSec / 0.040);
		smoothedTimeVelSecPerSec += (qBound(-20000.0, instSignedRate, 20000.0) - smoothedTimeVelSecPerSec) * velAttack;
		// Perceptual log10 compression matching rapid orbital angular rates
		const double targetAct = qBound(0.0, std::log10(qMax(1.0, effRate - 15.0)) / 2.6, 1.0);
		const double attack = 1.0 - std::exp(-dtSec / 0.032);
		motionTrailActivity += (targetAct - motionTrailActivity) * attack;
	}
	else
	{
		motionTrailIdleSec += dtSec;
		timeStepIdleSec += dtSec;
		if (motionTrailIdleSec >= 0.095)
		{
			const double decay = std::exp(-dtSec / 0.095);
			motionTrailActivity *= decay;
			smoothedTimeVelSecPerSec *= decay;
			if (motionTrailActivity < 0.004)
			{
				motionTrailActivity = 0.0;
				smoothedTimeVelSecPerSec = 0.0;
			}
		}
	}
#if defined(__OHOS__)
	const bool calendarScrub = std::fabs(dJD) > 0.015;
	lastUpdateJD = JD;
	forceFullUpdate = false;

	// Hard frame-time budgeted progressive SGP4 propagation on HarmonyOS:
	// Guarantees Satellites::update() stays <= 1.2-2.0ms even with 18k+ satellites during rapid
	// sky panning, magnifying glass interaction, or time-wheel scrubbing (Pass 1 always updates
	// selected/ISS/orbit satellites every frame).
	QElapsedTimer satBudgetTimer;
	satBudgetTimer.start();
	const bool fastMotionBudget = calendarScrub || timeScrubJump || motionTrailActivity > 0.02
		|| StelMainView::getInstance().needsMaxFPS();
	const qint64 budgetNs = fastMotionBudget
		? 1500000LL   // 1.5 ms cap during interactive motion / time scrubbing
		: 2200000LL;  // 2.2 ms cap during settled 1x viewing
	const qint64 onScreenBudgetNs = calendarScrub ? 1000000LL : 1600000LL;

	// Pass 1: Always update the selected satellite, ISS, previewed orbits, and orbit-displayed satellites (<0.2ms).
	for (int i = 0; i < satellites.size(); ++i)
	{
		Satellite* sat = satellites.at(i).data();
		if (!sat || !sat->initialized || !sat->displayed)
			continue;
		if (sat == selectedSat || sat->isISS || sat->orbitPreview || sat->orbitDisplayed)
		{
			sat->update(core, JD, false);
		}
	}

	// Pass 1.5: Dedicated EVERY-FRAME propagation for satellites currently visible on screen
	// (sat->lastFrameOnScreen). Keeps zoomed-in visible satellites gliding smoothly every frame
	// instead of waiting behind 11,000+ off-screen upper-hemisphere satellites in Pass 2!
	static int s_ohosOnScreenCursor = 0;
	const int totalSats = satellites.size();
	if (totalSats > 0 && !calendarScrub && satBudgetTimer.nsecsElapsed() < onScreenBudgetNs)
	{
		int startIdx = s_ohosOnScreenCursor % totalSats;
		int checked = 0;
		int updated = 0;
		for (; checked < totalSats; ++checked)
		{
			const int idx = (startIdx + checked) % totalSats;
			Satellite* sat = satellites.at(idx).data();
			if (!sat || !sat->initialized || !sat->displayed || !sat->lastFrameOnScreen)
				continue;
			if (sat == selectedSat || sat->isISS || sat->orbitPreview || sat->orbitDisplayed)
				continue;
			sat->update(core, JD, false);
			if ((++updated & 3) == 0 && satBudgetTimer.nsecsElapsed() >= onScreenBudgetNs)
				break;
		}
		s_ohosOnScreenCursor = (checked >= totalSats) ? 0 : ((startIdx + checked + 1) % totalSats);
	}

	// Pass 2: Round-robin update of off-screen upper-hemisphere / rising satellites (elAz >= -0.25)
	// using remaining frame budget so satellites panning or rising into view stay fresh.
	static int s_ohosScreenCursor = 0;
	if (totalSats > 0 && !calendarScrub && satBudgetTimer.nsecsElapsed() < budgetNs)
	{
		int startIdx = s_ohosScreenCursor % totalSats;
		int checked = 0;
		int updated = 0;
		for (; checked < totalSats; ++checked)
		{
			const int idx = (startIdx + checked) % totalSats;
			Satellite* sat = satellites.at(idx).data();
			if (!sat || !sat->initialized || !sat->displayed)
				continue;
			if (sat->lastFrameOnScreen || sat->elAzPosition[2] < -0.25)
				continue;
			if (sat == selectedSat || sat->isISS || sat->orbitPreview || sat->orbitDisplayed)
				continue;
			sat->update(core, JD, false);
			if ((++updated & 3) == 0 && satBudgetTimer.nsecsElapsed() >= budgetNs)
				break;
		}
		s_ohosScreenCursor = (startIdx + checked + 1) % totalSats;
	}

	// Pass 3: Round-robin background sweep across the rest of the catalog using remaining frame budget.
	static int s_ohosBgCursor = 0;
	if (totalSats > 0 && satBudgetTimer.nsecsElapsed() < budgetNs)
	{
		int startIdx = s_ohosBgCursor % totalSats;
		int processed = 0;
		int updated = 0;
		for (; processed < totalSats; ++processed)
		{
			const int idx = (startIdx + processed) % totalSats;
			Satellite* sat = satellites.at(idx).data();
			if (!sat || !sat->initialized || !sat->displayed)
				continue;
			if (sat == selectedSat || sat->isISS || sat->orbitPreview || sat->orbitDisplayed)
				continue;
			if (!calendarScrub && (sat->lastFrameOnScreen || sat->elAzPosition[2] >= -0.25))
				continue;
			sat->update(core, JD, false);
			if ((++updated & 3) == 0 && satBudgetTimer.nsecsElapsed() >= budgetNs)
				break;
		}
		s_ohosBgCursor = (startIdx + processed + 1) % totalSats;
	}

	Satellite::frameSunUnitValid = false;
	if (getFlagOrbitLines() && totalSats > 0)
	{
		// Always refresh selected satellite's orbit immediately, and keep orbit-displayed satellites
		// (ISS, HST, NOAA, etc.) continuously synced during time travel within the frame budget.
		if (selectedSat && selectedSat->shouldDisplayOrbit() && selectedSat->isAfterLaunch(JD))
			const_cast<Satellite*>(selectedSat)->updateOrbitLines();
		if (satBudgetTimer.nsecsElapsed() < budgetNs + 1000000LL)
		{
			static int s_ohosOrbitCursor = 0;
			int startIdx = s_ohosOrbitCursor % totalSats;
			int checked = 0;
			int rebuilt = 0;
			const int maxRebuilds = calendarScrub ? 1 : 2;
			for (; checked < totalSats; ++checked)
			{
				const int idx = (startIdx + checked) % totalSats;
				Satellite* sat = satellites.at(idx).data();
				if (!sat || sat == selectedSat || !sat->shouldDisplayOrbit() || !sat->isAfterLaunch(JD))
					continue;
				sat->updateOrbitLines();
				if (++rebuilt >= maxRebuilds || satBudgetTimer.nsecsElapsed() >= budgetNs + 1000000LL)
					break;
			}
			s_ohosOrbitCursor = (startIdx + checked + 1) % totalSats;
		}
	}
#else
	const bool fullRefresh = forceFullUpdate
		|| satellites.size() <= 500
		|| timeScrubJump;
	lastUpdateJD = JD;
	forceFullUpdate = false;

#if (QT_VERSION<QT_VERSION_CHECK(6,0,0))
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat->initialized && sat->displayed)
			sat->update(core, JD);
	}
#else
	if (fullRefresh)
	{
		const auto updateSat = [JD](QSharedPointer<Satellite>& sat){
			if (sat->initialized && sat->displayed)
				sat->update(core, JD, false);
		};
		QtConcurrent::blockingMap(QThreadPool::globalInstance(), satellites, updateSat);
	}
	else
	{
		static const QString grpStations = QStringLiteral("space stations");
		static const QString grpStationsShort = QStringLiteral("stations");
		static const QString grpVisual = QStringLiteral("visual");
		const bool fastMotion = timeScrubJump || motionTrailActivity > 0.02;
		const double curFovDeg = core->getMovementMgr() ? core->getMovementMgr()->getCurrentFov() : 60.0;
		QVector<Satellite*> batch;
		batch.reserve(1024);
		for (int i = 0; i < satellites.size(); ++i)
		{
			Satellite* sat = satellites.at(i).data();
			if (!sat || !sat->initialized || !sat->displayed)
				continue;
			const bool tier0 = !sat->hasUpdatedOnce
				|| sat == selectedSat
				|| sat->isISS
				|| sat->orbitDisplayed
				|| sat->lastFrameOnScreen
				|| sat->groups.contains(grpStations)
				|| sat->groups.contains(grpStationsShort);
			if (tier0)
			{
				batch.append(sat);
				continue;
			}
			quint32 stride = 64u;
			if (fastMotion && sat->elAzPosition[2] >= -0.025)
				stride = (sat->stdMag < 9.5 || sat->groups.contains(grpVisual)) ? 1u : 2u;
			else if (sat->elAzPosition[2] >= -0.035)
				stride = (curFovDeg < 30.0) ? 4u : 12u;
			if (((static_cast<quint32>(i) + tick) % stride) == 0u)
				batch.append(sat);
		}
		if (batch.size() >= 512)
		{
			const auto updatePtr = [JD](Satellite* sat){ sat->update(core, JD, false); };
			QtConcurrent::blockingMap(QThreadPool::globalInstance(), batch, updatePtr);
		}
		else
		{
			for (Satellite* sat : batch)
				sat->update(core, JD, false);
		}
	}
	Satellite::frameSunUnitValid = false;
	if (getFlagOrbitLines())
		for (const auto& sat : std::as_const(satellites))
			if (sat->shouldDisplayOrbit())
				sat->updateOrbitLines();
#endif
#endif
}

void Satellites::draw(StelCore* core)
{
	if (OhosStartupChoreography::constellationScale() <= 0.02f)
	{
		StelPainter::clearSkyLabels("satellites");
		return;
	}
	// Separated because first test should be very fast.
	if (!hintFader && hintFader.getInterstate() <= 0.f)
	{
		StelPainter::clearSkyLabels("satellites");
		return;
	}

	if (qAbs(core->getTimeRate())>=Satellite::timeRateLimit) // Do not show satellites when time rate is over limit
	{
		StelPainter::clearSkyLabels("satellites");
		return;
	}

	if (!isObserverOnEarth(core) || !isValidRangeDates(core))
	{
		StelPainter::clearSkyLabels("satellites");
		return;
	}

	StelProjectorP prj = core->getProjection(StelCore::FrameJ2000);
	StelPainter painter(prj);
	QFont font=QGuiApplication::font();
	font.setPixelSize(labelFontSize);
	painter.setFont(font);
	Satellite::hintBrightness = hintFader.getInterstate();
	const auto selectedLabels = GETSTELMODULE(StelObjectMgr)->getSelectedObject("Satellite");
	const QString selectedId = selectedLabels.isEmpty() ? QString() : selectedLabels.first()->getID();
	painter.beginSkyLabels("satellites", selectedId);

	// Observation replay: the transient recorded-TLE satellite is not part of the
	// ranked catalogue passes above. Update and draw it in the same label batch so
	// its marker, label and historical orbit appear around the fixed record time.
	for (const auto& replay : std::as_const(replaySatellites))
	{
		replay->orbitPreview = true;
		// The replay object never goes through the catalog selection animation;
		// seed the reveal progress so drawOrbit() does not skip its first frame.
		replay->orbitExpandProgress = 1.0f;
		replay->update(core, core->getJD(), true);
		replay->draw(core, painter);
	}

	painter.setBlending(true);
	Satellite::hintTexture->bind();
	Satellite::viewportHalfspace = painter.getProjector()->getBoundingCap();

	StelSkyDrawer* sd = core->getSkyDrawer();
	const double currentFovDeg = core->getMovementMgr() ? core->getMovementMgr()->getCurrentFov() : 60.0;
	Satellite::FrameDrawContext frameCtx;
	frameCtx.limitMag = sd ? sd->getLimitMagnitude() : 0.f;
	frameCtx.currentJD = core->getJD();
	frameCtx.fovDeg = currentFovDeg;
	frameCtx.selectedId = selectedId;
	frameCtx.markerLayer = Satellite::markerLayerEnabled;
	frameCtx.stationComplexes = Satellite::stationComplexesEnabled;
	frameCtx.timeRateOk = true;
	frameCtx.checkLandscape = false;
	const PlanetP moonObj = GETSTELMODULE(SolarSystem)->getMoon();
	if (sun)
	{
		frameCtx.sunPos = sun->getJ2000EquatorialPos(core);
		frameCtx.sunAngRad = sun->getSpheroidAngularRadius(core);
		frameCtx.hasSun = true;
	}
	if (moonObj)
	{
		frameCtx.moonPos = moonObj->getJ2000EquatorialPos(core);
		frameCtx.moonAngRad = moonObj->getSpheroidAngularRadius(core);
		frameCtx.hasMoon = true;
	}

	struct SatLabelCandidate
	{
		const Satellite* sat;
		QWeakPointer<Satellite> satRef;
		float magSat;
		float txtMag;
		Vec3f color;
		float opacity;
		int rank; // higher is more important (selected > station/ISS > visible > others)
	};
	struct SatMarkerCandidate
	{
		const Satellite* sat;
		QWeakPointer<Satellite> satRef;
		float magSat;
		float opacity;
		Vec3f color;
		bool isStation;
		bool isSelected;
		bool needsCenterDot;
		int rank;
	};
	struct SatTransitDraw
	{
		const Satellite* sat;
		int spriteSize;
	};
	struct SatIconCandidate
	{
		Satellite* sat;
		QWeakPointer<Satellite> satRef;
		Vec3d screenWin;
		Vec3f color;
		float alpha;
		float radius;
		float magSat;
		float txtMag;
		float prevFade;
		Satellite::IconCategory category;
		bool wasOnScreen;
		bool labelDrawn;
		bool isSelected;
		bool isStation;
		bool transitSunMoon;
		int rank;
	};
	QVector<SatLabelCandidate> labelCandidates;
	labelCandidates.reserve(128);
	QVector<SatMarkerCandidate> markerCandidates;
	markerCandidates.reserve(128);
	QVector<SatIconCandidate> iconCandidates;
	if (Satellite::iconicModeFlag)
		iconCandidates.reserve(256);
	QVector<SatTransitDraw> transitDraws;
	struct SatTrailCandidate
	{
		const Satellite* sat = nullptr;
		float mag = 99.f;
		float lumScale = 0.f;
		bool isPriority = false;
	};
	QVector<Satellite*> orbitDraws;
	QVector<SatTrailCandidate> trailDraws;
	const StarMgr* starMgr = GETSTELMODULE(StarMgr);
	const bool drawSatTrails = core->getFlagClearSky()
		&& !core->isBrightDaylight()
		&& motionTrailActivity > 0.01
		&& (!starMgr || starMgr->getFlagMotionTrails());

	static const Vec3f whiteColor(1.f, 1.f, 1.f);
	static const Vec3f markerSunlitColor(0.62f, 0.90f, 1.0f);
	static const Vec3f markerPenumbraColor(1.0f, 0.80f, 0.44f);
	static const Vec3f markerShadowColor(0.56f, 0.76f, 0.96f);
	static const QString grpStations = QStringLiteral("space stations");
	static const QString grpStationsShort = QStringLiteral("stations");
	static const QString grpCrewed = QStringLiteral("crewed");
	const bool drawOrbits = Satellite::orbitLinesFlag && core->getFlagClearSky();
	const bool iconic = Satellite::iconicModeFlag;
	const bool brightDaylight = core->isBrightDaylight();
	const bool groundOccludes = core->getVisibleSkyArea().d > -0.99;
	const bool legacyDarkInvisible = (Satellite::invisibleSatelliteColor[0] <= 0.25f
		&& Satellite::invisibleSatelliteColor[1] <= 0.25f
		&& Satellite::invisibleSatelliteColor[2] <= 0.25f);

	if (!iconic && sd)
		sd->preDrawPointSource(&painter);

	// Precompute a generously padded J2000 viewport bounding cap so off-screen satellites
	// are rejected with a 3-multiply dot product BEFORE calling getRenderState()/prj->project().
	const Vec3d capN = Satellite::viewportHalfspace.n;
	const double capHalfAngle = std::acos(qBound(-1.0, Satellite::viewportHalfspace.d, 1.0));
	const double capPadRad = qBound(0.06, (currentFovDeg * M_PI / 180.0) * 0.35, 0.45);
	const double paddedCapD = (capHalfAngle + capPadRad >= M_PI) ? -1.0 : std::cos(capHalfAngle + capPadRad);

	// On-demand freshness sync budget for iconic mode: prevents 1-frame "ghost flashes"
	// when zooming into a patch of sky containing stale Pass-2 satellite positions.
	const double maxIconStaleSec = qBound(0.45, currentFovDeg / 35.0, 1.8);
	constexpr int kMaxOnDemandSync = 80;
	int onDemandSynced = 0;
	if (iconic && frameCtx.hasSun)
	{
		Vec3d sunDir = frameCtx.sunPos;
		const double sunNorm = sunDir.norm();
		if (sunNorm > 0.0)
		{
			Satellite::frameSunUnitJ2000 = sunDir / sunNorm;
			Satellite::frameSunUnitValid = true;
		}
	}

	for (const auto& sat : std::as_const(satellites))
	{
		if (!sat || !sat->initialized || !sat->displayed || !sat->orbitValid)
			continue;

		const bool wasOnScreen = sat->lastFrameOnScreen;
		const float prevIconicFade = sat->iconicFade;

		const bool needsOrbit = drawOrbits && (sat->shouldDisplayOrbit() || sat->orbitExpandProgress > 0.004f);
		if (groundOccludes && sat->elAzPosition[2] < -0.025 && !needsOrbit)
		{
			sat->lastFrameOnScreen = false;
			sat->iconicFade = 0.f;
			continue;
		}

		const bool isSelectedFast = !selectedId.isEmpty() && sat->id == selectedId;
		if (!needsOrbit && !isSelectedFast && !sat->orbitPreview && paddedCapD > -0.999)
		{
			if (sat->XYZ.dot(capN) < paddedCapD)
			{
				sat->lastFrameOnScreen = false;
				sat->iconicFade = 0.f;
				continue;
			}
		}

		SatelliteRenderState st = sat->getRenderState(core, prj.data(), true, &frameCtx);
		// In iconic mode, lastFrameOnScreen and iconicFade are restored strictly for icons
		// surviving freshness verification, priority ranking, and hysteresis decluttering below.
		sat->lastFrameOnScreen = !iconic
			&& st.projectable
			&& (st.pointDrawn || st.markerDrawn)
			&& (sat->elAzPosition[2] >= -0.035);
		sat->iconicFade = 0.f;

		if (!st.displayed || !st.orbitValid || !st.dateRangeOk || !st.timeRateOk || !st.afterLaunch
			|| !st.altitudeFilterPass || !st.magnitudeFilterPass)
			continue;

		if (st.projectable)
		{
			const bool isSelected = !selectedId.isEmpty() && sat->id == selectedId;
			const bool isStation = sat->isISS
				|| sat->groups.contains(grpStations)
				|| sat->groups.contains(grpStationsShort)
				|| sat->groups.contains(grpCrewed);
			// Only genuinely visible (pointDrawn & above twilight/sky magnitude contrast) sunlit/penumbral
			// satellites emit motion streaks, preventing hundreds of faint dawn Starlinks from flooding the sky.
			if (drawSatTrails && st.pointDrawn
				&& (sat->visibility == gSatWrapper::VISIBLE || sat->visibility == gSatWrapper::PENUMBRAL)
				&& sat->position.normSquared() > 1e6 && sat->velocity.normSquared() > 1e-4
				&& sat->elAzPosition[2] >= 0.0)
			{
				const float maxTrailMag = qMin(static_cast<float>(st.limitMag) - 0.35f, (isSelected || isStation) ? 6.5f : 5.2f);
				if (st.magSat <= maxTrailMag)
				{
					const float contrastMargin = qBound(0.f, (static_cast<float>(st.limitMag) - st.magSat) / 3.2f, 1.f);
					const float magFactor = qBound(0.18f, 1.0f - qMax(0.f, st.magSat - 0.5f) / 6.0f, 1.f);
					const float lumScale = qBound(0.12f, contrastMargin * magFactor, 1.f);
					trailDraws.append({ sat.data(), st.magSat, lumScale, isSelected || isStation });
				}
			}
			int rank = 0;
			if (isSelected) rank = 4;
			else if (isStation) rank = 3;
			else if (sat->visibility == gSatWrapper::VISIBLE) rank = 2;
			else if (sat->visibility == gSatWrapper::PENUMBRAL) rank = 1;

			if (!iconic)
			{
				if (st.transitSunMoon)
				{
					if (st.pointDrawn)
						transitDraws.append({sat.data(), st.spriteSize});
					if (st.markerDrawn)
						markerCandidates.append({sat.data(), sat.toWeakRef(), st.magSat, st.markerOpacity * Satellite::hintBrightness,
							markerSunlitColor, isStation, isSelected, !st.pointDrawn, rank});
					if (st.labelDrawn)
					{
						const Vec3f lblCol = brightDaylight ? Satellite::transitSatelliteColor : whiteColor;
						const float lblAlpha = brightDaylight ? 1.f : Satellite::hintBrightness;
						labelCandidates.append({sat.data(), sat.toWeakRef(), st.magSat, st.txtMag, lblCol, lblAlpha, isSelected ? 4 : 3});
					}
				}
				else
				{
					if (st.pointDrawn && sd)
					{
						RCMag rcMag;
						Vec3f vf(sat->XYZ.toVec3f());
						Vec3f altAz(vf);
						altAz.normalize();
						core->j2000ToAltAzInPlaceNoRefraction(&altAz);
						sd->computeRCMag(st.magSat, &rcMag);
						sd->drawPointSource(&painter, vf.toVec3d(), rcMag, whiteColor * Satellite::hintBrightness,
							true, qMin(1.0f, 1.0f - 0.9f * altAz[2]));
					}
					if (st.markerDrawn && core->getFlagClearSky())
					{
						Vec3f mCol = markerShadowColor;
						if (sat->visibility == gSatWrapper::VISIBLE)
							mCol = markerSunlitColor;
						else if (sat->visibility == gSatWrapper::PENUMBRAL)
							mCol = markerPenumbraColor;
						markerCandidates.append({sat.data(), sat.toWeakRef(), st.magSat, st.markerOpacity * Satellite::hintBrightness,
							mCol, isStation, isSelected, !st.pointDrawn, rank});
					}
					if (st.labelDrawn)
					{
						float labelOpacity = Satellite::hintBrightness * MarkerVisibility::magnitudeOpacity(st.txtMag, st.limitMag);
						if (isSelected)
							labelOpacity = qMax(labelOpacity, 0.96f * Satellite::hintBrightness);
						if (labelOpacity > 0.01f)
						{
							Vec3f lblCol = legacyDarkInvisible ? Vec3f(0.64f, 0.78f, 0.96f) : Satellite::invisibleSatelliteColor;
							if (sat->visibility == gSatWrapper::VISIBLE)
								lblCol = (sat->hintColor.normSquared() > 0.05f) ? sat->hintColor : markerSunlitColor;
							else if (sat->visibility == gSatWrapper::PENUMBRAL)
								lblCol = 0.5f * sat->hintColor;
							labelCandidates.append({sat.data(), sat.toWeakRef(), st.magSat, st.txtMag, lblCol, labelOpacity, rank});
						}
					}
				}
			}
			else if (st.iconDrawn)
			{
				// Verify SGP4 freshness before accepting any iconic satellite onto screen.
				// Hidden Pass-2 satellites can lag by 10-15s (6-12 deg off for LEO); syncing
				// on demand eliminates 1-frame ghost flashes when zooming into a sky patch.
				const double staleSec = std::fabs(frameCtx.currentJD - sat->epochTime) * 86400.0;
				if (staleSec > maxIconStaleSec && sat->pSatWrapper)
				{
					if (isSelected || isStation || onDemandSynced < kMaxOnDemandSync)
					{
						sat->update(core, frameCtx.currentJD, false);
						++onDemandSynced;
						if (!sat->orbitValid || (groundOccludes && sat->elAzPosition[2] < -0.025 && !needsOrbit))
							continue;
						st = sat->getRenderState(core, prj.data(), true, &frameCtx);
						if (!st.displayed || !st.orbitValid || !st.dateRangeOk || !st.timeRateOk || !st.afterLaunch
							|| !st.altitudeFilterPass || !st.magnitudeFilterPass || !st.projectable || !st.iconDrawn)
							continue;
						rank = 0;
						if (isSelected) rank = 4;
						else if (isStation) rank = 3;
						else if (sat->visibility == gSatWrapper::VISIBLE) rank = 2;
						else if (sat->visibility == gSatWrapper::PENUMBRAL) rank = 1;
					}
					else
					{
						// Single-frame sync budget exhausted: defer 1 frame instead of flashing a stale ghost.
						continue;
					}
				}

				// Category-aware silhouette, color & size hierarchy:
				// shape conveys spacecraft type; color conveys illumination state (sunlit / penumbra / shadow).
				static const Vec3f iconicShadowColor(0.50f, 0.65f, 0.84f);
				static const Vec3f iconicPenumbraColor(0.95f, 0.78f, 0.44f);
				static const Vec3f iconicStationColor(1.0f, 0.94f, 0.78f);
				static const Vec3f iconicTelescopeSunlit(0.84f, 0.76f, 1.0f);
				static const Vec3f iconicTelescopeShadow(0.66f, 0.64f, 0.88f);
				static const Vec3f iconicRocketSunlit(0.94f, 0.78f, 0.56f);
				static const Vec3f iconicRocketShadow(0.62f, 0.64f, 0.72f);
				static const Vec3f iconicDebrisSunlit(0.88f, 0.58f, 0.46f);
				static const Vec3f iconicDebrisShadow(0.58f, 0.50f, 0.54f);
				static const Vec3f iconicDerelictSunlit(0.76f, 0.80f, 0.88f);
				static const Vec3f iconicDerelictShadow(0.48f, 0.56f, 0.68f);
				static const Vec3f iconicSunlitFallback(0.66f, 0.92f, 1.0f);

				const Satellite::IconCategory cat = sat->getIconCategory();
				const bool isTelescope = (cat == Satellite::IconTelescope);
				const bool isRocket = (cat == Satellite::IconRocketBody);
				const bool isDebris = (cat == Satellite::IconDebris);
				const bool isDerelict = (cat == Satellite::IconDerelict);
				const bool isConstellation = (cat == Satellite::IconConstellation);
				const bool isGeo = (cat == Satellite::IconGeo);

				Vec3f drawColor = sat->hintColor;
				float iconAlpha = Satellite::hintBrightness;
				float iconRadius = 8.5f;

				if (st.transitSunMoon)
				{
					drawColor = Satellite::transitSatelliteColor;
					iconAlpha = 1.f;
					iconRadius = st.spriteSize > 0 ? static_cast<float>(st.spriteSize) : 10.5f;
				}
				else if (sat->visibility == gSatWrapper::VISIBLE)
				{
					if (isStation)
						drawColor = iconicStationColor;
					else if (isTelescope)
						drawColor = iconicTelescopeSunlit;
					else if (isRocket)
						drawColor = iconicRocketSunlit;
					else if (isDebris)
						drawColor = iconicDebrisSunlit;
					else if (isDerelict)
						drawColor = iconicDerelictSunlit;
					else if (drawColor.normSquared() < 0.08f || (std::fabs(drawColor[0] - drawColor[1]) < 0.05f && std::fabs(drawColor[1] - drawColor[2]) < 0.05f && drawColor[0] <= 0.75f))
						drawColor = iconicSunlitFallback;

					iconAlpha = (isDebris || isDerelict ? 0.78f : 0.95f) * Satellite::hintBrightness;
					if (isSelected || isStation) iconRadius = 11.5f;
					else if (isTelescope)        iconRadius = 10.0f;
					else if (isDebris)           iconRadius = 5.8f;
					else if (isDerelict)         iconRadius = 7.2f;
					else if (isConstellation)    iconRadius = 7.8f;
					else if (isGeo)              iconRadius = 8.8f;
					else                         iconRadius = 8.5f;
				}
				else if (sat->visibility == gSatWrapper::PENUMBRAL)
				{
					if (isTelescope)      drawColor = iconicTelescopeSunlit;
					else if (isDebris)    drawColor = iconicDebrisSunlit;
					else if (isDerelict)  drawColor = iconicDerelictSunlit;
					else if (isRocket)    drawColor = iconicRocketSunlit;
					else drawColor = legacyDarkInvisible
						? iconicPenumbraColor
						: (Satellite::invisibleSatelliteColor + sat->hintColor) * 0.5f;

					iconAlpha = (isDebris || isDerelict ? 0.62f : 0.78f) * Satellite::hintBrightness;
					if (isSelected || isStation) iconRadius = 10.5f;
					else if (isTelescope)        iconRadius = 9.5f;
					else if (isDebris)           iconRadius = 5.2f;
					else if (isDerelict)         iconRadius = 6.5f;
					else if (isConstellation)    iconRadius = 6.8f;
					else                         iconRadius = 7.5f;
				}
				else
				{
					if (isStation)        drawColor = Vec3f(0.80f, 0.86f, 0.96f);
					else if (isTelescope) drawColor = iconicTelescopeShadow;
					else if (isRocket)    drawColor = iconicRocketShadow;
					else if (isDebris)    drawColor = iconicDebrisShadow;
					else if (isDerelict)  drawColor = iconicDerelictShadow;
					else drawColor = (Satellite::coloredInvisibleSatellitesFlag && !legacyDarkInvisible)
						? Satellite::invisibleSatelliteColor
						: iconicShadowColor;

					const float baseAlpha = isSelected ? 0.95f
						: (isStation || isTelescope ? 0.82f
						: (isDebris ? 0.46f
						: (isDerelict ? 0.48f
						: (isRocket ? 0.56f : 0.60f))));
					iconAlpha = baseAlpha * Satellite::hintBrightness;
					if (isSelected || isStation) iconRadius = 10.0f;
					else if (isTelescope)        iconRadius = 9.0f;
					else if (isDebris)           iconRadius = 4.8f;
					else if (isDerelict)         iconRadius = 5.8f;
					else if (isConstellation)    iconRadius = 6.0f;
					else if (isGeo)              iconRadius = 6.8f;
					else                         iconRadius = 6.5f;
				}

				int iconRank = rank;
				if (isTelescope && iconRank < 3)
					iconRank = 3; // Highlight orbital observatories alongside space stations
				else if ((isDebris || isDerelict) && !isSelected)
					iconRank = qMin(iconRank, 0) - 1; // Active spacecraft always outrank debris/derelicts
				if (sat->elAzPosition[2] < -0.025 && !isSelected && !isStation)
					iconRank = -2; // Always prioritize above-horizon objects over far-side Earth ones

				iconCandidates.append({
					sat.data(), sat.toWeakRef(), st.screenWin,
					drawColor, iconAlpha, iconRadius, st.magSat, st.txtMag,
					prevIconicFade, cat, wasOnScreen,
					st.labelDrawn, isSelected, isStation || isTelescope, st.transitSunMoon, iconRank
				});
			}
		}

		if (drawOrbits && st.afterLaunch && (sat->shouldDisplayOrbit() || sat->orbitExpandProgress > 0.004f) && sat->orbitValid)
			orbitDraws.append(sat.data());
	}
	Satellite::frameSunUnitValid = false;

	if (!iconic && sd)
		sd->postDrawPointSource(&painter);

	// Iconic mode: adaptive density (60 at wide FOV -> 240 zoomed in), hysteresis screen-space
	// decluttering (0.60x keep vs 1.10x enter), 0.25s smooth fade-in, and category texture batching
	// (max 8 texture binds per frame, stations/telescopes drawn on top).
	if (iconic && !iconCandidates.isEmpty())
	{
		static QElapsedTimer s_iconicFadeTimer;
		float drawDtSec = 0.016f;
		if (!s_iconicFadeTimer.isValid())
			s_iconicFadeTimer.start();
		else
			drawDtSec = qBound(0.008f, static_cast<float>(s_iconicFadeTimer.restart()) * 0.001f, 0.08f);

		const double zoomFracIcon = qBound(0.0, (60.0 - currentFovDeg) / 52.0, 1.0);
		const int maxIcons = qRound(60.0 + 180.0 * zoomFracIcon);
		const int sortCap = qMin(iconCandidates.size(), maxIcons * 6);
		auto iconOrder = [](const SatIconCandidate& a, const SatIconCandidate& b) {
			if (a.rank != b.rank) return a.rank > b.rank;
			// Temporal hysteresis within equal rank prevents border-flicker swaps.
			if (a.wasOnScreen != b.wasOnScreen) return a.wasOnScreen;
			// Quantize magnitude to 0.25-mag bins so tiny extinction jitter never swaps order.
			const int magBinA = static_cast<int>(a.magSat * 4.0f);
			const int magBinB = static_cast<int>(b.magSat * 4.0f);
			if (magBinA != magBinB) return magBinA < magBinB;
			return a.sat->id < b.sat->id;
		};
		if (iconCandidates.size() > sortCap)
		{
			std::partial_sort(iconCandidates.begin(), iconCandidates.begin() + sortCap, iconCandidates.end(), iconOrder);
			iconCandidates.resize(sortCap);
		}
		else
		{
			std::sort(iconCandidates.begin(), iconCandidates.end(), iconOrder);
		}

		const double dpr = prj ? prj->getDevicePixelsPerPixel() : 1.0;
		const double minDistPx = (22.0 - 18.0 * zoomFracIcon) * dpr;
		const double keepDistSq = (minDistPx * 0.60) * (minDistPx * 0.60);
		const double enterDistSq = (minDistPx * 1.10) * (minDistPx * 1.10);
		QVector<QPointF> acceptedPts;
		acceptedPts.reserve(maxIcons);

		struct AcceptedIconDraw
		{
			float x;
			float y;
			float radius;
			Vec3f color;
			float alpha;
		};
		QVector<AcceptedIconDraw> catBuckets[Satellite::IconCategoryCount];

		for (const SatIconCandidate& ic : iconCandidates)
		{
			const bool alwaysKeep = ic.isSelected || ic.isStation || ic.transitSunMoon;
			if (!alwaysKeep)
			{
				if (acceptedPts.size() >= maxIcons)
					break;
				const double distLimitSq = ic.wasOnScreen ? keepDistSq : enterDistSq;
				bool tooClose = false;
				for (const QPointF& pt : acceptedPts)
				{
					const double dx = ic.screenWin[0] - pt.x();
					const double dy = ic.screenWin[1] - pt.y();
					if (dx * dx + dy * dy < distLimitSq)
					{
						tooClose = true;
						break;
					}
				}
				if (tooClose)
					continue;
			}

			acceptedPts.append(QPointF(ic.screenWin[0], ic.screenWin[1]));
			ic.sat->lastFrameOnScreen = true;
			const float fade = alwaysKeep ? 1.0f : qMin(1.0f, ic.prevFade + drawDtSec / 0.25f);
			ic.sat->iconicFade = fade;
			const float drawAlpha = ic.alpha * fade;
			const int catIdx = qBound(0, static_cast<int>(ic.category), static_cast<int>(Satellite::IconCategoryCount) - 1);
			catBuckets[catIdx].append({
				static_cast<float>(ic.screenWin[0]),
				static_cast<float>(ic.screenWin[1]),
				ic.radius, ic.color, drawAlpha
			});

			if (ic.labelDrawn && fade > 0.25f)
			{
				labelCandidates.append({ic.sat, ic.satRef, ic.magSat, ic.txtMag, ic.color, drawAlpha, ic.rank});
			}
		}

		// Render in back-to-front visual hierarchy order with at most 8 texture binds total.
		static constexpr Satellite::IconCategory kDrawOrder[Satellite::IconCategoryCount] = {
			Satellite::IconDebris,
			Satellite::IconDerelict,
			Satellite::IconRocketBody,
			Satellite::IconConstellation,
			Satellite::IconGeneric,
			Satellite::IconGeo,
			Satellite::IconTelescope,
			Satellite::IconStation
		};
		painter.setBlending(true);
		for (Satellite::IconCategory cat : kDrawOrder)
		{
			const auto& bucket = catBuckets[static_cast<int>(cat)];
			if (bucket.isEmpty())
				continue;
			const StelTextureSP& tex = Satellite::hintTextures[static_cast<int>(cat)];
			if (tex)
				tex->bind();
			else if (Satellite::hintTexture)
				Satellite::hintTexture->bind();
			for (const AcceptedIconDraw& item : bucket)
			{
				painter.setColor(item.color, item.alpha);
				painter.drawSprite2dMode(item.x, item.y, item.radius);
			}
		}
	}

	// Draw razor-sharp, pinpoint-crisp satellite streaks during fast time-scrubbing
	// (zero wide halo, tight instantaneous angular arc, smoothstep(clamp(2t, 0, 1)) envelope).
	if (drawSatTrails && !trailDraws.isEmpty())
	{
		const float t2 = qBound(0.f, 2.0f * static_cast<float>(motionTrailActivity), 1.0f);
		const float trailEnv = t2 * t2 * (3.0f - 2.0f * t2) * Satellite::hintBrightness;
		if (trailEnv > 0.01f)
		{
			const double fovDeg = qBound(0.5, core->getMovementMgr()->getCurrentFov(), 179.0);
			const int vpH = prj ? prj->getViewportHeight() : 1080;
			const double radPerPx = (fovDeg * M_PI / 180.0) / qMax(360.0, static_cast<double>(vpH));
			const double screenScale = qBound(1.0, static_cast<double>(StelApp::getInstance().getScreenScale()), 3.5);
			const double coreHalfW = qBound(0.00005, 0.48 * screenScale * radPerPx, 0.0012);
			const double maxArcRad = qBound(0.010, 0.012 + 0.068 * static_cast<double>(t2), 0.082);

			satTrailVerts.clear();
			satTrailColors.clear();
			QVector<Vec3d> rawPts;
			QVector<Vec3d> trimmedPts;
			QVector<Vec3d> smoothPts;
			QVector<Vec3d> sideVecs;
			rawPts.reserve(8);
			trimmedPts.reserve(8);
			smoothPts.reserve(16);
			sideVecs.reserve(16);

			auto pushStreakQuad = [&](const Vec3d& a0, const Vec3d& a1, const Vec3d& b0, const Vec3d& b1,
				const Vec4f& ca0, const Vec4f& ca1, const Vec4f& cb0, const Vec4f& cb1) {
				satTrailVerts.append(a0); satTrailColors.append(ca0);
				satTrailVerts.append(a1); satTrailColors.append(ca1);
				satTrailVerts.append(b1); satTrailColors.append(cb1);

				satTrailVerts.append(a0); satTrailColors.append(ca0);
				satTrailVerts.append(b1); satTrailColors.append(cb1);
				satTrailVerts.append(b0); satTrailColors.append(cb0);
			};

			// Precompute observer ellipsoid frame once per draw call for analytic Keplerian streaks
			const StelLocation& obsLoc = core->getCurrentLocation();
			const double radLat = obsLoc.getLatitude() * M_PI_180;
			const double sinLat = std::sin(radLat);
			const double cosLat = std::cos(radLat);
			const double theta0 = gTime(core->getJD()).toThetaLMST(obsLoc.getLongitude() * M_PI_180);
			constexpr double kEarthRadiusKm = 6378.137;
			constexpr double kEarthFlat = 1.0 / 298.257223563;
			const double flatC = 1.0 / std::sqrt(1.0 + kEarthFlat * (kEarthFlat - 2.0) * sinLat * sinLat);
			const double flatS = (1.0 - kEarthFlat) * (1.0 - kEarthFlat) * flatC;
			const double rObs = (kEarthRadiusKm * flatC + obsLoc.altitude / 1000.0) * cosLat;
			const double zObs = (kEarthRadiusKm * flatS + obsLoc.altitude / 1000.0) * sinLat;
			constexpr double kMuEarth = 398600.4418;        // km^3 / s^2
			constexpr double kOmegaEarth = 7.2921150e-5;    // rad / s
			// Smooth exposure span driven by EMA-filtered signed time rate (zero frame-history stutter!)
			const double rawSpanSec = smoothedTimeVelSecPerSec * 0.042;
			const double signedSpanSec = qBound(-38.0, rawSpanSec, 38.0);
			// Cap to brightest visible satellites so dawn/dusk twilight illuminations stay crisp & uncluttered.
			constexpr int kMaxSatTrails = 28;
			if (trailDraws.size() > kMaxSatTrails)
			{
				std::partial_sort(trailDraws.begin(), trailDraws.begin() + kMaxSatTrails, trailDraws.end(),
					[](const SatTrailCandidate& a, const SatTrailCandidate& b) {
						if (a.isPriority != b.isPriority) return a.isPriority;
						return a.mag < b.mag;
					});
				trailDraws.resize(kMaxSatTrails);
			}
			if (std::fabs(signedSpanSec) > 0.15)
			{
			for (const SatTrailCandidate& cand : trailDraws)
			{
				const Satellite* sat = cand.sat;
				const bool sunlit = (sat->visibility == gSatWrapper::VISIBLE);
				const bool penumbra = (sat->visibility == gSatWrapper::PENUMBRAL);
				// Only sunlit & penumbral satellites draw sharp bright streaks; skip eclipsed dark bodies.
				if (!sunlit && !penumbra)
					continue;
				const Vec3d& r0 = sat->position;
				const Vec3d& v0 = sat->velocity;
				const double rNorm = r0.norm();
				if (!std::isfinite(rNorm) || rNorm < 1000.0)
					continue;
				const Vec3d a0 = r0 * (-kMuEarth / (rNorm * rNorm * rNorm));

				// Evaluate 9 smooth evenly-spaced points backwards along the exact 2nd-order Keplerian arc
				// from current epoch (k=0 -> head at dt=0) to trailing tail (k=8 -> dt=-signedSpanSec),
				// then trim cleanly at maxArcRad so streaks stay uniform, silky, and zero-stutter.
				constexpr int kSamples = 9;
				trimmedPts.clear();
				trimmedPts.append(sat->XYZ);
				double accumArc = 0.0;
				for (int k = 1; k < kSamples; ++k)
				{
					const double dt = -signedSpanSec * (static_cast<double>(k) / static_cast<double>(kSamples - 1));
					const Vec3d rSat = r0 + v0 * dt + a0 * (0.5 * dt * dt);
					const double theta = theta0 + kOmegaEarth * dt;
					const double sinT = std::sin(theta);
					const double cosT = std::cos(theta);
					const Vec3d slant(rSat[0] - rObs * cosT, rSat[1] - rObs * sinT, rSat[2] - zObs);
					Vec3d elAz(
						sinLat * cosT * slant[0] + sinLat * sinT * slant[1] - cosLat * slant[2],
						-sinT * slant[0] + cosT * slant[1],
						cosLat * cosT * slant[0] + cosLat * sinT * slant[1] + sinLat * slant[2]);
					const double en = elAz.norm();
					if (en < 1e-6)
						break;
					elAz /= en;
					Vec3d p = core->altAzToJ2000(elAz, StelCore::RefractionOff);
					const double pn = p.norm();
					if (pn < 1e-10)
						break;
					p /= pn;

					const Vec3d& prev = trimmedPts.last();
					const double segAng = std::acos(qBound(-1.0, prev.dot(p), 1.0));
					if (segAng < 1e-6)
						continue;
					if (accumArc + segAng >= maxArcRad)
					{
						const double frac = qBound(0.0, (maxArcRad - accumArc) / segAng, 1.0);
						Vec3d cut = prev * (1.0 - frac) + p * frac;
						const double cn = cut.norm();
						if (cn > 1e-10)
							trimmedPts.append(cut / cn);
						break;
					}
					trimmedPts.append(p);
					accumArc += segAng;
				}
				if (trimmedPts.size() < 2)
					continue;
				std::reverse(trimmedPts.begin(), trimmedPts.end()); // index 0 = tail, last = leading head

				// Smoothly subdivide long chords on unit sphere so fast zenith needles have zero kinks.
				smoothPts.clear();
				smoothPts.append(trimmedPts[0]);
				for (int k = 0; k < trimmedPts.size() - 1; ++k)
				{
					const Vec3d& p0 = trimmedPts[k];
					const Vec3d& p1 = trimmedPts[k + 1];
					const double ang = std::acos(qBound(-1.0, p0.dot(p1), 1.0));
					const int sub = qBound(1, static_cast<int>(std::ceil(ang / 0.0045)), 4);
					for (int s = 1; s <= sub; ++s)
					{
						const double f = static_cast<double>(s) / static_cast<double>(sub);
						Vec3d interp = p0 * (1.0 - f) + p1 * f;
						const double in = interp.norm();
						smoothPts.append((in > 1e-10) ? (interp / in) : p1);
					}
				}
				const int n = smoothPts.size();
				if (n < 2)
					continue;

				sideVecs.resize(n);
				Vec3d lastSide(1., 0., 0.);
				for (int k = 0; k < n; ++k)
				{
					const int kp = qMax(0, k - 1);
					const int kn = qMin(n - 1, k + 1);
					Vec3d tan = smoothPts[kn] - smoothPts[kp];
					Vec3d side = smoothPts[k] ^ tan;
					const double sn = side.norm();
					if (sn > 1e-10) { side /= sn; lastSide = side; }
					else { side = lastSide; }
					sideVecs[k] = side;
				}

				const Vec3f rgb = sunlit ? Vec3f(0.97f, 0.99f, 1.0f) : Vec3f(1.0f, 0.86f, 0.64f);
				const float visAlpha = (sunlit ? 0.88f : 0.52f) * cand.lumScale;
				const double widthMul = (sat->isISS ? 1.05 : 0.68) * (0.45 + 0.55 * static_cast<double>(cand.lumScale));

				// Crisp 3-band sub-pixel AA needle (no fuzzy wide outer halo!)
				for (int k = 0; k < n - 1; ++k)
				{
					const float u0 = static_cast<float>(k) / static_cast<float>(n - 1);
					const float u1 = static_cast<float>(k + 1) / static_cast<float>(n - 1);
					// Rapid crisp decay behind the razor-sharp leading pinpoint head (u=1)
					const float f0 = std::pow(u0, 2.25f);
					const float f1 = std::pow(u1, 2.25f);
					const double cw0 = coreHalfW * widthMul * (0.08 + 0.92 * static_cast<double>(u0));
					const double cw1 = coreHalfW * widthMul * (0.08 + 0.92 * static_cast<double>(u1));
					const double ow0 = cw0 * 1.85;
					const double ow1 = cw1 * 1.85;

					const float a0 = qBound(0.f, f0 * visAlpha * trailEnv, 0.95f);
					const float a1 = qBound(0.f, f1 * visAlpha * trailEnv, 0.95f);
					const Vec4f core0(rgb[0], rgb[1], rgb[2], a0);
					const Vec4f core1(rgb[0], rgb[1], rgb[2], a1);
					const Vec4f edge0(rgb[0], rgb[1], rgb[2], 0.f);
					const Vec4f edge1(rgb[0], rgb[1], rgb[2], 0.f);

					const Vec3d p0 = smoothPts[k];
					const Vec3d p1 = smoothPts[k + 1];
					const Vec3d s0 = sideVecs[k];
					const Vec3d s1 = sideVecs[k + 1];

					pushStreakQuad(p0 - s0 * ow0, p0 - s0 * cw0, p1 - s1 * ow1, p1 - s1 * cw1, edge0, core0, edge1, core1);
					pushStreakQuad(p0 - s0 * cw0, p0 + s0 * cw0, p1 - s1 * cw1, p1 + s1 * cw1, core0, core0, core1, core1);
					pushStreakQuad(p0 + s0 * cw0, p0 + s0 * ow0, p1 + s1 * cw1, p1 + s1 * ow1, core0, edge0, core1, edge1);
				}

				// Subtle pinpoint specular head only on genuinely bright sunlit satellites (mag <= 3.0)
				if (sunlit && cand.mag <= 3.0f)
				{
					Vec3d fwd = smoothPts[n - 1] - smoothPts[n - 2];
					const double fn = fwd.norm();
					if (fn > 1e-10)
					{
						fwd /= fn;
						const double headR = coreHalfW * widthMul * 1.35;
						const Vec3d hc = smoothPts[n - 1];
						const Vec3d hs = sideVecs[n - 1];
						const Vec4f hCenter(1.f, 1.f, 1.f, qBound(0.f, 0.90f * cand.lumScale * trailEnv, 0.95f));
						const Vec4f hEdge(rgb[0], rgb[1], rgb[2], 0.f);
						const Vec3d pF = hc + fwd * headR;
						const Vec3d pB = hc - fwd * (headR * 0.7);
						const Vec3d pL = hc - hs * headR;
						const Vec3d pR = hc + hs * headR;
						satTrailVerts.append(hc); satTrailColors.append(hCenter);
						satTrailVerts.append(pF); satTrailColors.append(hEdge);
						satTrailVerts.append(pR); satTrailColors.append(hEdge);
						satTrailVerts.append(hc); satTrailColors.append(hCenter);
						satTrailVerts.append(pR); satTrailColors.append(hEdge);
						satTrailVerts.append(pB); satTrailColors.append(hEdge);
						satTrailVerts.append(hc); satTrailColors.append(hCenter);
						satTrailVerts.append(pB); satTrailColors.append(hEdge);
						satTrailVerts.append(pL); satTrailColors.append(hEdge);
						satTrailVerts.append(hc); satTrailColors.append(hCenter);
						satTrailVerts.append(pL); satTrailColors.append(hEdge);
						satTrailVerts.append(pF); satTrailColors.append(hEdge);
					}
				}
			}
			}

			if (!satTrailVerts.isEmpty())
			{
				painter.setBlending(true, GL_SRC_ALPHA, GL_ONE);
				painter.enableClientStates(true, false, true);
				painter.setVertexPointer(3, GL_DOUBLE, satTrailVerts.constData());
				painter.setColorPointer(4, GL_FLOAT, satTrailColors.constData());
				painter.drawFromArray(StelPainter::Triangles, satTrailVerts.size(), 0, true);
				painter.setBlending(false);
				painter.enableClientStates(false);
			}
		}
	}

	// Compute frame delta for smooth satellite marker & label zoom transitions (zero abrupt pop-in/out!)
	static double s_lastSatFadeTimeSec = -1.0;
	const double nowSatSec = StelApp::getTotalRunTime();
	const float satFadeDt = (s_lastSatFadeTimeSec >= 0.0)
		? static_cast<float>(qBound(0.0, nowSatSec - s_lastSatFadeTimeSec, 0.05))
		: 0.016f;
	s_lastSatFadeTimeSec = nowSatSec;
	const float satFadeInStep  = satFadeDt / 0.28f;
	const float satFadeOutStep = satFadeDt / 0.24f;
	const double satZoomFrac = qBound(0.0, (60.0 - currentFovDeg) / 42.0, 1.0);

	// Draw batched minimal instrument micro-markers (crisp diamond + solar wings for stations)
	// so satellites stand apart from background stars and faint/shadow satellites reveal smoothly on zoom.
	struct SatMarkerFadeState
	{
		QWeakPointer<Satellite> satRef;
		float alpha = 0.f;
		Vec3f color = Vec3f(0.62f, 0.90f, 1.0f);
		bool isStation = false;
		bool isSelected = false;
		bool needsCenterDot = false;
		bool touched = false;
	};
	static QHash<QString, SatMarkerFadeState> s_satMarkerFadeMap;
	for (auto it = s_satMarkerFadeMap.begin(); it != s_satMarkerFadeMap.end(); ++it)
		it->touched = false;

	if (core->getFlagClearSky())
	{
		// Continuous adaptive cap (28 at wide FOV -> 72 when zoomed in; eliminates the 40 deg cliff)
		const int maxMarkers = qRound(28.0 + 44.0 * satZoomFrac);
		if (markerCandidates.size() > maxMarkers)
		{
			std::partial_sort(markerCandidates.begin(), markerCandidates.begin() + maxMarkers, markerCandidates.end(),
				[](const SatMarkerCandidate& a, const SatMarkerCandidate& b) {
					if (a.rank != b.rank) return a.rank > b.rank;
					if (a.magSat != b.magSat) return a.magSat < b.magSat;
					return a.sat->id < b.sat->id;
				});
			markerCandidates.resize(maxMarkers);
		}
		for (SatMarkerCandidate& mc : markerCandidates)
		{
			auto& stFade = s_satMarkerFadeMap[mc.sat->id];
			stFade.satRef = mc.satRef;
			stFade.color = mc.color;
			stFade.isStation = mc.isStation;
			stFade.isSelected = mc.isSelected;
			stFade.needsCenterDot = mc.needsCenterDot;
			stFade.touched = true;
			const float target = mc.opacity;
			if (mc.isSelected)
				stFade.alpha = target;
			else if (target > stFade.alpha)
				stFade.alpha = qMin(target, stFade.alpha + satFadeInStep);
			else
				stFade.alpha = qMax(target, stFade.alpha - satFadeOutStep);
			mc.opacity = stFade.alpha;
		}
		// Smoothly fade out markers that dropped below threshold or cap during fast zoom-out
		for (auto it = s_satMarkerFadeMap.begin(); it != s_satMarkerFadeMap.end(); )
		{
			if (!it->touched)
			{
				it->alpha = qMax(0.f, it->alpha - satFadeOutStep);
				SatelliteP satLock = it->satRef.toStrongRef();
				if (it->alpha <= 0.008f || !satLock || !satLock->displayed || !satLock->orbitValid ||
				    !satLock->isAfterLaunch(frameCtx.currentJD) ||
				    (groundOccludes && satLock->elAzPosition[2] < -0.025))
				{
					it = s_satMarkerFadeMap.erase(it);
					continue;
				}
				markerCandidates.append({satLock.data(), it->satRef, 99.f, it->alpha,
					it->color, it->isStation, false, it->needsCenterDot, -1});
			}
			++it;
		}
	}
	else
	{
		s_satMarkerFadeMap.clear();
	}

	if (!markerCandidates.isEmpty() && core->getFlagClearSky())
	{

		const double fovDeg = qBound(0.02, currentFovDeg, 179.0);
		const int vpH = prj ? prj->getViewportHeight() : 1080;
		const double radPerPx = (fovDeg * M_PI / 180.0) / qMax(360.0, static_cast<double>(vpH));
		const double screenScale = qBound(1.0, static_cast<double>(StelApp::getInstance().getScreenScale()), 3.5);
		const double strokeHalfW = qBound(1e-7, 0.58 * screenScale * radPerPx, 0.0018);
		Vec3d zenithJ2k = core->altAzToJ2000(Vec3d(0., 0., 1.), StelCore::RefractionOff);
		const double zn = zenithJ2k.norm();
		if (zn > 1e-9) zenithJ2k /= zn;
		else zenithJ2k = Vec3d(0., 0., 1.);

		QVector<Vec3d> mVerts;
		QVector<Vec4f> mCols;
		mVerts.reserve(markerCandidates.size() * 64);
		mCols.reserve(markerCandidates.size() * 64);

		auto pushMarkerLine = [&](const Vec3d& a, const Vec3d& b, double halfW, const Vec4f& col) {
			Vec3d dir = b - a;
			Vec3d mid = a + b;
			Vec3d side = mid ^ dir;
			const double sn = side.norm();
			if (sn <= 1e-10) return;
			side /= sn;
			const Vec3d p0L = a - side * halfW;
			const Vec3d p0R = a + side * halfW;
			const Vec3d p1L = b - side * halfW;
			const Vec3d p1R = b + side * halfW;
			mVerts.append(p0L); mCols.append(col);
			mVerts.append(p0R); mCols.append(col);
			mVerts.append(p1R); mCols.append(col);
			mVerts.append(p0L); mCols.append(col);
			mVerts.append(p1R); mCols.append(col);
			mVerts.append(p1L); mCols.append(col);
		};

		for (const SatMarkerCandidate& mc : markerCandidates)
		{
			if (mc.opacity <= 0.01f)
				continue;
			Vec3d c = mc.sat->XYZ;
			const double cn = c.norm();
			if (cn <= 1e-10) continue;
			c /= cn;

			Vec3d right = c ^ zenithJ2k;
			double rn = right.norm();
			if (rn < 1e-5)
			{
				right = c ^ Vec3d(1., 0., 0.);
				rn = right.norm();
			}
			right /= qMax(1e-9, rn);
			Vec3d up = right ^ c;
			up.normalize();

			const double rPx = mc.isSelected ? 6.8 : (mc.isStation ? 6.2 : 4.6);
			const double rad = qBound(1e-6, rPx * screenScale * radPerPx, 0.022);
			const Vec4f col(mc.color[0], mc.color[1], mc.color[2], qBound(0.f, mc.opacity, 0.96f));

			const Vec3d pN = c + up * rad;
			const Vec3d pS = c - up * rad;
			const Vec3d pE = c + right * rad;
			const Vec3d pW = c - right * rad;

			// Crisp hollow diamond (4 sides)
			pushMarkerLine(pN, pE, strokeHalfW, col);
			pushMarkerLine(pE, pS, strokeHalfW, col);
			pushMarkerLine(pS, pW, strokeHalfW, col);
			pushMarkerLine(pW, pN, strokeHalfW, col);

			// Delicate horizontal solar-panel wing ticks for space stations & selected satellite
			if (mc.isStation || mc.isSelected)
			{
				const double wingIn = rad * 1.18;
				const double wingOut = rad * 2.15;
				const Vec4f wingCol(mc.color[0], mc.color[1], mc.color[2], qBound(0.f, mc.opacity * 0.88f, 0.92f));
				pushMarkerLine(c - right * wingOut, c - right * wingIn, strokeHalfW * 0.9, wingCol);
				pushMarkerLine(c + right * wingIn, c + right * wingOut, strokeHalfW * 0.9, wingCol);
			}

			// Subtle crisp center core dot when eclipsed/faint so zoomed-in satellites never look hollow/empty
			if (mc.needsCenterDot)
			{
				const double dotR = qBound(1e-7, 1.55 * screenScale * radPerPx, 0.005);
				const Vec4f dotCol(mc.color[0], mc.color[1], mc.color[2], qBound(0.f, mc.opacity * 0.95f, 0.95f));
				const Vec3d dN = c + up * dotR;
				const Vec3d dS = c - up * dotR;
				const Vec3d dE = c + right * dotR;
				const Vec3d dW = c - right * dotR;
				mVerts.append(dN); mCols.append(dotCol);
				mVerts.append(dE); mCols.append(dotCol);
				mVerts.append(dS); mCols.append(dotCol);
				mVerts.append(dN); mCols.append(dotCol);
				mVerts.append(dS); mCols.append(dotCol);
				mVerts.append(dW); mCols.append(dotCol);
			}
		}

		if (!mVerts.isEmpty())
		{
			painter.setBlending(true, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
			painter.enableClientStates(true, false, true);
			painter.setVertexPointer(3, GL_DOUBLE, mVerts.constData());
			painter.setColorPointer(4, GL_FLOAT, mCols.constData());
			painter.drawFromArray(StelPainter::Triangles, mVerts.size(), 0, true);
			painter.setBlending(false);
			painter.enableClientStates(false);
		}
	}

	if (!transitDraws.isEmpty())
	{
		painter.setBlending(true);
		Satellite::hintTexture->bind();
		painter.setColor(Satellite::transitSatelliteColor, 1.f);
		for (const SatTransitDraw& td : transitDraws)
			painter.drawSprite2dMode(td.sat->XYZ, td.spriteSize);
	}

	// Continuous adaptive label cap (20 at wide FOV -> 48 when zoomed in; eliminates the 40 deg cliff)
	// combined with per-satellite temporal fade-in / fade-out so fast pinch zoom never pops labels.
	struct SatLabelFadeState
	{
		QWeakPointer<Satellite> satRef;
		float alpha = 0.f;
		Vec3f color = Vec3f(1.f, 1.f, 1.f);
		bool touched = false;
	};
	static QHash<QString, SatLabelFadeState> s_satLabelFadeMap;
	for (auto it = s_satLabelFadeMap.begin(); it != s_satLabelFadeMap.end(); ++it)
		it->touched = false;

	const int maxSatelliteLabels = qRound(20.0 + 28.0 * satZoomFrac);
	if (labelCandidates.size() > maxSatelliteLabels)
	{
		std::partial_sort(labelCandidates.begin(), labelCandidates.begin() + maxSatelliteLabels, labelCandidates.end(),
			[](const SatLabelCandidate& a, const SatLabelCandidate& b) {
				if (a.rank != b.rank) return a.rank > b.rank;
				if (a.magSat != b.magSat) return a.magSat < b.magSat;
				return a.sat->id < b.sat->id;
			});
		labelCandidates.resize(maxSatelliteLabels);
	}
	for (const SatLabelCandidate& lc : labelCandidates)
	{
		lc.sat->lastFrameOnScreen = true;
		auto& fade = s_satLabelFadeMap[lc.sat->id];
		fade.satRef = lc.satRef;
		fade.color = lc.color;
		fade.touched = true;
		const bool isSelectedCand = (lc.rank >= 4);
		if (isSelectedCand)
			fade.alpha = lc.opacity;
		else if (lc.opacity > fade.alpha)
			fade.alpha = qMin(lc.opacity, fade.alpha + satFadeInStep);
		else
			fade.alpha = qMax(lc.opacity, fade.alpha - satFadeOutStep);
		if (fade.alpha > 0.008f)
		{
			painter.setColor(lc.color, fade.alpha);
			painter.queueSkyLabel(lc.sat->id, lc.sat->XYZ, lc.sat->getNameI18n(), lc.magSat, lc.rank, 10, 10);
		}
	}

	for (Satellite* orbitSat : orbitDraws)
		orbitSat->drawOrbit(core, painter);

	painter.flushSkyLabels();

	// Gracefully dissolve departing satellite labels that dropped below threshold/cap during fast zoom-out
	// without reserving collision occupancy against newly entering labels.
	const bool allowDissolveLabels = Satellite::showLabels && Satellite::hintBrightness > 0.01f && core->getFlagClearSky();
	for (auto it = s_satLabelFadeMap.begin(); it != s_satLabelFadeMap.end(); )
	{
		if (!it->touched)
		{
			it->alpha = allowDissolveLabels ? qMax(0.f, it->alpha - satFadeOutStep) : 0.f;
			SatelliteP satLock = it->satRef.toStrongRef();
			if (it->alpha <= 0.008f || !satLock || !satLock->displayed || !satLock->orbitValid ||
			    !satLock->isAfterLaunch(frameCtx.currentJD) ||
			    (groundOccludes && satLock->elAzPosition[2] < -0.025))
			{
				it = s_satLabelFadeMap.erase(it);
				continue;
			}
			Vec3d win;
			if (prj && prj->project(satLock->XYZ, win))
			{
				const double scale = static_cast<double>(StelApp::getInstance().getScreenScale());
				const Vec4i& vp = prj->getViewport();
				if (win[0] >= vp[0] - 260.0 * scale && win[0] <= vp[0] + vp[2] + 32.0 * scale &&
				    win[1] >= vp[1] - 48.0 * scale  && win[1] <= vp[1] + vp[3] + 32.0 * scale)
				{
					painter.setColor(it->color, it->alpha);
					painter.drawText(static_cast<float>(win[0]), static_cast<float>(win[1]),
						satLock->getNameI18n(), 0.f, 10.f, 10.f, false);
				}
			}
		}
		++it;
	}

	// In screen accumulation mode (star trails), circles or pointer should be suppressed.
	if (!core->getFlagClearSky())
		return;

	if (GETSTELMODULE(StelObjectMgr)->getFlagSelectedObjectPointer())
		drawPointer(core, painter);

	if (getFlagUmbraVisible())
		drawCircles(core, painter);
}

void Satellites::drawPointer(StelCore* core, StelPainter& painter)
{
	const StelProjectorP prj = core->getProjection(StelCore::FrameJ2000);

	const QList<StelObjectP> newSelected = GETSTELMODULE(StelObjectMgr)->getSelectedObject("Satellite");
	if (!newSelected.empty())
	{
		const StelObjectP obj = newSelected[0];
		const SatelliteP satellite = qSharedPointerDynamicCast<Satellite>(obj);
		if (!satellite || !satellite->isOrbitValid() || !satellite->isAfterLaunch(core->getJD())) return;
		Vec3d pos=obj->getJ2000EquatorialPos(core);
		Vec3d screenpos;

		// Compute 2D pos and return if outside screen
		if (!prj->project(pos, screenpos))
			return;
		painter.setColor(0.4f,0.5f,0.8f);
		texPointer->bind();

		painter.setBlending(true);

		// Size on screen
		float size = obj->getAngularRadius(core)*(2.*M_PI_180)*static_cast<double>(prj->getPixelPerRadAtCenter());
		const float scale = StelApp::getInstance().getScreenScale();
		size += (12. + 3.*std::sin(2. * StelApp::getInstance().getTotalRunTime())) * scale;
		const float radius = 20 * scale;
		const float x = screenpos[0], y = screenpos[1];
		painter.drawSprite2dModeNoDeviceScale(x-size/2, y-size/2, radius, 90);
		painter.drawSprite2dModeNoDeviceScale(x-size/2, y+size/2, radius, 0);
		painter.drawSprite2dModeNoDeviceScale(x+size/2, y+size/2, radius, -90);
		painter.drawSprite2dModeNoDeviceScale(x+size/2, y-size/2, radius, -180);
	}
}

void Satellites::drawCircles(StelCore* core, StelPainter &painter)
{
	StelProjectorP saveProj = painter.getProjector();
	painter.setProjector(core->getProjection(StelCore::FrameHeliocentricEclipticJ2000, StelCore::RefractionAuto));
	painter.setLineSmooth(true);
	QFont font=QGuiApplication::font();
	font.setPixelSize(labelFontSize);
	painter.setFont(font);

	double lambda, beta;
	const Vec3d pos = earth->getEclipticPos();
	const Vec3d dir = - sun->getAberrationPush() + pos;
	StelUtils::rectToSphe(&lambda, &beta, dir);
	const Mat4d rot=Mat4d::zrotation(lambda)*Mat4d::yrotation(-beta);

	SatelliteP sat = nullptr;
	const QList<StelObjectP> newSelected = GETSTELMODULE(StelObjectMgr)->getSelectedObject("Satellite");
	if (!newSelected.empty())
		sat = getById(newSelected[0].staticCast<Satellite>()->getCatalogNumberString());

	Vec4d umbraData;
	if (flagUmbraAtFixedAltitude)
	{
		umbraData=Satellite::getUmbraData(earth->getEquatorialRadius()*AU+fixedUmbraAltitude)/AU;
	}
	else if (!sat.isNull())
	{
		umbraData=sat->getUmbraData()/AU;
	}
	else
		return;

	const double umbraDistance_AU    = umbraData[0];
	const double umbraRadius_AU      = umbraData[1];
	const double penumbraDistance_AU = umbraData[2];
	const double penumbraRadius_AU   = umbraData[3];
	StelVertexArray umbra(StelVertexArray::LineLoop);
	for (int i=0; i<4*360; ++i)
	{
		Vec3d point(umbraDistance_AU, cos(i*M_PI_180*0.25)*umbraRadius_AU, sin(i*M_PI_180*0.25)*umbraRadius_AU);
		rot.transfo(point);
		umbra.vertex.append(pos+point);
	}
	painter.setColor(getUmbraColor(), hintFader.getInterstate());
	painter.drawStelVertexArray(umbra, true);

	// plot a center cross mark
	texCross->bind();
	Vec3d point(umbraDistance_AU, 0.0, 0.0);
	rot.transfo(point);
	Vec3d coord = pos+point;
	painter.drawSprite2dMode(coord, 5.f);
	QString number = QString::number( (getFlagUmbraAtFixedAltitude() ? getUmbraAltitude() : sat->latLongSubPointPosition[2] ), 'f', 1);
	QString cuLabel = QString("%1 (h=%2 %3)").arg(q_("C.U."), number, qc_("km","distance"));
	const float shift = 8.f;
	painter.drawText(coord, cuLabel, 0, shift, shift, false);

	if (getFlagPenumbraVisible())
	{
		StelVertexArray penumbra(StelVertexArray::LineLoop);
		for (int i=0; i<4*360; ++i)
		{
			Vec3d point(penumbraDistance_AU, cos(i*M_PI_180*0.25)*penumbraRadius_AU, sin(i*M_PI_180*0.25)*penumbraRadius_AU);
			rot.transfo(point);
			penumbra.vertex.append(pos+point);
		}

		painter.setColor(getPenumbraColor(), hintFader.getInterstate());
		painter.drawStelVertexArray(penumbra, true);
	}
	painter.setProjector(saveProj);
}

bool Satellites::checkJsonFileFormat()
{
	QVariantMap map;
	return parseCatalogFile(catalogPath, map);
}

bool Satellites::isValidRangeDates(const StelCore *core) const
{
	double tJD = core->getJD();
	double uJD = lastUpdate.first.isNull() ?  // No updates yet?
			tJD : lastUpdate.second;
	// do not draw anything before Oct 4, 1957, 19:28:34GMT ;-)
	// upper limit for drawing is +5 years after latest update of TLE
	return ((tJD>=2436116.3115) && (tJD<=(uJD+5*365)));
}

// Return whether the current observer planet is the cached Earth.
bool Satellites::isObserverOnEarth(const StelCore* core) const
{
	return core && core->getCurrentPlanet() == earth;
}

// Refresh the cached Earth/Sun and all satellites' Sun/Moon pointers after
// SolarSystem::reloadPlanets() recreated the planets.
void Satellites::refreshSolarSystemPointers()
{
	SolarSystem* ssystem = GETSTELMODULE(SolarSystem);
	if (!ssystem)
		return;
	const PlanetP currentEarth = ssystem->getEarth();
	const PlanetP currentSun = ssystem->getSun();
	if (currentEarth == earth && currentSun == sun)
		return;
	earth = currentEarth;
	sun = currentSun;
	const PlanetP currentMoon = ssystem->getMoon();
	for (const auto& sat : std::as_const(satellites))
	{
		if (sat)
			sat->refreshSolarSystemPointers(currentSun, currentMoon);
	}
}

#if(SATELLITES_PLUGIN_IRIDIUM == 1)
#ifdef _OLD_IRIDIUM_PREDICTIONS
IridiumFlaresPredictionList Satellites::getIridiumFlaresPrediction()
{
	StelCore* pcore = StelApp::getInstance().getCore();
	double currentJD = pcore->getJD(); // save current JD
	bool isTimeNow = pcore->getIsTimeNow();
	long iJD =currentJD;
	double JDMidnight = iJD + 0.5 - pcore->getCurrentLocation().longitude / 360.f;
	double delta = currentJD - JDMidnight;

	pcore->setJD(iJD + 0.5 - pcore->getCurrentLocation().longitude / 360.f);
	pcore->update(10); // force update to get new coordinates

	IridiumFlaresPredictionList predictions;
	predictions.clear();
	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->getEnglishName().startsWith("IRIDIUM"))
		{
			double dt  = 0;
			double angle0 = 100;
			double lat0 = -1;
			while (dt<1)
			{
				Satellite::timeShift = dt+delta;
				sat->update(0);

				Vec3d pos = sat->getAltAzPosApparent(pcore);
				double lat = pos.latitude();
				double lon = M_PI - pos.longitude();
				double v =   sat->getVMagnitude(pcore);
				double angle =  sat->sunReflAngle;

				if (angle>0 && angle<2)
				{
					if (angle>angle0 && (v<1) && lat>5*M_PI/180)
					{
						IridiumFlaresPrediction flare;
						flare.datetime = StelUtils::julianDayToISO8601String(currentJD+dt+StelApp::getInstance().getCore()->getUTCOffset(currentJD+dt)/24.f);
						flare.satellite = sat->getEnglishName();
						flare.azimuth   = lon;
						flare.altitude  = lat;
						flare.magnitude = v;

						predictions.append(flare);

						dt +=0.005;
					}
					angle0 = angle;
				}
				if (angle>0)
					dt+=0.000002*angle*angle;
				else
				{
					if (lat0>0 && lat<0)
						dt+=0.05;
					else
						dt+=0.0002;
				}
				lat0 = lat;
			}
		}
	}
	Satellite::timeShift = 0.;
	if (isTimeNow)
		pcore->setTimeNow();
	else
		pcore->setJD(currentJD);

	return predictions;
}
#else

struct SatDataStruct {
	double nextJD;
	double angleToSun;
	double altitude;
	double azimuth;
	double v;
};

IridiumFlaresPredictionList Satellites::getIridiumFlaresPrediction()
{
	StelCore* pcore = StelApp::getInstance().getCore();
	SolarSystem* ssystem = (SolarSystem*)StelApp::getInstance().getModuleMgr().getModule("SolarSystem");

	double currentJD = pcore->getJD(); // save current JD
	bool isTimeNow = pcore->getIsTimeNow();

	double predictionJD = currentJD - 1.;  //  investigate what's seen recently// yesterday
	double predictionEndJD = currentJD + getIridiumFlaresPredictionDepth(); // 7 days interval by default
	pcore->setJD(predictionJD);

	bool useSouthAzimuth = StelApp::getInstance().getFlagSouthAzimuthUsage();

	IridiumFlaresPredictionList predictions;

	// create a lіst of Iridiums
	QMap<SatelliteP,SatDataStruct> iridiums;
	SatDataStruct sds;
	double nextJD = predictionJD + 1./24;

	for (const auto& sat : satellites)
	{
		if (sat->initialized && sat->getEnglishName().startsWith("IRIDIUM"))
		{
			Vec3d pos = sat->getAltAzPosApparent(pcore);
			sds.angleToSun = sat->sunReflAngle;
			sds.altitude = pos.latitude();
			sds.azimuth = pos.longitude();
			sds.v = sat->getVMagnitude(pcore);
			double t;
			if (sds.altitude<0)
				t = qMax(-sds.altitude, 1.) / 2880;
			else
			if (sds.angleToSun>0)
				t = qMax(sds.angleToSun, 1.) / (2*86400);
			else
			{
				//qDebug() << "IRIDIUM warn: alt, angleToSun = " <<sds.altitude << sds.angleToSun;
				t = 0.25/1440; // we should never be here, but assuming 1/4 minute to leave this
			}

			sds.nextJD = predictionJD + t;
			iridiums.insert(sat, sds);
			if (nextJD>sds.nextJD)
				nextJD = sds.nextJD;
		}
	}
	predictionJD = nextJD;

	while (predictionJD<predictionEndJD)
	{
		nextJD = predictionJD + 1./24;
		pcore->setJD(predictionJD);

		ssystem->getEarth()->computePosition(predictionJD, Vec3d(0.));
		pcore->update(0);

		for (auto i = iridiums.begin(); i != iridiums.end(); ++i)
		{
			if ( i.value().nextJD<=predictionJD)
			{
				i.key()->update(0);

				double v = i.key()->getVMagnitude(pcore);
				bool flareFound = false;
				if (v > i.value().v)
				{
					if (i.value().v < 1. // brightness limit
					 && i.value().angleToSun>0.
					 && i.value().angleToSun<2.)
					{
						IridiumFlaresPrediction flare;
						flare.datetime = StelUtils::julianDayToISO8601String(predictionJD+StelApp::getInstance().getCore()->getUTCOffset(predictionJD)/24.f);
						flare.satellite = i.key()->getEnglishName();
						flare.azimuth   = i.value().azimuth;
						if (useSouthAzimuth)
						{
							flare.azimuth += M_PI;
							if (flare.azimuth > M_PI*2)
								flare.azimuth -= M_PI*2;
						}
						flare.altitude  = i.value().altitude;
						flare.magnitude = i.value().v;

						predictions.append(flare);
						flareFound = true;
						//qDebug() << "Flare:" << flare.datetime << flare.satellite;
					}
				}

				Vec3d pos = i.key()->getAltAzPosApparent(pcore);

				i.value().v = flareFound ?  17 : v; // block extra report
				i.value().altitude = pos.latitude();
				i.value().azimuth = M_PI - pos.longitude();
				i.value().angleToSun = i.key()->sunReflAngle;

				double t;
				if (flareFound)
					t = 1./24;
				else
				if (i.value().altitude<0)
					t = qMax((-i.value().altitude)*57,1.) / 5600;
				else
				if (i.value().angleToSun>0)
					t = qMax(i.value().angleToSun,1.) / (4*86400);
				else
				{
					//qDebug() << "IRIDIUM warn2: alt, angleToSun = " <<i.value().altitude << i.value().angleToSun;
					t = 0.25/1440; // we should never be here, but assuming 1/4 minute to leave this
				}
				i.value().nextJD = predictionJD + t;
				if (nextJD>i.value().nextJD)
					nextJD = i.value().nextJD;
			}
		}
		predictionJD = nextJD;
	}

	//Satellite::timeShift = 0.;
	if (isTimeNow)
		pcore->setTimeNow();
	else
		pcore->setJD(currentJD);

	return predictions;
}
#endif
// close SATELLITES_PLUGIN_IRIDIUM
#endif

void Satellites::createSuperGroupsList()
{
	QString communications = "communications", navigation = "navigation", scientific = "scientific",
		earthresources = "earth resources", gps = "gps", glonass = "glonass", geostationary = "geostationary";
	satSuperGroupsMap = {
	        { "geo", communications },
	        { "geo", geostationary },
	        { "intelsat", communications },
	        { "eutelsat", communications },
	        { "telesat", communications },	        
	        { "ses", communications },
	        { "iridium", communications },
	        { "iridium-NEXT", communications },
	        { "starlink", communications },
	        { "qianfan", communications },
	        { "hulianwang", communications },
	        { "kuiper", communications },
	        { "yamal", communications },
	        { "oneweb", communications },
	        { "orbcomm", communications },
	        { "globalstar", communications },
	        { "swarm", communications },
	        { "amateur", communications },
	        { "x-comm", communications },
	        { "other-comm", communications },
	        { "satnogs", communications },
	        { "gorizont", communications },
	        { "raduga", communications },
	        { "raduga", geostationary },
	        { "molniya", communications },
	        { "gnss", navigation },
	        { "gps", navigation },
	        { "gps-ops", navigation },
	        { "gps-ops", gps },
	        { "glonass", navigation },
	        { "glo-ops", navigation },
	        { "glo-ops", glonass },
	        { "galileo", navigation },
	        { "beidou", navigation },
	        { "sbas", navigation },
	        { "nnss", navigation },
	        { "musson", navigation },
	        { "science", scientific },
	        { "geodetic", scientific },
	        { "engineering", scientific },
	        { "education", scientific },
	        { "goes", scientific },
	        { "goes", earthresources },
	        { "resource", earthresources },
	        { "sarsat", earthresources },
	        { "dmc", earthresources },
	        { "tdrss", earthresources },
	        { "argos", earthresources },
	        { "planet", earthresources },
	        { "spire", earthresources }
	};
}

void Satellites::translations()
{
#if 0
	// Satellite groups
	//
	// *** Generic groups (not related to CelesTrak groups)
	//
	// TRANSLATORS: Satellite group: Communication satellites
	N_("communications");
	// TRANSLATORS: Satellite group: Navigation satellites
	N_("navigation");
	// TRANSLATORS: Satellite group: Scientific satellites
	N_("scientific");
	// TRANSLATORS: Satellite group: Earth Resources satellites
	N_("earth resources");
	// TRANSLATORS: Satellite group: Satellites in geostationary orbit
	N_("geostationary");
	// TRANSLATORS: Satellite group: Satellites that are no longer functioning
	N_("non-operational");
	// TRANSLATORS: Satellite group: Satellites belonging to the space observatories
	N_("observatory");	
	// TRANSLATORS: Satellite group: The Indian Regional Navigation Satellite System (IRNSS) is an autonomous regional satellite navigation system being developed by the Indian Space Research Organisation (ISRO) which would be under complete control of the Indian government.
	N_("irnss");
	// TRANSLATORS: Satellite group: The Quasi-Zenith Satellite System (QZSS), is a proposed three-satellite regional time transfer system and Satellite Based Augmentation System for the Global Positioning System, that would be receivable within Japan.
	N_("qzss");
	// TRANSLATORS: Satellite group: Satellites belonging to the COSMOS satellites
	N_("cosmos");
	// TRANSLATORS: Satellite group: Debris of satellites
	N_("debris");
	// TRANSLATORS: Satellite group: Crewed satellites
	N_("crewed");
	// TRANSLATORS: Satellite group: Satellites of ISS resupply missions
	N_("resupply");
	// TRANSLATORS: Satellite group: are known to broadcast TV signals
	N_("tv");
	// TRANSLATORS: Satellite group: Satellites belonging to the GONETS satellites
	N_("gonets");
	//
	// *** Special-Interest Satellites [CelesTrak groups]
	//
	// TRANSLATORS: Satellite group: Last 30 Days' Launches
	// TRANSLATORS: CelesTrak source [Last 30 Days' Launches]: https://celestrak.org/NORAD/elements/gp.php?GROUP=last-30-days&FORMAT=csv
	N_("last-30-days");
	// TRANSLATORS: Satellite group: Space stations	
	// TRANSLATORS: CelesTrak source [Space Stations]: https://celestrak.org/NORAD/elements/gp.php?GROUP=stations&FORMAT=csv
	N_("stations");
	// TRANSLATORS: Satellite group: Bright/naked-eye-visible satellites
	// TRANSLATORS: CelesTrak source [100 (or so) Brightest]: https://celestrak.org/NORAD/elements/gp.php?GROUP=visual&FORMAT=csv
	N_("visual");
	// TRANSLATORS: Satellite group: Active Satellites
	// TRANSLATORS: CelesTrak source [Active Satellites]: https://celestrak.org/NORAD/elements/gp.php?GROUP=active&FORMAT=csv
	N_("active");
	// TRANSLATORS: Satellite group: Analyst Satellites
	// TRANSLATORS: CelesTrak source [Analyst Satellites]: https://celestrak.org/NORAD/elements/gp.php?GROUP=analyst&FORMAT=csv
	N_("analyst");
	//
	// *** Weather & Earth Resources Satellites [CelesTrak groups]
	//
	// TRANSLATORS: Satellite group: Weather (meteorological) satellites
	// TRANSLATORS: CelesTrak source [Weather]: https://celestrak.org/NORAD/elements/gp.php?GROUP=weather&FORMAT=csv
	N_("weather");
	// TRANSLATORS: Satellite group: Earth Resources satellites
	// TRANSLATORS: CelesTrak source [Earth Resources]: https://celestrak.org/NORAD/elements/gp.php?GROUP=resource&FORMAT=csv
	N_("resource");
	// TRANSLATORS: Satellite group: Search & Rescue (SARSAT) satellites
	// TRANSLATORS: CelesTrak source [Search & Rescue (SARSAT)]: https://celestrak.org/NORAD/elements/gp.php?GROUP=sarsat&FORMAT=csv
	N_("sarsat");
	// TRANSLATORS: Satellite group: Disaster Monitoring satellites
	// TRANSLATORS: CelesTrak source [Disaster Monitoring]: https://celestrak.org/NORAD/elements/gp.php?GROUP=dmc&FORMAT=csv
	N_("dmc");
	// TRANSLATORS: Satellite group: The Tracking and Data Relay Satellite System (TDRSS) is a network of communications satellites and ground stations used by NASA for space communications.
	// TRANSLATORS: CelesTrak source [Tracking and Data Relay Satellite System (TDRSS)]: https://celestrak.org/NORAD/elements/gp.php?GROUP=tdrss&FORMAT=csv
	N_("tdrss");
	// TRANSLATORS: Satellite group: ARGOS Data Collection System satellites
	// TRANSLATORS: CelesTrak source [ARGOS Data Collection System]: https://celestrak.org/NORAD/elements/gp.php?GROUP=argos&FORMAT=csv
	N_("argos");
	// TRANSLATORS: Satellite group: Satellites belonging to the Planet satellites
	// TRANSLATORS: CelesTrak source [Planet]: https://celestrak.org/NORAD/elements/gp.php?GROUP=planet&FORMAT=csv
	N_("planet");
	// TRANSLATORS: Satellite group: Satellites belonging to the Spire constellation (LEMUR satellites)
	// TRANSLATORS: CelesTrak source [Spire]: https://celestrak.org/NORAD/elements/gp.php?GROUP=spire&FORMAT=csv
	N_("spire");	
	//
	// *** Communications Satellites [CelesTrak groups]
	//
	// TRANSLATORS: Satellite group: Active Geosynchronous Satellites
	// TRANSLATORS: CelesTrak source [Active Geosynchronous]: https://celestrak.org/NORAD/elements/gp.php?GROUP=geo&FORMAT=csv
	N_("geo");
	// TRANSLATORS: Satellite group: Satellites belonging to the INTELSAT satellites
	// TRANSLATORS: CelesTrak source [Intelsat]: https://celestrak.org/NORAD/elements/gp.php?GROUP=intelsat&FORMAT=csv
	N_("intelsat");
	// TRANSLATORS: Satellite group: Satellites belonging to the EUTELSAT satellites
	// TRANSLATORS: CelesTrak source [Intelsat]: https://celestrak.org/NORAD/elements/gp.php?GROUP=eutelsat&FORMAT=csv
	N_("eutelsat");
	// TRANSLATORS: Satellite group: Satellites belonging to the SES satellites
	// TRANSLATORS: CelesTrak source [SES]: https://celestrak.org/NORAD/elements/gp.php?GROUP=ses&FORMAT=csv
	N_("ses");
	// TRANSLATORS: Satellite group: Satellites belonging to the Iridium NEXT constellation (Iridium is a proper name)
	// TRANSLATORS: CelesTrak source [Iridium NEXT]: https://celestrak.org/NORAD/elements/gp.php?GROUP=iridium-NEXT&FORMAT=csv
	N_("iridium-NEXT");
	// TRANSLATORS: Satellite group: Satellites belonging to the Starlink constellation (Starlink is a proper name)
	// TRANSLATORS: CelesTrak source [Starlink]: https://celestrak.org/NORAD/elements/gp.php?GROUP=starlink&FORMAT=csv
	N_("starlink");
	// TRANSLATORS: Satellite group: Satellites belonging to the OneWeb constellation (OneWeb is a proper name)
	// TRANSLATORS: CelesTrak source [OneWeb]: https://celestrak.org/NORAD/elements/gp.php?GROUP=oneweb&FORMAT=csv
	N_("oneweb");
	// TRANSLATORS: Satellite group: Satellites belonging to the ORBCOMM satellites
	// TRANSLATORS: CelesTrak source [Orbcomm]: https://celestrak.org/NORAD/elements/gp.php?GROUP=orbcomm&FORMAT=csv
	N_("orbcomm");
	// TRANSLATORS: Satellite group: Satellites belonging to the GLOBALSTAR satellites
	// TRANSLATORS: CelesTrak source [Globalstar]: https://celestrak.org/NORAD/elements/gp.php?GROUP=globalstar&FORMAT=csv
	N_("globalstar");
	// TRANSLATORS: Satellite group: Amateur radio (ham) satellites
	// TRANSLATORS: CelesTrak source [Amateur Radio]: https://celestrak.org/NORAD/elements/gp.php?GROUP=amateur&FORMAT=csv
	N_("amateur");
	// TRANSLATORS: Satellite group: Experimental communication satellites
	// TRANSLATORS: CelesTrak source [Experimental]: https://celestrak.org/NORAD/elements/gp.php?GROUP=x-comm&FORMAT=csv
	N_("x-comm");
	// TRANSLATORS: Satellite group: Other communication satellites
	// TRANSLATORS: CelesTrak source [Other Comm]: https://celestrak.org/NORAD/elements/gp.php?GROUP=other-comm&FORMAT=csv
	N_("other-comm");
	// TRANSLATORS: Satellite group: Satellites belonging to the SatNOGS satellites
	// TRANSLATORS: CelesTrak source [SatNOGS]: https://celestrak.org/NORAD/elements/gp.php?GROUP=satnogs&FORMAT=csv
	N_("satnogs");
	// TRANSLATORS: Satellite group: Satellites belonging to the Qianfan constellation (Qianfan is a proper name)
	// TRANSLATORS: CelesTrak source [Qianfan]: https://celestrak.org/NORAD/elements/gp.php?GROUP=qianfan&FORMAT=csv
	N_("qianfan");
	// TRANSLATORS: Satellite group: Satellites belonging to the Hulianwang constellation (Hulianwang is a proper name)
	// TRANSLATORS: CelesTrak source [Hulianwang Digui]: https://celestrak.org/NORAD/elements/gp.php?GROUP=hulianwang&FORMAT=csv
	N_("hulianwang");
	// TRANSLATORS: CelesTrak source [Kuiper]: https://celestrak.org/NORAD/elements/gp.php?GROUP=kuiper&FORMAT=csv
	N_("kuiper");
	// TRANSLATORS: Satellite group: Satellites belonging to the Yamal satellites
	N_("yamal");
	// TRANSLATORS: Satellite group: Satellites belonging to the Gorizont satellites
	N_("gorizont");
	// TRANSLATORS: Satellite group: Satellites belonging to the Raduga satellites
	N_("raduga");
	// TRANSLATORS: Satellite group: Satellites belonging to the Molniya satellites
	N_("molniya");
	//
	// *** Navigation Satellites [CelesTrak groups]
	//
	// TRANSLATORS: Satellite group: Satellites belonging to the GNSS satellites
	// TRANSLATORS: CelesTrak source [GNSS]: https://celestrak.org/NORAD/elements/gnss.txt
	// TRANSLATORS: CelesTrak source [GNSS]: https://celestrak.org/NORAD/elements/gp.php?GROUP=gnss&FORMAT=csv
	N_("gnss");
	// TRANSLATORS: Satellite group: Satellites belonging to the GPS constellation (the Global Positioning System)
	N_("gps");
	// TRANSLATORS: Satellite group: Satellites belonging to the GPS constellation (the Global Positioning System)
	// TRANSLATORS: CelesTrak source [GPS Operational]: https://celestrak.org/NORAD/elements/gp.php?GROUP=gps-ops&FORMAT=csv
	N_("gps-ops");
	// TRANSLATORS: Satellite group: Satellites belonging to the GLONASS constellation (GLObal NAvigation Satellite System)
	N_("glonass");
	// TRANSLATORS: Satellite group: Satellites belonging to the GLONASS constellation (GLObal NAvigation Satellite System)
	// TRANSLATORS: CelesTrak supplemental source [GLONASS Operational]: https://celestrak.org/NORAD/elements/gp.php?GROUP=glo-ops&FORMAT=csv
	N_("glo-ops");
	// TRANSLATORS: Satellite group: Satellites belonging to the Galileo constellation (global navigation satellite system by the European Union)
	// TRANSLATORS: CelesTrak source [Galileo]: https://celestrak.org/NORAD/elements/gp.php?GROUP=galileo&FORMAT=csv
	N_("galileo");
	// TRANSLATORS: Satellite group: Satellites belonging to the BeiDou constellation (BeiDou Navigation Satellite System)
	// TRANSLATORS: CelesTrak source [Beidou]: https://celestrak.org/NORAD/elements/gp.php?GROUP=beidou&FORMAT=csv
	N_("beidou");
	// TRANSLATORS: Satellite group: Satellite-Based Augmentation System (WAAS/EGNOS/MSAS)
	// TRANSLATORS: CelesTrak source [Satellite-Based Augmentation System (WAAS/EGNOS/MSAS)]: https://celestrak.org/NORAD/elements/gp.php?GROUP=sbas&FORMAT=csv
	N_("sbas");
	// TRANSLATORS: Satellite group: Navy Navigation Satellite System (NNSS)
	N_("nnss");
	// TRANSLATORS: Satellite group: Russian LEO Navigation Satellites
	N_("musson");
	//
	// *** Scientific Satellites [CelesTrak groups]
	//
	// TRANSLATORS: Satellite group: Space & Earth Science satellites
	// TRANSLATORS: CelesTrak source [Space & Earth Science]: https://celestrak.org/NORAD/elements/gp.php?GROUP=science&FORMAT=csv
	N_("science");
	// TRANSLATORS: Satellite group: Geodetic satellites
	N_("geodetic");
	// TRANSLATORS: Satellite group: Engineering satellites
	// TRANSLATORS: CelesTrak source [Engineering]: https://celestrak.org/NORAD/elements/gp.php?GROUP=engineering&FORMAT=csv
	N_("engineering");
	// TRANSLATORS: Satellite group: Education satellites
	// TRANSLATORS: CelesTrak source [Education]: https://celestrak.org/NORAD/elements/gp.php?GROUP=education&FORMAT=csv
	N_("education");
	//
	// *** Miscellaneous Satellites [CelesTrak groups]
	//
	// TRANSLATORS: Satellite group: Military satellites
	// TRANSLATORS: CelesTrak source [Miscellaneous Military]: https://celestrak.org/NORAD/elements/gp.php?GROUP=military&FORMAT=csv
	N_("military");
	// TRANSLATORS: Satellite group: Radar Calibration satellites
	// TRANSLATORS: CelesTrak source [Radar Calibration]: https://celestrak.org/NORAD/elements/gp.php?GROUP=radar&FORMAT=csv
	N_("radar");
	// TRANSLATORS: Satellite group: CubeSats (Cube Satellites)
	// TRANSLATORS: CelesTrak source [CubeSats]: https://celestrak.org/NORAD/elements/gp.php?GROUP=cubesat&FORMAT=csv
	N_("cubesat");
	// TRANSLATORS: Satellite group: Other satellites
	N_("other");
	//
	// *** Supplemental Two-Line Element Sets [CelesTrak groups]
	//
	// Probably the meteorological satellites
	// TRANSLATORS: Satellite group: Meteosat
	N_("meteosat");
	// Probably the communications satellites
	// TRANSLATORS: Satellite group: Telesat
	N_("telesat");
	// TRANSLATORS: Satellite group: ISS Segments
	N_("iss");
	// TRANSLATORS: Satellite group: CPF
	N_("cpf");

	// Satellite names - a few famous objects only
	// TRANSLATORS: Satellite name: International Space Station
	N_("ISS (ZARYA)");
	// TRANSLATORS: Satellite name: International Space Station
	N_("ISS (NAUKA)");
	// TRANSLATORS: Satellite name: International Space Station
	N_("ISS");
	// TRANSLATORS: Satellite name: Hubble Space Telescope
	N_("HST");
	// TRANSLATORS: Satellite name: Spektr-R Space Observatory (or RadioAstron)
	N_("SPEKTR-R");
	// TRANSLATORS: Satellite name: Spektr-RG Space Observatory
	N_("SPEKTR-RG");
	// TRANSLATORS: Satellite name: International Gamma-Ray Astrophysics Laboratory (INTEGRAL)
	N_("INTEGRAL");
	// TRANSLATORS: Satellite name: China's first space station name
	N_("TIANGONG 1");
	// TRANSLATORS: Satellite name: name of China's space station module
	N_("TIANHE");
	// TRANSLATORS: Satellite name: China's space station name (with name of base module)
	N_("TIANGONG (TIANHE)");
	// TRANSLATORS: Satellite name: China Space Station Tianhe core module
	N_("CSS (TIANHE)");
	// TRANSLATORS: Satellite name: China Space Station Wentian laboratory module
	N_("CSS (WENTIAN)");
	// TRANSLATORS: Satellite name: China Space Station Mengtian laboratory module
	N_("CSS (MENGTIAN)");

	// Special terms for communications
	// NOTE: Please remember to update Satellite::getCommLinkInfo() method after updating the list of terms
	// TRANSLATORS: An uplink (UL or U/L) is the link from a ground station to a satellite
	NC_("uplink", "comms");
	// TRANSLATORS: A downlink (DL) is the link from a satellite to a ground station
	NC_("downlink", "comms");
	// TRANSLATORS: The beacon (or radio beacon) is a device in the satellite, which emit one or more signals (normally on a fixed frequency) whose purpose is twofold: station-keeping information (telemetry) and locates the satellite (determines its azimuth and elevation) in the sky
	NC_("beacon", "comms");
	// TRANSLATORS: Telemetry is the collection of measurements or other data at satellites and their automatic transmission to receiving equipment (telecommunication) for monitoring
	NC_("telemetry", "comms");
	// TRANSLATORS: The channel for transmission of video data
	NC_("video", "comms");
	// TRANSLATORS: The broadband is wide bandwidth data transmission which transports multiple signals at a wide range of frequencies
	NC_("broadband", "comms");
	// TRANSLATORS: The channel for transmission of commands
	NC_("command", "comms");
	// TRANSLATORS: Meteorological is a service on the satellite for transmitting meteorological data to a ground station
	NC_("meteorological", "comms");
	// TRANSLATORS: Maritime is a service on the satellite
	NC_("maritime", "comms");
	// TRANSLATORS: Mobile is a service on the satellite
	NC_("mobile", "comms");
	// TRANSLATORS: Mobile telephony is a service on the satellite
	NC_("mobile telephony", "comms");
	// TRANSLATORS: A repeater is an electronic device that receives a signal and retransmits it.
	NC_("repeater", "comms");
	// TRANSLATORS: The digital repeater (or digipiter) is used in channels that transmit data by binary digital signals
	NC_("digipeater", "comms");
	// TRANSLATORS: A radio band is a small frequency band (a contiguous section of the range of the radio spectrum) in which channels are usually used or set aside for the same purpose. S-band for example.
	NC_("-band", "comms");
	NC_("crew voice", "comms");
	NC_("imaging", "comms");
	// TRANSLATORS: Some mode of communication via radio channel
	NC_("mode", "comms");

#endif
}
