/*
 * Stellarium
 * Space Station & Custom CCSDS OEM High-Precision Ephemeris Propagator & Importer
 */

#include "StationOemEphemeris.hpp"

#include "gsatellite/gTime.hpp"
#include "gsatellite/stdsat.h"

#include <QDate>
#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QTimeZone>
#include <QXmlStreamReader>
#include <QtMath>

#include <zlib.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>

namespace
{
constexpr double kMuEarthKm3S2     = 398600.4418;
constexpr double kJ2Earth          = 1.08262668e-3;
constexpr double kReEarthKm        = 6378.137;
constexpr double kOmegaEarthRadS   = 7.2921158553e-5; // WGS-84 sidereal Earth rotation rate [rad/s]
constexpr double kArcsecToRad      = M_PI / (180.0 * 3600.0);
constexpr double kDegToRad         = M_PI / 180.0;
constexpr double kRadToDeg         = 180.0 / M_PI;
constexpr double kMinEarthRadiusKm = 6450.0;
constexpr double kMaxEarthRadiusKm = 600000.0; // covers LEO, MEO, GEO, HEO & cislunar transfer
constexpr double kMinOrbitSpeedKmS = 0.05;
constexpr double kMaxOrbitSpeedKmS = 18.0;
constexpr int    kMaxRawFileBytes      = 16 * 1024 * 1024; // 16 MiB compressed/raw cap
constexpr int    kMaxUncompressedBytes = 32 * 1024 * 1024; // 32 MiB ZIP/GZIP bomb protection
constexpr int    kMaxStoredPoints      = 20000;

inline Vec3d gravityAccelJ2(const Vec3d& r)
{
	const double r2 = r[0] * r[0] + r[1] * r[1] + r[2] * r[2];
	const double rNorm = std::sqrt(r2);
	if (!std::isfinite(rNorm) || rNorm < 1000.0)
		return Vec3d(0.0, 0.0, 0.0);

	const double r3 = r2 * rNorm;
	const double r5 = r3 * r2;
	const double muOverR3 = -kMuEarthKm3S2 / r3;
	const double j2Factor = -1.5 * kJ2Earth * kMuEarthKm3S2 * (kReEarthKm * kReEarthKm) / r5;
	const double z2OverR2 = (r[2] * r[2]) / r2;
	const double xyScale  = muOverR3 + j2Factor * (1.0 - 5.0 * z2OverR2);
	const double zScale   = muOverR3 + j2Factor * (3.0 - 5.0 * z2OverR2);
	return Vec3d(r[0] * xyScale, r[1] * xyScale, r[2] * zScale);
}

// Passive coordinate-axis rotations: transform vector components into a frame rotated by +angle.
inline Vec3d rotX(const Vec3d& v, double a)
{
	const double c = std::cos(a);
	const double s = std::sin(a);
	return Vec3d(v[0], c * v[1] + s * v[2], -s * v[1] + c * v[2]);
}

inline Vec3d rotY(const Vec3d& v, double a)
{
	const double c = std::cos(a);
	const double s = std::sin(a);
	return Vec3d(c * v[0] - s * v[2], v[1], s * v[0] + c * v[2]);
}

inline Vec3d rotZ(const Vec3d& v, double a)
{
	const double c = std::cos(a);
	const double s = std::sin(a);
	return Vec3d(c * v[0] + s * v[1], -s * v[0] + c * v[1], v[2]);
}

struct PrecessionNutationAngles
{
	double zetaA = 0.0;
	double zA = 0.0;
	double thetaA = 0.0;
	double eps0 = 0.0;
	double dPsi = 0.0;
	double dEps = 0.0;
	double eps = 0.0;
	double eqEq = 0.0;
};

PrecessionNutationAngles computePrecessionNutation(double utcJd)
{
	PrecessionNutationAngles ang;
	const double T  = ((utcJd + 69.184 / 86400.0) - 2451545.0) / 36525.0;
	const double T2 = T * T;
	const double T3 = T2 * T;

	// IAU 1976 Lieske precession angles
	ang.zetaA  = (2306.2181 * T + 0.30188 * T2 + 0.017998 * T3) * kArcsecToRad;
	ang.zA     = (2306.2181 * T + 1.09468 * T2 + 0.018203 * T3) * kArcsecToRad;
	ang.thetaA = (2004.3109 * T - 0.42665 * T2 - 0.041833 * T3) * kArcsecToRad;
	ang.eps0   = (84381.448 - 46.8150 * T - 0.00059 * T2 + 0.001813 * T3) * kArcsecToRad;

	// Leading 10-term IAU 1980 nutation series (< 0.02 arcsec, < 0.7 m at LEO)
	const double l  = (134.96298139 + (1325.0 * 360.0 + 198.8673981) * T + 0.0086972 * T2 + T3 / 56250.0) * kDegToRad;
	const double lp = (357.52772333 + (  99.0 * 360.0 + 359.0503400) * T - 0.0001603 * T2 - T3 / 300000.0) * kDegToRad;
	const double F  = ( 93.27191028 + (1342.0 * 360.0 +  82.0175381) * T - 0.0036825 * T2 + T3 / 327270.0) * kDegToRad;
	const double D  = (297.85036306 + (1236.0 * 360.0 + 307.1114800) * T - 0.0019142 * T2 + T3 / 189474.0) * kDegToRad;
	const double Om = (125.04452222 - (   5.0 * 360.0 + 134.1362608) * T + 0.0020708 * T2 + T3 / 450000.0) * kDegToRad;

	struct NutTerm { int ml, mlp, mF, mD, mOm; double s0, s1, c0, c1; };
	static constexpr NutTerm kTerms[] = {
		{  0,  0,  0,  0,  1, -171996.0, -174.2,  92025.0,  8.9 },
		{  0,  0,  2, -2,  2,  -13187.0,   -1.6,   5736.0, -3.1 },
		{  0,  0,  2,  0,  2,   -2274.0,   -0.2,    977.0, -0.5 },
		{  0,  0,  0,  0,  2,    2062.0,    0.2,   -895.0,  0.5 },
		{  0,  1,  0,  0,  0,    1426.0,   -3.4,     54.0, -0.1 },
		{  1,  0,  0,  0,  0,     712.0,    0.1,     -7.0,  0.0 },
		{  0,  1,  2, -2,  2,    -517.0,    1.2,    224.0, -0.6 },
		{  0,  0,  2,  0,  1,    -386.0,   -0.4,    200.0,  0.0 },
		{  1,  0,  2,  0,  2,    -301.0,    0.0,    129.0, -0.1 },
		{  0, -1,  2, -2,  2,     217.0,   -0.5,    -95.0,  0.3 },
	};

	double dPsi0001 = 0.0;
	double dEps0001 = 0.0;
	for (const NutTerm& term : kTerms)
	{
		const double arg = term.ml * l + term.mlp * lp + term.mF * F + term.mD * D + term.mOm * Om;
		dPsi0001 += (term.s0 + term.s1 * T) * std::sin(arg);
		dEps0001 += (term.c0 + term.c1 * T) * std::cos(arg);
	}

	ang.dPsi = (dPsi0001 * 1e-4) * kArcsecToRad;
	ang.dEps = (dEps0001 * 1e-4) * kArcsecToRad;
	ang.eps  = ang.eps0 + ang.dEps;
	ang.eqEq = ang.dPsi * std::cos(ang.eps0);
	return ang;
}

// IERS TAI - UTC leap second table (1972 -> 2026+)
double taiMinusUtcSeconds(double utcJd)
{
	struct LeapEntry { double jd; double dAT; };
	static constexpr LeapEntry kLeaps[] = {
		{ 2457754.5, 37.0 }, // 2017-01-01
		{ 2457204.5, 36.0 }, // 2015-07-01
		{ 2456109.5, 35.0 }, // 2012-07-01
		{ 2454832.5, 34.0 }, // 2009-01-01
		{ 2453736.5, 33.0 }, // 2006-01-01
		{ 2451179.5, 32.0 }, // 1999-01-01
		{ 2450630.5, 31.0 }, // 1997-07-01
		{ 2450083.5, 30.0 }, // 1996-01-01
		{ 2449534.5, 29.0 }, // 1994-07-01
		{ 2449169.5, 28.0 }, // 1993-07-01
		{ 2448804.5, 27.0 }, // 1992-07-01
		{ 2448257.5, 26.0 }, // 1991-01-01
		{ 2447892.5, 25.0 }, // 1990-01-01
		{ 2447161.5, 24.0 }, // 1988-01-01
		{ 2446247.5, 23.0 }, // 1985-07-01
		{ 2445516.5, 22.0 }, // 1983-07-01
		{ 2445151.5, 21.0 }, // 1982-07-01
		{ 2444786.5, 20.0 }, // 1981-07-01
		{ 2444239.5, 19.0 }, // 1980-01-01
	};
	for (const LeapEntry& e : kLeaps)
	{
		if (utcJd >= e.jd)
			return e.dAT;
	}
	return 10.0;
}

inline uint16_t readLe16(const uchar* p)
{
	return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}

inline uint32_t readLe32(const uchar* p)
{
	return static_cast<uint32_t>(p[0])
	     | (static_cast<uint32_t>(p[1]) << 8)
	     | (static_cast<uint32_t>(p[2]) << 16)
	     | (static_cast<uint32_t>(p[3]) << 24);
}

// Streaming zlib inflate with strict output byte cap (protects against ZIP/GZIP bombs).
bool inflateBounded(const QByteArray& compressed, int windowBits, int maxOutBytes,
                    QByteArray& outPlain, QString& errOut)
{
	outPlain.clear();
	z_stream zs;
	std::memset(&zs, 0, sizeof(zs));
	zs.next_in = reinterpret_cast<Bytef*>(const_cast<char*>(compressed.constData()));
	zs.avail_in = static_cast<uInt>(compressed.size());

	if (inflateInit2(&zs, windowBits) != Z_OK)
	{
		errOut = QStringLiteral("zlib 初始化失败");
		return false;
	}

	char chunk[32768];
	int ret = Z_OK;
	while (ret != Z_STREAM_END)
	{
		zs.next_out = reinterpret_cast<Bytef*>(chunk);
		zs.avail_out = sizeof(chunk);
		ret = inflate(&zs, Z_NO_FLUSH);
		if (ret != Z_OK && ret != Z_STREAM_END)
		{
			inflateEnd(&zs);
			errOut = QStringLiteral("压缩流损坏或不受支持 (zlib=%1)").arg(ret);
			return false;
		}
		const int produced = static_cast<int>(sizeof(chunk) - zs.avail_out);
		if (outPlain.size() + produced > maxOutBytes)
		{
			inflateEnd(&zs);
			errOut = QStringLiteral("解压后体积超过 %1 MB 上限，已拦截").arg(maxOutBytes / (1024 * 1024));
			return false;
		}
		if (produced > 0)
			outPlain.append(chunk, produced);
		if (zs.avail_in == 0 && produced == 0 && ret != Z_STREAM_END)
		{
			inflateEnd(&zs);
			errOut = QStringLiteral("压缩数据不完整（提前截断）");
			return false;
		}
	}

	inflateEnd(&zs);
	return true;
}

// Extract the best OEM candidate file from a ZIP archive (supports Stored/Deflate,
// Data Descriptor via Central Directory, skips __MACOSX / directories / hidden files).
bool extractOemFromZip(const QByteArray& zipBytes, QByteArray& outPayload, QString& outEntryName, QString& errOut)
{
	const int len = zipBytes.size();
	if (len < 22)
	{
		errOut = QStringLiteral("ZIP 文件头不完整");
		return false;
	}
	const uchar* data = reinterpret_cast<const uchar*>(zipBytes.constData());

	struct ZipEntryInfo
	{
		QString name;
		uint16_t flags = 0;
		uint16_t method = 0;
		uint32_t compSize = 0;
		uint32_t uncompSize = 0;
		uint32_t localHeaderOffset = 0;
		int score = 0;
	};
	QVector<ZipEntryInfo> entries;

	// Prefer Central Directory (handles Data Descriptor bit 3 reliably)
	int eocdPos = -1;
	const int minEocdSearch = qMax(0, len - 65557);
	for (int i = len - 22; i >= minEocdSearch; --i)
	{
		if (data[i] == 0x50 && data[i + 1] == 0x4b && data[i + 2] == 0x05 && data[i + 3] == 0x06)
		{
			eocdPos = i;
			break;
		}
	}

	auto scoreEntryName = [](const QString& name) -> int {
		if (name.isEmpty() || name.endsWith(QLatin1Char('/')))
			return -100;
		const QString lower = name.toLower();
		if (lower.startsWith(QLatin1String("__macosx/")) || lower.contains(QLatin1String("/._")) || lower.startsWith(QLatin1String("._")))
			return -100;
		if (lower.endsWith(QLatin1String(".ds_store")))
			return -100;
		if (lower.endsWith(QLatin1String(".oem"))) return 100;
		if (lower.endsWith(QLatin1String(".dat"))) return 90;
		if (lower.endsWith(QLatin1String(".eph")) || lower.endsWith(QLatin1String(".e"))) return 85;
		if (lower.endsWith(QLatin1String(".xml"))) return 80;
		if (lower.endsWith(QLatin1String(".txt"))) return 70;
		if (lower.contains(QLatin1String("oem"))) return 60;
		return 10;
	};

	if (eocdPos >= 0)
	{
		const uint16_t totalEntries = readLe16(data + eocdPos + 10);
		const uint32_t cdOffset = readLe32(data + eocdPos + 16);
		int pos = static_cast<int>(cdOffset);
		for (int i = 0; i < totalEntries && pos + 46 <= len; ++i)
		{
			if (readLe32(data + pos) != 0x02014b50u)
				break;
			ZipEntryInfo e;
			e.flags = readLe16(data + pos + 8);
			e.method = readLe16(data + pos + 10);
			e.compSize = readLe32(data + pos + 20);
			e.uncompSize = readLe32(data + pos + 24);
			const uint16_t nameLen = readLe16(data + pos + 28);
			const uint16_t extraLen = readLe16(data + pos + 30);
			const uint16_t commentLen = readLe16(data + pos + 32);
			e.localHeaderOffset = readLe32(data + pos + 42);
			if (pos + 46 + nameLen > len)
				break;
			e.name = QString::fromUtf8(zipBytes.constData() + pos + 46, nameLen);
			e.score = scoreEntryName(e.name);
			if (e.score > 0)
				entries.append(e);
			pos += 46 + nameLen + extraLen + commentLen;
		}
	}

	// Fallback: sequential local file header scan (for minimal/synthetic ZIPs without EOCD)
	if (entries.isEmpty())
	{
		int pos = 0;
		while (pos + 30 <= len && readLe32(data + pos) == 0x04034b50u)
		{
			ZipEntryInfo e;
			e.flags = readLe16(data + pos + 6);
			e.method = readLe16(data + pos + 8);
			e.compSize = readLe32(data + pos + 18);
			e.uncompSize = readLe32(data + pos + 22);
			const uint16_t nameLen = readLe16(data + pos + 26);
			const uint16_t extraLen = readLe16(data + pos + 28);
			e.localHeaderOffset = static_cast<uint32_t>(pos);
			if (pos + 30 + nameLen > len)
				break;
			e.name = QString::fromUtf8(zipBytes.constData() + pos + 30, nameLen);
			e.score = scoreEntryName(e.name);
			if (e.score > 0)
				entries.append(e);
			if (e.compSize == 0 && (e.flags & 0x08u) != 0)
				break;
			pos += 30 + nameLen + extraLen + static_cast<int>(e.compSize);
		}
	}

	if (entries.isEmpty())
	{
		errOut = QStringLiteral("ZIP 压缩包中未找到可用的 OEM 文本/数据文件");
		return false;
	}

	std::stable_sort(entries.begin(), entries.end(),
		[](const ZipEntryInfo& a, const ZipEntryInfo& b) { return a.score > b.score; });

	QString lastErr;
	for (const ZipEntryInfo& e : entries)
	{
		if ((e.flags & 0x01u) != 0)
		{
			lastErr = QStringLiteral("ZIP 文件已加密，请先解压后再导入");
			continue;
		}
		if (e.uncompSize > static_cast<uint32_t>(kMaxUncompressedBytes))
		{
			lastErr = QStringLiteral("ZIP 内文件解压体积超过 %1 MB 上限").arg(kMaxUncompressedBytes / (1024 * 1024));
			continue;
		}
		const int lhPos = static_cast<int>(e.localHeaderOffset);
		if (lhPos < 0 || lhPos + 30 > len || readLe32(data + lhPos) != 0x04034b50u)
		{
			lastErr = QStringLiteral("ZIP 局部文件头损坏");
			continue;
		}
		const uint16_t lhNameLen = readLe16(data + lhPos + 26);
		const uint16_t lhExtraLen = readLe16(data + lhPos + 28);
		const int dataStart = lhPos + 30 + lhNameLen + lhExtraLen;
		if (dataStart < 0 || e.compSize == 0 || dataStart + static_cast<int>(e.compSize) > len)
		{
			lastErr = QStringLiteral("ZIP 条目数据长度异常");
			continue;
		}
		const QByteArray comp = QByteArray::fromRawData(zipBytes.constData() + dataStart, static_cast<int>(e.compSize));
		QByteArray plain;
		if (e.method == 0)
		{
			if (comp.size() > kMaxUncompressedBytes)
			{
				lastErr = QStringLiteral("ZIP 内文件体积超限");
				continue;
			}
			plain = QByteArray(comp.constData(), comp.size());
		}
		else if (e.method == 8)
		{
			if (!inflateBounded(comp, -MAX_WBITS, kMaxUncompressedBytes, plain, lastErr))
				continue;
		}
		else
		{
			lastErr = QStringLiteral("不支持的 ZIP 压缩算法 (%1)").arg(e.method);
			continue;
		}

		// Prefer an entry that actually looks like OEM if multiple entries exist
		if (entries.size() == 1
		    || plain.contains("CCSDS_OEM")
		    || plain.contains("META_START")
		    || plain.contains("<oem")
		    || plain.contains("<stateVector"))
		{
			outPayload = std::move(plain);
			outEntryName = e.name;
			return true;
		}
		if (outPayload.isEmpty())
		{
			outPayload = std::move(plain);
			outEntryName = e.name;
		}
	}

	if (!outPayload.isEmpty())
		return true;

	errOut = lastErr.isEmpty() ? QStringLiteral("无法从 ZIP 中提取有效 OEM 数据") : lastErr;
	return false;
}

// Decode UTF-8 / UTF-16LE / UTF-16BE with BOM into QString, rejecting binary garbage.
bool decodeTextSafely(const QByteArray& bytes, QString& textOut, QString& errOut)
{
	if (bytes.isEmpty())
	{
		errOut = QStringLiteral("文件内容为空");
		return false;
	}
	const uchar* d = reinterpret_cast<const uchar*>(bytes.constData());
	const int n = bytes.size();

	if (n >= 2 && d[0] == 0xFF && d[1] == 0xFE)
	{
		// UTF-16 LE
		const int chars = (n - 2) / 2;
		textOut.resize(chars);
		for (int i = 0; i < chars; ++i)
			textOut[i] = QChar(readLe16(d + 2 + i * 2));
	}
	else if (n >= 2 && d[0] == 0xFE && d[1] == 0xFF)
	{
		// UTF-16 BE
		const int chars = (n - 2) / 2;
		textOut.resize(chars);
		for (int i = 0; i < chars; ++i)
		{
			const uint16_t ch = (static_cast<uint16_t>(d[2 + i * 2]) << 8) | static_cast<uint16_t>(d[3 + i * 2]);
			textOut[i] = QChar(ch);
		}
	}
	else
	{
		int start = 0;
		if (n >= 3 && d[0] == 0xEF && d[1] == 0xBB && d[2] == 0xBF)
			start = 3;
		// Reject binary files containing NUL bytes
		const int checkLen = qMin(n - start, 4096);
		if (std::memchr(bytes.constData() + start, '\0', static_cast<size_t>(checkLen)) != nullptr)
		{
			errOut = QStringLiteral("检测到二进制内容，不是有效的 CCSDS OEM 文本/XML 文件");
			return false;
		}
		textOut = QString::fromUtf8(bytes.constData() + start, n - start);
	}

	// Normalize CRLF and legacy Mac CR to LF
	textOut.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
	textOut.replace(QLatin1Char('\r'), QLatin1Char('\n'));
	return true;
}

bool parseDoubleToken(QString token, double& outVal)
{
	token = token.trimmed();
	if (token.isEmpty())
		return false;
	// Support Fortran D-exponent notation (e.g., 1.2345D+03)
	token.replace(QLatin1Char('D'), QLatin1Char('E'));
	token.replace(QLatin1Char('d'), QLatin1Char('e'));
	bool ok = false;
	const double v = token.toDouble(&ok);
	if (!ok || !std::isfinite(v))
		return false;
	outVal = v;
	return true;
}

struct RawOemRow
{
	double rawJd = 0.0;
	Vec3d pos;
	Vec3d vel;
	bool unitsMeters = false;
};

struct RawOemBlock
{
	QString objectName;
	QString objectId;
	QString centerName;
	QString refFrame;
	QString timeSystem;
	double usableStartJd = 0.0;
	double usableStopJd = 0.0;
	bool hasUsableStart = false;
	bool hasUsableStop = false;
	bool commentHintMeters = false;
	QVector<RawOemRow> rows;
};

QString canonicalFrameName(const QString& raw)
{
	const QString f = raw.trimmed().toUpper();
	if (f.isEmpty() || f == QLatin1String("EME2000") || f == QLatin1String("J2000") || f == QLatin1String("EMEJ2000"))
		return QStringLiteral("EME2000");
	if (f == QLatin1String("ICRF") || f == QLatin1String("GCRF") || f == QLatin1String("ICRS") || f == QLatin1String("ECI"))
		return f;
	if (f == QLatin1String("MOD") || f == QLatin1String("MEAN_OF_DATE") || f == QLatin1String("EME_MOD"))
		return QStringLiteral("MOD");
	if (f == QLatin1String("TOD") || f == QLatin1String("TRUE_OF_DATE") || f == QLatin1String("EME_TOD"))
		return QStringLiteral("TOD");
	if (f == QLatin1String("TEME") || f == QLatin1String("TEME_OF_DATE") || f == QLatin1String("TEMEOFDATE"))
		return QStringLiteral("TEME");
	if (f.startsWith(QLatin1String("ITRF")) || f == QLatin1String("ECEF") || f == QLatin1String("FIXED")
	    || f == QLatin1String("GRC") || f == QLatin1String("TDR") || f == QLatin1String("PEF")
	    || f == QLatin1String("WGS84") || f == QLatin1String("EFG"))
		return f;
	return f;
}

bool isSupportedFrame(const QString& canonical)
{
	return canonical == QLatin1String("EME2000")
	    || canonical == QLatin1String("ICRF")
	    || canonical == QLatin1String("GCRF")
	    || canonical == QLatin1String("ICRS")
	    || canonical == QLatin1String("ECI")
	    || canonical == QLatin1String("MOD")
	    || canonical == QLatin1String("TOD")
	    || canonical == QLatin1String("TEME")
	    || canonical.startsWith(QLatin1String("ITRF"))
	    || canonical == QLatin1String("ECEF")
	    || canonical == QLatin1String("FIXED")
	    || canonical == QLatin1String("GRC")
	    || canonical == QLatin1String("TDR")
	    || canonical == QLatin1String("PEF")
	    || canonical == QLatin1String("WGS84")
	    || canonical == QLatin1String("EFG");
}

bool isSupportedTimeSystem(const QString& ts)
{
	const QString u = ts.trimmed().toUpper();
	return u.isEmpty() || u == QLatin1String("UTC") || u == QLatin1String("UT1")
	    || u == QLatin1String("TAI") || u == QLatin1String("TT") || u == QLatin1String("TDT")
	    || u == QLatin1String("GPS") || u == QLatin1String("TDB");
}

double roundDigits(double v, int digits)
{
	const double f = std::pow(10.0, digits);
	return std::round(v * f) / f;
}

} // namespace

