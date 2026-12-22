#include "StarCatalogIndex.hpp"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFileInfo>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <memory>
#include <vector>

#include <QtEndian>

#include "StelFileMgr.hpp"

namespace occultation
{

namespace
{

constexpr double kPi = 3.14159265358979323846264338327950288;
constexpr double kDeg2Rad = kPi / 180.0;
constexpr double kObliquity = 23.439291111 * kDeg2Rad;
constexpr double kMasToRad = kPi / (180.0 * 3600.0 * 1000.0);
constexpr quint32 kStarCatalogMagic = 0x835F040Au;
constexpr qint32 kRaUnitsPerTurn = 129600000;
constexpr qint32 kMaxDecUnit = 32400000;

struct CatalogView
{
	QFile file;
	QString fileName;
	const uchar* data = nullptr;
	qint64 size = 0;
	int type = 0;
	int recordSize = 0;
	quint32 count = 0;
	qint64 base = 0;
	int accepted = 0;
	int acceptedLunar = 0;
	int acceptedSky = 0;
};

struct DecodedStar
{
	StarRecord rec;
	bool lunar = false;
	bool sky = false;
};

inline double roundHalfEven(double value)
{
	return std::nearbyint(value);
}

double eclipticLatitudeRad(double ra, double dec)
{
	const double sinB = std::sin(dec) * std::cos(kObliquity)
		- std::cos(dec) * std::sin(kObliquity) * std::sin(ra);
	return std::asin(std::max(-1.0, std::min(1.0, sinB)));
}

bool decodeStar(const CatalogView& view, quint32 index, DecodedStar& out)
{
	const uchar* p = view.data + view.base + quint64(index) * quint64(view.recordSize);
	double ra = 0.0;
	double dec = 0.0;
	double pmRa = 0.0;
	double pmDec = 0.0;
	double mag = 0.0;
	quint16 flags = 0;
	quint64 starId = 0;

	if (view.type == 0)
	{
		const qint64 gaiaId = qFromLittleEndian<qint64>(p);
		const qint32 x0 = qFromLittleEndian<qint32>(p + 8);
		const qint32 x1 = qFromLittleEndian<qint32>(p + 12);
		const qint32 x2 = qFromLittleEndian<qint32>(p + 16);
		const qint32 dx0 = qFromLittleEndian<qint32>(p + 20);
		const qint32 dx1 = qFromLittleEndian<qint32>(p + 24);
		const qint32 dx2 = qFromLittleEndian<qint32>(p + 28);
		const qint16 vmag = qFromLittleEndian<qint16>(p + 34);
		const quint32 hipRaw = quint32(p[45]) | (quint32(p[46]) << 8) | (quint32(p[47]) << 16);
		const quint32 hip = hipRaw >> 5;
		const double norm = std::sqrt(double(x0) * x0 + double(x1) * x1 + double(x2) * x2);
		if (!(norm > 0.0))
			return false;
		ra = std::atan2(double(x1), double(x0));
		if (ra < 0.0)
			ra += 2.0 * kPi;
		dec = std::asin(std::max(-1.0, std::min(1.0, double(x2) / norm)));
		const double cosDec = std::cos(dec);
		const double sinRa = std::sin(ra);
		const double cosRa = std::cos(ra);
		const double sinDec = std::sin(dec);
		const double pm0 = double(dx0) / 1000.0;
		const double pm1 = double(dx1) / 1000.0;
		const double pm2 = double(dx2) / 1000.0;
		pmRa = -sinRa * pm0 + cosRa * pm1;
		pmDec = -sinDec * cosRa * pm0 - sinDec * sinRa * pm1 + cosDec * pm2;
		if (gaiaId != 0)
		{
			starId = static_cast<quint64>(gaiaId);
			flags = 2;
		}
		else if (hip != 0)
		{
			starId = hip;
			flags = 1;
		}
		else
		{
			return false;
		}
		mag = double(vmag) / 1000.0;
	}
	else if (view.type == 1)
	{
		const qint64 gaiaId = qFromLittleEndian<qint64>(p);
		const qint32 x0 = qFromLittleEndian<qint32>(p + 8);
		const qint32 x1 = qFromLittleEndian<qint32>(p + 12);
		const qint32 dx0 = qFromLittleEndian<qint32>(p + 16);
		const qint32 dx1 = qFromLittleEndian<qint32>(p + 20);
		const qint16 vmag = qFromLittleEndian<qint16>(p + 26);
		ra = double(x0) * kMasToRad;
		dec = double(x1) * kMasToRad;
		const double pmRaRaw = double(dx0) / 1000.0;
		pmDec = double(dx1) / 1000.0;
		pmRa = pmRaRaw * std::cos(dec);
		mag = double(vmag) / 1000.0;
		if (gaiaId == 0)
			return false;
		starId = static_cast<quint64>(gaiaId);
		flags = 2;
	}
	else if (view.type == 2)
	{
		const qint64 gaiaId = qFromLittleEndian<qint64>(p);
		const quint32 x0 = quint32(p[8]) | (quint32(p[9]) << 8) | (quint32(p[10]) << 16);
		const quint32 x1 = quint32(p[11]) | (quint32(p[12]) << 8) | (quint32(p[13]) << 16);
		const quint8 vmagRaw = p[15];
		ra = double(x0) * 100.0 * kMasToRad;
		dec = (double(x1) - 90.0 * 36000.0) * 100.0 * kMasToRad;
		mag = double(vmagRaw) * 0.02 + 16.0;
		if (gaiaId == 0)
			return false;
		starId = static_cast<quint64>(gaiaId);
		flags = 2;
	}
	else
	{
		return false;
	}

	if (mag > 12.0)
		return false;
	const double bandLat = eclipticLatitudeRad(ra, dec);
	out.sky = mag <= 11.0;
	out.lunar = mag <= 12.0 && std::abs(bandLat) <= StarCatalogIndex::kLunarBandDeg * kDeg2Rad;
	if (!out.sky && !out.lunar)
		return false;

	double raUnit = roundHalfEven((ra / (2.0 * kPi)) * double(kRaUnitsPerTurn));
	qint32 raInt = static_cast<qint32>(std::llround(raUnit));
	raInt %= kRaUnitsPerTurn;
	if (raInt < 0)
		raInt += kRaUnitsPerTurn;
	qint32 decUnit = static_cast<qint32>(std::llround(roundHalfEven(dec * (180.0 / kPi) * 3600.0 * 100.0)));
	decUnit = std::max(-kMaxDecUnit, std::min(kMaxDecUnit, decUnit));
	const double pmRaRounded = roundHalfEven(std::max(-32767.0, std::min(32767.0, pmRa)));
	const double pmDecRounded = roundHalfEven(std::max(-32767.0, std::min(32767.0, pmDec)));
	const double magRounded = roundHalfEven(std::max(0.0, std::min(65535.0, mag * 100.0)));

	out.rec.raUnit = static_cast<quint32>(raInt);
	out.rec.decUnit = decUnit;
	out.rec.pmRa = static_cast<qint16>(pmRaRounded);
	out.rec.pmDec = static_cast<qint16>(pmDecRounded);
	out.rec.magCenti = static_cast<quint16>(magRounded);
	out.rec.flags = flags;
	out.rec.id = starId;
	return true;
}

bool openCatalog(const QString& fileName, CatalogView& view, QString& error)
{
	const QString path = StelFileMgr::findFile(QStringLiteral("stars/hip_gaia3/") + fileName);
	if (path.isEmpty())
	{
		error = QStringLiteral("star catalog not found: ") + fileName;
		return false;
	}
	view.file.setFileName(path);
	if (!view.file.open(QIODevice::ReadOnly))
	{
		error = QStringLiteral("star catalog cannot be opened: ") + fileName;
		return false;
	}
	view.size = view.file.size();
	if (view.size < 28 || view.size > (1ll << 31))
	{
		error = QStringLiteral("star catalog size is invalid: ") + fileName;
		return false;
	}
	view.data = view.file.map(0, view.size);
	if (!view.data)
	{
		error = QStringLiteral("star catalog cannot be mapped: ") + fileName;
		return false;
	}
	const uchar* d = view.data;
	auto rdU32 = [&](int offset) { return qFromLittleEndian<quint32>(d + offset); };
	const quint32 magic = rdU32(0);
	if (magic != kStarCatalogMagic)
	{
		error = QStringLiteral("unsupported star catalog magic: ") + fileName;
		return false;
	}
	view.type = static_cast<int>(rdU32(4));
	const quint32 level = rdU32(16);
	const float epoch = [&]() {
		quint32 bits = rdU32(24);
		float value = 0.0f;
		std::memcpy(&value, &bits, sizeof(float));
		return value;
	}();
	if (std::abs(epoch - StarCatalogIndex::kEpochJd) > 1e-6)
	{
		error = QStringLiteral("unexpected star catalog epoch: ") + fileName;
		return false;
	}
	if (view.type == 0) view.recordSize = 48;
	else if (view.type == 1) view.recordSize = 32;
	else if (view.type == 2) view.recordSize = 16;
	else
	{
		error = QStringLiteral("unsupported star catalog type: ") + fileName;
		return false;
	}
	const quint32 zones = 20u * (1u << (2u * level)) + 1u;
	view.base = 28 + qint64(zones) * 4;
	if (view.base + 4 > view.size)
	{
		error = QStringLiteral("star catalog header is truncated: ") + fileName;
		return false;
	}
	quint64 count64 = 0;
	for (quint32 i = 0; i < zones; ++i)
	{
		const qint64 off = 28 + qint64(i) * 4;
		if (off + 4 > view.size)
		{
			error = QStringLiteral("star catalog zone table is truncated: ") + fileName;
			return false;
		}
		count64 += qFromLittleEndian<quint32>(view.data + off);
	}
	if (count64 > 0xffffffffull
		|| view.base + qint64(count64) * view.recordSize != view.size)
	{
		error = QStringLiteral("star catalog size mismatch: ") + fileName;
		return false;
	}
	view.count = static_cast<quint32>(count64);
	return true;
}

QString configVersionString(const QJsonObject& config)
{
	const int version = config.value("version").toInt(0);
	return version > 0 ? QStringLiteral("v%1").arg(version) : QStringLiteral("bundled");
}

QString findDefaultConfigPath()
{
	QString path = StelFileMgr::findFile(QStringLiteral("stars/hip_gaia3/defaultStarsConfig.json"));
	if (!path.isEmpty())
		return path;
	return StelFileMgr::findFile(QStringLiteral("stars/hip_gaia3/starsConfig.json"));
}

} // namespace

bool StarCatalogIndex::load(const std::atomic<bool>* cancelFlag)
{
	if (loaded.load(std::memory_order_acquire))
		return true;
	{
		std::lock_guard<std::mutex> lock(m_mutex);
		if (m_attempted.load(std::memory_order_acquire))
			return false;
		m_attempted.store(true, std::memory_order_release);
		m_error.clear();
	}

	auto fail = [&](const QString& message) -> bool {
		std::lock_guard<std::mutex> lock(m_mutex);
		m_error = message;
		m_attempted.store(false, std::memory_order_release);
		return false;
	};

	const QString configPath = findDefaultConfigPath();
	if (configPath.isEmpty())
		return fail(QStringLiteral("star catalog configuration not found"));
	QFile configFile(configPath);
	if (!configFile.open(QIODevice::ReadOnly))
		return fail(QStringLiteral("star catalog configuration cannot be opened"));
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(configFile.readAll(), &parseError);
	if (parseError.error != QJsonParseError::NoError || !doc.isObject())
		return fail(QStringLiteral("star catalog configuration is invalid"));
	const QJsonObject config = doc.object();
	const QString version = configVersionString(config);
	const QJsonArray catalogs = config.value("catalogs").toArray();

	std::vector<std::unique_ptr<CatalogView>> views;
	views.reserve(catalogs.size());
	for (const QJsonValue& value : catalogs)
	{
		const QJsonObject entry = value.toObject();
		const QString fileName = entry.value("fileName").toString().trimmed();
		if (fileName.isEmpty())
			continue;
		const bool checked = entry.value("checked").toBool(true);
		if (!checked)
			continue;
		const QString path = StelFileMgr::findFile(QStringLiteral("stars/hip_gaia3/") + fileName);
		if (path.isEmpty())
			return fail(QStringLiteral("required star catalog not ready: ") + fileName);
		auto view = std::make_unique<CatalogView>();
		view->fileName = fileName;
		QString openError;
		if (!openCatalog(fileName, *view, openError))
		{
			for (const auto& v : views)
				if (v->data) v->file.unmap(const_cast<uchar*>(v->data));
			return fail(openError);
		}
		views.push_back(std::move(view));
	}

	int scanned = 0;
	QVector<DecodedStar> decoded;
	quint64 estimated = 0;
	for (const auto& view : views)
		estimated += view->count;
	decoded.reserve(static_cast<int>(std::min<quint64>(estimated, 1500000ull)));
	bool cancelled = false;
	for (const auto& viewPtr : views)
	{
		CatalogView& view = *viewPtr;
		for (quint32 i = 0; i < view.count; ++i)
		{
			if (cancelFlag && (i & 1023u) == 0u
				&& cancelFlag->load(std::memory_order_relaxed))
			{
				cancelled = true;
				break;
			}
			++scanned;
			DecodedStar star;
			if (decodeStar(view, i, star))
			{
				decoded.append(star);
				++view.accepted;
				if (star.lunar) ++view.acceptedLunar;
				if (star.sky) ++view.acceptedSky;
			}
		}
		if (cancelled)
			break;
	}
	if (cancelled)
	{
		for (const auto& v : views)
			if (v->data) v->file.unmap(const_cast<uchar*>(v->data));
		views.clear();
		return fail(QStringLiteral("cancelled"));
	}
	QJsonArray catalogStats;
	for (const auto& viewPtr : views)
	{
		const CatalogView& view = *viewPtr;
		QJsonObject stat;
		stat["fileName"] = view.fileName;
		stat["type"] = view.type;
		stat["count"] = static_cast<qint64>(view.count);
		stat["accepted"] = view.accepted;
		stat["lunar"] = view.acceptedLunar;
		stat["sky"] = view.acceptedSky;
		catalogStats.append(stat);
	}
	const int loadedCatalogCount = static_cast<int>(views.size());
	// Copy out before unmapping the catalog files.
	for (const auto& v : views)
		if (v->data) v->file.unmap(const_cast<uchar*>(v->data));
	views.clear();

	std::sort(decoded.begin(), decoded.end(), [](const DecodedStar& a, const DecodedStar& b) {
		const StarRecord& ra = a.rec;
		const StarRecord& rb = b.rec;
		if (ra.raUnit != rb.raUnit) return ra.raUnit < rb.raUnit;
		if (ra.decUnit != rb.decUnit) return ra.decUnit < rb.decUnit;
		return ra.id < rb.id;
	});

	QVector<StarRecord> records;
	QVector<int> lunarOrder;
	QVector<int> skyOrder;
	records.reserve(decoded.size());
	for (const DecodedStar& star : decoded)
	{
		const int index = records.size();
		records.append(star.rec);
		if (star.lunar)
			lunarOrder.append(index);
		if (star.sky)
			skyOrder.append(index);
	}

	std::lock_guard<std::mutex> lock(m_mutex);
	m_records = std::move(records);
	m_lunarOrder = std::move(lunarOrder);
	m_skyOrder = std::move(skyOrder);
	m_scanned = scanned;
	m_catalogCount = loadedCatalogCount;
	m_catalogStats = catalogStats;
	m_version = version;
	m_error.clear();
	loaded.store(true, std::memory_order_release);
	return true;
}

QString StarCatalogIndex::error() const
{
	std::lock_guard<std::mutex> lock(m_mutex);
	return m_error;
}

QJsonObject StarCatalogIndex::statusJson(const QString& kind) const
{
	const bool lunar = kind != QLatin1String("sky");
	const QString configPath = findDefaultConfigPath();
	QString version = QStringLiteral("bundled");
	int catalogCount = 0;
	QStringList fileNames;
	if (!configPath.isEmpty())
	{
		QFile configFile(configPath);
		if (configFile.open(QIODevice::ReadOnly))
		{
			QJsonParseError parseError;
			const QJsonDocument doc = QJsonDocument::fromJson(configFile.readAll(), &parseError);
			if (parseError.error == QJsonParseError::NoError && doc.isObject())
			{
				const QJsonObject config = doc.object();
				version = configVersionString(config);
				const QJsonArray catalogs = config.value("catalogs").toArray();
				for (const QJsonValue& value : catalogs)
				{
					const QJsonObject entry = value.toObject();
					const QString fileName = entry.value("fileName").toString().trimmed();
					if (fileName.isEmpty() || !entry.value("checked").toBool(true))
						continue;
					++catalogCount;
					fileNames.append(fileName);
				}
			}
		}
	}
	bool allPresent = !configPath.isEmpty() && catalogCount > 0;
	for (const QString& name : fileNames)
	{
		if (StelFileMgr::findFile(QStringLiteral("stars/hip_gaia3/") + name).isEmpty())
		{
			allPresent = false;
			break;
		}
	}
	const bool indexLoaded = isLoaded();
	const bool preparing = !indexLoaded && m_attempted.load(std::memory_order_acquire);
	QJsonObject info;
	info["kind"] = lunar ? "lunar-stars" : "sky";
	info["mode"] = "runtime-bundled-catalogs";
	info["available"] = allPresent;
	info["loaded"] = indexLoaded;
	info["preparing"] = preparing;
	info["count"] = indexLoaded ? (lunar ? m_lunarOrder.size() : m_skyOrder.size()) : 0;
	info["magLimit"] = lunar ? 12.0 : 11.0;
	info["epochJd"] = kEpochJd;
	if (lunar)
		info["eclipticBandDeg"] = kLunarBandDeg;
	const QJsonObject source{
		{"provider", "bundled-stars"},
		{"product", "stars/hip_gaia3 catalogs (runtime StarCatalogIndex)"},
		{"version", version},
		{"license", "bundled catalog terms (ESA/Gaia/DPAC; Hipparcos)"},
		{"attribution", "ESA/Gaia/DPAC; Hipparcos (via Stellarium hip_gaia3 catalog)"}
	};
	info["source"] = source;
	info["sourceCatalogVersion"] = version;
	info["sourceCatalogCount"] = catalogCount;
	if (indexLoaded)
	{
		info["scanned"] = m_scanned;
		info["recordCount"] = m_records.size();
		info["catalogCount"] = m_catalogCount;
		info["catalogStats"] = m_catalogStats;
	}
	if (!indexLoaded)
	{
		if (preparing)
		{
			info["status"] = QStringLiteral("preparing");
		}
		else
		{
			const QString err = error();
			if (!allPresent)
				info["error"] = err.isEmpty()
					? QStringLiteral("required star catalogs are not installed yet")
					: err;
			else if (!err.isEmpty())
				info["error"] = err;
			else
				info["status"] = QStringLiteral("not-loaded");
		}
	}
	return info;
}

} // namespace occultation