bool StationOemTrack::coversJd(double utcJd) const
{
	if (!isValid() || !std::isfinite(utcJd))
		return false;
	if (utcJd < validFromJd || utcJd > validUntilJd)
		return false;
	for (const StationOemSegment& seg : segments)
	{
		if (seg.states.size() >= 2 && utcJd >= seg.startJd && utcJd <= seg.endJd)
			return true;
	}
	return false;
}

namespace StationOemEphemeris
{

QString normalizeCosparId(const QString& raw)
{
	QString s = raw.trimmed().toUpper();
	if (s.isEmpty())
		return QString();
	// Normalize "1998-067-A" -> "1998-067A"
	static const QRegularExpression kExtraHyphen(QStringLiteral("^(\\d{4})-(\\d{3})-([A-Z0-9]+)$"));
	const QRegularExpressionMatch m = kExtraHyphen.match(s);
	if (m.hasMatch())
		return m.captured(1) + QLatin1Char('-') + m.captured(2) + m.captured(3);
	return s;
}

bool parseCcsdsTimestampToJd(const QString& text, double& outJd)
{
	const QString s = text.trimmed();
	if (s.isEmpty())
		return false;

	// Format 1: Calendar ISO "YYYY-MM-DD[T ]hh:mm:ss[.fff][Z]"
	static const QRegularExpression kCalRe(
		QStringLiteral("^(\\d{4})-(\\d{2})-(\\d{2})[T ](\\d{2}):(\\d{2}):(\\d{2})(?:\\.(\\d+))?Z?$"),
		QRegularExpression::CaseInsensitiveOption);
	QRegularExpressionMatch m = kCalRe.match(s);
	if (m.hasMatch())
	{
		const int year = m.captured(1).toInt();
		const int month = m.captured(2).toInt();
		const int day = m.captured(3).toInt();
		const int hour = m.captured(4).toInt();
		const int minute = m.captured(5).toInt();
		const int second = m.captured(6).toInt();
		const QString fracStr = m.captured(7);
		const double fracSec = fracStr.isEmpty() ? 0.0 : (QStringLiteral("0.") + fracStr).toDouble();

		if (hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 60)
			return false;
		const QDate qd(year, month, day);
		if (!qd.isValid())
			return false;
		// QDate::toJulianDay() returns integer JD at 12:00 noon, so 00:00 UTC is toJulianDay() - 0.5
		const double baseJd = static_cast<double>(qd.toJulianDay()) - 0.5;
		const double secOfDay = hour * 3600.0 + minute * 60.0 + second + fracSec;
		outJd = baseJd + secOfDay / 86400.0;
		return std::isfinite(outJd);
	}

	// Format 2: CCSDS Day-Of-Year "YYYY-DDD[T ]hh:mm:ss[.fff][Z]"
	static const QRegularExpression kDoyRe(
		QStringLiteral("^(\\d{4})-(\\d{3})[T ](\\d{2}):(\\d{2}):(\\d{2})(?:\\.(\\d+))?Z?$"),
		QRegularExpression::CaseInsensitiveOption);
	m = kDoyRe.match(s);
	if (m.hasMatch())
	{
		const int year = m.captured(1).toInt();
		const int doy = m.captured(2).toInt();
		const int hour = m.captured(3).toInt();
		const int minute = m.captured(4).toInt();
		const int second = m.captured(5).toInt();
		const QString fracStr = m.captured(6);
		const double fracSec = fracStr.isEmpty() ? 0.0 : (QStringLiteral("0.") + fracStr).toDouble();

		const int maxDoy = QDate::isLeapYear(year) ? 366 : 365;
		if (doy < 1 || doy > maxDoy || hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 60)
			return false;
		const QDate jan1(year, 1, 1);
		if (!jan1.isValid())
			return false;
		const double baseJd = static_cast<double>(jan1.toJulianDay()) - 0.5 + static_cast<double>(doy - 1);
		const double secOfDay = hour * 3600.0 + minute * 60.0 + second + fracSec;
		outJd = baseJd + secOfDay / 86400.0;
		return std::isfinite(outJd);
	}

	return false;
}

bool convertTimeSystemToUtcJd(double rawJd, const QString& timeSystem, double& outUtcJd)
{
	if (!std::isfinite(rawJd))
		return false;
	const QString ts = timeSystem.trimmed().toUpper();
	if (ts.isEmpty() || ts == QLatin1String("UTC") || ts == QLatin1String("UT1"))
	{
		outUtcJd = rawJd;
		return true;
	}
	double taiJd = rawJd;
	if (ts == QLatin1String("TAI"))
	{
		taiJd = rawJd;
	}
	else if (ts == QLatin1String("TT") || ts == QLatin1String("TDT"))
	{
		taiJd = rawJd - 32.184 / 86400.0;
	}
	else if (ts == QLatin1String("GPS"))
	{
		// Exact relation: TAI - GPS = 19.0 seconds
		taiJd = rawJd + 19.0 / 86400.0;
	}
	else if (ts == QLatin1String("TDB"))
	{
		const double T = (rawJd - 2451545.0) / 36525.0;
		const double g = (357.528 + 35999.050 * T) * kDegToRad;
		const double ttJd = rawJd - (0.001657 * std::sin(g) + 0.000014 * std::sin(2.0 * g)) / 86400.0;
		taiJd = ttJd - 32.184 / 86400.0;
	}
	else
	{
		return false;
	}

	// Two-pass exact lookup across leap-second boundaries
	double approxUtc = taiJd - taiMinusUtcSeconds(taiJd) / 86400.0;
	outUtcJd = taiJd - taiMinusUtcSeconds(approxUtc) / 86400.0;
	return std::isfinite(outUtcJd);
}

void j2000ToTeme(double utcJd, const Vec3d& posJ2kKm, const Vec3d& velJ2kKmS,
                 Vec3d& posTemeKm, Vec3d& velTemeKmS)
{
	const PrecessionNutationAngles a = computePrecessionNutation(utcJd);
	auto rotate = [&](const Vec3d& vJ2k) -> Vec3d {
		const Vec3d mod = rotZ(rotY(rotZ(vJ2k, -a.zetaA), a.thetaA), -a.zA);
		const Vec3d tod = rotX(rotZ(rotX(mod, a.eps0), -a.dPsi), -a.eps);
		return rotZ(tod, a.eqEq);
	};
	posTemeKm = rotate(posJ2kKm);
	velTemeKmS = rotate(velJ2kKmS);
}

void temeToJ2000(double utcJd, const Vec3d& posTemeKm, const Vec3d& velTemeKmS,
                 Vec3d& posJ2kKm, Vec3d& velJ2kKmS)
{
	const PrecessionNutationAngles a = computePrecessionNutation(utcJd);
	auto invRotate = [&](const Vec3d& vTeme) -> Vec3d {
		const Vec3d tod = rotZ(vTeme, -a.eqEq);
		const Vec3d mod = rotX(rotZ(rotX(tod, a.eps), a.dPsi), -a.eps0);
		return rotZ(rotY(rotZ(mod, a.zA), -a.thetaA), a.zetaA);
	};
	posJ2kKm = invRotate(posTemeKm);
	velJ2kKmS = invRotate(velTemeKmS);
}

bool convertFrameToJ2000(const QString& frameName, double utcJd,
                         const Vec3d& posInKm, const Vec3d& velInKmS,
                         Vec3d& posJ2kKm, Vec3d& velJ2kKmS)
{
	const QString f = canonicalFrameName(frameName);
	if (f == QLatin1String("EME2000") || f == QLatin1String("ICRF")
	    || f == QLatin1String("GCRF") || f == QLatin1String("ICRS") || f == QLatin1String("ECI"))
	{
		posJ2kKm = posInKm;
		velJ2kKmS = velInKmS;
		return true;
	}
	if (f == QLatin1String("MOD"))
	{
		const PrecessionNutationAngles a = computePrecessionNutation(utcJd);
		posJ2kKm  = rotZ(rotY(rotZ(posInKm, a.zA), -a.thetaA), a.zetaA);
		velJ2kKmS = rotZ(rotY(rotZ(velInKmS, a.zA), -a.thetaA), a.zetaA);
		return true;
	}
	if (f == QLatin1String("TOD"))
	{
		const PrecessionNutationAngles a = computePrecessionNutation(utcJd);
		auto todToJ2k = [&](const Vec3d& vTod) -> Vec3d {
			const Vec3d mod = rotX(rotZ(rotX(vTod, a.eps), a.dPsi), -a.eps0);
			return rotZ(rotY(rotZ(mod, a.zA), -a.thetaA), a.zetaA);
		};
		posJ2kKm  = todToJ2k(posInKm);
		velJ2kKmS = todToJ2k(velInKmS);
		return true;
	}
	if (f == QLatin1String("TEME"))
	{
		temeToJ2000(utcJd, posInKm, velInKmS, posJ2kKm, velJ2kKmS);
		return true;
	}
	if (f.startsWith(QLatin1String("ITRF")) || f == QLatin1String("ECEF") || f == QLatin1String("FIXED")
	    || f == QLatin1String("GRC") || f == QLatin1String("TDR") || f == QLatin1String("PEF")
	    || f == QLatin1String("WGS84") || f == QLatin1String("EFG"))
	{
		const gTime gEpoch(utcJd);
		const double gmst = gEpoch.toThetaGMST();
		// r_TEME = Rz(-GMST) * r_ECEF
		const Vec3d rTeme = rotZ(posInKm, -gmst);
		const Vec3d vRot  = rotZ(velInKmS, -gmst);
		// v_TEME = Rz(-GMST) * v_ECEF + omega_Earth x r_TEME
		const Vec3d vTeme(
			vRot[0] - kOmegaEarthRadS * rTeme[1],
			vRot[1] + kOmegaEarthRadS * rTeme[0],
			vRot[2]);
		temeToJ2000(utcJd, rTeme, vTeme, posJ2kKm, velJ2kKmS);
		return true;
	}
	return false;
}

StationOemParseResult parseRawOemBytes(const QByteArray& rawBytes, const QString& fileNameHint)
{
	StationOemParseResult res;
	if (rawBytes.isEmpty())
	{
		res.error = QStringLiteral("OEM 文件为空");
		return res;
	}
	if (rawBytes.size() > kMaxRawFileBytes)
	{
		res.error = QStringLiteral("文件超过 %1 MB 上限").arg(kMaxRawFileBytes / (1024 * 1024));
		return res;
	}

	QByteArray payload = rawBytes;
	QString effectiveName = fileNameHint;

	// Container detection: ZIP ("PK\x03\x04") or GZIP ("\x1f\x8b")
	if (payload.size() >= 4
	    && static_cast<uchar>(payload.at(0)) == 0x50
	    && static_cast<uchar>(payload.at(1)) == 0x4B
	    && static_cast<uchar>(payload.at(2)) == 0x03
	    && static_cast<uchar>(payload.at(3)) == 0x04)
	{
		QByteArray extracted;
		QString entryName;
		QString zipErr;
		if (!extractOemFromZip(payload, extracted, entryName, zipErr))
		{
			res.error = zipErr;
			return res;
		}
		payload = std::move(extracted);
		if (!entryName.isEmpty())
			effectiveName = entryName;
	}
	else if (payload.size() >= 2
	    && static_cast<uchar>(payload.at(0)) == 0x1F
	    && static_cast<uchar>(payload.at(1)) == 0x8B)
	{
		QByteArray inflated;
		QString gzErr;
		if (!inflateBounded(payload, 16 + MAX_WBITS, kMaxUncompressedBytes, inflated, gzErr))
		{
			res.error = gzErr;
			return res;
		}
		payload = std::move(inflated);
	}

	QString text;
	if (!decodeTextSafely(payload, text, res.error))
		return res;

	QString creationDate;
	QString originator;
	QString globalObjectName;
	QString globalObjectId;
	QVector<RawOemBlock> rawBlocks;

	const QString trimmedStart = text.trimmed();
	const bool isXml = trimmedStart.startsWith(QLatin1String("<?xml"), Qt::CaseInsensitive)
	                || trimmedStart.startsWith(QLatin1String("<oem"), Qt::CaseInsensitive)
	                || trimmedStart.contains(QLatin1String("<stateVector>"), Qt::CaseInsensitive);

	if (isXml)
	{
		// CCSDS OEM XML parser (CCSDS 505.0-B)
		QXmlStreamReader xml(text);
		RawOemBlock* cur = nullptr;
		bool inStateVector = false;
		bool inCovariance = false;
		QString epochStr;
		double x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0;
		bool hx = false, hy = false, hz = false, hvx = false, hvy = false, hvz = false;
		bool rowMetersPos = false;
		bool rowMetersVel = false;

		while (!xml.atEnd())
		{
			const auto tok = xml.readNext();
			if (tok == QXmlStreamReader::StartElement)
			{
				const QString tag = xml.name().toString().toUpper();
				if (tag == QLatin1String("SEGMENT"))
				{
					rawBlocks.append(RawOemBlock());
					cur = &rawBlocks.last();
				}
				else if (tag == QLatin1String("COVARIANCEMATRIX"))
				{
					inCovariance = true;
				}
				else if (tag == QLatin1String("STATEVECTOR") && !inCovariance)
				{
					if (!cur)
					{
						rawBlocks.append(RawOemBlock());
						cur = &rawBlocks.last();
					}
					inStateVector = true;
					epochStr.clear();
					hx = hy = hz = hvx = hvy = hvz = false;
					rowMetersPos = rowMetersVel = false;
				}
				else if (inStateVector)
				{
					const QString units = xml.attributes().value(QStringLiteral("units")).toString().trimmed().toLower();
					const QString val = xml.readElementText().trimmed();
					if (tag == QLatin1String("EPOCH"))
						epochStr = val;
					else if (tag == QLatin1String("X")) { hx = parseDoubleToken(val, x); if (units == QLatin1String("m")) rowMetersPos = true; }
					else if (tag == QLatin1String("Y")) { hy = parseDoubleToken(val, y); if (units == QLatin1String("m")) rowMetersPos = true; }
					else if (tag == QLatin1String("Z")) { hz = parseDoubleToken(val, z); if (units == QLatin1String("m")) rowMetersPos = true; }
					else if (tag == QLatin1String("X_DOT")) { hvx = parseDoubleToken(val, vx); if (units == QLatin1String("m/s")) rowMetersVel = true; }
					else if (tag == QLatin1String("Y_DOT")) { hvy = parseDoubleToken(val, vy); if (units == QLatin1String("m/s")) rowMetersVel = true; }
					else if (tag == QLatin1String("Z_DOT")) { hvz = parseDoubleToken(val, vz); if (units == QLatin1String("m/s")) rowMetersVel = true; }
				}
				else if (!inCovariance)
				{
					if (tag == QLatin1String("CREATION_DATE"))
						creationDate = xml.readElementText().trimmed();
					else if (tag == QLatin1String("ORIGINATOR"))
						originator = xml.readElementText().trimmed();
					else if (tag == QLatin1String("OBJECT_NAME"))
					{
						const QString v = xml.readElementText().trimmed();
						if (cur) cur->objectName = v;
						if (globalObjectName.isEmpty()) globalObjectName = v;
					}
					else if (tag == QLatin1String("OBJECT_ID"))
					{
						const QString v = xml.readElementText().trimmed();
						if (cur) cur->objectId = v;
						if (globalObjectId.isEmpty()) globalObjectId = v;
					}
					else if (tag == QLatin1String("CENTER_NAME"))
					{
						const QString v = xml.readElementText().trimmed().toUpper();
						if (cur) cur->centerName = v;
					}
					else if (tag == QLatin1String("REF_FRAME"))
					{
						const QString v = xml.readElementText().trimmed().toUpper();
						if (cur) cur->refFrame = v;
					}
					else if (tag == QLatin1String("TIME_SYSTEM"))
					{
						const QString v = xml.readElementText().trimmed().toUpper();
						if (cur) cur->timeSystem = v;
					}
					else if (tag == QLatin1String("USEABLE_START_TIME") && cur)
					{
						double jd = 0.0;
						if (parseCcsdsTimestampToJd(xml.readElementText().trimmed(), jd))
						{
							cur->usableStartJd = jd;
							cur->hasUsableStart = true;
						}
					}
					else if (tag == QLatin1String("USEABLE_STOP_TIME") && cur)
					{
						double jd = 0.0;
						if (parseCcsdsTimestampToJd(xml.readElementText().trimmed(), jd))
						{
							cur->usableStopJd = jd;
							cur->hasUsableStop = true;
						}
					}
				}
			}
			else if (tok == QXmlStreamReader::EndElement)
			{
				const QString tag = xml.name().toString().toUpper();
				if (tag == QLatin1String("COVARIANCEMATRIX"))
					inCovariance = false;
				else if (tag == QLatin1String("STATEVECTOR") && inStateVector)
				{
					inStateVector = false;
					double rawJd = 0.0;
					if (cur && hx && hy && hz && hvx && hvy && hvz && parseCcsdsTimestampToJd(epochStr, rawJd))
					{
						RawOemRow r;
						r.rawJd = rawJd;
						r.pos = rowMetersPos ? Vec3d(x * 1e-3, y * 1e-3, z * 1e-3) : Vec3d(x, y, z);
						r.vel = rowMetersVel ? Vec3d(vx * 1e-3, vy * 1e-3, vz * 1e-3) : Vec3d(vx, vy, vz);
						r.unitsMeters = rowMetersPos || rowMetersVel;
						cur->rows.append(r);
					}
				}
			}
		}
		if (xml.hasError())
		{
			res.error = QStringLiteral("CCSDS OEM XML 解析失败：%1").arg(xml.errorString());
			return res;
		}
	}
	else
	{
		// CCSDS OEM KVN parser (1.0 / 2.0 / 3.0)
		bool inMeta = false;
		bool inCovariance = false;
		RawOemBlock* cur = nullptr;
		QString lastFrame;
		QString lastTimeSystem;
		QString lastCenter;

		const QStringList lines = text.split(QLatin1Char('\n'));
		for (const QString& rawLine : lines)
		{
			const QString line = rawLine.trimmed();
			if (line.isEmpty())
				continue;

			const QString upper = line.toUpper();
			if (upper == QLatin1String("META_START"))
			{
				inMeta = true;
				inCovariance = false;
				rawBlocks.append(RawOemBlock());
				cur = &rawBlocks.last();
				continue;
			}
			if (upper == QLatin1String("META_STOP"))
			{
				inMeta = false;
				continue;
			}
			if (upper == QLatin1String("COVARIANCE_START"))
			{
				inCovariance = true;
				continue;
			}
			if (upper == QLatin1String("COVARIANCE_STOP"))
			{
				inCovariance = false;
				continue;
			}
			if (inCovariance)
				continue;

			if (upper.startsWith(QLatin1String("COMMENT")))
			{
				if (cur && (upper.contains(QLatin1String("UNIT IS M ")) || upper.contains(QLatin1String("UNITS: M")) || upper.contains(QLatin1String("METERS"))))
					cur->commentHintMeters = true;
				continue;
			}

			const int eqIdx = line.indexOf(QLatin1Char('='));
			if (inMeta || (eqIdx > 0 && !line.at(0).isDigit()))
			{
				if (eqIdx > 0)
				{
					const QString key = line.left(eqIdx).trimmed().toUpper();
					const QString val = line.mid(eqIdx + 1).trimmed();
					if (key == QLatin1String("CREATION_DATE")) creationDate = val;
					else if (key == QLatin1String("ORIGINATOR")) originator = val;
					else if (key == QLatin1String("OBJECT_NAME"))
					{
						if (cur) cur->objectName = val;
						if (globalObjectName.isEmpty()) globalObjectName = val;
					}
					else if (key == QLatin1String("OBJECT_ID"))
					{
						if (cur) cur->objectId = val;
						if (globalObjectId.isEmpty()) globalObjectId = val;
					}
					else if (key == QLatin1String("CENTER_NAME"))
					{
						lastCenter = val.toUpper();
						if (cur) cur->centerName = lastCenter;
					}
					else if (key == QLatin1String("REF_FRAME"))
					{
						lastFrame = val.toUpper();
						if (cur) cur->refFrame = lastFrame;
					}
					else if (key == QLatin1String("TIME_SYSTEM"))
					{
						lastTimeSystem = val.toUpper();
						if (cur) cur->timeSystem = lastTimeSystem;
					}
					else if (key == QLatin1String("USEABLE_START_TIME") && cur)
					{
						double jd = 0.0;
						if (parseCcsdsTimestampToJd(val, jd))
						{
							cur->usableStartJd = jd;
							cur->hasUsableStart = true;
						}
					}
					else if (key == QLatin1String("USEABLE_STOP_TIME") && cur)
					{
						double jd = 0.0;
						if (parseCcsdsTimestampToJd(val, jd))
						{
							cur->usableStopJd = jd;
							cur->hasUsableStop = true;
						}
					}
				}
				continue;
			}

			// State vector line: EPOCH X Y Z VX VY VZ [AX AY AZ]
			const QStringList toks = line.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
			if (toks.size() < 7)
				continue;

			double rawJd = 0.0;
			int numOffset = 1;
			if (!parseCcsdsTimestampToJd(toks.at(0), rawJd))
			{
				// Handle space-separated "YYYY-MM-DD hh:mm:ss.fff"
				if (toks.size() >= 8 && parseCcsdsTimestampToJd(toks.at(0) + QLatin1Char(' ') + toks.at(1), rawJd))
					numOffset = 2;
				else
					continue;
			}
			if (toks.size() < numOffset + 6)
				continue;

			double x = 0, y = 0, z = 0, vx = 0, vy = 0, vz = 0;
			if (!parseDoubleToken(toks.at(numOffset + 0), x)
			    || !parseDoubleToken(toks.at(numOffset + 1), y)
			    || !parseDoubleToken(toks.at(numOffset + 2), z)
			    || !parseDoubleToken(toks.at(numOffset + 3), vx)
			    || !parseDoubleToken(toks.at(numOffset + 4), vy)
			    || !parseDoubleToken(toks.at(numOffset + 5), vz))
				continue;

			if (!cur)
			{
				rawBlocks.append(RawOemBlock());
				cur = &rawBlocks.last();
				cur->refFrame = lastFrame;
				cur->timeSystem = lastTimeSystem;
				cur->centerName = lastCenter;
			}
			RawOemRow row;
			row.rawJd = rawJd;
			row.pos = Vec3d(x, y, z);
			row.vel = Vec3d(vx, vy, vz);
			cur->rows.append(row);
		}
	}

	if (rawBlocks.isEmpty())
	{
		res.error = QStringLiteral("未解析到有效的 CCSDS OEM 状态矢量数据（需包含 EPOCH X Y Z VX VY VZ）");
		return res;
	}

	auto track = QSharedPointer<StationOemTrack>::create();
	track->name = globalObjectName;
	track->objectId = normalizeCosparId(globalObjectId);
	track->originator = originator;
	track->creationDate = creationDate;
	track->userImported = true;
	track->importedAt = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);

	QString primaryFrame;
	QString primaryTimeSystem;
	bool warnedMeters = false;
	bool warnedDownsample = false;
	bool warnedUt1 = false;
	int droppedOutOfBounds = 0;

	for (const RawOemBlock& blk : rawBlocks)
	{
		if (blk.rows.size() < 2)
			continue;

		const QString center = blk.centerName.trimmed().toUpper();
		if (!center.isEmpty() && center != QLatin1String("EARTH") && center != QLatin1String("GEOCENTRIC"))
		{
			res.error = QStringLiteral("仅支持以地球 (EARTH) 为中心天体的 OEM，当前文件中心天体为：%1").arg(center);
			return res;
		}

		const QString frame = canonicalFrameName(blk.refFrame);
		if (!isSupportedFrame(frame))
		{
			res.error = QStringLiteral("暂不支持该参考坐标系：%1（支持 EME2000/GCRF/ICRF/MOD/TOD/TEME/ITRF/ECEF）").arg(blk.refFrame);
			return res;
		}

		const QString ts = blk.timeSystem.trimmed().isEmpty() ? QStringLiteral("UTC") : blk.timeSystem.trimmed().toUpper();
		if (!isSupportedTimeSystem(ts))
		{
			res.error = QStringLiteral("暂不支持该时间系统：%1（支持 UTC/UT1/TAI/TT/GPS/TDB）").arg(ts);
			return res;
		}

		if (primaryFrame.isEmpty()) primaryFrame = frame;
		if (primaryTimeSystem.isEmpty()) primaryTimeSystem = ts;
		if (ts == QLatin1String("UT1") && !warnedUt1)
		{
			res.warnings.append(QStringLiteral("时间系统为 UT1，已按 UTC 近似处理（偏差 < 1 秒）"));
			warnedUt1 = true;
		}

		// Auto-detect meters vs kilometers if not already converted from XML units
		bool scaleMetersToKm = false;
		if (!blk.rows.constFirst().unitsMeters)
		{
			int meterVotes = 0;
			const int sampleCount = qMin(blk.rows.size(), 16);
			for (int i = 0; i < sampleCount; ++i)
			{
				const double r = blk.rows.at(i).pos.norm();
				const double v = blk.rows.at(i).vel.norm();
				if (r >= 6.45e6 && r <= 6.0e8 && v >= 50.0 && v <= 18000.0)
					++meterVotes;
			}
			if (meterVotes >= (sampleCount + 1) / 2 || (blk.commentHintMeters && meterVotes > 0))
			{
				scaleMetersToKm = true;
				if (!warnedMeters)
				{
					res.warnings.append(QStringLiteral("自动检测到米制单位 (m / m/s)，已换算为 km / km/s"));
					warnedMeters = true;
				}
			}
		}

		// Convert all rows in this block into canonical EME2000 / UTC / km & km/s
		QVector<StationOemState> converted;
		converted.reserve(blk.rows.size());
		for (const RawOemRow& r : blk.rows)
		{
			// Honor USEABLE_START_TIME / USEABLE_STOP_TIME if present (with 1ms tolerance)
			if (blk.hasUsableStart && r.rawJd < blk.usableStartJd - 1e-8)
				continue;
			if (blk.hasUsableStop && r.rawJd > blk.usableStopJd + 1e-8)
				continue;

			Vec3d pKm = scaleMetersToKm ? (r.pos * 1e-3) : r.pos;
			Vec3d vKmS = scaleMetersToKm ? (r.vel * 1e-3) : r.vel;

			double utcJd = 0.0;
			if (!convertTimeSystemToUtcJd(r.rawJd, ts, utcJd))
				continue;

			Vec3d pJ2k, vJ2k;
			if (!convertFrameToJ2000(frame, utcJd, pKm, vKmS, pJ2k, vJ2k))
				continue;

			const double rNorm = pJ2k.norm();
			const double vNorm = vJ2k.norm();
			if (!std::isfinite(rNorm) || !std::isfinite(vNorm)
			    || rNorm < kMinEarthRadiusKm || rNorm > kMaxEarthRadiusKm
			    || vNorm < kMinOrbitSpeedKmS || vNorm > kMaxOrbitSpeedKmS)
			{
				++droppedOutOfBounds;
				continue;
			}

			StationOemState st;
			st.jd = utcJd;
			st.posKm = pJ2k;
			st.velKmS = vJ2k;
			converted.append(st);
		}

		if (converted.size() < 2)
			continue;

		// Estimate nominal step and orbit-adaptive max gap
		QVector<double> dts;
		for (int i = 1; i < qMin(converted.size(), 40); ++i)
		{
			const double dtSec = (converted.at(i).jd - converted.at(i - 1).jd) * 86400.0;
			if (dtSec > 0.5 && dtSec <= 7200.0)
				dts.append(dtSec);
		}
		std::sort(dts.begin(), dts.end());
		const double nominalStepSec = dts.isEmpty() ? 240.0 : dts.at(dts.size() / 2);
		const double orbitRadius = converted.constFirst().posKm.norm();
		const double maxOrbitGapSec = (orbitRadius > 15000.0) ? 7200.0 : 3600.0;
		const double maxGapSec = qBound(60.0, qMax(nominalStepSec * 1.65, nominalStepSec + 30.0), maxOrbitGapSec);

		// Split into smooth maneuver-free segments (handling duplicates, impulsive burns, backward time, gaps)
		auto flushSeg = [&](const QVector<StationOemState>& segStates) {
			if (segStates.size() < 2)
				return;
			StationOemSegment seg;
			seg.stepSec = nominalStepSec;
			// Downsample ultra-dense segments (> 10,000 pts with < 60s cadence) to ~60s while preserving endpoints
			if (segStates.size() > 10000 && nominalStepSec > 0.0 && nominalStepSec < 50.0)
			{
				const int stride = qMax(2, static_cast<int>(std::round(60.0 / nominalStepSec)));
				seg.states.reserve(segStates.size() / stride + 2);
				for (int k = 0; k < segStates.size(); k += stride)
					seg.states.append(segStates.at(k));
				if (seg.states.constLast().jd < segStates.constLast().jd - 1e-10)
					seg.states.append(segStates.constLast());
				seg.stepSec = nominalStepSec * stride;
				if (!warnedDownsample)
				{
					res.warnings.append(QStringLiteral("原始采样极高，已智能抽稀至约 60 秒步长以节省存储（保持亚毫米级插值精度）"));
					warnedDownsample = true;
				}
			}
			else
			{
				seg.states = segStates;
			}
			seg.startJd = seg.states.constFirst().jd;
			seg.endJd = seg.states.constLast().jd;
			track->segments.append(std::move(seg));
		};

		QVector<StationOemState> currentSeg;
		currentSeg.append(converted.constFirst());

		for (int i = 1; i < converted.size(); ++i)
		{
			const StationOemState& prev = currentSeg.constLast();
			const StationOemState& curSt = converted.at(i);
			const double dtSec = (curSt.jd - prev.jd) * 86400.0;

			if (std::fabs(dtSec) <= 1e-4)
			{
				// Identical timestamp: either duplicate row or impulsive maneuver discontinuity
				const double dp = (curSt.posKm - prev.posKm).norm();
				const double dv = (curSt.velKmS - prev.velKmS).norm();
				if (dp < 0.05 && dv < 0.001)
					continue; // benign duplicate
				// Impulsive maneuver -> split cleanly here
				flushSeg(currentSeg);
				currentSeg.clear();
				currentSeg.append(curSt);
				continue;
			}

			bool split = false;
			if (dtSec < 0.0 || dtSec > maxGapSec)
			{
				split = true;
			}
			else if (dtSec <= 600.0)
			{
				// Detect unannounced finite maneuver (> 0.08 km/s residual from two-body gravity)
				const double r0 = prev.posKm.norm();
				const double r1 = curSt.posKm.norm();
				const double f0 = -kMuEarthKm3S2 / (r0 * r0 * r0);
				const double f1 = -kMuEarthKm3S2 / (r1 * r1 * r1);
				const Vec3d dvPred = (prev.posKm * f0 + curSt.posKm * f1) * (0.5 * dtSec);
				const double dvErr = ((curSt.velKmS - prev.velKmS) - dvPred).norm();
				if (dvErr > 0.08)
					split = true;
			}

			if (split)
			{
				flushSeg(currentSeg);
				currentSeg.clear();
			}
			currentSeg.append(curSt);
		}
		flushSeg(currentSeg);
	}

	if (track->segments.isEmpty())
	{
		res.error = droppedOutOfBounds > 0
			? QStringLiteral("所有状态矢量均超出地球轨道物理范围（半径 6,450–600,000 km，速度 0.05–18 km/s）")
			: QStringLiteral("未找到包含至少 2 个有效连续时间点的 OEM 轨道段");
		return res;
	}

	if (track->totalPoints() > kMaxStoredPoints)
	{
		res.error = QStringLiteral("OEM 点数过多（%1 点，上限 %2 点），请缩短时间跨度或增大步长").arg(track->totalPoints()).arg(kMaxStoredPoints);
		return res;
	}

	double minJd = track->segments.constFirst().startJd;
	double maxJd = track->segments.constFirst().endJd;
	for (const StationOemSegment& seg : track->segments)
	{
		if (seg.startJd < minJd) minJd = seg.startJd;
		if (seg.endJd > maxJd) maxJd = seg.endJd;
	}
	track->validFromJd = minJd;
	track->validUntilJd = maxJd;
	track->originalFrame = primaryFrame;
	track->originalTimeSystem = primaryTimeSystem;
	track->warnings = res.warnings;

	QString label = !effectiveName.isEmpty() ? effectiveName : originator;
	if (label.isEmpty()) label = QStringLiteral("本地导入");
	track->source = QStringLiteral("用户导入 OEM (%1 · %2/%3)").arg(label, primaryFrame, primaryTimeSystem);

	res.ok = true;
	res.track = track;
	return res;
}

QHash<QString, StationOemTrackP> parseCatalogJson(const QByteArray& jsonBytes)
{
	QHash<QString, StationOemTrackP> tracks;
	if (jsonBytes.isEmpty())
		return tracks;

	QJsonParseError err;
	const QJsonDocument doc = QJsonDocument::fromJson(jsonBytes, &err);
	if (err.error != QJsonParseError::NoError || !doc.isObject())
		return tracks;

	const QJsonArray objects = doc.object().value(QStringLiteral("objects")).toArray();
	for (const QJsonValue& v : objects)
	{
		const QJsonObject obj = v.toObject();
		const QString noradId = obj.value(QStringLiteral("noradId")).toString().trimmed();
		const QString frame = obj.value(QStringLiteral("frame")).toString(QStringLiteral("EME2000")).trimmed().toUpper();
		const QString timeSystem = obj.value(QStringLiteral("timeSystem")).toString(QStringLiteral("UTC")).trimmed().toUpper();
		if (noradId.isEmpty() || (frame != QLatin1String("EME2000") && frame != QLatin1String("J2000")) || timeSystem != QLatin1String("UTC"))
			continue;

		auto track = QSharedPointer<StationOemTrack>::create();
		track->noradId = noradId;
		track->name = obj.value(QStringLiteral("name")).toString().trimmed();
		track->objectId = obj.value(QStringLiteral("objectId")).toString().trimmed();
		track->source = obj.value(QStringLiteral("source")).toString().trimmed();
		track->originator = obj.value(QStringLiteral("originator")).toString().trimmed();
		track->creationDate = obj.value(QStringLiteral("creationDate")).toString().trimmed();
		track->originalFrame = obj.value(QStringLiteral("originalFrame")).toString(frame).trimmed();
		track->originalTimeSystem = obj.value(QStringLiteral("originalTimeSystem")).toString(timeSystem).trimmed();
		track->importedAt = obj.value(QStringLiteral("importedAt")).toString().trimmed();
		track->stale = obj.value(QStringLiteral("stale")).toBool(false);
		track->userImported = obj.value(QStringLiteral("userImported")).toBool(false);
		for (const QJsonValue& wv : obj.value(QStringLiteral("warnings")).toArray())
		{
			const QString ws = wv.toString().trimmed();
			if (!ws.isEmpty()) track->warnings.append(ws);
		}

		const QJsonArray segArr = obj.value(QStringLiteral("segments")).toArray();
		track->segments.reserve(segArr.size());
		double minJd = 0.0;
		double maxJd = 0.0;
		bool haveBounds = false;

		for (const QJsonValue& sv : segArr)
		{
			const QJsonObject sobj = sv.toObject();
			const QJsonArray statesArr = sobj.value(QStringLiteral("states")).toArray();
			if (statesArr.size() < 2)
				continue;

			StationOemSegment seg;
			seg.stepSec = sobj.value(QStringLiteral("stepSec")).toDouble(240.0);
			seg.states.reserve(statesArr.size());

			double prevJd = -1.0;
			for (const QJsonValue& rowVal : statesArr)
			{
				const QJsonArray row = rowVal.toArray();
				if (row.size() < 7)
					continue;
				const double jd = row.at(0).toDouble(0.0);
				const double x  = row.at(1).toDouble(0.0);
				const double y  = row.at(2).toDouble(0.0);
				const double z  = row.at(3).toDouble(0.0);
				const double vx = row.at(4).toDouble(0.0);
				const double vy = row.at(5).toDouble(0.0);
				const double vz = row.at(6).toDouble(0.0);
				if (!std::isfinite(jd) || jd <= 2400000.0 || jd <= prevJd)
					continue;
				const double r = std::sqrt(x * x + y * y + z * z);
				const double vNorm = std::sqrt(vx * vx + vy * vy + vz * vz);
				if (!std::isfinite(r) || r < kMinEarthRadiusKm || r > kMaxEarthRadiusKm
				    || !std::isfinite(vNorm) || vNorm < kMinOrbitSpeedKmS || vNorm > kMaxOrbitSpeedKmS)
					continue;

				StationOemState st;
				st.jd = jd;
				st.posKm = Vec3d(x, y, z);
				st.velKmS = Vec3d(vx, vy, vz);
				seg.states.append(st);
				prevJd = jd;
			}

			if (seg.states.size() >= 2)
			{
				seg.startJd = seg.states.constFirst().jd;
				seg.endJd = seg.states.constLast().jd;
				if (!haveBounds)
				{
					minJd = seg.startJd;
					maxJd = seg.endJd;
					haveBounds = true;
				}
				else
				{
					if (seg.startJd < minJd) minJd = seg.startJd;
					if (seg.endJd > maxJd) maxJd = seg.endJd;
				}
				track->segments.append(std::move(seg));
			}
		}

		if (haveBounds && !track->segments.isEmpty())
		{
			track->validFromJd = minJd;
			track->validUntilJd = maxJd;
			tracks.insert(noradId, track);
		}
	}

	return tracks;
}

QByteArray serializeCatalogJson(const QHash<QString, StationOemTrackP>& tracks)
{
	QJsonArray objects;
	QStringList keys = tracks.keys();
	keys.sort();
	for (const QString& key : keys)
	{
		const StationOemTrackP& t = tracks.value(key);
		if (!t || !t->isValid())
			continue;
		QJsonObject obj;
		obj.insert(QStringLiteral("noradId"), t->noradId);
		obj.insert(QStringLiteral("name"), t->name);
		if (!t->objectId.isEmpty()) obj.insert(QStringLiteral("objectId"), t->objectId);
		obj.insert(QStringLiteral("source"), t->source);
		obj.insert(QStringLiteral("originator"), t->originator);
		obj.insert(QStringLiteral("creationDate"), t->creationDate);
		obj.insert(QStringLiteral("frame"), QStringLiteral("EME2000"));
		obj.insert(QStringLiteral("timeSystem"), QStringLiteral("UTC"));
		obj.insert(QStringLiteral("originalFrame"), t->originalFrame.isEmpty() ? QStringLiteral("EME2000") : t->originalFrame);
		obj.insert(QStringLiteral("originalTimeSystem"), t->originalTimeSystem.isEmpty() ? QStringLiteral("UTC") : t->originalTimeSystem);
		obj.insert(QStringLiteral("userImported"), t->userImported);
		if (!t->importedAt.isEmpty()) obj.insert(QStringLiteral("importedAt"), t->importedAt);
		obj.insert(QStringLiteral("validFromJd"), roundDigits(t->validFromJd, 10));
		obj.insert(QStringLiteral("validUntilJd"), roundDigits(t->validUntilJd, 10));
		obj.insert(QStringLiteral("totalPoints"), t->totalPoints());
		if (!t->warnings.isEmpty())
		{
			QJsonArray wArr;
			for (const QString& w : t->warnings) wArr.append(w);
			obj.insert(QStringLiteral("warnings"), wArr);
		}

		QJsonArray segArr;
		for (const StationOemSegment& seg : t->segments)
		{
			QJsonObject sobj;
			sobj.insert(QStringLiteral("startJd"), roundDigits(seg.startJd, 10));
			sobj.insert(QStringLiteral("endJd"), roundDigits(seg.endJd, 10));
			sobj.insert(QStringLiteral("stepSec"), seg.stepSec);
			QJsonArray stArr;
			for (const StationOemState& st : seg.states)
			{
				QJsonArray row;
				row.append(roundDigits(st.jd, 10));
				row.append(roundDigits(st.posKm[0], 6));
				row.append(roundDigits(st.posKm[1], 6));
				row.append(roundDigits(st.posKm[2], 6));
				row.append(roundDigits(st.velKmS[0], 8));
				row.append(roundDigits(st.velKmS[1], 8));
				row.append(roundDigits(st.velKmS[2], 8));
				stArr.append(row);
			}
			sobj.insert(QStringLiteral("states"), stArr);
			segArr.append(sobj);
		}
		obj.insert(QStringLiteral("segments"), segArr);
		objects.append(obj);
	}

	QJsonObject root;
	root.insert(QStringLiteral("schemaVersion"), 1);
	root.insert(QStringLiteral("generatedAt"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
	root.insert(QStringLiteral("objects"), objects);
	return QJsonDocument(root).toJson(QJsonDocument::Compact);
}

bool evaluateJ2000(const StationOemTrack& track, double utcJd, Vec3d& posJ2kKm, Vec3d& velJ2kKmS)
{
	if (!track.isValid() || !std::isfinite(utcJd) || utcJd < track.validFromJd || utcJd > track.validUntilJd)
		return false;

	const StationOemSegment* targetSeg = nullptr;
	for (const StationOemSegment& seg : track.segments)
	{
		if (seg.states.size() >= 2 && utcJd >= seg.startJd && utcJd <= seg.endJd)
		{
			targetSeg = &seg;
			break;
		}
	}
	if (!targetSeg)
		return false;

	const QVector<StationOemState>& states = targetSeg->states;
	auto it = std::lower_bound(states.constBegin(), states.constEnd(), utcJd,
		[](const StationOemState& st, double jd) { return st.jd < jd; });

	if (it == states.constBegin())
	{
		if (std::fabs(utcJd - it->jd) < 1e-12)
		{
			posJ2kKm = it->posKm;
			velJ2kKmS = it->velKmS;
			return true;
		}
		return false;
	}
	if (it == states.constEnd())
	{
		const StationOemState& last = states.constLast();
		if (std::fabs(utcJd - last.jd) < 1e-12)
		{
			posJ2kKm = last.posKm;
			velJ2kKmS = last.velKmS;
			return true;
		}
		return false;
	}

	const StationOemState& s1 = *it;
	const StationOemState& s0 = *(it - 1);
	const double h = (s1.jd - s0.jd) * 86400.0;
	const double maxGapSec = (s0.posKm.norm() > 15000.0) ? 7200.0 : 3600.0;
	if (!std::isfinite(h) || h <= 0.0 || h > maxGapSec)
		return false;

	const double u = qBound(0.0, ((utcJd - s0.jd) * 86400.0) / h, 1.0);
	const double u2 = u * u;
	const double u3 = u2 * u;
	const double u4 = u3 * u;
	const double u5 = u4 * u;

	// Quintic Hermite basis functions on [0, 1]
	const double h00 = 1.0 - 10.0 * u3 + 15.0 * u4 - 6.0 * u5;
	const double h10 = u - 6.0 * u3 + 8.0 * u4 - 3.0 * u5;
	const double h20 = 0.5 * u2 - 1.5 * u3 + 1.5 * u4 - 0.5 * u5;
	const double h01 = 10.0 * u3 - 15.0 * u4 + 6.0 * u5;
	const double h11 = -4.0 * u3 + 7.0 * u4 - 3.0 * u5;
	const double h21 = 0.5 * u3 - u4 + 0.5 * u5;

	// First derivatives w.r.t. u for exact analytical velocity
	const double dh00 = -30.0 * u2 + 60.0 * u3 - 30.0 * u4;
	const double dh10 = 1.0 - 18.0 * u2 + 32.0 * u3 - 15.0 * u4;
	const double dh20 = u - 4.5 * u2 + 6.0 * u3 - 2.5 * u4;
	const double dh01 = -dh00;
	const double dh11 = -12.0 * u2 + 28.0 * u3 - 15.0 * u4;
	const double dh21 = 1.5 * u2 - 4.0 * u3 + 2.5 * u4;

	const Vec3d a0 = gravityAccelJ2(s0.posKm);
	const Vec3d a1 = gravityAccelJ2(s1.posKm);
	const double h2 = h * h;
	const double invH = 1.0 / h;

	posJ2kKm = s0.posKm * h00 + s0.velKmS * (h * h10) + a0 * (h2 * h20)
	         + s1.posKm * h01 + s1.velKmS * (h * h11) + a1 * (h2 * h21);

	velJ2kKmS = s0.posKm * (dh00 * invH) + s0.velKmS * dh10 + a0 * (h * dh20)
	          + s1.posKm * (dh01 * invH) + s1.velKmS * dh11 + a1 * (h * dh21);

	return std::isfinite(posJ2kKm[0]) && std::isfinite(posJ2kKm[1]) && std::isfinite(posJ2kKm[2])
	    && std::isfinite(velJ2kKmS[0]) && std::isfinite(velJ2kKmS[1]) && std::isfinite(velJ2kKmS[2]);
}

bool evaluateTeme(const StationOemTrack& track, double utcJd, Vec3d& posTemeKm, Vec3d& velTemeKmS)
{
	Vec3d posJ2k, velJ2k;
	if (!evaluateJ2000(track, utcJd, posJ2k, velJ2k))
		return false;
	j2000ToTeme(utcJd, posJ2k, velJ2k, posTemeKm, velTemeKmS);
	return true;
}

Vec3d computeSubPoint(const Vec3d& posTemeKm, double utcJd)
{
	Vec3d result; // [0]=lat deg, [1]=lon deg, [2]=alt km (same layout as gSatTEME::computeSubPoint)
	const gTime gEpoch(utcJd);
	const double theta = std::atan2(posTemeKm[1], posTemeKm[0]);
	double lon = std::fmod(theta - gEpoch.toThetaGMST(), 2.0 * M_PI);

	const double r = std::sqrt(posTemeKm[0] * posTemeKm[0] + posTemeKm[1] * posTemeKm[1]);
	const double e2 = __f * (2.0 - __f);
	double lat = std::atan2(posTemeKm[2], r);

	double phi = 0.0;
	double c = 1.0;
	for (int iter = 0; iter < 12; ++iter)
	{
		phi = lat;
		const double sinPhi = std::sin(phi);
		c = 1.0 / std::sqrt(1.0 - e2 * sinPhi * sinPhi);
		lat = std::atan2(posTemeKm[2] + kReEarthKm * c * e2 * sinPhi, r);
		if (std::fabs(lat - phi) < 1e-10)
			break;
	}

	const double cosLat = std::cos(lat);
	const double altKm = (std::fabs(cosLat) > 1e-6)
		? (r / cosLat - kReEarthKm * c)
		: (std::fabs(posTemeKm[2]) - kReEarthKm * (1.0 - __f));

	if (lat > (M_PI / 2.0))
		lat -= 2.0 * M_PI;

	lat *= kRadToDeg;
	lon *= kRadToDeg;
	if (lon < -180.0) lon += 360.0;
	else if (lon > 180.0) lon -= 360.0;

	result[0] = lat;
	result[1] = lon;
	result[2] = altKm;
	return result;
}

QString formatUtcTimestamp(double utcJd)
{
	if (!std::isfinite(utcJd) || utcJd <= 2400000.0)
		return QString();
	const qint64 msecs = static_cast<qint64>(std::llround((utcJd - 2440587.5) * 86400000.0));
	const QDateTime dt = QDateTime::fromMSecsSinceEpoch(msecs, QTimeZone::utc());
	if (!dt.isValid())
		return QString();
	return dt.toString(QStringLiteral("yyyy-MM-dd HH:mm 'UTC'"));
}

} // namespace StationOemEphemeris
