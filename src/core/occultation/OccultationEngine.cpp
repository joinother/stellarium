#include "OccultationEngine.hpp"

#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QHash>
#include <QtEndian>
#include <QSaveFile>
#include <QSet>
#include <QVector>

#include <algorithm>
#include <cstring>
#include <cmath>
#include <limits>
#include <memory>

#include "StelCore.hpp"
#include "StelFileMgr.hpp"
#include "StelModuleMgr.hpp"
#include "StelUtils.hpp"
#include "SolarSystem.hpp"
#include "Planet.hpp"
#include "VecMath.hpp"
#include "planetsephems/precession.h"


namespace
{

constexpr double DEG2RAD = M_PI / 180.0;
constexpr double RAD2DEG = 180.0 / M_PI;
constexpr double EARTH_EQ_KM = 6378.137;
constexpr double EARTH_FLATTENING = 1.0 / 298.257223563;
constexpr double MOON_RADIUS_KM = 1737.4;
constexpr double SUN_RADIUS_KM = 695700.0;
constexpr double AU_KM_VALUE = 149597870.691;
constexpr double SECONDS_PER_DAY = 86400.0;
constexpr double MAX_FORECAST_FILE_BYTES = 8.0 * 1024.0 * 1024.0;
constexpr double MAX_CORRIDOR_SAMPLES = 21;
constexpr double MIN_CORRIDOR_SAMPLES = 5;

double clampDouble(double v, double lo, double hi)
{
	return v < lo ? lo : (v > hi ? hi : v);
}

double wrapLon(double lon)
{
	while (lon > 180.0) lon -= 360.0;
	while (lon < -180.0) lon += 360.0;
	return lon;
}

struct GeoPoint
{
	double lat = 0.0;
	double lon = 0.0;
	GeoPoint() = default;
	GeoPoint(double latDeg, double lonDeg) : lat(latDeg), lon(lonDeg) {}
};

struct Site
{
	double lat = 0.0;
	double lon = 0.0;
	double altKm = 0.0;
};

QJsonArray pointArray(const GeoPoint& point)
{
	QJsonArray arr;
	arr.append(point.lat);
	arr.append(point.lon);
	return arr;
}

QJsonArray pathArray(const QVector<GeoPoint>& path)
{
	QJsonArray arr;
	for (const GeoPoint& point : path) arr.append(pointArray(point));
	return arr;
}

QJsonObject pointObject(const GeoPoint& point)
{
	QJsonObject obj;
	obj["latitude"] = point.lat;
	obj["longitude"] = point.lon;
	return obj;
}

bool parseGeoPointValue(const QJsonValue& value, GeoPoint& out)
{
	if (value.isArray())
	{
		const QJsonArray arr = value.toArray();
		if (arr.size() < 2) return false;
		const double lat = arr.at(0).toDouble(std::numeric_limits<double>::quiet_NaN());
		const double lon = arr.at(1).toDouble(std::numeric_limits<double>::quiet_NaN());
		if (!std::isfinite(lat) || !std::isfinite(lon) || lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0)
			return false;
		out.lat = lat;
		out.lon = wrapLon(lon);
		return true;
	}
	if (value.isObject())
	{
		const QJsonObject obj = value.toObject();
		const QJsonValue latVal = obj.contains("latitude") ? obj.value("latitude") : obj.value("lat");
		const QJsonValue lonVal = obj.contains("longitude") ? obj.value("longitude") : obj.value("lon");
		const double lat = latVal.toDouble(std::numeric_limits<double>::quiet_NaN());
		const double lon = lonVal.toDouble(std::numeric_limits<double>::quiet_NaN());
		if (!std::isfinite(lat) || !std::isfinite(lon) || lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0)
			return false;
		out.lat = lat;
		out.lon = wrapLon(lon);
		return true;
	}
	return false;
}

bool parseGeoPath(const QJsonValue& value, QVector<GeoPoint>& out, QString& reason, const QString& label)
{
	out.clear();
	if (value.isUndefined() || value.isNull()) return true;
	if (!value.isArray()) { reason = label + " must be an array"; return false; }
	const QJsonArray arr = value.toArray();
	for (const QJsonValue& item : arr)
	{
		GeoPoint point;
		if (!parseGeoPointValue(item, point)) { reason = label + " contains an invalid coordinate"; return false; }
		out.append(point);
	}
	return true;
}

QJsonArray variantPathToJson(const QVariantList& list)
{
	QJsonArray arr;
	for (const QVariant& item : list)
	{
		const QVariantList pair = item.toList();
		if (pair.size() < 2) continue;
		QJsonArray point;
		point.append(pair.at(0).toDouble());
		point.append(pair.at(1).toDouble());
		arr.append(point);
	}
	return arr;
}

QString utcToken(double jd)
{
	if (!std::isfinite(jd) || jd <= 0.0) return QStringLiteral("0");
	const QString iso = StelUtils::julianDayToISO8601String(jd, false);
	QString token = iso;
	token.remove('-');
	token.remove(':');
	if (!token.endsWith('Z')) token += 'Z';
	return token;
}

double roundJdToSecond(double jd)
{
	return std::round((jd - 2440587.5) * SECONDS_PER_DAY) / SECONDS_PER_DAY + 2440587.5;
}

double jdFromUtcToken(const QString& token)
{
	// YYYYMMDDTHHMMSSZ
	if (token.size() != 16 || token.at(8) != 'T' || !token.endsWith('Z')) return std::numeric_limits<double>::quiet_NaN();
	const int year = token.mid(0, 4).toInt();
	const int month = token.mid(4, 2).toInt();
	const int day = token.mid(6, 2).toInt();
	const int hour = token.mid(9, 2).toInt();
	const int minute = token.mid(11, 2).toInt();
	const int second = token.mid(13, 2).toInt();
	if (year < 1900 || month < 1 || month > 12 || day < 1 || day > 31) return std::numeric_limits<double>::quiet_NaN();
	const QDateTime dt(QDate(year, month, day), QTime(hour, minute, second), Qt::UTC);
	if (!dt.isValid()) return std::numeric_limits<double>::quiet_NaN();
	return dt.toMSecsSinceEpoch() / 86400000.0 + 2440587.5;
}

Vec3d normalized(const Vec3d& v)
{
	const double n = v.norm();
	if (!std::isfinite(n) || n <= 1e-15) return Vec3d(0.0, 0.0, 0.0);
	return v * (1.0 / n);
}

Vec3d crossProduct(const Vec3d& a, const Vec3d& b)
{
	return Vec3d(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]);
}

double angleBetween(const Vec3d& a, const Vec3d& b)
{
	const double na = a.norm();
	const double nb = b.norm();
	if (!std::isfinite(na) || !std::isfinite(nb) || na <= 1e-15 || nb <= 1e-15)
		return std::numeric_limits<double>::quiet_NaN();
	const double c = clampDouble(a.dot(b) / (na * nb), -1.0, 1.0);
	return std::acos(c);
}

Mat4d vsopToEqMatrix(double jde)
{
	double eps = 0.0, chi = 0.0, omega = 0.0, psi = 0.0;
	getPrecessionAnglesVondrak(jde, &eps, &chi, &omega, &psi);
	return Mat4d::zrotation(-chi) * Mat4d::xrotation(omega) * Mat4d::zrotation(psi);
}

bool helioState(const PlanetP& body, double jde, Vec3d& pos, Vec3d& vel)
{
	pos.set(0.0, 0.0, 0.0);
	vel.set(0.0, 0.0, 0.0);
	PlanetP cursor = body;
	int depth = 0;
	while (cursor && depth < 6)
	{
		if (cursor->getEnglishName() == QLatin1String("Sun")) break;
		Vec3d p, v;
		cursor->computePosition(jde, p, v);
		if (!std::isfinite(p[0]) || !std::isfinite(p[1]) || !std::isfinite(p[2])) return false;
		pos += p;
		vel += v;
		cursor = cursor->getParent();
		++depth;
	}
	return true;
}

// Geocentric vector of a solar-system body in the mean-equator-of-date frame, km.
// Includes annual aberration/light time consistently with the calendar helpers.
Vec3d bodyGeocentricKm(StelCore* core, const PlanetP& earth, const PlanetP& target, double jd)
{
	if (!core || !earth || !target) return Vec3d(std::numeric_limits<double>::quiet_NaN());
	const double jde = jd + core->computeDeltaT(jd) / SECONDS_PER_DAY;
	Vec3d obsPos, obsVel, tgtPos, tgtVel;
	if (!helioState(earth, jde, obsPos, obsVel) || !helioState(target, jde, tgtPos, tgtVel))
		return Vec3d(std::numeric_limits<double>::quiet_NaN());
	Vec3d dir = tgtPos - obsPos;
	for (int iteration = 0; iteration < 2; ++iteration)
	{
		const double lightTime = dir.norm() * (AU / (SPEED_OF_LIGHT * SECONDS_PER_DAY));
		if (!std::isfinite(lightTime)) return Vec3d(std::numeric_limits<double>::quiet_NaN());
		if (!helioState(target, jde - lightTime, tgtPos, tgtVel))
			return Vec3d(std::numeric_limits<double>::quiet_NaN());
		dir = tgtPos - obsPos + obsVel * lightTime;
	}
	const Mat4d toEq = vsopToEqMatrix(jde);
	return (toEq * dir) * AU;
}

// Convert a J2000 equatorial direction (RA/Dec, any distance) to mean equator of date.
Vec3d j2000EqToDateVec(const Vec3d& j2000Eq, double jde)
{
	const double eps0 = 23.439291111 * DEG2RAD;
	const double ce = std::cos(eps0);
	const double se = std::sin(eps0);
	// Equatorial J2000 -> ecliptic J2000.
	const Vec3d ecl(j2000Eq[0], j2000Eq[1] * ce + j2000Eq[2] * se, -j2000Eq[1] * se + j2000Eq[2] * ce);
	const Mat4d toEq = vsopToEqMatrix(jde);
	return toEq * ecl;
}

Vec3d raDecUnit(double raDeg, double decDeg)
{
	const double ra = raDeg * DEG2RAD;
	const double dec = decDeg * DEG2RAD;
	const double cd = std::cos(dec);
	return Vec3d(cd * std::cos(ra), cd * std::sin(ra), std::sin(dec));
}

Vec3d starDirectionOfDate(StelCore* core, double raJ2000Deg, double decJ2000Deg, double jd)
{
	double deltaT = 0.0;
	if (core) deltaT = core->computeDeltaT(jd);
	const double jde = jd + deltaT / SECONDS_PER_DAY;
	return normalized(j2000EqToDateVec(raDecUnit(raJ2000Deg, decJ2000Deg), jde));
}

Vec3d aberrationForEarth(const PlanetP& earth, double jde)
{
	if (!earth) return Vec3d(0.0, 0.0, 0.0);
	Vec3d pos(0.0, 0.0, 0.0);
	Vec3d vel(0.0, 0.0, 0.0);
	if (!helioState(earth, jde, pos, vel)) return Vec3d(0.0, 0.0, 0.0);
	const double cAuPerDay = SPEED_OF_LIGHT * SECONDS_PER_DAY / AU;
	return (vsopToEqMatrix(jde) * vel) / cAuPerDay;
}

Vec3d starDateDirectionRaDec(double raDeg, double decDeg, double jde, const Vec3d& aberration)
{
	Vec3d dir = normalized(j2000EqToDateVec(raDecUnit(raDeg, decDeg), jde));
	dir += aberration;
	return normalized(dir);
}

double gmstAngle(double jd)
{
	// Greenwich mean sidereal angle in radians (IAU 1982 expression).
	const double UT = std::fmod(jd + 0.5, 1.0);
	const double jd0 = jd - UT;
	const double TU = (jd0 - 2451545.0) / 36525.0;
	double gmst = 24110.54841 + TU * (8640184.812866 + TU * (0.093104 - TU * 6.2e-06));
	gmst = std::fmod(gmst + 86400.0 * 1.002737909350795 * UT, 86400.0);
	double theta = 2.0 * M_PI * (gmst / 86400.0);
	theta = std::fmod(theta, 2.0 * M_PI);
	if (theta < 0.0) theta += 2.0 * M_PI;
	return theta;
}

double siteSiderealAngle(double jd, double lonDeg)
{
	// GMST in seconds from the J2000 epoch, then add local longitude east.
	const double UT = std::fmod(jd + 0.5, 1.0);
	const double jd0 = jd - UT;
	const double TU = (jd0 - 2451545.0) / 36525.0;
	double gmst = 24110.54841 + TU * (8640184.812866 + TU * (0.093104 - TU * 6.2e-06));
	gmst = std::fmod(gmst + 86400.0 * 1.002737909350795 * UT, 86400.0);
	double theta = 2.0 * M_PI * (gmst / 86400.0) + lonDeg * DEG2RAD;
	theta = std::fmod(theta, 2.0 * M_PI);
	if (theta < 0.0) theta += 2.0 * M_PI;
	return theta;
}

Vec3d observerGeocentricKm(const Site& site, double jd)
{
	const double lat = site.lat * DEG2RAD;
	const double sinLat = std::sin(lat);
	const double cosLat = std::cos(lat);
	const double C = 1.0 / std::sqrt(1.0 + EARTH_FLATTENING * (EARTH_FLATTENING - 2.0) * sinLat * sinLat);
	const double S = (1.0 - EARTH_FLATTENING) * (1.0 - EARTH_FLATTENING) * C;
	const double rEq = (EARTH_EQ_KM * C + site.altKm) * cosLat;
	const double z = (EARTH_EQ_KM * S + site.altKm) * sinLat;
	const double theta = siteSiderealAngle(jd, site.lon);
	return Vec3d(rEq * std::cos(theta), rEq * std::sin(theta), z);
}

void siteBasis(const Site& site, double jd, Vec3d& up, Vec3d& east, Vec3d& north)
{
	const double lat = site.lat * DEG2RAD;
	const double theta = siteSiderealAngle(jd, site.lon);
	const double sinLat = std::sin(lat);
	const double cosLat = std::cos(lat);
	const double sinTheta = std::sin(theta);
	const double cosTheta = std::cos(theta);
	up = Vec3d(cosLat * cosTheta, cosLat * sinTheta, sinLat);
	east = Vec3d(-sinTheta, cosTheta, 0.0);
	north = Vec3d(-sinLat * cosTheta, -sinLat * sinTheta, cosLat);
}

double horizontalAltRad(const Vec3d& geoOrTopoVec, const Vec3d& obsKm, const Vec3d& up)
{
	// Direction of a body: if a finite geocentric vector is provided, convert to topocentric.
	const Vec3d dir = normalized(geoOrTopoVec - obsKm);
	if (dir.norm() <= 0.0) return std::numeric_limits<double>::quiet_NaN();
	return std::asin(clampDouble(dir.dot(up), -1.0, 1.0));
}

double directionAltRad(const Vec3d& unitDir, const Vec3d& up)
{
	return std::asin(clampDouble(normalized(unitDir).dot(up), -1.0, 1.0));
}

double directionAzRad(const Vec3d& unitDir, const Vec3d& east, const Vec3d& north)
{
	const Vec3d dir = normalized(unitDir);
	double az = std::atan2(dir.dot(east), dir.dot(north));
	if (az < 0.0) az += 2.0 * M_PI;
	return az;
}

// -------------------- Target ephemeris cache --------------------
struct TargetEphemeris
{
	bool valid = false;
	QString kind;
	double radiusKm = 0.0;
	QVector<double> times;
	QVector<Vec3d> geoKm;

	Vec3d at(double jd) const
	{
		if (times.isEmpty()) return Vec3d(0.0, 0.0, 0.0);
		if (jd <= times.first()) return geoKm.first();
		if (jd >= times.last()) return geoKm.last();
		int lo = 0;
		int hi = times.size() - 1;
		while (hi - lo > 1)
		{
			const int mid = (lo + hi) / 2;
			if (times.at(mid) <= jd) lo = mid;
			else hi = mid;
		}
		const double span = times.at(hi) - times.at(lo);
		const double f = span > 0.0 ? (jd - times.at(lo)) / span : 0.0;
		return geoKm.at(lo) * (1.0 - f) + geoKm.at(hi) * f;
	}
};

QString targetKindFromString(const QString& raw);
QString targetEnglishName(const QString& targetKind);

TargetEphemeris buildTargetEphemeris(StelCore* core, const PlanetP& earth, const QString& targetKind,
	double startJd, double endJd, double stepSeconds = 600.0)
{
	TargetEphemeris out;
	const QString normalizedKind = targetKindFromString(targetKind);
	out.kind = normalizedKind;
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	PlanetP target;
	if (ssys)
	{
		if (normalizedKind == QLatin1String("moon")) target = ssys->getMoon();
		else if (normalizedKind == QLatin1String("sun")) target = ssys->getSun();
		else target = ssys->searchByEnglishName(targetEnglishName(normalizedKind));
	}
	if (!core || !earth || !target) return out;
	const double radius = target->getEquatorialRadius() * AU;
	out.radiusKm = std::isfinite(radius) && radius > 0.0 ? radius : (normalizedKind == QLatin1String("moon") ? MOON_RADIUS_KM : SUN_RADIUS_KM);
	const double spanDays = std::max(0.0, endJd - startJd);
	const double effectiveStep = (normalizedKind == QLatin1String("sun") || normalizedKind == QLatin1String("moon"))
		? stepSeconds : std::max(stepSeconds, 1800.0);
	const double stepDays = std::max(30.0, effectiveStep) / SECONDS_PER_DAY;
	const int count = qBound(2, static_cast<int>(std::ceil(spanDays / stepDays)) + 1, 20000);
	out.times.reserve(count);
	out.geoKm.reserve(count);
	for (int i = 0; i < count; ++i)
	{
		const double jd = startJd + spanDays * i / (count - 1);
		const Vec3d vec = bodyGeocentricKm(core, earth, target, jd);
		if (!std::isfinite(vec[0]) || !std::isfinite(vec[1]) || !std::isfinite(vec[2]))
			return TargetEphemeris();
		out.times.append(jd);
		out.geoKm.append(vec);
	}
	out.valid = true;
	return out;
}

// Fast geocentric lunar ephemeris for the local predictor. The Moon's coordFunc
// already returns geocentric inertial ecliptic J2000 coordinates (AU), so we do
// not need the Earth heliocentric VSOP term per sample. Two light-time
// iterations reproduce bodyGeocentricKm() to well below 0.01 arcsec while
// avoiding three VSOP/precession evaluations per sample.
TargetEphemeris buildLunarEphemerisFast(const PlanetP& moon, StelCore* core,
	double startJd, double endJd, double stepSeconds)
{
	TargetEphemeris out;
	out.kind = QStringLiteral("moon");
	if (!core || !moon) return out;
	const double radius = moon->getEquatorialRadius() * AU;
	out.radiusKm = std::isfinite(radius) && radius > 0.0 ? radius : MOON_RADIUS_KM;
	const double spanDays = std::max(0.0, endJd - startJd);
	const double stepDays = std::max(30.0, stepSeconds) / SECONDS_PER_DAY;
	const int count = qBound(2, static_cast<int>(std::ceil(spanDays / stepDays)) + 1, 20000);
	out.times.reserve(count);
	out.geoKm.reserve(count);
	for (int i = 0; i < count; ++i)
	{
		const double jd = startJd + spanDays * i / (count - 1);
		const double jde = jd + core->computeDeltaT(jd) / SECONDS_PER_DAY;
		Vec3d ecl(0.0, 0.0, 0.0), vel(0.0, 0.0, 0.0);
		moon->computePosition(jde, ecl, vel);
		for (int iteration = 0; iteration < 2; ++iteration)
		{
			const double lightTime = ecl.norm() * (AU / (SPEED_OF_LIGHT * SECONDS_PER_DAY));
			if (!std::isfinite(lightTime)) return TargetEphemeris();
			moon->computePosition(jde - lightTime, ecl, vel);
		}
		const Vec3d geo = (vsopToEqMatrix(jde) * ecl) * AU;
		if (!std::isfinite(geo[0]) || !std::isfinite(geo[1]) || !std::isfinite(geo[2]))
			return TargetEphemeris();
		out.times.append(jd);
		out.geoKm.append(geo);
	}
	out.valid = true;
	return out;
}

// -------------------- Satellite propagation and geometry --------------------
// Rotate a TEME vector (true equator, mean equinox of date, as produced by SGP4)
// into the mean-equator/mean-equinox-of-date frame used by the solar-system
// ephemeris and observer vectors in this engine.
// With Mat4d's active convention, N = xrotation(-eps_A - dEps) * zrotation(-dPsi) * xrotation(eps_A)
// maps true-of-date -> mean-of-date (TOD -> MOD), and TOD = zrotation(EqEq) * TEME with
// EqEq = dPsi * cos(eps_A), so r_MOD = N * zrotation(EqEq) * r_TEME.
// The nutation/precession angles are cached by Stellarium's precession module
// (precession: 1 day, nutation: 1 hour), so this is cheap enough per evaluation.
Mat4d temeToMeanOfDateMatrix(double jd)
{
	double epsA = 0.0, chi = 0.0, omega = 0.0, psi = 0.0;
	double dPsi = 0.0, dEps = 0.0;
	getPrecessionAnglesVondrak(jd, &epsA, &chi, &omega, &psi);
	getNutationAngles(jd, &dPsi, &dEps);
	const double eqEq = dPsi * std::cos(epsA);
	const Mat4d nutation = Mat4d::xrotation(-epsA - dEps) * Mat4d::zrotation(-dPsi) * Mat4d::xrotation(epsA);
	return nutation * Mat4d::zrotation(eqEq);
}

struct SatContext
{
	QString id;
	QString name;
	QString tleEpoch;
	double tleEpochJD = 0.0;
	double diameterM = 0.0;
	bool sizeKnown = false;
	bool valid = false;
	QDateTime lastUpdated;
	QByteArray line1;
	QByteArray line2;
	occultation::SatelliteOemInfo oem;
	std::function<bool(double jd)> oemCoversJd;
	std::function<bool(double jd, Vec3d& posTeme, Vec3d& velTeme)> propagateTeme;

	bool propagate(double jd, Vec3d& pos, Vec3d& vel)
	{
		if (!valid || !propagateTeme) return false;
		Vec3d temePos(0.0, 0.0, 0.0);
		Vec3d temeVel(0.0, 0.0, 0.0);
		if (!propagateTeme(jd, temePos, temeVel)) return false;
		if (!std::isfinite(temePos[0]) || !std::isfinite(temePos[1]) || !std::isfinite(temePos[2])) return false;
		if (!std::isfinite(temeVel[0]) || !std::isfinite(temeVel[1]) || !std::isfinite(temeVel[2])) return false;
		const Mat4d toMeanOfDate = temeToMeanOfDateMatrix(jd);
		pos = toMeanOfDate * temePos;
		vel = toMeanOfDate * temeVel;
		return true;
	}
};

bool initSatContext(const occultation::SatelliteInput& sat, SatContext& out)
{
	if (!sat.propagateTeme) return false;
	if (!std::isfinite(sat.tleEpochJD) || sat.tleEpochJD <= 0.0) return false;
	out.id = sat.id;
	out.name = sat.name;
	out.tleEpoch = sat.tleEpoch;
	out.tleEpochJD = sat.tleEpochJD;
	out.lastUpdated = sat.lastUpdated;
	out.diameterM = sat.diameterM;
	out.sizeKnown = sat.sizeKnown && out.diameterM > 0.0 && std::isfinite(out.diameterM);
	out.line1 = sat.tleLine1.toLatin1();
	out.line2 = sat.tleLine2.toLatin1();
	out.line1.truncate(130);
	out.line2.truncate(130);
	out.oem = sat.oem;
	out.oemCoversJd = sat.oemCoversJd;
	out.propagateTeme = sat.propagateTeme;
	out.valid = true;
	return true;
}

QString shadowStateAt(const Vec3d& satPos, const Vec3d& sunGeoKm)
{
	const Vec3d satToSun = sunGeoKm - satPos;
	const double psun = satToSun.norm();
	const double pearth = satPos.norm();
	if (!std::isfinite(psun) || !std::isfinite(pearth) || psun <= 1e-6 || pearth <= 1e-6) return QStringLiteral("unknown");
	const double thetaE = std::asin(clampDouble(EARTH_EQ_KM / pearth, -1.0, 1.0));
	const double thetaS = std::asin(clampDouble(SUN_RADIUS_KM / psun, -1.0, 1.0));
	const double cosAngle = clampDouble((-satPos).dot(satToSun) / (pearth * psun), -1.0, 1.0);
	const double angle = std::acos(cosAngle);
	if (angle < thetaE - thetaS) return QStringLiteral("umbra");
	if (angle < thetaE + thetaS) return QStringLiteral("penumbra");
	return QStringLiteral("sunlit");
}

QString confidenceForAge(double ageDays)
{
	const double age = std::abs(ageDays);
	if (!std::isfinite(age)) return QStringLiteral("stale");
	if (age <= 2.0) return QStringLiteral("high");
	if (age <= 7.0) return QStringLiteral("medium");
	if (age <= 14.0) return QStringLiteral("low");
	return QStringLiteral("stale");
}

bool satUsesOemAt(const SatContext& sat, double jd)
{
	if (!sat.oem.available || !std::isfinite(jd)) return false;
	if (sat.oemCoversJd) return sat.oemCoversJd(jd);
	return jd >= sat.oem.validFromJd && jd <= sat.oem.validUntilJd;
}

bool satInputUsesOemAt(const occultation::SatelliteInput& sat, double jd)
{
	if (!sat.oem.available || !std::isfinite(jd)) return false;
	if (sat.oemCoversJd) return sat.oemCoversJd(jd);
	return jd >= sat.oem.validFromJd && jd <= sat.oem.validUntilJd;
}

QString propagationSourceForTimes(const SatContext& sat, const QVector<double>& times)
{
	bool anyOem = false;
	bool anyTle = false;
	for (double t : times)
	{
		if (!std::isfinite(t)) continue;
		if (satUsesOemAt(sat, t)) anyOem = true;
		else anyTle = true;
		if (anyOem && anyTle) return QStringLiteral("hybrid");
	}
	return anyOem ? QStringLiteral("oem") : QStringLiteral("tle");
}

QString confidenceForSource(const SatContext& sat, const QString& propagationSource, double jd)
{
	if (propagationSource == QLatin1String("oem")) return QStringLiteral("high");
	if (propagationSource == QLatin1String("hybrid")) return QStringLiteral("medium");
	return confidenceForAge(jd - sat.tleEpochJD);
}

QString satelliteRevision(const SatContext& sat, const QString& propagationSource)
{
	if (propagationSource != QLatin1String("tle") && sat.oem.available)
	{
		const QString stamp = std::isfinite(sat.oem.validUntilJd) && sat.oem.validUntilJd > 0.0
			? QString::number(sat.oem.validUntilJd, 'f', 6)
			: (sat.oem.validUntilUtc.isEmpty() ? QStringLiteral("window") : sat.oem.validUntilUtc);
		return QStringLiteral("oem-") + stamp + QStringLiteral("|geom-1");
	}
	return QStringLiteral("tle-") + QString::number(sat.tleEpochJD, 'f', 6) + QStringLiteral("|geom-1");
}

void appendSatelliteOemFields(QJsonObject& out, const SatContext& sat, const QString& propagationSource)
{
	out["propagationSource"] = propagationSource;
	out["oemAvailable"] = sat.oem.available;
	out["oemActive"] = sat.oem.available && propagationSource != QLatin1String("tle");
	if (!sat.oem.available) return;
	out["oemSource"] = sat.oem.source;
	if (!sat.oem.originator.isEmpty()) out["oemOriginator"] = sat.oem.originator;
	out["oemFrame"] = sat.oem.frame;
	out["oemTimeSystem"] = sat.oem.timeSystem;
	out["oemValidFromUtc"] = sat.oem.validFromUtc;
	out["oemValidUntilUtc"] = sat.oem.validUntilUtc;
	out["oemValidFromJd"] = sat.oem.validFromJd;
	out["oemValidUntilJd"] = sat.oem.validUntilJd;
	out["oemPoints"] = sat.oem.points;
	out["oemSegments"] = sat.oem.segments;
	out["oemUserImported"] = sat.oem.userImported;
	if (!sat.oem.importedAt.isEmpty()) out["oemImportedAt"] = sat.oem.importedAt;
}

QJsonObject satelliteSourceJson(const SatContext& sat, const QString& propagationSource)
{
	QJsonObject source;
	if (propagationSource != QLatin1String("tle") && sat.oem.available)
	{
		const bool hybrid = propagationSource == QLatin1String("hybrid");
		const QString frame = sat.oem.frame.isEmpty() ? QStringLiteral("EME2000") : sat.oem.frame;
		const QString timeSystem = sat.oem.timeSystem.isEmpty() ? QStringLiteral("UTC") : sat.oem.timeSystem;
		QString attribution = sat.oem.source;
		if (attribution.isEmpty()) attribution = sat.oem.originator;
		if (attribution.isEmpty()) attribution = QStringLiteral("CCSDS OEM official ephemeris");
		source["provider"] = hybrid ? QStringLiteral("oem-hermite+tle-fallback") : QStringLiteral("oem-hermite");
		source["product"] = hybrid
			? QStringLiteral("CCSDS OEM high-precision ephemeris (with SGP4/TLE fallback)")
			: QStringLiteral("CCSDS OEM high-precision ephemeris");
		source["version"] = QStringLiteral("oem-hermite|") + frame + QLatin1Char('|') + timeSystem;
		source["license"] = QStringLiteral("CCSDS OEM official ephemeris");
		source["attribution"] = attribution;
		source["oemSource"] = sat.oem.source;
		source["oemOriginator"] = sat.oem.originator;
		source["oemFrame"] = frame;
		source["oemTimeSystem"] = timeSystem;
		source["oemValidFromUtc"] = sat.oem.validFromUtc;
		source["oemValidUntilUtc"] = sat.oem.validUntilUtc;
		source["oemUserImported"] = sat.oem.userImported;
		source["dataFetchedAt"] = sat.lastUpdated.isValid() ? sat.lastUpdated.toUTC().toString(Qt::ISODate) : QString();
		if (hybrid) source["tleEpoch"] = sat.tleEpoch;
		return source;
	}
	source["provider"] = QStringLiteral("local-tle-sgp4");
	source["product"] = QStringLiteral("Stellarium satellite transit");
	source["version"] = QStringLiteral("sgp4");
	source["license"] = QStringLiteral("TLE catalog terms");
	source["attribution"] = QStringLiteral("Satellite TLE catalog (configured sources / local import)");
	source["tleEpoch"] = sat.tleEpoch;
	source["dataFetchedAt"] = sat.lastUpdated.isValid() ? sat.lastUpdated.toUTC().toString(Qt::ISODate) : QString();
	return source;
}

QJsonObject satelliteMetaJson(const SatContext& sat, const QString& propagationSource)
{
	QJsonObject meta;
	meta["satelliteId"] = sat.id;
	meta["satelliteName"] = sat.name;
	meta["satelliteEnglishName"] = sat.name;
	meta["tleEpoch"] = sat.tleEpoch;
	meta["tleEpochJD"] = sat.tleEpochJD;
	meta["tleLine1"] = QString::fromLatin1(sat.line1);
	meta["tleLine2"] = QString::fromLatin1(sat.line2);
	meta["diameterM"] = sat.diameterM;
	meta["sizeKnown"] = sat.sizeKnown;
	appendSatelliteOemFields(meta, sat, propagationSource);
	meta["dataSource"] = satelliteSourceJson(sat, propagationSource);
	return meta;
}

double evalSatTargetSeparation(SatContext& sat, const TargetEphemeris& ephem, const Site& site, double jd,
	Vec3d* satPosOut = nullptr)
{
	Vec3d satPos, satVel;
	if (!sat.propagate(jd, satPos, satVel)) return std::numeric_limits<double>::quiet_NaN();
	if (satPosOut) *satPosOut = satPos;
	const Vec3d obs = observerGeocentricKm(site, jd);
	const Vec3d topoSat = satPos - obs;
	const Vec3d topoTarget = ephem.at(jd) - obs;
	return angleBetween(topoSat, topoTarget) * RAD2DEG;
}

struct MinSepResult
{
	bool ok = false;
	double sepDeg = 90.0;
	double jd = 0.0;
};

MinSepResult minSepNear(SatContext& sat, const TargetEphemeris& ephem, const Site& site, double t0,
	double halfWindowSec = 2.0)
{
	MinSepResult out;
	const double h = 0.08 / SECONDS_PER_DAY;
	const double f0 = evalSatTargetSeparation(sat, ephem, site, t0);
	const double fp = evalSatTargetSeparation(sat, ephem, site, t0 + h);
	const double fm = evalSatTargetSeparation(sat, ephem, site, t0 - h);
	if (!std::isfinite(f0) || !std::isfinite(fp) || !std::isfinite(fm)) return out;
	const double a = (fp + fm - 2.0 * f0) / (2.0 * h * h);
	const double b = (fp - fm) / (2.0 * h);
	double dt = 0.0;
	if (a > 1e-12) dt = -b / (2.0 * a);
	dt = clampDouble(dt, -halfWindowSec / SECONDS_PER_DAY, halfWindowSec / SECONDS_PER_DAY);
	double tMin = t0 + dt;
	double sep = evalSatTargetSeparation(sat, ephem, site, tMin);
	double best = f0;
	double bestT = t0;
	if (std::isfinite(sep) && sep <= best)
	{
		best = sep;
		bestT = tMin;
	}
	out.ok = true;
	out.sepDeg = best;
	out.jd = bestT;
	return out;
}

double satAngularRadiusDeg(const SatContext& sat, double rangeKm)
{
	if (!sat.sizeKnown || !std::isfinite(rangeKm) || rangeKm <= 0.0) return 0.0;
	const double radiusM = sat.diameterM * 0.5;
	const double rangeM = rangeKm * 1000.0;
	return std::atan(radiusM / rangeM) * RAD2DEG;
}

double targetAngularRadiusDeg(const TargetEphemeris& ephem, const Site& site, double jd, double* rangeKmOut = nullptr)
{
	const Vec3d geo = ephem.at(jd);
	const Vec3d obs = observerGeocentricKm(site, jd);
	const Vec3d topo = geo - obs;
	const double dist = topo.norm();
	if (rangeKmOut) *rangeKmOut = dist;
	if (!std::isfinite(dist) || dist <= 1.0) return 0.0;
	return std::asin(clampDouble(ephem.radiusKm / dist, -1.0, 1.0)) * RAD2DEG;
}

double totalTransitRadiusDeg(SatContext& sat, const TargetEphemeris& ephem, const Site& site, double jd)
{
	// Determine satellite range at this time.
	const Vec3d obs = observerGeocentricKm(site, jd);
	Vec3d sp, sv;
	if (!sat.propagate(jd, sp, sv)) return 0.0;
	const double satRangeKm = (sp - obs).norm();
	return targetAngularRadiusDeg(ephem, site, jd) +
		satAngularRadiusDeg(sat, satRangeKm);
}

// Celestial sky-plane direction of the satellite relative to the target at jd:
//   offset PA: direction from target centre to satellite (from celestial north through east)
//   track PA:  direction of the satellite's apparent motion relative to the target
// Both are computed in the mean-equator-of-date frame used consistently by this engine.
bool satelliteSkyDirection(SatContext& sat, const TargetEphemeris& ephem, const Site& site, double jd,
	double& offsetPaDeg, double& trackPaDeg)
{
	Vec3d satPos, satVel;
	if (!sat.propagate(jd, satPos, satVel)) return false;
	const Vec3d obs = observerGeocentricKm(site, jd);
	const Vec3d topoSat = satPos - obs;
	const Vec3d topoTarget = ephem.at(jd) - obs;
	if (topoSat.norm() <= 1e-6 || topoTarget.norm() <= 1e-6) return false;
	const Vec3d uS = normalized(topoSat);
	const Vec3d uT = normalized(topoTarget);
	const double ra = std::atan2(uT[1], uT[0]);
	const double dec = std::asin(clampDouble(uT[2], -1.0, 1.0));
	const Vec3d eastBasis(-std::sin(ra), std::cos(ra), 0.0);
	const Vec3d northBasis(-std::sin(dec) * std::cos(ra), -std::sin(dec) * std::sin(ra), std::cos(dec));
	const Vec3d delta = uS - uT * uS.dot(uT);
	const double de = delta.dot(eastBasis);
	const double dn = delta.dot(northBasis);

	const double h = 0.5 / SECONDS_PER_DAY;
	Vec3d sp, sv, sm, svm;
	if (!sat.propagate(jd + h, sp, sv) || !sat.propagate(jd - h, sm, svm)) return false;
	const Vec3d obsP = observerGeocentricKm(site, jd + h);
	const Vec3d obsM = observerGeocentricKm(site, jd - h);
	const Vec3d uSp = normalized(sp - obsP);
	const Vec3d uSm = normalized(sm - obsM);
	const Vec3d uTp = normalized(ephem.at(jd + h) - obsP);
	const Vec3d uTm = normalized(ephem.at(jd - h) - obsM);
	const Vec3d relVel = ((uSp - uSm) - (uTp - uTm)) / (2.0 * h);
	const double ve = relVel.dot(eastBasis);
	const double vn = relVel.dot(northBasis);
	auto normalizePa = [](double deg) -> double {
		double d = std::fmod(deg, 360.0);
		if (d < 0.0) d += 360.0;
		return d;
	};
	const double trackPa = (std::abs(ve) + std::abs(vn) > 1e-14)
		? std::atan2(ve, vn) * RAD2DEG : 0.0;
	trackPaDeg = normalizePa(trackPa);
	offsetPaDeg = (std::hypot(de, dn) > 1e-10)
		? normalizePa(std::atan2(de, dn) * RAD2DEG)
		: normalizePa(trackPaDeg + 90.0);
	return std::isfinite(trackPaDeg) && std::isfinite(offsetPaDeg);
}

QJsonObject localStatsJson(StelCore* core, const PlanetP& earth, SatContext& sat,
	const TargetEphemeris& ephem, const Site& site, double jd, double sepDeg, double targetRangeKm,
	const Vec3d& satPos, const Vec3d& satVel)
{
	QJsonObject out;
	const Vec3d obs = observerGeocentricKm(site, jd);
	const Vec3d topoSatVec = satPos - obs;
	const double satRangeKm = topoSatVec.norm();
	const double satAngularRadius = satAngularRadiusDeg(sat, satRangeKm);
	const double targetAngularRadius = targetAngularRadiusDeg(ephem, site, jd);
	const double targetRange = targetRangeKm > 0.0 ? targetRangeKm : (ephem.at(jd) - obs).norm();
	const double thetaTotal = targetAngularRadius + satAngularRadius;
	Vec3d up, east, north;
	siteBasis(site, jd, up, east, north);
	const double satAlt = directionAltRad(topoSatVec, up);
	const double satAz = directionAzRad(topoSatVec, east, north);
	const Vec3d topoTargetVec = ephem.at(jd) - obs;
	const double targetAlt = directionAltRad(topoTargetVec, up);
	const double targetAz = directionAzRad(topoTargetVec, east, north);
	const Vec3d sunGeo = bodyGeocentricKm(core, earth, GETSTELMODULE(SolarSystem)->getSun(), jd);
	const double sunAlt = directionAltRad(sunGeo - obs, up);
	const QString shadow = shadowStateAt(satPos, sunGeo);
	const bool satelliteLit = shadow == QLatin1String("sunlit");

	out["jd"] = jd;
	out["separationDeg"] = sepDeg;
	out["targetAltitudeDeg"] = targetAlt * RAD2DEG;
	out["targetAzimuthDeg"] = targetAz * RAD2DEG;
	out["sunAltitudeDeg"] = sunAlt * RAD2DEG;
	out["satelliteAltitudeDeg"] = satAlt * RAD2DEG;
	out["satelliteAzimuthDeg"] = satAz * RAD2DEG;
	out["satelliteRangeKm"] = satRangeKm;
	out["satelliteAngularDiameterArcsec"] = satAngularRadius * 2.0 * 3600.0;
	out["targetAngularDiameterArcsec"] = targetAngularRadius * 2.0 * 3600.0;
	out["transitRadiusDeg"] = thetaTotal;
	out["satelliteLit"] = satelliteLit;
	out["shadowState"] = shadow;
	out["satelliteSpeedKmS"] = satVel.norm();
	out["targetRangeKm"] = targetRange;
	double offsetPaDeg = 0.0;
	double trackPaDeg = 0.0;
	if (satelliteSkyDirection(sat, ephem, site, jd, offsetPaDeg, trackPaDeg))
	{
		out["skyOffsetPositionAngleDeg"] = offsetPaDeg;
		out["skyTrackPositionAngleDeg"] = trackPaDeg;
		out["skyDirectionSource"] = QStringLiteral("computed");
	}
	else
	{
		out["skyDirectionSource"] = QStringLiteral("unavailable");
	}
	return out;
}

QJsonObject buildSatelliteLocalResult(StelCore* core, const PlanetP& earth, SatContext& sat,
	const TargetEphemeris& ephem, const Site& site, double aroundJd, double searchHalfSeconds,
	bool includeGeometry = true)
{
	QJsonObject out;
	if (!sat.valid || !ephem.valid)
	{
		out["ok"] = false;
		out["error"] = QStringLiteral("satellite or target ephemeris unavailable");
		return out;
	}
	if (!sat.sizeKnown)
	{
		out["ok"] = false;
		out["error"] = QStringLiteral("satellite size unknown; transit band unavailable");
		return out;
	}
	const double step = 0.25 / SECONDS_PER_DAY;
	const int count = qBound(2, static_cast<int>(std::llround(searchHalfSeconds * 2.0 / 0.25)), 30000);
	const double startJd = aroundJd - searchHalfSeconds / SECONDS_PER_DAY;
	double bestSep = std::numeric_limits<double>::infinity();
	double bestT = aroundJd;
	for (int i = 0; i <= count; ++i)
	{
		const double t = startJd + step * i;
		const double sep = evalSatTargetSeparation(sat, ephem, site, t);
		if (std::isfinite(sep) && sep < bestSep)
		{
			bestSep = sep;
			bestT = t;
		}
	}
	if (!std::isfinite(bestSep))
	{
		out["ok"] = false;
		out["error"] = QStringLiteral("satellite propagation failed");
		return out;
	}
	// Golden-section refine around the best sample; separation is unimodal near conjunction.
	double lo = bestT - 0.35 / SECONDS_PER_DAY;
	double hi = bestT + 0.35 / SECONDS_PER_DAY;
	const double invPhi = 0.6180339887498949;
	double c = hi - (hi - lo) * invPhi;
	double d = lo + (hi - lo) * invPhi;
	double fc = evalSatTargetSeparation(sat, ephem, site, c);
	double fd = evalSatTargetSeparation(sat, ephem, site, d);
	for (int i = 0; i < 22; ++i)
	{
		if (fc < fd)
		{
			hi = d; d = c; fd = fc;
			c = hi - (hi - lo) * invPhi; fc = evalSatTargetSeparation(sat, ephem, site, c);
		}
		else
		{
			lo = c; c = d; fc = fd;
			d = lo + (hi - lo) * invPhi; fd = evalSatTargetSeparation(sat, ephem, site, d);
		}
	}
	const double tMin = 0.5 * (lo + hi);
	const double minSep = evalSatTargetSeparation(sat, ephem, site, tMin);
	if (!std::isfinite(minSep))
	{
		out["ok"] = false;
		out["error"] = QStringLiteral("satellite propagation failed at conjunction");
		return out;
	}
	Vec3d satPos, satVel;
	if (!sat.propagate(tMin, satPos, satVel))
	{
		out["ok"] = false;
		out["error"] = QStringLiteral("satellite propagation failed at conjunction");
		return out;
	}
	const double thetaAtMin = totalTransitRadiusDeg(sat, ephem, site, tMin);
	const bool occurs = minSep <= thetaAtMin;
	double ingressJd = 0.0;
	double egressJd = 0.0;
	if (occurs)
	{
		auto rootContact = [&](double direction) -> double {
			double inside = tMin;
			double outside = tMin;
			const double stepSec = 0.05;
			for (int i = 1; i <= 120; ++i)
			{
				outside = tMin + direction * i * stepSec / SECONDS_PER_DAY;
				const double sep = evalSatTargetSeparation(sat, ephem, site, outside);
				const double theta = totalTransitRadiusDeg(sat, ephem, site, outside);
				if (!std::isfinite(sep) || sep > theta) break;
				inside = outside;
			}
			if (outside == inside) outside = tMin + direction * 2.0 / SECONDS_PER_DAY;
			for (int it = 0; it < 18; ++it)
			{
				const double mid = 0.5 * (inside + outside);
				const double sep = evalSatTargetSeparation(sat, ephem, site, mid);
				const double theta = totalTransitRadiusDeg(sat, ephem, site, mid);
				if (std::isfinite(sep) && sep <= theta) inside = mid;
				else outside = mid;
			}
			return 0.5 * (inside + outside);
		};
		ingressJd = rootContact(-1.0);
		egressJd = rootContact(1.0);
	}
	const double durationSec = occurs ? std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY) : 0.0;
	const QJsonObject stats = localStatsJson(core, earth, sat, ephem, site, tMin, minSep, 0.0, satPos, satVel);
	const double targetAlt = stats.value("targetAltitudeDeg").toDouble();
	const double satAlt = stats.value("satelliteAltitudeDeg").toDouble();

	out["ok"] = true;
	out["geometricTransit"] = occurs;
	out["aboveHorizon"] = targetAlt > 0.0 && satAlt > 0.0;
	out["localVisible"] = occurs && targetAlt > 0.0 && satAlt > 0.0;
	out["maxJd"] = tMin;
	out["ingressJd"] = occurs ? ingressJd : 0.0;
	out["egressJd"] = occurs ? egressJd : 0.0;
	out["durationSec"] = durationSec;
	for (auto it = stats.constBegin(); it != stats.constEnd(); ++it)
		out[it.key()] = it.value();
	QVector<double> localSourceTimes;
	localSourceTimes.append(tMin);
	if (occurs)
	{
		localSourceTimes.append(ingressJd);
		localSourceTimes.append(egressJd);
	}
	const QString localSource = propagationSourceForTimes(sat, localSourceTimes);
	appendSatelliteOemFields(out, sat, localSource);
	out["tleAgeDays"] = tMin - sat.tleEpochJD;
	out["confidence"] = confidenceForSource(sat, localSource, tMin);
	out["revision"] = satelliteRevision(sat, localSource);
	if (includeGeometry)
	{
		// The site's angular offset from the transit center line is not required by
		// the local result; callers may compare inBand fields from the forecast.
	}
	return out;
}

// -------------------- Satellite corridor construction --------------------
bool rayEllipsoidIntersect(const Vec3d& satPos, const Vec3d& rayDir, double& lambdaOut, Vec3d& pointOut)
{
	const double a = EARTH_EQ_KM;
	const double b = EARTH_EQ_KM * (1.0 - EARTH_FLATTENING);
	const double a2 = a * a;
	const double b2 = b * b;
	const double A = rayDir[0] * rayDir[0] / a2 + rayDir[1] * rayDir[1] / a2 + rayDir[2] * rayDir[2] / b2;
	const double rmd = satPos[0] * rayDir[0] / a2 + satPos[1] * rayDir[1] / a2 + satPos[2] * rayDir[2] / b2;
	const double c0 = satPos[0] * satPos[0] / a2 + satPos[1] * satPos[1] / a2 + satPos[2] * satPos[2] / b2 - 1.0;
	if (A <= 1e-15) return false;
	const double disc = rmd * rmd - A * c0;
	if (disc < 0.0) return false;
	const double sq = std::sqrt(disc);
	double lambda = (rmd - sq) / A;
	if (lambda <= 0.0) lambda = (rmd + sq) / A;
	if (!std::isfinite(lambda) || lambda <= 0.0) return false;
	lambdaOut = lambda;
	pointOut = satPos - rayDir * lambda;
	return true;
}

GeoPoint vecToGeodetic(const Vec3d& point, double jd)
{
	const double p = std::hypot(point[0], point[1]);
	const double gs = gmstAngle(jd);
	double lat = std::atan2(point[2], p);
	for (int i = 0; i < 4; ++i)
	{
		const double sinLat = std::sin(lat);
		const double N = EARTH_EQ_KM / std::sqrt(1.0 - (2.0 * EARTH_FLATTENING - EARTH_FLATTENING * EARTH_FLATTENING) * sinLat * sinLat);
		const double h = p / std::max(1e-9, std::cos(lat)) - N;
		lat = std::atan2(point[2], p * (1.0 - (2.0 * EARTH_FLATTENING - EARTH_FLATTENING * EARTH_FLATTENING) * N / (N + h)));
	}
	const double lon = wrapLon((std::atan2(point[1], point[0]) - gs) * RAD2DEG);
	return GeoPoint(lat * RAD2DEG, lon);
}

// Solve the center-line point at jd: observer sees the satellite exactly against
// the target center. Uses topocentric target direction and fixes the parallax
// by a short fixed-point iteration.
bool corridorCenterAt(SatContext& sat, const TargetEphemeris& ephem, double jd, GeoPoint& out,
	Vec3d& satPosOut, Vec3d& targetGeoOut, double& satDistanceKm)
{
	Vec3d satPos, satVel;
	if (!sat.propagate(jd, satPos, satVel)) return false;
	const Vec3d targetGeo = ephem.at(jd);
	if (!std::isfinite(targetGeo[0])) return false;
	Vec3d p(0.0, 0.0, 0.0);
	Vec3d dir = normalized(targetGeo);
	double lambda = 0.0;
	for (int iter = 0; iter < 12; ++iter)
	{
		const Vec3d prev = p;
		dir = normalized(targetGeo - p);
		if (!rayEllipsoidIntersect(satPos, dir, lambda, p)) return false;
		if (iter > 0 && (p - prev).norm() < 1e-6) break;
	}
	satPosOut = satPos;
	targetGeoOut = targetGeo;
	satDistanceKm = lambda;
	out = vecToGeodetic(p, jd);
	return true;
}

// WGS84 ellipsoidal geodesic distance (Vincenty inverse). Short-distance cases
// converge in 1-3 iterations; the spherical haversine has a ~0.2-0.4% latitude
// scale error that matters at the hundreds-of-metre level for transit corridors.
double geodesicDistanceKm(const GeoPoint& a, const GeoPoint& b)
{
	const double semiMajor = EARTH_EQ_KM;
	const double f = EARTH_FLATTENING;
	const double lat1 = a.lat * DEG2RAD;
	const double lat2 = b.lat * DEG2RAD;
	const double L = wrapLon(b.lon - a.lon) * DEG2RAD;
	if (std::abs(lat1 - lat2) < 1e-13 && std::abs(L) < 1e-13) return 0.0;
	const double U1 = std::atan((1.0 - f) * std::tan(lat1));
	const double U2 = std::atan((1.0 - f) * std::tan(lat2));
	const double sinU1 = std::sin(U1);
	const double cosU1 = std::cos(U1);
	const double sinU2 = std::sin(U2);
	const double cosU2 = std::cos(U2);
	double lambda = L;
	double sinSigma = 0.0;
	double cosSigma = 0.0;
	double sigma = 0.0;
	double cosSqAlpha = 0.0;
	double cos2SigmaM = 0.0;
	bool converged = false;
	for (int iter = 0; iter < 50; ++iter)
	{
		const double sinLambda = std::sin(lambda);
		const double cosLambda = std::cos(lambda);
		const double t1 = cosU2 * sinLambda;
		const double t2 = cosU1 * sinU2 - sinU1 * cosU2 * cosLambda;
		sinSigma = std::hypot(t1, t2);
		if (sinSigma <= 1e-15) return 0.0;
		cosSigma = sinU1 * sinU2 + cosU1 * cosU2 * cosLambda;
		sigma = std::atan2(sinSigma, cosSigma);
		const double sinAlpha = cosU1 * cosU2 * sinLambda / sinSigma;
		cosSqAlpha = std::max(0.0, 1.0 - sinAlpha * sinAlpha);
		cos2SigmaM = cosSqAlpha > 1e-12 ? (cosSigma - 2.0 * sinU1 * sinU2 / cosSqAlpha) : 0.0;
		const double C = (f / 16.0) * cosSqAlpha * (4.0 + f * (4.0 - 3.0 * cosSqAlpha));
		const double lambdaPrev = lambda;
		lambda = L + (1.0 - C) * f * sinAlpha *
			(sigma + C * sinSigma * (cos2SigmaM + C * cosSigma *
				(-1.0 + 2.0 * cos2SigmaM * cos2SigmaM)));
		if (std::abs(lambda - lambdaPrev) <= 1e-12) { converged = true; break; }
	}
	if (!converged)
	{
		// Near-antipodal fallback: spherical mean-radius distance.
		const double dLat = lat2 - lat1;
		const double s1 = std::sin(dLat * 0.5);
		const double s2 = std::sin(L * 0.5);
		const double h = s1 * s1 + std::cos(lat1) * std::cos(lat2) * s2 * s2;
		return 2.0 * 6371.0088 * std::asin(clampDouble(std::sqrt(h), -1.0, 1.0));
	}
	const double semiMinor = semiMajor * (1.0 - f);
	const double uSq = cosSqAlpha * (semiMajor * semiMajor - semiMinor * semiMinor) / (semiMinor * semiMinor);
	const double A = 1.0 + (uSq / 16384.0) * (4096.0 + uSq * (-768.0 + uSq * (320.0 - 175.0 * uSq)));
	const double B = (uSq / 1024.0) * (256.0 + uSq * (-128.0 + uSq * (74.0 - 47.0 * uSq)));
	const double c2m2 = cos2SigmaM * cos2SigmaM;
	const double deltaSigma = B * sinSigma * (cos2SigmaM + (B / 4.0) * (cosSigma * (-1.0 + 2.0 * c2m2) -
		(B / 6.0) * cos2SigmaM * (-3.0 + 4.0 * sinSigma * sinSigma) * (-3.0 + 4.0 * c2m2)));
	const double distance = semiMinor * A * (sigma - deltaSigma);
	return std::isfinite(distance) ? distance : 0.0;
}

GeoPoint offsetGeoPoint(const GeoPoint& base, double eastKm, double northKm)
{
	// Use WGS84 meridional (M) and prime-vertical (N) radii at the base latitude.
	const double latRad = base.lat * DEG2RAD;
	const double sinLat = std::sin(latRad);
	const double e2 = EARTH_FLATTENING * (2.0 - EARTH_FLATTENING);
	const double W = std::sqrt(1.0 - e2 * sinLat * sinLat);
	const double N = EARTH_EQ_KM / W;
	const double M = EARTH_EQ_KM * (1.0 - e2) / (W * W * W);
	const double lat = clampDouble(base.lat + northKm / M * RAD2DEG, -89.9, 89.9);
	const double cosLat = std::max(0.05, std::cos(lat * DEG2RAD));
	const double lon = wrapLon(base.lon + eastKm / (N * cosLat) * RAD2DEG);
	return GeoPoint(lat, lon);
}

struct CorridorGeometry
{
	QVector<double> times;
	QVector<GeoPoint> center;
	QVector<GeoPoint> north;
	QVector<GeoPoint> south;
	QVector<double> widthsKm;
	bool ok = false;
};

struct CorridorSample
{
	double jd = 0.0;
	GeoPoint center;
	GeoPoint north;
	GeoPoint south;
	double targetAltDeg = 0.0;
	double widthKm = 0.0;
	double satRangeKm = 0.0;
};

// Build corridor geometry for one continuous hit interval [startJd, endJd].
bool buildCorridorForInterval(StelCore* core, const PlanetP& earth, SatContext& sat,
	const TargetEphemeris& ephem, double startJd, double endJd, CorridorGeometry& out)
{
	const double span = endJd - startJd;
	if (!(span > 0.0)) return false;
	const double spanSeconds = span * SECONDS_PER_DAY;
	const int sampleCount = qBound(21, static_cast<int>(std::ceil(spanSeconds / 30.0)) + 1, 181);
	const double margin = span * 0.04;
	const double left = startJd + margin;
	const double right = endJd - margin;
	const double step = (right - left) / std::max(1, sampleCount - 1);

	struct CenterSample
	{
		double t = 0.0;
		GeoPoint center;
		double crossEast = 0.0;
		double crossNorth = 0.0;
		double initialOffsetKm = 0.0;
	};
	QVector<CenterSample> samples;
	samples.reserve(sampleCount);
	for (int i = 0; i < sampleCount; ++i)
	{
		const double t = left + step * i;
		GeoPoint center;
		Vec3d satPos, targetGeo;
		double satDistanceKm = 0.0;
		if (!corridorCenterAt(sat, ephem, t, center, satPos, targetGeo, satDistanceKm)) continue;
		Vec3d satVel;
		if (!sat.propagate(t, satPos, satVel)) continue;
		Vec3d up, east, north;
		const Site centerSite{center.lat, center.lon, 0.0};
		siteBasis(centerSite, t, up, east, north);
		// Cross-track direction in the local tangent plane, oriented northward.
		Vec3d trackDir = satVel - up * satVel.dot(up);
		if (trackDir.norm() <= 1e-6) trackDir = north;
		const Vec3d crossRaw = normalized(crossProduct(up, trackDir));
		Vec3d cross = crossRaw;
		if (cross.dot(north) < 0.0) cross = cross * -1.0;
		const double thetaDeg = targetAngularRadiusDeg(ephem, centerSite, t) +
			satAngularRadiusDeg(sat, satDistanceKm);
		const double thetaRad = thetaDeg * DEG2RAD;
		CenterSample cs;
		cs.t = t;
		cs.center = center;
		cs.crossEast = cross.dot(east);
		cs.crossNorth = cross.dot(north);
		cs.initialOffsetKm = std::max(0.05, satDistanceKm * std::tan(thetaRad));
		samples.append(cs);
	}
	if (samples.size() < 2) return false;

	// Solve the physical cross-track boundary offsets on ~21 key times and linearly
	// interpolate them between keys. The centerline itself is sampled every ~30 s so
	// map corridors follow Earth's curvature instead of chord-cutting 700+ km.
	const int keyTarget = 21;
	const int sampleSize = static_cast<int>(samples.size());
	const int keyCount = std::min(sampleSize, keyTarget);
	QVector<int> keyIndices;
	keyIndices.reserve(keyCount);
	for (int k = 0; k < keyCount; ++k)
	{
		const int idx = keyCount > 1
			? static_cast<int>(std::llround(static_cast<double>(k) * (sampleSize - 1) / (keyCount - 1)))
			: 0;
		if (keyIndices.isEmpty() || keyIndices.last() != idx) keyIndices.append(idx);
	}
	QVector<double> keyTimes;
	QVector<double> keyNorth;
	QVector<double> keySouth;
	keyTimes.reserve(keyIndices.size());
	keyNorth.reserve(keyIndices.size());
	keySouth.reserve(keyIndices.size());
	for (int ki = 0; ki < static_cast<int>(keyIndices.size()); ++ki)
	{
		const CenterSample cs = samples.at(keyIndices.at(ki));
		auto boundaryOffset = [&](double sign) -> double {
			auto siteAt = [&](double offsetKm) -> Site {
				const GeoPoint p = offsetGeoPoint(cs.center, offsetKm * cs.crossEast, offsetKm * cs.crossNorth);
				return Site{p.lat, p.lon, 0.0};
			};
			auto excess = [&](double offsetKm) -> double {
				const Site probe = siteAt(offsetKm);
				const MinSepResult ms = minSepNear(sat, ephem, probe, cs.t, 2.5);
				if (!ms.ok) return std::numeric_limits<double>::quiet_NaN();
				const double theta = totalTransitRadiusDeg(sat, ephem, probe, ms.jd);
				return ms.sepDeg - theta;
			};
			const double f0 = excess(0.0);
			if (!std::isfinite(f0)) return std::numeric_limits<double>::quiet_NaN();
			if (f0 > 0.0) return 0.0;
			double hi = cs.initialOffsetKm;
			double fHi = excess(sign * hi);
			int guard = 0;
			while ((!std::isfinite(fHi) || fHi < 0.0) && guard < 6 && hi < 200.0)
			{
				hi *= 1.7;
				fHi = excess(sign * hi);
				++guard;
			}
			if (!std::isfinite(fHi) || fHi < 0.0) return std::numeric_limits<double>::quiet_NaN();
			double lo = 0.0;
			for (int it = 0; it < 14; ++it)
			{
				const double mid = 0.5 * (lo + hi);
				const double fMid = excess(sign * mid);
				if (std::isfinite(fMid) && fMid < 0.0) lo = mid;
				else hi = mid;
			}
			const double result = 0.5 * (lo + hi);
			return std::isfinite(result) ? sign * result : std::numeric_limits<double>::quiet_NaN();
		};
		const double northOffset = boundaryOffset(1.0);
		const double southOffset = boundaryOffset(-1.0);
		if (!std::isfinite(northOffset) || !std::isfinite(southOffset)) continue;
		keyTimes.append(cs.t);
		keyNorth.append(northOffset);
		keySouth.append(southOffset);
	}
	if (keyTimes.isEmpty()) return false;
	auto offsetAt = [&](const QVector<double>& vals, double t) -> double {
		if (vals.isEmpty()) return 0.0;
		if (t <= keyTimes.first()) return vals.first();
		if (t >= keyTimes.last()) return vals.last();
		int hi = 1;
		while (hi < static_cast<int>(keyTimes.size()) && keyTimes.at(hi) < t) ++hi;
		const int lo = hi - 1;
		const double dt = keyTimes.at(hi) - keyTimes.at(lo);
		const double f = dt > 0.0 ? (t - keyTimes.at(lo)) / dt : 0.0;
		return vals.at(lo) * (1.0 - f) + vals.at(hi) * f;
	};
	for (int i = 0; i < sampleSize; ++i)
	{
		const CenterSample& cs = samples.at(i);
		const double northOffset = offsetAt(keyNorth, cs.t);
		const double southOffset = offsetAt(keySouth, cs.t);
		if (!std::isfinite(northOffset) || !std::isfinite(southOffset)) continue;
		out.times.append(cs.t);
		out.center.append(cs.center);
		out.north.append(offsetGeoPoint(cs.center, northOffset * cs.crossEast, northOffset * cs.crossNorth));
		out.south.append(offsetGeoPoint(cs.center, southOffset * cs.crossEast, southOffset * cs.crossNorth));
		out.widthsKm.append(std::abs(northOffset) + std::abs(southOffset));
	}
	out.ok = out.center.size() >= 2;
	return out.ok;
}

// Corridor sample stats are computed in a separate pass so the caller can decide
// which point to evaluate locally (nearest site / best altitude).
QVector<CorridorSample> corridorSamplesFromGeometry(const CorridorGeometry& geometry)
{
	QVector<CorridorSample> samples;
	for (int i = 0; i < geometry.center.size(); ++i)
	{
		CorridorSample s;
		s.jd = geometry.times.at(i);
		s.center = geometry.center.at(i);
		s.north = geometry.north.at(i);
		s.south = geometry.south.at(i);
		s.widthKm = geometry.widthsKm.value(i);
		samples.append(s);
	}
	return samples;
}

struct TargetHitInterval
{
	double startJd = 0.0;
	double endJd = 0.0;
};

bool targetRayIntersectsEarth(const Vec3d& satPos, const Vec3d& targetGeoKm, double& lambdaOut)
{
	const Vec3d dir = normalized(targetGeoKm);
	const double p = satPos.norm();
	const double dot = satPos.dot(dir);
	if (dot <= 0.0) return false;
	const double perp2 = p * p - dot * dot;
	const double re2 = EARTH_EQ_KM * EARTH_EQ_KM;
	if (perp2 > re2) return false;
	const double lambda = dot - std::sqrt(std::max(0.0, re2 - perp2));
	if (!std::isfinite(lambda) || lambda <= 0.0) return false;
	lambdaOut = lambda;
	return true;
}

QVector<TargetHitInterval> findTargetHitIntervals(SatContext& sat, const TargetEphemeris& ephem,
	double fromJd, double toJd, double stepSeconds)
{
	QVector<TargetHitInterval> intervals;
	const double step = std::max(1.0, stepSeconds) / SECONDS_PER_DAY;
	const int count = qBound(2, static_cast<int>(std::ceil((toJd - fromJd) / step)), 200000);
	struct State { double jd = 0.0; bool hit = false; double lambda = 0.0; };
	auto stateAt = [&](double jd, State& st) -> bool {
		Vec3d pos, vel;
		if (!sat.propagate(jd, pos, vel)) return false;
		double lambda = 0.0;
		st.jd = jd;
		st.hit = targetRayIntersectsEarth(pos, ephem.at(jd), lambda);
		st.lambda = lambda;
		return true;
	};
	State previous;
	if (!stateAt(fromJd, previous)) return intervals;
	State current = previous;
	for (int i = 1; i <= count; ++i)
	{
		const double jd = fromJd + step * i;
		if (!stateAt(jd, current)) return intervals;
		if (current.hit != previous.hit)
		{
			double lo = previous.jd;
			double hi = current.jd;
			const bool startHit = current.hit;
			for (int it = 0; it < 22; ++it)
			{
				const double mid = 0.5 * (lo + hi);
				State midState;
				if (!stateAt(mid, midState)) break;
				if (midState.hit == startHit) hi = mid;
				else lo = mid;
			}
			const double crossing = 0.5 * (lo + hi);
			if (startHit)
			{
				TargetHitInterval interval;
				interval.startJd = crossing;
				interval.endJd = toJd;
				intervals.append(interval);
			}
			else if (!intervals.isEmpty())
			{
				intervals.last().endJd = crossing;
			}
		}
		previous = current;
	}
	if (previous.hit && !intervals.isEmpty() && intervals.last().endJd == toJd)
		intervals.last().endJd = toJd;
	// Drop tiny grazes.
	QVector<TargetHitInterval> filtered;
	for (const TargetHitInterval& interval : intervals)
		if (interval.endJd - interval.startJd > 2.0 / SECONDS_PER_DAY) filtered.append(interval);
	return filtered;
}

QStringList defaultSatelliteIds()
{
	return {QStringLiteral("25544"), QStringLiteral("48274"), QStringLiteral("20580")};
}

QJsonObject eventGeometryJson(const QVector<GeoPoint>& center, const QVector<GeoPoint>& north,
	const QVector<GeoPoint>& south, const GeoPoint* best)
{
	QJsonObject geometry;
	geometry["centralPath"] = pathArray(center);
	geometry["north"] = pathArray(north);
	geometry["south"] = pathArray(south);
	if (best) geometry["bestPoint"] = pointObject(*best);
	return geometry;
}

QString targetKindFromString(const QString& raw)
{
	const QString kind = raw.trimmed().toLower();
	if (kind == QLatin1String("moon") || kind == QLatin1String("lunar")) return QStringLiteral("moon");
	if (kind == QLatin1String("sun") || kind == QLatin1String("solar")) return QStringLiteral("sun");
	if (kind == QLatin1String("mercury") || kind == QLatin1String("venus") || kind == QLatin1String("mars") ||
		kind == QLatin1String("jupiter") || kind == QLatin1String("saturn") ||
		kind == QLatin1String("uranus") || kind == QLatin1String("neptune") || kind == QLatin1String("pluto"))
		return kind;
	return QStringLiteral("sun");
}

QString targetEnglishName(const QString& targetKind)
{
	if (targetKind == QLatin1String("sun")) return QStringLiteral("Sun");
	if (targetKind == QLatin1String("moon")) return QStringLiteral("Moon");
	if (targetKind == QLatin1String("mercury")) return QStringLiteral("Mercury");
	if (targetKind == QLatin1String("venus")) return QStringLiteral("Venus");
	if (targetKind == QLatin1String("mars")) return QStringLiteral("Mars");
	if (targetKind == QLatin1String("jupiter")) return QStringLiteral("Jupiter");
	if (targetKind == QLatin1String("saturn")) return QStringLiteral("Saturn");
	if (targetKind == QLatin1String("uranus")) return QStringLiteral("Uranus");
	if (targetKind == QLatin1String("neptune")) return QStringLiteral("Neptune");
	if (targetKind == QLatin1String("pluto")) return QStringLiteral("Pluto");
	return QStringLiteral("Sun");
}

QString targetDisplayName(const QString& targetKind)
{
	return targetEnglishName(targetKind);
}

QString satelliteKindForTarget(const QString& targetKind)
{
	if (targetKind == QLatin1String("moon")) return QStringLiteral("satellite-lunar-transit");
	if (targetKind == QLatin1String("sun")) return QStringLiteral("satellite-solar-transit");
	return QStringLiteral("satellite-planet-transit");
}

double findClosestApproachTime(SatContext& sat, const TargetEphemeris& ephem, const Site& site,
	double tGuess, double halfWindowSec)
{
	const double phi = 0.6180339887498949;
	double lo = tGuess - halfWindowSec / SECONDS_PER_DAY;
	double hi = tGuess + halfWindowSec / SECONDS_PER_DAY;
	double x1 = hi - phi * (hi - lo);
	double x2 = lo + phi * (hi - lo);
	double f1 = evalSatTargetSeparation(sat, ephem, site, x1);
	double f2 = evalSatTargetSeparation(sat, ephem, site, x2);
	if (!std::isfinite(f1) || !std::isfinite(f2)) return tGuess;
	for (int i = 0; i < 28; ++i)
	{
		if (f1 < f2)
		{
			hi = x2;
			x2 = x1;
			f2 = f1;
			x1 = hi - phi * (hi - lo);
			f1 = evalSatTargetSeparation(sat, ephem, site, x1);
		}
		else
		{
			lo = x1;
			x1 = x2;
			f1 = f2;
			x2 = lo + phi * (hi - lo);
			f2 = evalSatTargetSeparation(sat, ephem, site, x2);
		}
	}
	return 0.5 * (lo + hi);
}

bool findClosestCenterlineTime(SatContext& sat, const TargetEphemeris& ephem, const GeoPoint& observer,
	double tLeft, double tRight, double& timeOut, GeoPoint& centerOut, double& distKmOut)
{
	auto distanceAt = [&](double t, GeoPoint* centerPtr) -> double {
		GeoPoint cp;
		Vec3d sp, tg;
		double dist = 0.0;
		if (!corridorCenterAt(sat, ephem, t, cp, sp, tg, dist)) return 1e18;
		if (centerPtr != nullptr) *centerPtr = cp;
		return geodesicDistanceKm(observer, cp);
	};
	double lo = std::min(tLeft, tRight);
	double hi = std::max(tLeft, tRight);
	if (!(hi > lo))
	{
		timeOut = lo;
		distKmOut = distanceAt(lo, &centerOut);
		return std::isfinite(distKmOut) && distKmOut < 1e17;
	}
	const double phi = 0.6180339887498949;
	double x1 = hi - phi * (hi - lo);
	double x2 = lo + phi * (hi - lo);
	double f1 = distanceAt(x1, nullptr);
	double f2 = distanceAt(x2, nullptr);
	if (!std::isfinite(f1) || !std::isfinite(f2) || f1 >= 1e17 || f2 >= 1e17) return false;
	for (int i = 0; i < 26; ++i)
	{
		if (f1 < f2)
		{
			hi = x2;
			x2 = x1;
			f2 = f1;
			x1 = hi - phi * (hi - lo);
			f1 = distanceAt(x1, nullptr);
		}
		else
		{
			lo = x1;
			x1 = x2;
			f1 = f2;
			x2 = lo + phi * (hi - lo);
			f2 = distanceAt(x2, nullptr);
		}
	}
	timeOut = 0.5 * (lo + hi);
	distKmOut = distanceAt(timeOut, &centerOut);
	return std::isfinite(distKmOut) && distKmOut < 1e17;
}

// Build events for one satellite/target pair over [fromJd, toJd].
void appendSatelliteEventsForTarget(StelCore* core, const PlanetP& earth, SatContext& sat,
	const TargetEphemeris& ephem, const QString& targetKind, double fromJd, double toJd,
	const Site* observerSite, double travelRadiusKm, double minDiameterArcsec, int limit,
	QJsonArray& events, QElapsedTimer& timer, int* skippedCount)
{
	if (!sat.sizeKnown)
	{
		if (skippedCount) ++(*skippedCount);
		return;
	}
	const double angularDiameterAtBest = 0.0;
	Q_UNUSED(angularDiameterAtBest);
	const double scanSpanDays = toJd - fromJd;
	const double scanStepSeconds = scanSpanDays > 2.0 ? 30.0 : 15.0;
	const QVector<TargetHitInterval> intervals = findTargetHitIntervals(sat, ephem, fromJd, toJd, scanStepSeconds);
	for (const TargetHitInterval& interval : intervals)
	{
		if (events.size() >= limit) break;
		if (timer.elapsed() > 2500) break;
		// Cheap observer-distance prefilter: probe center-line points without solving
		// boundary offsets. This keeps multi-day/multi-target scans responsive.
		if (observerSite)
		{
			const GeoPoint observerPoint(observerSite->lat, observerSite->lon);
			const double span = interval.endJd - interval.startJd;
			const int probes = 33;
			const double marginKm = 80.0;
			const double thresholdKm = travelRadiusKm + marginKm;
			const double spanWindow = span * 0.88;
			const double probeStepT = spanWindow / static_cast<double>(probes - 1);
			double coarseMinKm = 1e18;
			double bestT = interval.startJd + span * 0.5;
			auto centerDistanceKm = [&](double t) -> double {
				GeoPoint cp;
				Vec3d sp, tg;
				double dist = 0.0;
				if (!corridorCenterAt(sat, ephem, t, cp, sp, tg, dist)) return 1e18;
				return geodesicDistanceKm(observerPoint, cp);
			};
			for (int pi = 0; pi < probes; ++pi)
			{
				const double t = interval.startJd + span * (0.06 + 0.88 * pi / (probes - 1));
				const double d = centerDistanceKm(t);
				if (d < coarseMinKm)
				{
					coarseMinKm = d;
					bestT = t;
				}
			}
			if (coarseMinKm > thresholdKm)
			{
				// Coarse probes can straddle a narrow corridor; refine the closest
				// approach inside the bracketing probe interval before discarding.
				double lo = std::max(interval.startJd, bestT - probeStepT);
				double hi = std::min(interval.endJd, bestT + probeStepT);
				const double phi = 0.6180339887498949;
				double x1 = hi - phi * (hi - lo);
				double x2 = lo + phi * (hi - lo);
				double f1 = centerDistanceKm(x1);
				double f2 = centerDistanceKm(x2);
				for (int it = 0; it < 18; ++it)
				{
					if (f1 < f2)
					{
						hi = x2;
						x2 = x1;
						f2 = f1;
						x1 = hi - phi * (hi - lo);
						f1 = centerDistanceKm(x1);
					}
					else
					{
						lo = x1;
						x1 = x2;
						f1 = f2;
						x2 = lo + phi * (hi - lo);
						f2 = centerDistanceKm(x2);
					}
				}
				coarseMinKm = std::min(coarseMinKm, std::min(f1, f2));
			}
			if (coarseMinKm > thresholdKm) continue;
		}
		CorridorGeometry geometry;
		if (!buildCorridorForInterval(core, earth, sat, ephem, interval.startJd, interval.endJd, geometry))
			continue;
		if (geometry.center.size() < 2) continue;
		// Pick the centerline point nearest to the requested observer site; without a
		// site use the middle sample (highest typical altitude around the day side).
		// The closest approach is refined by golden-section search so the reported
		// distance/time do not depend on the ~30 s geometry sampling grid.
		int bestIdx = static_cast<int>(geometry.center.size()) / 2;
		double nearestKm = -1.0;
		double bestAroundJd = geometry.times.at(bestIdx);
		GeoPoint bestPoint = geometry.center.at(bestIdx);
		if (observerSite)
		{
			const GeoPoint observerPoint(observerSite->lat, observerSite->lon);
			double bestDistance = std::numeric_limits<double>::infinity();
			for (int i = 0; i < static_cast<int>(geometry.center.size()); ++i)
			{
				const double d = geodesicDistanceKm(observerPoint, geometry.center.at(i));
				if (d < bestDistance)
				{
					bestDistance = d;
					bestIdx = i;
				}
			}
			const double tLeft = geometry.times.at(bestIdx > 0 ? bestIdx - 1 : bestIdx);
			const double tRight = geometry.times.at(bestIdx + 1 < static_cast<int>(geometry.times.size()) ? bestIdx + 1 : bestIdx);
			double refinedT = geometry.times.at(bestIdx);
			GeoPoint refinedCenter;
			double refinedDistance = bestDistance;
			if (tRight > tLeft &&
				findClosestCenterlineTime(sat, ephem, observerPoint, tLeft, tRight, refinedT, refinedCenter, refinedDistance) &&
				refinedDistance <= bestDistance + 1e-6)
			{
				bestAroundJd = refinedT;
				bestPoint = refinedCenter;
				nearestKm = refinedDistance;
			}
			else
			{
				bestAroundJd = geometry.times.at(bestIdx);
				bestPoint = geometry.center.at(bestIdx);
				nearestKm = bestDistance;
			}
			if (nearestKm < 0.0) nearestKm = 0.0;
			if (travelRadiusKm > 0.0 && nearestKm > travelRadiusKm) continue;
		}
		// Local circumstances are reported at the current observer site (what the
		// user actually sees), while bestPoint/nearestKm describe the corridor
		// centerline for travel planning. Near-miss events within the search radius
		// are kept (duration 0, localVisible false), matching planetarium tools.
		QJsonObject local;
		if (observerSite)
		{
			const double travelKm = travelRadiusKm > 0.0 ? travelRadiusKm : 50.0;
			const double halfWindowSec = clampDouble(15.0 + travelKm / 6.0, 15.0, 120.0);
			const double observerMinJd = findClosestApproachTime(sat, ephem, *observerSite, bestAroundJd, halfWindowSec);
			local = buildSatelliteLocalResult(core, earth, sat, ephem, *observerSite, observerMinJd, 0.6, false);
		}
		else
		{
			const Site bestSite{bestPoint.lat, bestPoint.lon, 0.0};
			local = buildSatelliteLocalResult(core, earth, sat, ephem, bestSite, bestAroundJd, 3.0, false);
		}
		if (local.value("ok").toBool() != true) continue;
		if (observerSite && local.value("aboveHorizon").toBool() != true) continue;
		const double angularDiameterArcsec = local.value("satelliteAngularDiameterArcsec").toDouble();
		if (angularDiameterArcsec < minDiameterArcsec) continue;
		const double maxJd = local.value("maxJd").toDouble(bestAroundJd);
		const double eventJd = roundJdToSecond(maxJd);
		const double durationSec = local.value("durationSec").toDouble();
		const double tleAge = maxJd - sat.tleEpochJD;
		const bool occurs = local.value("geometricTransit").toBool();
		if (!observerSite && !occurs) continue;
		QVector<double> sourceTimes;
		sourceTimes.append(interval.startJd);
		sourceTimes.append(interval.endJd);
		sourceTimes.append(bestAroundJd);
		sourceTimes.append(maxJd);
		for (double t : geometry.times) sourceTimes.append(t);
		if (occurs)
		{
			sourceTimes.append(local.value("ingressJd").toDouble());
			sourceTimes.append(local.value("egressJd").toDouble());
		}
		const QString propagationSource = propagationSourceForTimes(sat, sourceTimes);
		const QString kind = satelliteKindForTarget(targetKind);
		const QString id = QStringLiteral("occl:") + kind + QStringLiteral(":") + targetKind +
			QStringLiteral(":") + sat.id + QStringLiteral(":") + utcToken(eventJd);
		QJsonObject event;
		event["id"] = id;
		event["kind"] = kind;
		event["subtype"] = targetKind;
		const QString satDisplay = sat.name.isEmpty() ? sat.id : sat.name;
		event["title"] = satDisplay + QStringLiteral(" ") + targetDisplayName(targetKind) + QStringLiteral(" transit");
		event["jd"] = eventJd;
		event["maxJd"] = maxJd;
		event["ingressJd"] = local.value("ingressJd").toDouble();
		event["egressJd"] = local.value("egressJd").toDouble();
		event["observerPlanet"] = QStringLiteral("Earth");
		event["target"] = targetKind;
		event["targetName"] = targetDisplayName(targetKind);
		event["occulter"] = sat.id;
		event["localVisible"] = local.value("localVisible").toBool();
		event["bestPoint"] = pointObject(bestPoint);
		event["nearestDistanceKm"] = nearestKm;
		event["durationSec"] = durationSec;
		event["angularDiameterArcsec"] = angularDiameterArcsec;
		event["separationDeg"] = local.value("separationDeg").toDouble();
		event["transitRadiusDeg"] = local.value("transitRadiusDeg").toDouble();
		event["targetAngularDiameterArcsec"] = local.value("targetAngularDiameterArcsec").toDouble();
		event["targetAltitudeDeg"] = local.value("targetAltitudeDeg").toDouble();
		event["targetAzimuthDeg"] = local.value("targetAzimuthDeg").toDouble();
		event["sunAltitudeDeg"] = local.value("sunAltitudeDeg").toDouble();
		event["satelliteAltitudeDeg"] = local.value("satelliteAltitudeDeg").toDouble();
		event["satelliteAzimuthDeg"] = local.value("satelliteAzimuthDeg").toDouble();
		event["satelliteRangeKm"] = local.value("satelliteRangeKm").toDouble();
		event["satelliteSpeedKmS"] = local.value("satelliteSpeedKmS").toDouble();
		if (local.contains("skyOffsetPositionAngleDeg"))
			event["skyOffsetPositionAngleDeg"] = local.value("skyOffsetPositionAngleDeg").toDouble();
		if (local.contains("skyTrackPositionAngleDeg"))
			event["skyTrackPositionAngleDeg"] = local.value("skyTrackPositionAngleDeg").toDouble();
		if (local.contains("skyDirectionSource"))
			event["skyDirectionSource"] = local.value("skyDirectionSource").toString();
		event["satelliteLit"] = local.value("satelliteLit").toBool();
		event["shadowState"] = local.value("shadowState").toString();
		event["tleAgeDays"] = tleAge;
		appendSatelliteOemFields(event, sat, propagationSource);
		event["confidence"] = confidenceForSource(sat, propagationSource, maxJd);
		event["supportsLocalRecompute"] = true;
		event["geometryAvailable"] = true;
		event["geometry"] = eventGeometryJson(geometry.center, geometry.north, geometry.south, &bestPoint);
		event["local"] = local;
		event["source"] = satelliteSourceJson(sat, propagationSource);
		event["revision"] = satelliteRevision(sat, propagationSource);
		const QJsonObject meta = satelliteMetaJson(sat, propagationSource);
		for (auto it = meta.constBegin(); it != meta.constEnd(); ++it)
			if (!event.contains(it.key())) event[it.key()] = it.value();
		events.append(event);
	}
}

// -------------------- Forecast store and parsing --------------------
QString forecastStorePath()
{
	return StelFileMgr::getUserDir() + QStringLiteral("/occultation-forecasts.json");
}

QJsonObject readForecastStore(QString* errorOut = nullptr)
{
	QJsonObject empty;
	const QString path = forecastStorePath();
	QFile file(path);
	if (!file.exists()) return empty;
	if (!file.open(QIODevice::ReadOnly))
	{
		if (errorOut) *errorOut = QStringLiteral("cannot read local occultation forecast store");
		return empty;
	}
	if (file.size() > MAX_FORECAST_FILE_BYTES)
	{
		if (errorOut) *errorOut = QStringLiteral("occultation forecast store is too large");
		return empty;
	}
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(file.readAll(), &parseError);
	if (parseError.error != QJsonParseError::NoError || !doc.isObject())
	{
		if (errorOut) *errorOut = QStringLiteral("occultation forecast store is corrupted");
		return empty;
	}
	return doc.object();
}

bool writeForecastStore(const QJsonObject& store, QString* errorOut)
{
	const QString path = forecastStorePath();
	QDir().mkpath(QFileInfo(path).absolutePath());
	QSaveFile file(path);
	if (!file.open(QIODevice::WriteOnly))
	{
		if (errorOut) *errorOut = QStringLiteral("cannot open occultation forecast store for writing");
		return false;
	}
	file.write(QJsonDocument(store).toJson(QJsonDocument::Indented));
	if (!file.commit())
	{
		if (errorOut) *errorOut = QStringLiteral("cannot save occultation forecast store");
		return false;
	}
	return true;
}

QString slugKey(const QString& raw)
{
	QString out;
	const QString t = raw.trimmed().toLower();
	for (const QChar ch : t)
	{
		if (ch.isLetterOrNumber()) out.append(ch);
		else if (ch == '-' || ch == '_' || ch == ' ') out.append('-');
	}
	while (out.contains(QStringLiteral("--"))) out.replace(QStringLiteral("--"), QStringLiteral("-"));
	while (out.startsWith('-')) out.remove(0, 1);
	while (out.endsWith('-')) out.chop(1);
	if (out.isEmpty()) out = QStringLiteral("target");
	return out.left(64);
}

bool isValidOccultationEventId(const QString& id)
{
	if (!id.startsWith(QStringLiteral("occl:"))) return false;
	const QStringList parts = id.split(':');
	if (parts.size() != 5) return false;
	if (parts.at(4).size() != 16 || !parts.at(4).endsWith('Z')) return false;
	return std::isfinite(jdFromUtcToken(parts.at(4)));
}

QString makeForecastEventId(const QString& kind, const QString& target, const QString& occulter, double jd)
{
	QString targetKey = QStringLiteral("target");
	if (target.trimmed().compare(QStringLiteral("Sun"), Qt::CaseInsensitive) == 0) targetKey = QStringLiteral("sun");
	else if (target.trimmed().compare(QStringLiteral("Moon"), Qt::CaseInsensitive) == 0) targetKey = QStringLiteral("moon");
	else targetKey = slugKey(target);
	QString occulterKey = slugKey(occulter);
	if (occulter.trimmed().isEmpty())
		occulterKey = kind == QLatin1String("lunar-occultation") ? QStringLiteral("moon") : QStringLiteral("asteroid");
	return QStringLiteral("occl:") + kind + QStringLiteral(":") + targetKey + QStringLiteral(":") +
		occulterKey + QStringLiteral(":") + utcToken(roundJdToSecond(jd));
}

double jsonNumber(const QJsonObject& obj, const char* key, double fallback = std::numeric_limits<double>::quiet_NaN())
{
	if (!obj.contains(QLatin1String(key))) return fallback;
	const QJsonValue v = obj.value(QLatin1String(key));
	if (v.isDouble()) return v.toDouble();
	if (v.isString())
	{
		bool ok = false;
		const double parsed = v.toString().trimmed().toDouble(&ok);
		return ok ? parsed : fallback;
	}
	return fallback;
}

bool optionalNumber(const QJsonObject& obj, const char* key, double& out)
{
	if (!obj.contains(QLatin1String(key)) || obj.value(QLatin1String(key)).isNull() || obj.value(QLatin1String(key)).isUndefined())
		return false;
	const double v = jsonNumber(obj, key);
	if (!std::isfinite(v)) return false;
	out = v;
	return true;
}

QString normalizeForecastKind(const QString& raw)
{
	const QString kind = raw.trimmed().toLower();
	if (kind == QLatin1String("lunar-occultation") || kind == QLatin1String("lunar") ||
		kind == QLatin1String("moon")) return QStringLiteral("lunar-occultation");
	if (kind == QLatin1String("lunar-planet-occultation") || kind == QLatin1String("lunar-planet") ||
		kind == QLatin1String("moon-planet")) return QStringLiteral("lunar-planet-occultation");
	if (kind == QLatin1String("asteroid-occultation") || kind == QLatin1String("asteroid"))
		return QStringLiteral("asteroid-occultation");
	if (kind == QLatin1String("planet-satellite-occultation") || kind == QLatin1String("planet-satellite") ||
		kind == QLatin1String("planet-moon") || kind == QLatin1String("planetary-satellite-occultation"))
		return QStringLiteral("planet-satellite-occultation");
	if (kind == QLatin1String("planet-star-occultation") || kind == QLatin1String("planet-star") ||
		kind == QLatin1String("planet-occults-star") || kind == QLatin1String("planetary-star-occultation"))
		return QStringLiteral("planet-star-occultation");
	return QString();
}

QString geoPointToJsonString(const GeoPoint& p)
{
	return QString::number(p.lat, 'f', 4) + ',' + QString::number(p.lon, 'f', 4);
}

// Parse and normalize one forecast event. Returns false with a human readable reason.
bool normalizeForecastEvent(const QJsonValue& value, int index, QJsonObject& out, QString& reason)
{
	if (!value.isObject()) { reason = QStringLiteral("event is not an object"); return false; }
	const QJsonObject src = value.toObject();
	const QString kind = normalizeForecastKind(src.value("kind").toString());
	if (kind.isEmpty()) { reason = QStringLiteral("unsupported or missing event kind"); return false; }
	const double jdRaw = jsonNumber(src, "jd");
	if (!std::isfinite(jdRaw) || jdRaw < 2400000.0 || jdRaw > 2600000.0)
	{
		reason = QStringLiteral("jd must be a finite Julian date");
		return false;
	}
	const double jd = roundJdToSecond(jdRaw);
	QString target = src.value("target").toString().trimmed();
	if (target.isEmpty())
	{
		if (src.value("targetName").isString()) target = src.value("targetName").toString().trimmed();
		if (target.isEmpty()) target = src.value("star").toString().trimmed();
	}
	if (target.isEmpty()) target = QStringLiteral("Target");
	QString occulter = src.value("occulter").toString().trimmed();
	if (occulter.isEmpty())
		occulter = kind == QLatin1String("lunar-occultation") ? QStringLiteral("Moon") : QStringLiteral("Asteroid");

	QJsonObject norm;
	norm["kind"] = kind;
	norm["target"] = target;
	norm["occulter"] = occulter;
	norm["jd"] = jd;

	QString id = src.value("id").toString().trimmed();
	if (!isValidOccultationEventId(id)) id = makeForecastEventId(kind, target, occulter, jd);
	norm["id"] = id;
	if (src.contains("title")) norm["title"] = src.value("title").toString().trimmed();

	auto copyNumber = [&](const char* key, const char* outKey, double minValue, double maxValue, bool required,
		QString& failReason) -> bool {
		double v = 0.0;
		if (!optionalNumber(src, key, v))
		{
			if (required) { failReason = QStringLiteral("missing numeric field ") + QLatin1String(key); return false; }
			return true;
		}
		if (v < minValue || v > maxValue)
		{
			failReason = QStringLiteral("field ") + QLatin1String(key) + QStringLiteral(" is out of range");
			return false;
		}
		norm[QLatin1String(outKey)] = v;
		return true;
	};
	auto copyOptionalNumber = [&](const char* srcKey, const char* outKey, double minValue, double maxValue,
		QString& failReason) -> bool {
		return copyNumber(srcKey, outKey, minValue, maxValue, false, failReason);
	};
	if (!copyOptionalNumber("targetRaDeg", "targetRaDeg", -720.0, 720.0, reason)) return false;
	if (!copyOptionalNumber("targetDecDeg", "targetDecDeg", -90.0, 90.0, reason)) return false;
	if (!copyOptionalNumber("starRaDeg", "targetRaDeg", -720.0, 720.0, reason)) return false;
	if (!copyOptionalNumber("starDecDeg", "targetDecDeg", -90.0, 90.0, reason)) return false;
	if (!copyOptionalNumber("targetMag", "targetMag", -10.0, 30.0, reason)) return false;
	if (!copyOptionalNumber("dropMag", "dropMag", 0.0, 30.0, reason)) return false;
	if (!copyOptionalNumber("durationSec", "durationSec", 0.0, 86400.0, reason)) return false;
	if (!copyOptionalNumber("ingressJd", "ingressJd", 2400000.0, 2600000.0, reason)) return false;
	if (!copyOptionalNumber("egressJd", "egressJd", 2400000.0, 2600000.0, reason)) return false;
	if (!copyOptionalNumber("maxJd", "maxJd", 2400000.0, 2600000.0, reason)) return false;
	if (!copyOptionalNumber("greatestJdUTC", "greatestJdUTC", 2400000.0, 2600000.0, reason)) return false;
	if (!copyOptionalNumber("subLunarLatDeg", "subLunarLatDeg", -90.0, 90.0, reason)) return false;
	if (!copyOptionalNumber("subLunarLonDeg", "subLunarLonDeg", -180.0, 180.0, reason)) return false;
	if (!copyOptionalNumber("subTargetLatDeg", "subTargetLatDeg", -90.0, 90.0, reason)) return false;
	if (!copyOptionalNumber("subTargetLonDeg", "subTargetLonDeg", -180.0, 180.0, reason)) return false;
	if (!copyOptionalNumber("subSolarLatDeg", "subSolarLatDeg", -90.0, 90.0, reason)) return false;
	if (!copyOptionalNumber("subSolarLonDeg", "subSolarLonDeg", -180.0, 180.0, reason)) return false;
	if (!copyOptionalNumber("rank", "rank", 0.0, 100.0, reason)) return false;
	if (!copyOptionalNumber("uncertaintyKm", "uncertaintyKm", 0.0, 50000.0, reason)) return false;
	if (!copyOptionalNumber("widthKm", "widthKm", 0.0, 50000.0, reason)) return false;
	if (!copyOptionalNumber("halfWidthKm", "widthKm", 0.0, 50000.0, reason)) return false;
	if (!copyOptionalNumber("grazeWidthKm", "grazeWidthKm", 0.0, 500.0, reason)) return false;
	// Occulter (asteroid) geometry fields.
	if (!copyOptionalNumber("occulterDiameterKm", "occulterDiameterKm", 0.0, 100000.0, reason)) return false;
	if (!copyOptionalNumber("asteroidDiameterKm", "occulterDiameterKm", 0.0, 100000.0, reason)) return false;
	if (!copyOptionalNumber("occulterDistanceAu", "occulterDistanceAu", 1e-6, 1000.0, reason)) return false;
	if (!copyOptionalNumber("asteroidDistanceAu", "occulterDistanceAu", 1e-6, 1000.0, reason)) return false;
	if (!copyOptionalNumber("occulterRaDeg", "occulterRaDeg", -720.0, 720.0, reason)) return false;
	if (!copyOptionalNumber("asteroidRaDeg", "occulterRaDeg", -720.0, 720.0, reason)) return false;
	if (!copyOptionalNumber("occulterDecDeg", "occulterDecDeg", -90.0, 90.0, reason)) return false;
	if (!copyOptionalNumber("asteroidDecDeg", "occulterDecDeg", -90.0, 90.0, reason)) return false;
	if (!copyOptionalNumber("occulterRaRateDegPerHour", "occulterRaRateDegPerHour", -100.0, 100.0, reason)) return false;
	if (!copyOptionalNumber("asteroidRaRateDegPerHour", "occulterRaRateDegPerHour", -100.0, 100.0, reason)) return false;
	if (!copyOptionalNumber("occulterDecRateDegPerHour", "occulterDecRateDegPerHour", -100.0, 100.0, reason)) return false;
	if (!copyOptionalNumber("asteroidDecRateDegPerHour", "occulterDecRateDegPerHour", -100.0, 100.0, reason)) return false;

	// Geometry arrays.
	QVector<GeoPoint> centralPath, north, south, grazeNorth, grazeSouth, uncertaintyPolygon;
	if (!parseGeoPath(src.value("centralPath"), centralPath, reason, QStringLiteral("centralPath"))) return false;
	if (src.contains("northLimit") && !parseGeoPath(src.value("northLimit"), north, reason, QStringLiteral("northLimit"))) return false;
	if (src.contains("southLimit") && !parseGeoPath(src.value("southLimit"), south, reason, QStringLiteral("southLimit"))) return false;
	if (src.contains("north") && !parseGeoPath(src.value("north"), north, reason, QStringLiteral("north"))) return false;
	if (src.contains("south") && !parseGeoPath(src.value("south"), south, reason, QStringLiteral("south"))) return false;
	if (!parseGeoPath(src.value("grazeNorth"), grazeNorth, reason, QStringLiteral("grazeNorth"))) return false;
	if (!parseGeoPath(src.value("grazeSouth"), grazeSouth, reason, QStringLiteral("grazeSouth"))) return false;
	if (!parseGeoPath(src.value("uncertaintyPolygon"), uncertaintyPolygon, reason, QStringLiteral("uncertaintyPolygon"))) return false;
	if (!centralPath.isEmpty()) norm["centralPath"] = pathArray(centralPath);
	if (!north.isEmpty()) norm["northLimit"] = pathArray(north);
	if (!south.isEmpty()) norm["southLimit"] = pathArray(south);
	if (!grazeNorth.isEmpty()) norm["grazeNorth"] = pathArray(grazeNorth);
	if (!grazeSouth.isEmpty()) norm["grazeSouth"] = pathArray(grazeSouth);
	if (!uncertaintyPolygon.isEmpty()) norm["uncertaintyPolygon"] = pathArray(uncertaintyPolygon);

	GeoPoint bestPoint;
	bool hasBest = false;
	if (src.value("bestPoint").isObject() || src.value("bestPoint").isArray())
		hasBest = parseGeoPointValue(src.value("bestPoint"), bestPoint);
	if (!hasBest && src.contains("bestLat") && src.contains("bestLon"))
	{
		const double lat = jsonNumber(src, "bestLat");
		const double lon = jsonNumber(src, "bestLon");
		if (std::isfinite(lat) && std::isfinite(lon) && lat >= -90.0 && lat <= 90.0 && lon >= -180.0 && lon <= 180.0)
		{
			bestPoint = GeoPoint(lat, wrapLon(lon));
			hasBest = true;
		}
	}
	if (hasBest) norm["bestPoint"] = pointObject(bestPoint);

	// Optional fields kept for detail display.
	for (const char* key : {"note", "timezone", "visibility", "rankLabel", "confidence", "source", "eventRevision",
		"targetId", "occulterId", "sourceKind"})
	{
		const QJsonValue v = src.value(QLatin1String(key));
		if (v.isString() && !v.toString().trimmed().isEmpty()) norm[QLatin1String(key)] = v.toString();
	}
	if (src.value("supportsLocalRecompute").isBool())
	{
		// Explicit source flag cannot force recompute when required data is missing.
	}

	bool supports = false;
	if (kind == QLatin1String("lunar-occultation"))
	{
		supports = norm.contains("targetRaDeg") && norm.contains("targetDecDeg");
	}
	else if (kind == QLatin1String("planet-star-occultation"))
	{
		supports = false;
	}
	else
	{
		supports = norm.contains("targetRaDeg") && norm.contains("targetDecDeg") &&
			norm.contains("occulterRaDeg") && norm.contains("occulterDecDeg") &&
			norm.contains("occulterRaRateDegPerHour") && norm.contains("occulterDecRateDegPerHour") &&
			norm.contains("occulterDiameterKm") && norm.contains("occulterDistanceAu");
	}
	norm["supportsLocalRecompute"] = supports;
	// Provide a concise geometry availability marker for generic event adapters.
	const bool geometryAvailable = !centralPath.isEmpty() || !north.isEmpty() || !south.isEmpty() ||
		!uncertaintyPolygon.isEmpty() || hasBest;
	norm["geometryAvailable"] = geometryAvailable;
	out = norm;
	return true;
}

QJsonObject forecastGeometryJson(const QJsonObject& event)
{
	QJsonObject geometry;
	for (const char* key : {"centralPath", "northLimit", "southLimit", "grazeNorth", "grazeSouth", "uncertaintyPolygon"})
	{
		if (event.contains(QLatin1String(key))) geometry[QLatin1String(key)] = event.value(QLatin1String(key));
	}
	if (event.contains("bestPoint")) geometry["bestPoint"] = event.value("bestPoint");
	return geometry;
}

// -------------------- Forecast local geometry helpers --------------------
double distanceToPolylineKm(const GeoPoint& point, const QVector<GeoPoint>& path)
{
	if (path.isEmpty()) return -1.0;
	if (path.size() == 1) return geodesicDistanceKm(point, path.first());
	double best = 1e18;
	const double lat0 = point.lat * DEG2RAD;
	const double cosLat = std::cos(lat0);
	const double kx = 111.32 * std::max(0.05, cosLat);
	const double ky = 110.57;
	for (int i = 0; i + 1 < path.size(); ++i)
	{
		const double ax = wrapLon(path.at(i).lon - point.lon) * kx;
		const double ay = (path.at(i).lat - point.lat) * ky;
		const double bx = wrapLon(path.at(i + 1).lon - point.lon) * kx;
		const double by = (path.at(i + 1).lat - point.lat) * ky;
		const double dx = bx - ax;
		const double dy = by - ay;
		const double len2 = dx * dx + dy * dy;
		double t = 0.0;
		if (len2 > 1e-12) t = clampDouble(-(ax * dx + ay * dy) / len2, 0.0, 1.0);
		const double px = ax + dx * t;
		const double py = ay + dy * t;
		best = std::min(best, std::hypot(px, py));
	}
	return best;
}

bool pointInPolygon(const QVector<GeoPoint>& polygon, const GeoPoint& point)
{
	if (polygon.size() < 3) return false;
	bool inside = false;
	for (int i = 0, j = polygon.size() - 1; i < polygon.size(); j = i++)
	{
		const double xi = polygon.at(i).lon;
		const double yi = polygon.at(i).lat;
		const double xj = polygon.at(j).lon;
		const double yj = polygon.at(j).lat;
		const bool intersect = ((yi > point.lat) != (yj > point.lat)) &&
			(point.lon < (xj - xi) * (point.lat - yi) / (yj - yi + 1e-18) + xi);
		if (intersect) inside = !inside;
	}
	return inside;
}

struct BandAssessment
{
	bool bandKnown = false;
	bool inBand = false;
	bool uncertaintyKnown = false;
	bool inUncertainty = false;
	double distanceToCenterKm = -1.0;
};

BandAssessment assessBand(const QJsonObject& event, const Site& site)
{
	BandAssessment out;
	const GeoPoint p(site.lat, site.lon);
	QVector<GeoPoint> center, north, south, uncertainty;
	QString reason;
	parseGeoPath(event.value("centralPath"), center, reason, QStringLiteral("centralPath"));
	parseGeoPath(event.value("northLimit"), north, reason, QStringLiteral("northLimit"));
	parseGeoPath(event.value("southLimit"), south, reason, QStringLiteral("southLimit"));
	parseGeoPath(event.value("uncertaintyPolygon"), uncertainty, reason, QStringLiteral("uncertaintyPolygon"));
	if (!center.isEmpty()) out.distanceToCenterKm = distanceToPolylineKm(p, center);
	const double widthKm = jsonNumber(event, "widthKm", 0.0);
	if (north.size() >= 2 && south.size() >= 2)
	{
		QVector<GeoPoint> band = north;
		for (int i = south.size() - 1; i >= 0; --i) band.append(south.at(i));
		out.bandKnown = true;
		out.inBand = pointInPolygon(band, p);
	}
	else if (!center.isEmpty() && widthKm > 0.0)
	{
		out.bandKnown = true;
		out.inBand = out.distanceToCenterKm >= 0.0 && out.distanceToCenterKm <= widthKm * 0.5;
	}
	const double uncertaintyKm = jsonNumber(event, "uncertaintyKm", 0.0);
	if (uncertainty.size() >= 3)
	{
		out.uncertaintyKnown = true;
		out.inUncertainty = pointInPolygon(uncertainty, p);
	}
	else if (!center.isEmpty() && widthKm > 0.0 && uncertaintyKm > 0.0)
	{
		out.uncertaintyKnown = true;
		out.inUncertainty = out.distanceToCenterKm >= 0.0 &&
			out.distanceToCenterKm <= widthKm * 0.5 + uncertaintyKm;
	}
	return out;
}

// -------------------- Lunar / asteroid local recomputation --------------------
QJsonObject computeLunarForecastLocal(StelCore* core, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& moon, const QJsonObject& event, const Site& site)
{
	QJsonObject result;
	const double seedJd = event.value("jd").toDouble(0.0);
	const bool supports = event.value("supportsLocalRecompute").toBool(false);
	const BandAssessment band = assessBand(event, site);
	result["inBand"] = band.inBand;
	result["bandKnown"] = band.bandKnown;
	result["inUncertainty"] = band.inUncertainty;
	result["uncertaintyKnown"] = band.uncertaintyKnown;
	result["distanceToCenterKm"] = band.distanceToCenterKm;
	result["supportsLocalRecompute"] = supports;

	const double ra = jsonNumber(event, "targetRaDeg");
	const double dec = jsonNumber(event, "targetDecDeg");
	if (!supports || !std::isfinite(ra) || !std::isfinite(dec))
	{
		// Limited mode: visibility from the tabulated star position only (no invented contacts).
		if (std::isfinite(ra) && std::isfinite(dec))
		{
			const Vec3d obs = observerGeocentricKm(site, seedJd);
			Vec3d up, east, north;
			siteBasis(site, seedJd, up, east, north);
			const Vec3d starDir = starDirectionOfDate(core, ra, dec, seedJd);
			const double starAlt = directionAltRad(starDir, up) * RAD2DEG;
			const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, seedJd);
			const double sunAlt = directionAltRad(sunGeo - obs, up) * RAD2DEG;
			result["ok"] = true;
			result["limitedData"] = true;
			result["localRecompute"] = true;
			result["eventId"] = event.value("id").toString();
			result["eventKind"] = event.value("kind").toString();
			result["geometricTransit"] = false;
			result["aboveHorizon"] = starAlt > 0.0;
			result["localVisible"] = starAlt > 0.0 && (!band.bandKnown || band.inBand);
			result["targetAltitudeDeg"] = starAlt;
			result["sunAltitudeDeg"] = sunAlt;
			result["maxJd"] = seedJd;
			result["forecastDurationSec"] = jsonNumber(event, "durationSec", 0.0);
			result["forecastDropMag"] = jsonNumber(event, "dropMag", 0.0);
			result["rank"] = jsonNumber(event, "rank", -1.0);
			result["note"] = QStringLiteral("insufficient star/ephemeris data for local contact recompute; showing visibility and band position only");
			return result;
		}
		result["ok"] = false;
		result["error"] = QStringLiteral("forecast event lacks target RA/Dec for local recomputation");
		return result;
	}

	TargetEphemeris moonEphem = buildTargetEphemeris(core, earth, QStringLiteral("moon"), seedJd - 0.32, seedJd + 0.32, 120.0);
	if (!moonEphem.valid)
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("lunar ephemeris unavailable");
		return result;
	}
	const double jde = seedJd + core->computeDeltaT(seedJd) / SECONDS_PER_DAY;
	const Vec3d aberration = aberrationForEarth(earth, jde);
	const Vec3d starDir = starDateDirectionRaDec(ra, dec, jde, aberration);
	auto moonTopoAt = [&](double jd) -> Vec3d {
		const Vec3d obs = observerGeocentricKm(site, jd);
		return moonEphem.at(jd) - obs;
	};
	auto sepAt = [&](double jd) -> double {
		const Vec3d topo = moonTopoAt(jd);
		return angleBetween(topo, starDir) * RAD2DEG;
	};
	auto moonRadiusAt = [&](double jd) -> double {
		const double dist = moonTopoAt(jd).norm();
		return dist > 1.0 ? std::asin(clampDouble(MOON_RADIUS_KM / dist, -1.0, 1.0)) * RAD2DEG : 0.0;
	};

	// Coarse scan over +-0.25 day, 30 s step, then golden refine the minimum.
	const double halfWindowDays = 0.25;
	const double coarseStep = 30.0 / SECONDS_PER_DAY;
	double bestSep = 1e18;
	int bestIndex = 0;
	QVector<double> seps;
	QVector<double> jds;
	const int count = static_cast<int>(std::llround(halfWindowDays * 2.0 / coarseStep)) + 1;
	for (int i = 0; i < count; ++i)
	{
		const double t = seedJd - halfWindowDays + coarseStep * i;
		const double sep = sepAt(t);
		jds.append(t);
		seps.append(sep);
		if (sep < bestSep) { bestSep = sep; bestIndex = i; }
	}
	double lo = jds.value(std::max(0, bestIndex - 1), seedJd - coarseStep);
	double hi = jds.value(std::min(count - 1, bestIndex + 1), seedJd + coarseStep);
	const double invPhi = 0.6180339887498949;
	double c = hi - (hi - lo) * invPhi;
	double d = lo + (hi - lo) * invPhi;
	double fc = sepAt(c);
	double fd = sepAt(d);
	for (int it = 0; it < 26; ++it)
	{
		if (fc < fd) { hi = d; d = c; fd = fc; c = hi - (hi - lo) * invPhi; fc = sepAt(c); }
		else { lo = c; c = d; fc = fd; d = lo + (hi - lo) * invPhi; fd = sepAt(d); }
	}
	const double tMin = 0.5 * (lo + hi);
	const double minSep = sepAt(tMin);
	const double moonRadius = moonRadiusAt(tMin);
	const bool occurs = minSep <= moonRadius;
	double ingressJd = 0.0;
	double egressJd = 0.0;
	if (occurs)
	{
		auto rootContact = [&](double direction) -> double {
			double inside = tMin;
			double outside = tMin;
			for (int i = 1; i <= 400; ++i)
			{
				outside = tMin + direction * i * 5.0 / SECONDS_PER_DAY;
				if (sepAt(outside) > moonRadiusAt(outside)) break;
				inside = outside;
			}
			if (outside == inside) outside = tMin + direction * 2000.0 / SECONDS_PER_DAY;
			for (int it = 0; it < 20; ++it)
			{
				const double mid = 0.5 * (inside + outside);
				if (sepAt(mid) <= moonRadiusAt(mid)) inside = mid;
				else outside = mid;
			}
			return 0.5 * (inside + outside);
		};
		ingressJd = rootContact(-1.0);
		egressJd = rootContact(1.0);
	}

	Vec3d up, east, north;
	siteBasis(site, tMin, up, east, north);
	const Vec3d obs = observerGeocentricKm(site, tMin);
	const Vec3d topoMoon = moonTopoAt(tMin);
	const double targetAlt = directionAltRad(starDir, up) * RAD2DEG;
	const double moonAlt = directionAltRad(topoMoon, up) * RAD2DEG;
	const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, tMin);
	const Vec3d topoSun = sunGeo - obs;
	const double sunAlt = directionAltRad(topoSun, up) * RAD2DEG;
	const double elong = angleBetween(topoMoon, topoSun);
	const double illumination = 0.5 * (1.0 - std::cos(elong));
	const bool aboveHorizon = targetAlt > 0.0;

	result["ok"] = true;
	result["limitedData"] = false;
	result["localRecompute"] = true;
	result["eventId"] = event.value("id").toString();
	result["eventKind"] = event.value("kind").toString();
	result["geometricTransit"] = occurs;
	result["aboveHorizon"] = aboveHorizon;
	result["localVisible"] = occurs && aboveHorizon;
	result["maxJd"] = tMin;
	result["ingressJd"] = occurs ? ingressJd : 0.0;
	result["egressJd"] = occurs ? egressJd : 0.0;
	result["durationSec"] = occurs ? std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY) : 0.0;
	result["separationDeg"] = minSep;
	result["moonAngularRadiusDeg"] = moonRadius;
	result["targetAltitudeDeg"] = targetAlt;
	result["moonAltitudeDeg"] = moonAlt;
	result["sunAltitudeDeg"] = sunAlt;
	result["moonIllumination"] = illumination;
	result["moonElongationDeg"] = elong * RAD2DEG;
	result["moonLimbModel"] = QStringLiteral("mean-limb");
	result["forecastDurationSec"] = jsonNumber(event, "durationSec", 0.0);
	result["forecastDropMag"] = jsonNumber(event, "dropMag", 0.0);
	result["rank"] = jsonNumber(event, "rank", -1.0);
	if (aboveHorizon && sunAlt > -0.833)
		result["daylightHint"] = QStringLiteral("target visible in daylight; use optical aid and compare with lunar glare");
	return result;
}

QJsonObject computeAsteroidForecastLocal(StelCore* core, const PlanetP& earth, const PlanetP& sun,
	const QJsonObject& event, const Site& site)
{
	QJsonObject result;
	const double seedJd = event.value("jd").toDouble(0.0);
	const bool supports = event.value("supportsLocalRecompute").toBool(false);
	const BandAssessment band = assessBand(event, site);
	result["inBand"] = band.inBand;
	result["bandKnown"] = band.bandKnown;
	result["inUncertainty"] = band.inUncertainty;
	result["uncertaintyKnown"] = band.uncertaintyKnown;
	result["distanceToCenterKm"] = band.distanceToCenterKm;
	result["supportsLocalRecompute"] = supports;
	result["rank"] = jsonNumber(event, "rank", -1.0);
	result["forecastDurationSec"] = jsonNumber(event, "durationSec", 0.0);
	result["forecastDropMag"] = jsonNumber(event, "dropMag", 0.0);

	const double starRa = jsonNumber(event, "targetRaDeg");
	const double starDec = jsonNumber(event, "targetDecDeg");
	if (!supports || !std::isfinite(starRa) || !std::isfinite(starDec))
	{
		if (std::isfinite(starRa) && std::isfinite(starDec))
		{
			const Vec3d obs = observerGeocentricKm(site, seedJd);
			Vec3d up, east, north;
			siteBasis(site, seedJd, up, east, north);
			const Vec3d starDir = starDirectionOfDate(core, starRa, starDec, seedJd);
			const double starAlt = directionAltRad(starDir, up) * RAD2DEG;
			const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, seedJd);
			const double sunAlt = directionAltRad(sunGeo - obs, up) * RAD2DEG;
			result["ok"] = true;
			result["limitedData"] = true;
			result["localRecompute"] = true;
			result["eventId"] = event.value("id").toString();
			result["eventKind"] = event.value("kind").toString();
			result["geometricTransit"] = false;
			result["aboveHorizon"] = starAlt > 0.0;
			result["localVisible"] = starAlt > 0.0 && (!band.bandKnown || band.inBand);
			result["targetAltitudeDeg"] = starAlt;
			result["sunAltitudeDeg"] = sunAlt;
			result["maxJd"] = seedJd;
			result["note"] = QStringLiteral("insufficient asteroid ephemeris data for local contact recompute; showing visibility and band position only");
			return result;
		}
		result["ok"] = false;
		result["error"] = QStringLiteral("forecast event lacks target RA/Dec for local recomputation");
		return result;
	}

	const double astRa = jsonNumber(event, "occulterRaDeg");
	const double astDec = jsonNumber(event, "occulterDecDeg");
	const double raRate = jsonNumber(event, "occulterRaRateDegPerHour");
	const double decRate = jsonNumber(event, "occulterDecRateDegPerHour");
	const double diameterKm = jsonNumber(event, "occulterDiameterKm");
	const double distanceAu = jsonNumber(event, "occulterDistanceAu");
	const double jde = seedJd + core->computeDeltaT(seedJd) / SECONDS_PER_DAY;
	const Vec3d starDir = normalized(j2000EqToDateVec(raDecUnit(starRa, starDec), jde));
	const double astRangeKm = distanceAu * AU_KM_VALUE;
	const double astRadiusDeg = std::asin(clampDouble((diameterKm * 0.5) / std::max(1.0, astRangeKm), -1.0, 1.0)) * RAD2DEG;
	auto astTopoAt = [&](double jd) -> Vec3d {
		const double hours = (jd - seedJd) * 24.0;
		const double ra = astRa + raRate * hours;
		const double dec = clampDouble(astDec + decRate * hours, -89.999, 89.999);
		const Vec3d astDir = normalized(j2000EqToDateVec(raDecUnit(ra, dec), jde));
		const Vec3d geo = astDir * astRangeKm;
		const Vec3d obs = observerGeocentricKm(site, jd);
		return geo - obs;
	};
	auto sepAt = [&](double jd) -> double {
		return angleBetween(astTopoAt(jd), starDir) * RAD2DEG;
	};
	const double windowDays = 0.1;
	const double step = 15.0 / SECONDS_PER_DAY;
	const int count = static_cast<int>(std::llround(windowDays * 2.0 / step)) + 1;
	double bestSep = 1e18;
	int bestIndex = 0;
	QVector<double> jds, seps;
	for (int i = 0; i < count; ++i)
	{
		const double t = seedJd - windowDays + step * i;
		const double sep = sepAt(t);
		jds.append(t); seps.append(sep);
		if (sep < bestSep) { bestSep = sep; bestIndex = i; }
	}
	double lo = jds.value(std::max(0, bestIndex - 1), seedJd - step);
	double hi = jds.value(std::min(count - 1, bestIndex + 1), seedJd + step);
	const double invPhi = 0.6180339887498949;
	double c = hi - (hi - lo) * invPhi;
	double d = lo + (hi - lo) * invPhi;
	double fc = sepAt(c);
	double fd = sepAt(d);
	for (int it = 0; it < 24; ++it)
	{
		if (fc < fd) { hi = d; d = c; fd = fc; c = hi - (hi - lo) * invPhi; fc = sepAt(c); }
		else { lo = c; c = d; fc = fd; d = lo + (hi - lo) * invPhi; fd = sepAt(d); }
	}
	const double tMin = 0.5 * (lo + hi);
	const double minSep = sepAt(tMin);
	const bool occurs = minSep <= astRadiusDeg;
	double ingressJd = 0.0;
	double egressJd = 0.0;
	if (occurs)
	{
		auto rootContact = [&](double direction) -> double {
			double inside = tMin;
			double outside = tMin;
			for (int i = 1; i <= 400; ++i)
			{
				outside = tMin + direction * i * 5.0 / SECONDS_PER_DAY;
				if (sepAt(outside) > astRadiusDeg) break;
				inside = outside;
			}
			if (outside == inside) outside = tMin + direction * 2000.0 / SECONDS_PER_DAY;
			for (int it = 0; it < 20; ++it)
			{
				const double mid = 0.5 * (inside + outside);
				if (sepAt(mid) <= astRadiusDeg) inside = mid;
				else outside = mid;
			}
			return 0.5 * (inside + outside);
		};
		ingressJd = rootContact(-1.0);
		egressJd = rootContact(1.0);
	}

	Vec3d up, east, north;
	siteBasis(site, tMin, up, east, north);
	const Vec3d obs = observerGeocentricKm(site, tMin);
	const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, tMin);
	const double starAlt = directionAltRad(starDir, up) * RAD2DEG;
	const double sunAlt = directionAltRad(sunGeo - obs, up) * RAD2DEG;
	const bool aboveHorizon = starAlt > 0.0;
	const double chordKm = occurs ? 2.0 * std::sqrt(std::max(0.0, std::pow(diameterKm * 0.5, 2.0) - std::pow(astRangeKm * minSep * DEG2RAD, 2.0))) : 0.0;
	result["ok"] = true;
	result["limitedData"] = false;
	result["localRecompute"] = true;
	result["eventId"] = event.value("id").toString();
	result["eventKind"] = event.value("kind").toString();
	result["geometricTransit"] = occurs;
	result["aboveHorizon"] = aboveHorizon;
	result["localVisible"] = occurs && aboveHorizon;
	result["maxJd"] = tMin;
	result["ingressJd"] = occurs ? ingressJd : 0.0;
	result["egressJd"] = occurs ? egressJd : 0.0;
	result["durationSec"] = occurs ? std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY) : 0.0;
	result["separationDeg"] = minSep;
	result["occulterAngularRadiusDeg"] = astRadiusDeg;
	result["occulterDiameterKm"] = diameterKm;
	result["chordKm"] = chordKm;
	result["targetAltitudeDeg"] = starAlt;
	result["sunAltitudeDeg"] = sunAlt;
	result["dropMag"] = jsonNumber(event, "dropMag", 0.0);
	return result;
}

QString planetKeyFromEvent(const QJsonObject& event, const QString& field)
{
	QString id = event.value(field).toString().trimmed().toLower();
	if (id.startsWith(QLatin1String("planet:"))) id = id.mid(7).trimmed();
	if (id.isEmpty() && field == QLatin1String("occulterId"))
		id = event.value("occulter").toString().trimmed().toLower();
	if (id.isEmpty() && field == QLatin1String("targetId"))
		id = event.value("target").toString().trimmed().toLower();
	return id;
}

// Moon occults a planet: topocentric lunar + planetary ephemerides, external
// tangency contacts (geometric disks).
QJsonObject computeLunarPlanetForecastLocal(StelCore* core, const PlanetP& earth, const PlanetP& sun,
	const QJsonObject& event, const Site& site)
{
	QJsonObject result;
	result["ok"] = false;
	result["eventId"] = event.value("id").toString();
	result["eventKind"] = event.value("kind").toString();
	result["supportsLocalRecompute"] = true;
	const double seedJd = event.value("jd").toDouble(0.0);
	const QString planetKey = planetKeyFromEvent(event, "targetId");
	if (!std::isfinite(seedJd) || seedJd < 2000000.0 || planetKey.isEmpty())
	{
		result["error"] = QStringLiteral("lunar-planet event lacks ephemeris keys");
		return result;
	}
	TargetEphemeris moonEphem = buildTargetEphemeris(core, earth, QStringLiteral("moon"),
		seedJd - 0.32, seedJd + 0.32, 120.0);
	TargetEphemeris planetEphem = buildTargetEphemeris(core, earth, planetKey,
		seedJd - 0.32, seedJd + 0.32, 120.0);
	if (!moonEphem.valid || !planetEphem.valid)
	{
		result["error"] = QStringLiteral("lunar-planet ephemeris unavailable");
		return result;
	}
	auto topoAt = [&](const TargetEphemeris& ephem, double jd) -> Vec3d {
		return ephem.at(jd) - observerGeocentricKm(site, jd);
	};
	auto sepAt = [&](double jd) -> double {
		return angleBetween(topoAt(moonEphem, jd), topoAt(planetEphem, jd));
	};
	auto radiusAt = [&](double jd) -> double {
		const Vec3d moonTopo = topoAt(moonEphem, jd);
		const Vec3d planetTopo = topoAt(planetEphem, jd);
		const double moonDist = moonTopo.norm();
		const double planetDist = planetTopo.norm();
		if (moonDist <= 1.0 || planetDist <= 1.0) return 0.0;
		return std::asin(clampDouble(moonEphem.radiusKm / moonDist, -1.0, 1.0)) +
			std::asin(clampDouble(planetEphem.radiusKm / planetDist, -1.0, 1.0));
	};
	const double halfWindowDays = 0.25;
	const double coarseStep = 30.0 / SECONDS_PER_DAY;
	double bestSep = 1e18;
	int bestIndex = 0;
	QVector<double> seps;
	QVector<double> jds;
	const int count = static_cast<int>(std::llround(halfWindowDays * 2.0 / coarseStep)) + 1;
	for (int i = 0; i < count; ++i)
	{
		const double t = seedJd - halfWindowDays + coarseStep * i;
		const double sep = sepAt(t);
		jds.append(t);
		seps.append(sep);
		if (sep < bestSep) { bestSep = sep; bestIndex = i; }
	}
	double lo = jds.value(std::max(0, bestIndex - 1), seedJd - coarseStep);
	double hi = jds.value(std::min(count - 1, bestIndex + 1), seedJd + coarseStep);
	const double invPhi = 0.6180339887498949;
	double c = hi - (hi - lo) * invPhi;
	double d = lo + (hi - lo) * invPhi;
	double fc = sepAt(c);
	double fd = sepAt(d);
	for (int it = 0; it < 26; ++it)
	{
		if (fc < fd) { hi = d; d = c; fd = fc; c = hi - (hi - lo) * invPhi; fc = sepAt(c); }
		else { lo = c; c = d; fc = fd; d = lo + (hi - lo) * invPhi; fd = sepAt(d); }
	}
	const double tMin = 0.5 * (lo + hi);
	const double minSep = sepAt(tMin);
	const double sumRadius = radiusAt(tMin);
	const bool occurs = minSep <= sumRadius;
	double ingressJd = 0.0;
	double egressJd = 0.0;
	if (occurs)
	{
		auto rootContact = [&](double direction) -> double {
			double inside = tMin;
			double outside = tMin;
			for (int i = 1; i <= 400; ++i)
			{
				outside = tMin + direction * i * 5.0 / SECONDS_PER_DAY;
				if (sepAt(outside) > radiusAt(outside)) break;
				inside = outside;
			}
			if (outside == inside) outside = tMin + direction * 2000.0 / SECONDS_PER_DAY;
			for (int it = 0; it < 20; ++it)
			{
				const double mid = 0.5 * (inside + outside);
				if (sepAt(mid) <= radiusAt(mid)) inside = mid;
				else outside = mid;
			}
			return 0.5 * (inside + outside);
		};
		ingressJd = rootContact(-1.0);
		egressJd = rootContact(1.0);
	}
	Vec3d up, east, north;
	siteBasis(site, tMin, up, east, north);
	const Vec3d obs = observerGeocentricKm(site, tMin);
	const Vec3d moonTopo = topoAt(moonEphem, tMin);
	const Vec3d planetTopo = topoAt(planetEphem, tMin);
	const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, tMin);
	const double targetAlt = directionAltRad(planetTopo, up) * RAD2DEG;
	const double moonAlt = directionAltRad(moonTopo, up) * RAD2DEG;
	const double sunAlt = directionAltRad(sunGeo - obs, up) * RAD2DEG;
	const double elong = angleBetween(moonTopo, sunGeo - obs);
	const double moonRadiusDeg = std::asin(clampDouble(moonEphem.radiusKm / moonTopo.norm(), -1.0, 1.0)) * RAD2DEG;
	const bool aboveHorizon = targetAlt > 0.0;
	result["ok"] = true;
	result["limitedData"] = false;
	result["localRecompute"] = true;
	result["geometricTransit"] = occurs;
	result["aboveHorizon"] = aboveHorizon;
	result["localVisible"] = occurs && aboveHorizon;
	result["maxJd"] = tMin;
	result["ingressJd"] = occurs ? ingressJd : 0.0;
	result["egressJd"] = occurs ? egressJd : 0.0;
	result["durationSec"] = occurs ? std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY) : 0.0;
	result["separationDeg"] = minSep * RAD2DEG;
	result["occulterAngularRadiusDeg"] = moonRadiusDeg;
	result["moonAngularRadiusDeg"] = moonRadiusDeg;
	result["targetAltitudeDeg"] = targetAlt;
	result["moonAltitudeDeg"] = moonAlt;
	result["sunAltitudeDeg"] = sunAlt;
	result["moonIllumination"] = 0.5 * (1.0 - std::cos(elong));
	result["moonElongationDeg"] = elong * RAD2DEG;
	result["forecastDurationSec"] = jsonNumber(event, "durationSec", 0.0);
	result["forecastDropMag"] = jsonNumber(event, "dropMag", 0.0);
	result["rank"] = jsonNumber(event, "rank", -1.0);
	return result;
}

// Planet occults a star: VSOP87 planet ephemeris + apparent stellar direction
// (stored J2000 RA/Dec), geometric planet disk.
QJsonObject computePlanetStarForecastLocal(StelCore* core, const PlanetP& earth, const PlanetP& sun,
	const QJsonObject& event, const Site& site)
{
	QJsonObject result;
	result["ok"] = false;
	result["eventId"] = event.value("id").toString();
	result["eventKind"] = event.value("kind").toString();
	result["supportsLocalRecompute"] = true;
	const double seedJd = event.value("jd").toDouble(0.0);
	const QString planetKey = planetKeyFromEvent(event, "occulterId");
	const double raJ2000 = jsonNumber(event, "targetRaJ2000Deg");
	const double decJ2000 = jsonNumber(event, "targetDecJ2000Deg");
	if (!std::isfinite(seedJd) || seedJd < 2000000.0 || planetKey.isEmpty() ||
		!std::isfinite(raJ2000) || !std::isfinite(decJ2000))
	{
		result["error"] = QStringLiteral("planet-star event lacks star/planet coordinates");
		return result;
	}
	TargetEphemeris planetEphem = buildTargetEphemeris(core, earth, planetKey,
		seedJd - 0.32, seedJd + 0.32, 120.0);
	if (!planetEphem.valid)
	{
		result["error"] = QStringLiteral("planet ephemeris unavailable");
		return result;
	}
	auto topoAt = [&](double jd) -> Vec3d {
		return planetEphem.at(jd) - observerGeocentricKm(site, jd);
	};
	auto starDirAt = [&](double jd) -> Vec3d {
		const double jde = jd + core->computeDeltaT(jd) / SECONDS_PER_DAY;
		return starDateDirectionRaDec(raJ2000, decJ2000, jde, aberrationForEarth(earth, jde));
	};
	auto sepAt = [&](double jd) -> double {
		return angleBetween(starDirAt(jd), topoAt(jd));
	};
	auto radiusAt = [&](double jd) -> double {
		const Vec3d planetTopo = topoAt(jd);
		const double planetDist = planetTopo.norm();
		if (planetDist <= 1.0) return 0.0;
		return std::asin(clampDouble(planetEphem.radiusKm / planetDist, -1.0, 1.0));
	};
	const double halfWindowDays = 0.25;
	const double coarseStep = 30.0 / SECONDS_PER_DAY;
	double bestSep = 1e18;
	int bestIndex = 0;
	QVector<double> seps;
	QVector<double> jds;
	const int count = static_cast<int>(std::llround(halfWindowDays * 2.0 / coarseStep)) + 1;
	for (int i = 0; i < count; ++i)
	{
		const double t = seedJd - halfWindowDays + coarseStep * i;
		const double sep = sepAt(t);
		jds.append(t);
		seps.append(sep);
		if (sep < bestSep) { bestSep = sep; bestIndex = i; }
	}
	double lo = jds.value(std::max(0, bestIndex - 1), seedJd - coarseStep);
	double hi = jds.value(std::min(count - 1, bestIndex + 1), seedJd + coarseStep);
	const double invPhi = 0.6180339887498949;
	double c = hi - (hi - lo) * invPhi;
	double d = lo + (hi - lo) * invPhi;
	double fc = sepAt(c);
	double fd = sepAt(d);
	for (int it = 0; it < 26; ++it)
	{
		if (fc < fd) { hi = d; d = c; fd = fc; c = hi - (hi - lo) * invPhi; fc = sepAt(c); }
		else { lo = c; c = d; fc = fd; d = lo + (hi - lo) * invPhi; fd = sepAt(d); }
	}
	const double tMin = 0.5 * (lo + hi);
	const double minSep = sepAt(tMin);
	const double planetRadius = radiusAt(tMin);
	const bool occurs = minSep <= planetRadius;
	double ingressJd = 0.0;
	double egressJd = 0.0;
	if (occurs)
	{
		auto rootContact = [&](double direction) -> double {
			double inside = tMin;
			double outside = tMin;
			for (int i = 1; i <= 400; ++i)
			{
				outside = tMin + direction * i * 5.0 / SECONDS_PER_DAY;
				if (sepAt(outside) > radiusAt(outside)) break;
				inside = outside;
			}
			if (outside == inside) outside = tMin + direction * 2000.0 / SECONDS_PER_DAY;
			for (int it = 0; it < 20; ++it)
			{
				const double mid = 0.5 * (inside + outside);
				if (sepAt(mid) <= radiusAt(mid)) inside = mid;
				else outside = mid;
			}
			return 0.5 * (inside + outside);
		};
		ingressJd = rootContact(-1.0);
		egressJd = rootContact(1.0);
	}
	Vec3d up, east, north;
	siteBasis(site, tMin, up, east, north);
	const Vec3d obs = observerGeocentricKm(site, tMin);
	const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, tMin);
	const Vec3d starDir = starDirAt(tMin);
	const Vec3d planetTopo = topoAt(tMin);
	const double starAlt = directionAltRad(starDir, up) * RAD2DEG;
	const double planetAlt = directionAltRad(planetTopo, up) * RAD2DEG;
	const double sunAlt = directionAltRad(sunGeo - obs, up) * RAD2DEG;
	const bool aboveHorizon = starAlt > 0.0;
	result["ok"] = true;
	result["limitedData"] = false;
	result["localRecompute"] = true;
	result["geometricTransit"] = occurs;
	result["aboveHorizon"] = aboveHorizon;
	result["localVisible"] = occurs && aboveHorizon;
	result["maxJd"] = tMin;
	result["ingressJd"] = occurs ? ingressJd : 0.0;
	result["egressJd"] = occurs ? egressJd : 0.0;
	result["durationSec"] = occurs ? std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY) : 0.0;
	result["separationDeg"] = minSep * RAD2DEG;
	result["occulterAngularRadiusDeg"] = planetRadius * RAD2DEG;
	result["targetAltitudeDeg"] = starAlt;
	result["occulterAltitudeDeg"] = planetAlt;
	result["sunAltitudeDeg"] = sunAlt;
	result["moonAltitudeDeg"] = jsonNumber(event, "moonAltitudeDeg", 0.0);
	result["moonIllumination"] = jsonNumber(event, "moonIllumination", 0.0);
	result["forecastDurationSec"] = jsonNumber(event, "durationSec", 0.0);
	result["forecastDropMag"] = jsonNumber(event, "dropMag", 0.0);
	result["rank"] = jsonNumber(event, "rank", -1.0);
	return result;
}

// Honest fallback for local events whose ephemeris model is not re-instantiated
// here (planet-satellite): visibility only, no invented contacts.
QJsonObject computeVisibilityOnlyLocal(StelCore* core, const PlanetP& earth, const PlanetP& sun,
	const QJsonObject& event, const Site& site)
{
	QJsonObject result;
	result["ok"] = false;
	result["eventId"] = event.value("id").toString();
	result["eventKind"] = event.value("kind").toString();
	const double seedJd = event.value("jd").toDouble(0.0);
	const double ra = jsonNumber(event, "targetRaDeg");
	const double dec = jsonNumber(event, "targetDecDeg");
	if (!std::isfinite(seedJd) || seedJd < 2000000.0 || !std::isfinite(ra) || !std::isfinite(dec))
	{
		result["error"] = QStringLiteral("event lacks target coordinates for local recomputation");
		return result;
	}
	Vec3d up, east, north;
	siteBasis(site, seedJd, up, east, north);
	const Vec3d obs = observerGeocentricKm(site, seedJd);
	const Vec3d targetDir = raDecUnit(ra, dec);
	const double targetAlt = directionAltRad(targetDir, up) * RAD2DEG;
	const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, seedJd);
	const double sunAlt = directionAltRad(sunGeo - obs, up) * RAD2DEG;
	const bool aboveHorizon = targetAlt > 0.0;
	result["ok"] = true;
	result["limitedData"] = true;
	result["localRecompute"] = true;
	result["eventId"] = event.value("id").toString();
	result["eventKind"] = event.value("kind").toString();
	result["geometricTransit"] = false;
	result["aboveHorizon"] = aboveHorizon;
	result["localVisible"] = aboveHorizon;
	result["targetAltitudeDeg"] = targetAlt;
	result["sunAltitudeDeg"] = sunAlt;
	result["maxJd"] = seedJd;
	result["forecastDurationSec"] = jsonNumber(event, "durationSec", 0.0);
	result["forecastDropMag"] = jsonNumber(event, "dropMag", 0.0);
	result["rank"] = jsonNumber(event, "rank", -1.0);
	result["note"] = QStringLiteral("local contacts are not recomputed for this event type; showing visibility only");
	return result;
}

} // namespace

// -------------------- Public commands --------------------
namespace occultation
{

QJsonObject computeSatelliteTransitEvents(StelCore* core, const QString& arg, const QVector<SatelliteInput>& satellites)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core)
	{
		result["error"] = QStringLiteral("core unavailable");
		return result;
	}
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	if (!earth)
	{
		result["error"] = QStringLiteral("Earth ephemeris unavailable");
		return result;
	}
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	const QJsonObject req = (parseError.error == QJsonParseError::NoError && doc.isObject()) ? doc.object() : QJsonObject();

	double fromJd = jsonNumber(req, "fromJd", jsonNumber(req, "startJD", core->getJD()));
	if (!std::isfinite(fromJd) || fromJd < 2400000.0) fromJd = core->getJD();
	double toJd = jsonNumber(req, "toJd", fromJd + 1.0);
	if (!std::isfinite(toJd) || toJd <= fromJd) toJd = fromJd + 1.0;
	toJd = std::min(toJd, fromJd + 15.0);
	const double horizonDays = jsonNumber(req, "horizonDays", 1.0);
	if (!std::isfinite(toJd) || toJd <= fromJd) toJd = fromJd + clampDouble(horizonDays, 0.05, 7.0);

	double travelRadiusKm = jsonNumber(req, "travelRadiusKm", 300.0);
	if (!std::isfinite(travelRadiusKm) || travelRadiusKm < 0.0) travelRadiusKm = 300.0;
	const int limit = qBound(1, req.value("limit").toInt(40), 100);
	QStringList targetKinds;
	if (req.value("targets").isArray())
	{
		for (const QJsonValue& v : req.value("targets").toArray())
		{
			const QString kind = targetKindFromString(v.toString());
			if (!kind.isEmpty() && !targetKinds.contains(kind)) targetKinds.append(kind);
		}
	}
	if (targetKinds.isEmpty())
	{
		const QString targetRaw = req.value("target").toString(QStringLiteral("all")).trimmed().toLower();
		if (targetRaw.isEmpty() || targetRaw == QLatin1String("all"))
		{
			targetKinds << QStringLiteral("sun") << QStringLiteral("moon");
		}
		else
		{
			for (const QString& part : targetRaw.split(',', Qt::SkipEmptyParts))
			{
				const QString kind = targetKindFromString(part);
				if (!targetKinds.contains(kind)) targetKinds.append(kind);
			}
		}
	}
	if (targetKinds.isEmpty()) targetKinds << QStringLiteral("sun");
	double minDiameterArcsec = jsonNumber(req, "minDiameterArcsec", 0.0);
	if (!std::isfinite(minDiameterArcsec) || minDiameterArcsec < 0.0) minDiameterArcsec = 0.0;
	double minTargetAltitudeDeg = jsonNumber(req, "minTargetAltitudeDeg", 0.0);
	if (!std::isfinite(minTargetAltitudeDeg)) minTargetAltitudeDeg = 0.0;
	minTargetAltitudeDeg = clampDouble(minTargetAltitudeDeg, -90.0, 90.0);

	Site observerSite;
	bool hasSite = false;
	if (req.contains("latitude") || req.contains("lat"))
	{
		const double lat = req.contains("latitude") ? req.value("latitude").toDouble() : req.value("lat").toDouble();
		const double lon = req.contains("longitude") ? req.value("longitude").toDouble() : req.value("lon").toDouble();
		if (std::isfinite(lat) && std::isfinite(lon) && lat >= -90.0 && lat <= 90.0 && lon >= -180.0 && lon <= 180.0)
		{
			observerSite.lat = lat;
			observerSite.lon = wrapLon(lon);
			observerSite.altKm = clampDouble(jsonNumber(req, "altKm", 0.0), -0.5, 20.0);
			hasSite = true;
		}
	}

	QStringList satelliteIds;
	if (req.value("satellites").isArray())
	{
		for (const QJsonValue& v : req.value("satellites").toArray())
		{
			const QString id = v.toString().trimmed();
			if (!id.isEmpty() && !satelliteIds.contains(id)) satelliteIds.append(id);
		}
	}
	if (satelliteIds.isEmpty() && !req.value("satelliteId").toString().trimmed().isEmpty())
		satelliteIds.append(req.value("satelliteId").toString().trimmed());
	if (satelliteIds.isEmpty()) satelliteIds = defaultSatelliteIds();

	QElapsedTimer timer;
	timer.start();
	QJsonArray events;
	QJsonArray skippedSatellites;
	QSet<QString> emittedIds;
	int skippedSizeCount = 0;

	// Target ephemerides are shared across all satellites in this request.
	QVector<QPair<QString, TargetEphemeris>> targetEphems;
	for (const QString& targetKind : targetKinds)
	{
		const double stepSeconds = targetKind == QLatin1String("moon") ? 600.0
			: (targetKind == QLatin1String("sun") ? 900.0 : 3600.0);
		TargetEphemeris ephem = buildTargetEphemeris(core, earth, targetKind, fromJd - 0.01, toJd + 0.01, stepSeconds);
		if (ephem.valid) targetEphems.append(qMakePair(targetKind, ephem));
	}

	auto processTarget = [&](const QString& targetKind, const TargetEphemeris& ephem) {
		if (!ephem.valid) return;
		for (const QString& id : satelliteIds)
		{
			if (events.size() >= limit || timer.elapsed() > 5000) break;
			const SatelliteInput* satInput = nullptr;
			for (const SatelliteInput& candidate : satellites)
			{
				if (candidate.id == id) { satInput = &candidate; break; }
			}
			if (!satInput)
			{
				if (!skippedSatellites.contains(QJsonValue(id))) skippedSatellites.append(id);
				continue;
			}
			SatContext ctx;
			if (!initSatContext(*satInput, ctx))
			{
				if (!skippedSatellites.contains(QJsonValue(id))) skippedSatellites.append(id);
				continue;
			}
			appendSatelliteEventsForTarget(core, earth, ctx, ephem, targetKind, fromJd, toJd,
				hasSite ? &observerSite : nullptr, hasSite ? travelRadiusKm : -1.0,
				minDiameterArcsec, limit, events, timer, &skippedSizeCount);
			if (!ctx.sizeKnown && !skippedSatellites.contains(QJsonValue(id)))
				skippedSatellites.append(id);
		}
	};
	for (const auto& entry : targetEphems) processTarget(entry.first, entry.second);

	// Parse, filter and sort events; dedupe by stable ID.
	QJsonArray filtered;
	QVector<QJsonObject> list;
	for (const QJsonValue& v : events)
	{
		const QJsonObject e = v.toObject();
		const double jd = e.value("jd").toDouble();
		if (jd < fromJd || jd > toJd) continue;
		if (minTargetAltitudeDeg > 0.0 && e.value("targetAltitudeDeg").toDouble(-90.0) < minTargetAltitudeDeg - 0.01)
			continue;
		if (emittedIds.contains(e.value("id").toString())) continue;
		emittedIds.insert(e.value("id").toString());
		list.append(e);
	}
	std::sort(list.begin(), list.end(), [](const QJsonObject& a, const QJsonObject& b) {
		return a.value("jd").toDouble() < b.value("jd").toDouble();
	});
	for (int i = 0; i < list.size() && i < limit; ++i) filtered.append(list.at(i));

	result["ok"] = true;
	result["requestId"] = QStringLiteral("sat-tx-") + QString::number(QDateTime::currentMSecsSinceEpoch());
	result["generatedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	result["events"] = filtered;
	result["count"] = filtered.size();
	result["fromJd"] = fromJd;
	result["toJd"] = toJd;
	result["travelRadiusKm"] = travelRadiusKm;
	result["hasSite"] = hasSite;
	if (hasSite)
	{
		result["site"] = QJsonObject{{"latitude", observerSite.lat}, {"longitude", observerSite.lon}, {"altKm", observerSite.altKm}};
	}
	result["skippedSatellites"] = skippedSatellites;
	QJsonArray satelliteStatus;
	const double statusJd = core ? core->getJD() : fromJd;
	for (const SatelliteInput& input : satellites)
	{
		QJsonObject item;
		item["satelliteId"] = input.id;
		item["name"] = input.name;
		item["tleEpoch"] = input.tleEpoch;
		item["tleEpochJD"] = input.tleEpochJD;
		item["oemAvailable"] = input.oem.available;
		const bool oemActiveNow = satInputUsesOemAt(input, statusJd);
		item["oemActiveNow"] = oemActiveNow;
		item["propagationSourceAtNow"] = oemActiveNow ? QStringLiteral("oem") : QStringLiteral("tle");
		item["confidenceAtNow"] = oemActiveNow ? QStringLiteral("high") : confidenceForAge(statusJd - input.tleEpochJD);
		if (input.oem.available)
		{
			item["oemSource"] = input.oem.source;
			if (!input.oem.originator.isEmpty()) item["oemOriginator"] = input.oem.originator;
			item["oemFrame"] = input.oem.frame;
			item["oemTimeSystem"] = input.oem.timeSystem;
			item["oemValidFromUtc"] = input.oem.validFromUtc;
			item["oemValidUntilUtc"] = input.oem.validUntilUtc;
			item["oemPoints"] = input.oem.points;
			item["oemSegments"] = input.oem.segments;
			item["oemUserImported"] = input.oem.userImported;
		}
		satelliteStatus.append(item);
	}
	result["satellites"] = satelliteStatus;
	result["skippedNoSizeCount"] = skippedSizeCount;
	result["elapsedMs"] = timer.elapsed();
	QJsonArray warnings;
	if (skippedSizeCount > 0) warnings.append(QStringLiteral("satellite-size-unknown"));
	if (timer.elapsed() > 5000) warnings.append(QStringLiteral("scan-truncated"));
	result["warnings"] = warnings;
	return result;
}

QJsonObject computeSatelliteTransitLocal(StelCore* core, const QString& arg, const SatelliteResolver& resolve)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core)
	{
		result["error"] = QStringLiteral("core unavailable");
		return result;
	}
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	if (parseError.error != QJsonParseError::NoError || !doc.isObject())
	{
		result["error"] = QStringLiteral("invalid JSON payload");
		return result;
	}
	QJsonObject req = doc.object();
	QString eventId = req.value("eventId").toString().trimmed();
	QString satId = req.value("satelliteId").toString().trimmed();
	QString targetKind = targetKindFromString(req.value("target").toString(req.value("targetKind").toString(QStringLiteral("sun"))));
	double jd = jsonNumber(req, "jd");
	if (!eventId.isEmpty() && eventId.startsWith(QStringLiteral("occl:")))
	{
		const QStringList parts = eventId.split(':');
		if (parts.size() == 5)
		{
			const QString kind = parts.at(1);
			if (kind == QLatin1String("satellite-solar-transit") || kind == QLatin1String("satellite-lunar-transit"))
			{
				targetKind = targetKindFromString(parts.at(2));
				if (satId.isEmpty()) satId = parts.at(3);
				if (!std::isfinite(jd) || jd <= 0.0) jd = jdFromUtcToken(parts.at(4));
			}
		}
	}
	if (satId.isEmpty()) satId = req.value("occulter").toString().trimmed();
	const double lat = req.contains("latitude") ? req.value("latitude").toDouble() : jsonNumber(req, "lat");
	const double lon = req.contains("longitude") ? req.value("longitude").toDouble() : jsonNumber(req, "lon");
	if (satId.isEmpty() || !std::isfinite(jd) || jd < 2400000.0 ||
		!std::isfinite(lat) || lat < -90.0 || lat > 90.0 || !std::isfinite(lon) || lon < -180.0 || lon > 180.0)
	{
		result["error"] = QStringLiteral("expected satelliteId, target, jd, lat and lon");
		return result;
	}
	Site site{lat, wrapLon(lon), clampDouble(jsonNumber(req, "altKm", 0.0), -0.5, 20.0)};
	SatelliteInput satInput;
	if (!resolve || !resolve(satId, satInput))
	{
		result["error"] = QStringLiteral("satellite not found or TLE invalid");
		return result;
	}
	SatContext ctx;
	if (!initSatContext(satInput, ctx))
	{
		result["error"] = QStringLiteral("satellite not found or TLE invalid");
		return result;
	}
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	if (!earth)
	{
		result["error"] = QStringLiteral("Earth ephemeris unavailable");
		return result;
	}
	// Search a generous window: when the event ID comes from another site along the
	// same pass the local transit can be tens of minutes offset along the corridor.
	const double spanDays = jsonNumber(req, "searchMinutes", 60.0) / 1440.0;
	const double safeSpan = clampDouble(std::isfinite(spanDays) ? spanDays : 60.0 / 1440.0, 0.005, 0.1);
	TargetEphemeris ephem = buildTargetEphemeris(core, earth, targetKind, jd - safeSpan - 0.01, jd + safeSpan + 0.01, 120.0);
	if (!ephem.valid)
	{
		result["error"] = QStringLiteral("target ephemeris unavailable");
		return result;
	}
	QElapsedTimer timer;
	timer.start();
	const QJsonObject local = buildSatelliteLocalResult(core, earth, ctx, ephem, site, jd, safeSpan * SECONDS_PER_DAY, true);
	if (local.value("ok").toBool() != true)
	{
		result["ok"] = false;
		result["error"] = local.value("error").toString(QStringLiteral("satellite transit local recompute failed"));
		return result;
	}
	for (auto it = local.constBegin(); it != local.constEnd(); ++it) result[it.key()] = it.value();
	const QString kind = satelliteKindForTarget(targetKind);
	result["eventId"] = eventId.isEmpty()
		? QStringLiteral("occl:") + kind + QStringLiteral(":") + targetKind + QStringLiteral(":") + ctx.id + QStringLiteral(":") +
			utcToken(roundJdToSecond(local.value("maxJd").toDouble(jd)))
		: eventId;
	result["eventKind"] = kind;
	result["localRecompute"] = true;
	const QString propagationSource = local.value("propagationSource").toString(QStringLiteral("tle"));
	result["satelliteId"] = ctx.id;
	result["satelliteName"] = ctx.name;
	result["targetName"] = targetDisplayName(targetKind);
	result["tleAgeDays"] = local.value("tleAgeDays").toDouble();
	result["propagationSource"] = propagationSource;
	result["confidence"] = local.value("confidence").toString();
	result["tleEpoch"] = ctx.tleEpoch;
	result["tleEpochJD"] = ctx.tleEpochJD;
	result["source"] = satelliteSourceJson(ctx, propagationSource);
	result["revision"] = satelliteRevision(ctx, propagationSource);
	result["elapsedMs"] = timer.elapsed();
	return result;
}

QJsonObject importForecastData(const QString& arg)
{
	QJsonObject result;
	result["ok"] = false;
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	if (parseError.error != QJsonParseError::NoError || !doc.isObject())
	{
		result["error"] = QStringLiteral("invalid import payload");
		return result;
	}
	const QJsonObject req = doc.object();
	QString content;
	QString sourceName = req.value("fileName").toString().trimmed();
	if (req.value("content").isString())
	{
		content = req.value("content").toString();
	}
	else if (req.value("path").isString())
	{
		const QString path = req.value("path").toString().trimmed();
		QFile file(path);
		if (path.isEmpty() || !file.exists() || !file.isReadable())
		{
			result["ok"] = false;
			result["error"] = QStringLiteral("forecast file is not readable");
			return result;
		}
		if (file.size() > MAX_FORECAST_FILE_BYTES)
		{
			result["ok"] = false;
			result["error"] = QStringLiteral("forecast file is too large");
			return result;
		}
		if (!file.open(QIODevice::ReadOnly))
		{
			result["ok"] = false;
			result["error"] = QStringLiteral("cannot open forecast file");
			return result;
		}
		content = QString::fromUtf8(file.readAll());
		if (sourceName.isEmpty()) sourceName = QFileInfo(path).fileName();
	}
	else
	{
		result["error"] = QStringLiteral("expected content or path");
		return result;
	}
	if (content.size() > MAX_FORECAST_FILE_BYTES)
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("forecast content is too large");
		return result;
	}
	QJsonParseError contentError;
	const QJsonDocument contentDoc = QJsonDocument::fromJson(content.toUtf8(), &contentError);
	if (contentError.error != QJsonParseError::NoError || !contentDoc.isObject())
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("forecast file is not valid JSON");
		return result;
	}
	const QJsonObject incoming = contentDoc.object();
	const QString schema = incoming.value("schema").toString().trimmed();
	if (!schema.isEmpty() && schema != QLatin1String(kForecastSchema) &&
		schema != QLatin1String(kLegacyForecastSchema) &&
		!schema.startsWith(QLatin1String("occultation-forecast")))
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("unsupported forecast schema: ") + schema;
		return result;
	}
	if (!incoming.value("events").isArray())
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("forecast schema requires an events array");
		return result;
	}

	QString storeError;
	QJsonObject store = readForecastStore(&storeError);
	if (!storeError.isEmpty())
	{
		result["ok"] = false;
		result["error"] = storeError;
		return result;
	}
	QHash<QString, QJsonObject> existing;
	if (store.value("events").isArray())
	{
		for (const QJsonValue& v : store.value("events").toArray())
		{
			const QJsonObject e = v.toObject();
			const QString id = e.value("id").toString();
			if (!id.isEmpty()) existing.insert(id, e);
		}
	}
	QHash<QString, QJsonObject> merged = existing;
	const QJsonArray inputEvents = incoming.value("events").toArray();
	QJsonArray failed;
	QJsonArray addedIds, updatedIds, removedIds;
	int addedCount = 0, updatedCount = 0, unchangedCount = 0;
	QSet<QString> incomingIds;
	for (int i = 0; i < inputEvents.size(); ++i)
	{
		QJsonObject normalized;
		QString reason;
		if (!normalizeForecastEvent(inputEvents.at(i), i, normalized, reason))
		{
			QJsonObject failure;
			failure["index"] = i;
			const QJsonObject raw = inputEvents.at(i).isObject() ? inputEvents.at(i).toObject() : QJsonObject();
			if (!raw.value("id").toString().isEmpty()) failure["id"] = raw.value("id").toString();
			failure["reason"] = reason;
			failed.append(failure);
			continue;
		}
		const QString id = normalized.value("id").toString();
		incomingIds.insert(id);
		if (existing.contains(id))
		{
			const QByteArray before = QJsonDocument(existing.value(id)).toJson(QJsonDocument::Compact);
			const QByteArray after = QJsonDocument(normalized).toJson(QJsonDocument::Compact);
			if (before == after)
			{
				++unchangedCount;
			}
			else
			{
				++updatedCount;
				updatedIds.append(id);
				merged.insert(id, normalized);
			}
		}
		else
		{
			++addedCount;
			addedIds.append(id);
			merged.insert(id, normalized);
		}
	}
	const bool replace = req.value("replace").toBool(incoming.value("replace").toBool(false));
	if (replace)
	{
		const QStringList keys = existing.keys();
		for (const QString& id : keys)
		{
			if (!incomingIds.contains(id))
			{
				removedIds.append(id);
				merged.remove(id);
			}
		}
	}
	if (failed.size() == inputEvents.size() && inputEvents.size() > 0)
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("no valid forecast events found");
		result["failed"] = failed;
		result["total"] = existing.size();
		return result;
	}

	QJsonArray mergedEvents;
	QVector<QJsonObject> sorted;
	for (auto it = merged.constBegin(); it != merged.constEnd(); ++it) sorted.append(it.value());
	std::sort(sorted.begin(), sorted.end(), [](const QJsonObject& a, const QJsonObject& b) {
		const double ja = a.value("jd").toDouble();
		const double jb = b.value("jd").toDouble();
		if (ja != jb) return ja < jb;
		return a.value("id").toString() < b.value("id").toString();
	});
	for (const QJsonObject& e : sorted) mergedEvents.append(e);

	QJsonObject newStore;
	newStore["schema"] = QString::fromLatin1(kForecastSchema);
	QString provider = incoming.value("provider").toString().trimmed();
	QString product = incoming.value("product").toString().trimmed();
	QString license = incoming.value("license").toString().trimmed();
	QString attribution = incoming.value("attribution").toString().trimmed();
	QString revision = incoming.value("revision").toString().trimmed();
	if (provider.isEmpty()) provider = store.value("provider").toString();
	if (product.isEmpty()) product = store.value("product").toString();
	if (license.isEmpty()) license = store.value("license").toString();
	if (attribution.isEmpty()) attribution = store.value("attribution").toString();
	if (revision.isEmpty()) revision = store.value("revision").toString();
	newStore["provider"] = provider;
	newStore["product"] = product;
	newStore["license"] = license;
	newStore["attribution"] = attribution;
	newStore["revision"] = revision;
	newStore["importedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	newStore["lastFileName"] = sourceName;
	newStore["events"] = mergedEvents;
	if (!writeForecastStore(newStore, &storeError))
	{
		result["ok"] = false;
		result["error"] = storeError;
		return result;
	}

	result["ok"] = true;
	result["added"] = addedCount;
	result["updated"] = updatedCount;
	result["removed"] = removedIds.size();
	result["unchanged"] = unchangedCount;
	result["failedCount"] = failed.size();
	result["total"] = mergedEvents.size();
	result["addedIds"] = addedIds;
	result["updatedIds"] = updatedIds;
	result["removedIds"] = removedIds;
	result["failed"] = failed;
	result["revision"] = revision;
	result["provider"] = provider;
	result["product"] = product;
	result["license"] = license;
	result["attribution"] = attribution;
	result["updatedAt"] = newStore.value("importedAt");
	result["replace"] = replace;
	result["events"] = mergedEvents;
	return result;
}

QJsonObject removeForecastData(const QString& arg)
{
	QJsonObject result;
	result["ok"] = false;
	QJsonObject req;
	if (!arg.trimmed().isEmpty())
	{
		QJsonParseError parseError;
		const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
		if (parseError.error != QJsonParseError::NoError || !doc.isObject())
		{
			result["error"] = QStringLiteral("invalid remove payload");
			return result;
		}
		req = doc.object();
	}
	const QString eventId = req.value("eventId").toString().trimmed();
	const bool removeAll = req.value("all").toBool(false) || (eventId.isEmpty() && req.isEmpty());
	if (!removeAll && eventId.isEmpty())
	{
		result["error"] = QStringLiteral("expected all=true or eventId");
		return result;
	}
	QString error;
	const QJsonObject store = readForecastStore(&error);
	if (!error.isEmpty())
	{
		result["error"] = error;
		return result;
	}
	const QJsonArray current = store.value("events").toArray();
	QJsonObject remainingStore = store;
	QJsonArray remaining;
	int removed = 0;
	if (removeAll)
	{
		removed = current.size();
	}
	else
	{
		for (const QJsonValue& v : current)
		{
			const QJsonObject e = v.toObject();
			if (e.value("id").toString() == eventId) ++removed;
			else remaining.append(e);
		}
	}
	const QString path = forecastStorePath();
	if (removeAll || remaining.isEmpty())
	{
		if (QFileInfo::exists(path))
		{
			if (QFile::remove(path))
			{
				// removed cleanly
			}
			else
			{
				result["error"] = QStringLiteral("cannot delete local occultation forecast store");
				return result;
			}
		}
		remainingStore = QJsonObject();
	}
	else
	{
		remainingStore["events"] = remaining;
		remainingStore["importedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
		QString storeError;
		if (!writeForecastStore(remainingStore, &storeError))
		{
			result["error"] = storeError;
			return result;
		}
	}
	result["ok"] = true;
	result["removed"] = removed;
	result["remaining"] = remaining.size();
	result["events"] = remaining;
	result["revision"] = remainingStore.value("revision").toString();
	result["provider"] = remainingStore.value("provider").toString();
	result["product"] = remainingStore.value("product").toString();
	result["license"] = remainingStore.value("license").toString();
	result["attribution"] = remainingStore.value("attribution").toString();
	result["updatedAt"] = remainingStore.value("importedAt").toString();
	return result;
}

QJsonObject getForecasts(const QString& arg)
{
	QJsonObject result;
	result["ok"] = false;
	QJsonObject req;
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	if (parseError.error == QJsonParseError::NoError && doc.isObject()) req = doc.object();
	QString error;
	const QJsonObject store = readForecastStore(&error);
	if (!error.isEmpty())
	{
		result["error"] = error;
		return result;
	}
	const QString kindFilter = normalizeForecastKind(req.value("kind").toString());
	const double fromJd = jsonNumber(req, "fromJd", 0.0);
	const double toJd = jsonNumber(req, "toJd", 0.0);
	const int limit = qBound(1, req.value("limit").toInt(100), 500);
	QJsonArray events;
	const QJsonArray all = store.value("events").toArray();
	for (const QJsonValue& v : all)
	{
		const QJsonObject e = v.toObject();
		const QString kind = e.value("kind").toString();
		if (!kindFilter.isEmpty() && kind != kindFilter) continue;
		const double jd = e.value("jd").toDouble();
		if (fromJd > 0.0 && jd < fromJd) continue;
		if (toJd > 0.0 && jd > toJd) continue;
		if (events.size() >= limit) break;
		events.append(e);
	}
	result["ok"] = true;
	result["requestId"] = QStringLiteral("forecast-") + QString::number(QDateTime::currentMSecsSinceEpoch());
	result["generatedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	result["schema"] = store.value("schema").toString(QString::fromLatin1(kForecastSchema));
	result["revision"] = store.value("revision").toString();
	result["provider"] = store.value("provider").toString();
	result["product"] = store.value("product").toString();
	result["license"] = store.value("license").toString();
	result["attribution"] = store.value("attribution").toString();
	result["updatedAt"] = store.value("importedAt").toString();
	result["lastFileName"] = store.value("lastFileName").toString();
	result["count"] = events.size();
	result["total"] = all.size();
	result["events"] = events;
	result["source"] = QStringLiteral("local-import");
	result["networkUsed"] = false;
	return result;
}

QJsonObject getForecastDataStatus()
{
	QJsonObject result;
	QString error;
	const QJsonObject store = readForecastStore(&error);
	QJsonObject forecast;
	forecast["schema"] = store.value("schema").toString(QString::fromLatin1(kForecastSchema));
	forecast["revision"] = store.value("revision").toString();
	forecast["provider"] = store.value("provider").toString();
	forecast["product"] = store.value("product").toString();
	forecast["license"] = store.value("license").toString();
	forecast["attribution"] = store.value("attribution").toString();
	forecast["updatedAt"] = store.value("importedAt").toString();
	forecast["lastFileName"] = store.value("lastFileName").toString();
	forecast["count"] = store.value("events").toArray().size();
	forecast["storeError"] = error;
	forecast["storePath"] = forecastStorePath();
	result["ok"] = true;
	result["forecast"] = forecast;
	result["networkUsed"] = false;
	return result;
}

QHash<QString, QJsonObject> g_lastLocalPredictions;

QJsonObject computeForecastLocal(StelCore* core, const QString& arg)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core)
	{
		result["error"] = QStringLiteral("core unavailable");
		return result;
	}
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	if (parseError.error != QJsonParseError::NoError || !doc.isObject())
	{
		result["error"] = QStringLiteral("invalid JSON payload");
		return result;
	}
	const QJsonObject req = doc.object();
	const QString eventId = req.value("eventId").toString().trimmed();
	const double lat = req.contains("latitude") ? req.value("latitude").toDouble() : jsonNumber(req, "lat");
	const double lon = req.contains("longitude") ? req.value("longitude").toDouble() : jsonNumber(req, "lon");
	if (eventId.isEmpty() || !std::isfinite(lat) || lat < -90.0 || lat > 90.0 ||
		!std::isfinite(lon) || lon < -180.0 || lon > 180.0)
	{
		result["error"] = QStringLiteral("expected eventId, lat and lon");
		return result;
	}
	QString error;
	QJsonObject store;
	bool haveStore = false;
	bool fromLocalPredictions = false;
	QJsonObject event;
	store = readForecastStore(&error);
	if (!error.isEmpty()) store = QJsonObject();
	else haveStore = true;
	if (haveStore)
	{
		for (const QJsonValue& v : store.value("events").toArray())
		{
			const QJsonObject candidate = v.toObject();
			if (candidate.value("id").toString() == eventId)
			{
				event = candidate;
				break;
			}
		}
	}
	if (event.isEmpty())
	{
		for (auto it = g_lastLocalPredictions.constBegin(); it != g_lastLocalPredictions.constEnd() && event.isEmpty(); ++it)
		{
			for (const QJsonValue& v : it.value().value("events").toArray())
			{
				const QJsonObject candidate = v.toObject();
				if (candidate.value("id").toString() == eventId)
				{
					event = candidate;
					fromLocalPredictions = true;
					break;
				}
			}
		}
	}
	if (event.isEmpty())
	{
		result["error"] = QStringLiteral("forecast event not found");
		return result;
	}
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	const PlanetP sun = ssys ? ssys->getSun() : PlanetP();
	const PlanetP moon = ssys ? ssys->getMoon() : PlanetP();
	if (!earth || !sun || !moon)
	{
		result["error"] = QStringLiteral("solar system ephemeris unavailable");
		return result;
	}
	Site site{lat, wrapLon(lon), clampDouble(jsonNumber(req, "altKm", 0.0), -0.5, 20.0)};
	const QString kind = event.value("kind").toString();
	QElapsedTimer timer;
	timer.start();
	if (kind == QLatin1String("lunar-occultation"))
		result = computeLunarForecastLocal(core, earth, sun, moon, event, site);
	else if (kind == QLatin1String("asteroid-occultation"))
		result = computeAsteroidForecastLocal(core, earth, sun, event, site);
	else if (kind == QLatin1String("lunar-planet-occultation"))
		result = computeLunarPlanetForecastLocal(core, earth, sun, event, site);
	else if (kind == QLatin1String("planet-star-occultation"))
		result = computePlanetStarForecastLocal(core, earth, sun, event, site);
	else if (kind == QLatin1String("planet-satellite-occultation"))
		result = computeVisibilityOnlyLocal(core, earth, sun, event, site);
	else
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("unsupported forecast event kind");
		return result;
	}
	result["elapsedMs"] = timer.elapsed();
	result["revision"] = fromLocalPredictions ? event.value("revision").toString()
		: (haveStore ? store.value("revision").toString() : event.value("revision").toString());
	return result;
}

QJsonObject getBand(StelCore* core, const QString& arg, const SatelliteResolver& resolve)
{
	QJsonObject result;
	result["ok"] = false;
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	QString eventId;
	if (parseError.error == QJsonParseError::NoError && doc.isObject())
		eventId = doc.object().value("eventId").toString().trimmed();
	else if (!arg.trimmed().isEmpty() && !arg.trimmed().startsWith('{'))
		eventId = arg.trimmed();
	if (eventId.isEmpty())
	{
		result["error"] = QStringLiteral("eventId is required");
		return result;
	}
	// Forecast events carry their normalized geometry in the local store.
	QString storeError;
	const QJsonObject store = readForecastStore(&storeError);
	for (const QJsonValue& v : store.value("events").toArray())
	{
		const QJsonObject e = v.toObject();
		if (e.value("id").toString() == eventId)
		{
			result["ok"] = true;
			result["eventId"] = eventId;
			result["kind"] = e.value("kind").toString();
			result["geometry"] = forecastGeometryJson(e);
			result["source"] = QStringLiteral("local-import");
			return result;
		}
	}
	// Satellite events are recomputed from TLE around the encoded timestamp.
	if (eventId.startsWith(QStringLiteral("occl:")) && core)
	{
		const QStringList parts = eventId.split(':');
		if (parts.size() == 5 &&
			(parts.at(1) == QLatin1String("satellite-solar-transit") ||
				parts.at(1) == QLatin1String("satellite-lunar-transit") ||
				parts.at(1) == QLatin1String("satellite-planet-transit")))
		{
			const QString targetKind = targetKindFromString(parts.at(2));
			const QString satId = parts.at(3);
			const double jd = jdFromUtcToken(parts.at(4));
			if (!std::isfinite(jd) || jd < 2400000.0)
			{
				result["error"] = QStringLiteral("invalid satellite event timestamp");
				return result;
			}
			SolarSystem* ssys = GETSTELMODULE(SolarSystem);
			const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
			if (!earth)
			{
				result["error"] = QStringLiteral("Earth ephemeris unavailable");
				return result;
			}
			SatelliteInput satInput;
			if (!resolve || !resolve(satId, satInput))
			{
				result["error"] = QStringLiteral("satellite not found or TLE invalid");
				return result;
			}
			SatContext ctx;
			if (!initSatContext(satInput, ctx))
			{
				result["error"] = QStringLiteral("satellite not found or TLE invalid");
				return result;
			}
			if (!ctx.sizeKnown)
			{
				result["error"] = QStringLiteral("satellite size unknown; transit band unavailable");
				return result;
			}
			const double fromJd = jd - 0.03;
			const double toJd = jd + 0.03;
			TargetEphemeris ephem = buildTargetEphemeris(core, earth, targetKind, fromJd - 0.005, toJd + 0.005, 300.0);
			if (!ephem.valid)
			{
				result["error"] = QStringLiteral("target ephemeris unavailable");
				return result;
			}
			const QVector<TargetHitInterval> intervals = findTargetHitIntervals(ctx, ephem, fromJd, toJd, 5.0);
			for (const TargetHitInterval& interval : intervals)
			{
				if (jd < interval.startJd - 0.002 || jd > interval.endJd + 0.002) continue;
				CorridorGeometry geometry;
				if (!buildCorridorForInterval(core, earth, ctx, ephem, interval.startJd, interval.endJd, geometry))
					continue;
				if (geometry.center.size() < 2) continue;
				int bestIdx = geometry.center.size() / 2;
				double bestDelta = std::numeric_limits<double>::infinity();
				for (int i = 0; i < geometry.times.size(); ++i)
				{
					const double d = std::abs(geometry.times.at(i) - jd);
					if (d < bestDelta) { bestDelta = d; bestIdx = i; }
				}
				const GeoPoint best = geometry.center.at(bestIdx);
				QVector<double> sourceTimes;
				sourceTimes.append(jd);
				for (double t : geometry.times) sourceTimes.append(t);
				const QString propagationSource = propagationSourceForTimes(ctx, sourceTimes);
				result["ok"] = true;
				result["eventId"] = eventId;
				result["kind"] = satelliteKindForTarget(targetKind);
				result["geometry"] = eventGeometryJson(geometry.center, geometry.north, geometry.south, &best);
				result["source"] = propagationSource == QLatin1String("tle")
					? QStringLiteral("local-tle-sgp4")
					: (propagationSource == QLatin1String("hybrid")
						? QStringLiteral("oem-hermite+tle-fallback") : QStringLiteral("oem-hermite"));
				result["propagationSource"] = propagationSource;
				appendSatelliteOemFields(result, ctx, propagationSource);
				result["confidence"] = confidenceForSource(ctx, propagationSource, jd);
				result["revision"] = satelliteRevision(ctx, propagationSource);
				result["dataSource"] = satelliteSourceJson(ctx, propagationSource);
				return result;
			}
			result["error"] = QStringLiteral("no satellite transit corridor near this event time");
			return result;
		}
	}
	result["ok"] = false;
	result["error"] = QStringLiteral("occultation event not found");
	return result;
}

// -------------------- Local occultation prediction (V1) --------------------
namespace
{

constexpr double STAR_INDEX_EPOCH = 2457389.0;
constexpr double ARCSEC2RAD = M_PI / (180.0 * 3600.0);
constexpr double PREDICT_STEP_SECONDS = 300.0;
constexpr double LUNAR_GRAZE_TOLERANCE_RAD = 3.0 * ARCSEC2RAD;

struct StarRecord
{
	quint64 id = 0;
	quint32 raUnit = 0;
	qint32 decUnit = 0;
	qint16 pmRa = 0;
	qint16 pmDec = 0;
	quint16 magCenti = 0;
	quint16 flags = 0;
};

struct StarIndexData
{
	bool loaded = false;
	bool attempted = false;
	QString error;
	QString path;
	int magLimitCenti = 1200;
	double epochJd = STAR_INDEX_EPOCH;
	QVector<StarRecord> records;
};

StarIndexData g_lunarStarIndex;
StarIndexData g_skyStarIndex;

QString findOccultationDataFile(const QString& fileName)
{
	QStringList roots;
	roots << (StelFileMgr::getInstallationDir() + QStringLiteral("/data/ohos/occultation"));
	roots << (StelFileMgr::getUserDir() + QStringLiteral("/data/ohos/occultation"));
	roots << (QDir::currentPath() + QStringLiteral("/data/ohos/occultation"));
	for (const QString& root : roots)
	{
		const QString candidate = root + QStringLiteral("/") + fileName;
		if (QFileInfo::exists(candidate)) return candidate;
	}
	return QString();
}

bool loadStarIndex(StarIndexData& index, const QString& fileName)
{
	if (index.loaded || index.attempted) return index.loaded;
	index.attempted = true;
	index.path = findOccultationDataFile(fileName);
	if (index.path.isEmpty())
	{
		index.error = QStringLiteral("star index not found: ") + fileName;
		return false;
	}
	QFile file(index.path);
	if (!file.open(QIODevice::ReadOnly))
	{
		index.error = QStringLiteral("star index cannot be opened");
		return false;
	}
	const QByteArray header = file.read(40);
	if (header.size() < 40 || header.left(8) != QByteArray("OCCLSTAR"))
	{
		index.error = QStringLiteral("star index header is invalid");
		return false;
	}
	const uchar* hp = reinterpret_cast<const uchar*>(header.constData());
	const quint32 version = qFromLittleEndian<quint32>(hp + 8);
	const quint32 recordSize = qFromLittleEndian<quint32>(hp + 12);
	const quint32 count = qFromLittleEndian<quint32>(hp + 16);
	quint64 epochBits = 0;
	for (int i = 0; i < 8; ++i) epochBits |= (quint64(hp[24 + i]) << (8 * i));
	double epoch = 0.0;
	std::memcpy(&epoch, &epochBits, sizeof(double));
	quint64 magBits = 0;
	for (int i = 0; i < 8; ++i) magBits |= (quint64(hp[32 + i]) << (8 * i));
	double magLimit = 0.0;
	std::memcpy(&magLimit, &magBits, sizeof(double));
	if (version != 1 || recordSize != 24 || count == 0 || count > 20000000u)
	{
		index.error = QStringLiteral("star index format is unsupported");
		return false;
	}
	const QByteArray body = file.readAll();
	if (quint64(body.size()) < quint64(count) * 24ull)
	{
		index.error = QStringLiteral("star index is truncated");
		return false;
	}
	index.records.resize(static_cast<int>(count));
	const uchar* p = reinterpret_cast<const uchar*>(body.constData());
	for (quint32 i = 0; i < count; ++i)
	{
		const uchar* r = p + quint64(i) * 24ull;
		StarRecord rec;
		rec.raUnit = qFromLittleEndian<quint32>(r);
		rec.decUnit = qFromLittleEndian<qint32>(r + 4);
		rec.pmRa = qFromLittleEndian<qint16>(r + 8);
		rec.pmDec = qFromLittleEndian<qint16>(r + 10);
		rec.magCenti = qFromLittleEndian<quint16>(r + 12);
		rec.flags = qFromLittleEndian<quint16>(r + 14);
		rec.id = qFromLittleEndian<quint64>(r + 16);
		index.records[static_cast<int>(i)] = rec;
	}
	index.epochJd = std::isfinite(epoch) ? epoch : STAR_INDEX_EPOCH;
	index.magLimitCenti = std::isfinite(magLimit) ? static_cast<int>(std::round(magLimit * 100.0)) : 1200;
	index.loaded = true;
	return true;
}

StarIndexData& starIndexForKind(const QString& kind)
{
	if (kind == QLatin1String("sky")) return g_skyStarIndex;
	return g_lunarStarIndex;
}

const char* starIndexFileName(const QString& kind)
{
	return kind == QLatin1String("sky") ? "sky-stars-v1.bin" : "lunar-stars-v1.bin";
}

QJsonObject starIndexStatus(const QString& kind)
{
	const QString binName = QString::fromLatin1(starIndexFileName(kind));
	const QString metaName = binName.left(binName.size() - 4) + QStringLiteral(".json");
	QJsonObject info;
	info["kind"] = kind;
	info["file"] = binName;
	info["available"] = false;
	const QString binPath = findOccultationDataFile(binName);
	if (!binPath.isEmpty())
	{
		info["available"] = true;
		info["path"] = binPath;
		info["bytes"] = QFileInfo(binPath).size();
	}
	const QString metaPath = findOccultationDataFile(metaName);
	if (!metaPath.isEmpty())
	{
		QFile file(metaPath);
		if (file.open(QIODevice::ReadOnly))
		{
			QJsonParseError err;
			const QJsonDocument doc = QJsonDocument::fromJson(file.readAll(), &err);
			if (err.error == QJsonParseError::NoError && doc.isObject())
			{
				const QJsonObject meta = doc.object();
				info["version"] = meta.value("schemaVersion").toInt(1);
				info["format"] = meta.value("format").toString();
				info["count"] = meta.value("count").toInt();
				info["magLimit"] = meta.value("magLimit").toDouble();
				info["epochJd"] = meta.value("epochJd").toDouble(STAR_INDEX_EPOCH);
				info["sha256"] = meta.value("sha256").toString();
				info["source"] = meta.value("source").toObject();
				info["notes"] = meta.value("notes").toString();
			}
		}
	}
	if (!info.value("available").toBool())
	{
		info["error"] = QStringLiteral("star index not found: ") + binName;
	}
	return info;
}

double starRaRad(const StarRecord& rec)
{
	return (double(rec.raUnit) / 129600000.0) * 2.0 * M_PI;
}

double starDecRad(const StarRecord& rec)
{
	return (double(rec.decUnit) / 360000.0) * DEG2RAD;
}

double starMag(const StarRecord& rec)
{
	return double(rec.magCenti) / 100.0;
}

QString starDisplayName(const StarRecord& rec)
{
	if (rec.flags & 1u) return QStringLiteral("HIP ") + QString::number(rec.id);
	if (rec.flags & 2u) return QStringLiteral("Gaia DR3 ") + QString::number(rec.id);
	return QStringLiteral("STAR ") + QString::number(rec.id);
}

Vec3d starJ2000Unit(const StarRecord& rec)
{
	Vec3d v;
	StelUtils::spheToRect(starRaRad(rec), starDecRad(rec), v);
	return v;
}

Vec3d starDateDirectionFast(const StarRecord& rec, double jde, const Vec3d& aberration, const Mat4d& toEq)
{
	const double dyrs = (jde - STAR_INDEX_EPOCH) / 365.25;
	double ra = starRaRad(rec);
	double dec = starDecRad(rec);
	const double cosDec = std::max(0.05, std::cos(dec));
	ra += (double(rec.pmRa) / 1000.0 / cosDec) * dyrs * ARCSEC2RAD;
	dec += (double(rec.pmDec) / 1000.0) * dyrs * ARCSEC2RAD;
	Vec3d j2000;
	StelUtils::spheToRect(ra, dec, j2000);
	const double eps0 = 23.439291111 * DEG2RAD;
	const double ce = std::cos(eps0);
	const double se = std::sin(eps0);
	const Vec3d ecl(j2000[0], j2000[1] * ce + j2000[2] * se, -j2000[1] * se + j2000[2] * ce);
	Vec3d dir = normalized(toEq * ecl);
	dir += aberration;
	return normalized(dir);
}

Vec3d starDateDirection(const StarRecord& rec, double jde, const Vec3d& aberration)
{
	return starDateDirectionFast(rec, jde, aberration, vsopToEqMatrix(jde));
}

double equatorialPositionAngle(const Vec3d& fromUnit, const Vec3d& toUnit)
{
	const Vec3d from = normalized(fromUnit);
	const double ra = std::atan2(from[1], from[0]);
	const double dec = std::asin(clampDouble(from[2], -1.0, 1.0));
	const Vec3d east(-std::sin(ra), std::cos(ra), 0.0);
	const Vec3d north(-std::sin(dec) * std::cos(ra), -std::sin(dec) * std::sin(ra), std::cos(dec));
	Vec3d offset = toUnit - from * from.dot(toUnit);
	if (offset.norm() <= 1e-12) return 0.0;
	double pa = std::atan2(offset.dot(east), offset.dot(north)) * RAD2DEG;
	while (pa < 0.0) pa += 360.0;
	while (pa >= 360.0) pa -= 360.0;
	return pa;
}

bool findRaRange(const QVector<StarRecord>& records, quint32 lowUnit, quint32 highUnit,
	QVector<int>& out)
{
	out.clear();
	if (records.isEmpty()) return true;
	auto lower = [](const StarRecord& rec, quint32 value) { return rec.raUnit < value; };
	if (lowUnit <= highUnit)
	{
		auto it0 = std::lower_bound(records.constBegin(), records.constEnd(), lowUnit, lower);
		auto it1 = std::upper_bound(records.constBegin(), records.constEnd(), highUnit,
			[](quint32 value, const StarRecord& rec) { return value < rec.raUnit; });
		for (auto it = it0; it != it1; ++it)
			out.append(static_cast<int>(it - records.constBegin()));
	}
	else
	{
		auto it0 = std::lower_bound(records.constBegin(), records.constEnd(), lowUnit, lower);
		auto it1 = std::upper_bound(records.constBegin(), records.constEnd(), highUnit,
			[](quint32 value, const StarRecord& rec) { return value < rec.raUnit; });
		for (auto it = it0; it != records.constEnd(); ++it)
			out.append(static_cast<int>(it - records.constBegin()));
		for (auto it = records.constBegin(); it != it1; ++it)
			out.append(static_cast<int>(it - records.constBegin()));
	}
	return true;
}

double positionAngleDeg(const Vec3d& centerDir, const Vec3d& otherDir)
{
	// Position angle of otherDir relative to centerDir, measured from celestial
	// north through east on the tangent plane at centerDir.
	const Vec3d c = normalized(centerDir);
	const Vec3d o = normalized(otherDir);
	const double ra = std::atan2(c[1], c[0]);
	const double dec = std::asin(clampDouble(c[2], -1.0, 1.0));
	const Vec3d east(-std::sin(ra), std::cos(ra), 0.0);
	const Vec3d north(-std::sin(dec) * std::cos(ra), -std::sin(dec) * std::sin(ra), std::cos(dec));
	Vec3d diff = o - c * o.dot(c);
	const double e = diff.dot(east);
	const double n = diff.dot(north);
	double pa = std::atan2(e, n) * RAD2DEG;
	if (pa < 0.0) pa += 360.0;
	return pa;
}

struct LunarStarState
{
	double prevJd = 0.0;
	double prevF = 0.0;
	bool havePrev = false;
	bool inside = false;
	double ingressJd = 0.0;
	double minF = std::numeric_limits<double>::infinity();
	double minJd = 0.0;
	double minSep = 0.0;
	bool grazeReported = false;
};

struct LunarPredictJob
{
	QString key;
	QString kind = QStringLiteral("lunar-occultation");
	double fromJd = 0.0;
	double toJd = 0.0;
	double latitude = 0.0;
	double longitude = 0.0;
	double altKm = 0.0;
	double magLimit = 9.0;
	double minAltitudeDeg = 10.0;
	double maxSunAltitudeDeg = -6.0;
	Site site;
	double stepDays = PREDICT_STEP_SECONDS / SECONDS_PER_DAY;
	int totalSteps = 1;
	int nextStep = 0;
	int progressDays = 0;
	int totalDays = 1;
	StarIndexData* index = nullptr;
	TargetEphemeris moonEphem;
	QVector<Vec3d> approxDateUnits;
	QHash<int, LunarStarState> states;
	QJsonArray events;
	bool done = false;
	QElapsedTimer timer;
};

LunarPredictJob* g_lunarPredictJob = nullptr;

struct LunarEval
{
	bool valid = false;
	double sepRad = 0.0;
	double radiusRad = 0.0;
	double sepArcsec = 0.0;
	Vec3d starDir;
	Vec3d moonGeo;
	Vec3d moonTopo;
};

LunarEval evaluateLunarStar(const StarIndexData& index, int starIndex, double jd, double jde,
	const TargetEphemeris& ephem, const Site& site, const Vec3d& aberration, const Mat4d& toEq)
{
	LunarEval out;
	if (starIndex < 0 || starIndex >= index.records.size() || !ephem.valid) return out;
	const StarRecord& rec = index.records.at(starIndex);
	out.starDir = starDateDirectionFast(rec, jde, aberration, toEq);
	out.moonGeo = ephem.at(jd);
	const Vec3d obs = observerGeocentricKm(site, jd);
	out.moonTopo = out.moonGeo - obs;
	const double dist = out.moonTopo.norm();
	if (!std::isfinite(dist) || dist <= 1.0) return out;
	out.radiusRad = std::asin(clampDouble(ephem.radiusKm / dist, -1.0, 1.0));
	out.sepRad = angleBetween(out.starDir, out.moonTopo);
	if (!std::isfinite(out.sepRad)) return out;
	out.sepArcsec = out.sepRad * RAD2DEG * 3600.0;
	out.valid = true;
	return out;
}

QJsonObject buildLunarPredictionEvent(const StarIndexData& index, int starIndex, double ingressJd,
	double egressJd, double greatestJd, double minSepRad, bool nearGraze,
	const LunarPredictJob& job, StelCore* core, const PlanetP& earth, const PlanetP& sun)
{
	QJsonObject event;
	const double jd = greatestJd;
	const double jde = jd + core->computeDeltaT(jd) / SECONDS_PER_DAY;
	const Vec3d aberration = aberrationForEarth(earth, jde);
	const StarRecord& rec = index.records.at(starIndex);
	const double mag = starMag(rec);
	if (mag > job.magLimit + 1e-6) return event;

	const Vec3d starDir = starDateDirection(rec, jde, aberration);
	const Vec3d moonGeo = job.moonEphem.at(jd);
	const Vec3d obs = observerGeocentricKm(job.site, jd);
	const Vec3d moonTopo = moonGeo - obs;
	const Vec3d sunGeo = (sun ? bodyGeocentricKm(core, earth, sun, jd) : Vec3d(0.0, 0.0, 0.0));
	Vec3d up(0.0, 0.0, 1.0), east(0.0, 1.0, 0.0), north(1.0, 0.0, 0.0);
	siteBasis(job.site, jd, up, east, north);
	const double targetAltDeg = directionAltRad(starDir, up) * RAD2DEG;
	const double targetAzDeg = directionAzRad(starDir, east, north) * RAD2DEG;
	const double moonAltDeg = horizontalAltRad(moonGeo, obs, up) * RAD2DEG;
	const double sunAltDeg = sun ? horizontalAltRad(sunGeo, obs, up) * RAD2DEG : 0.0;
	if (targetAltDeg < job.minAltitudeDeg - 1e-6) return event;
	if (job.maxSunAltitudeDeg < 89.0 && sunAltDeg > job.maxSunAltitudeDeg + 1e-6) return event;

	const double moonDist = moonTopo.norm();
	const double angularDiameterArcsec = 2.0 * std::asin(clampDouble(job.moonEphem.radiusKm / moonDist, -1.0, 1.0)) * RAD2DEG * 3600.0;
	double moonIllumination = 0.0;
	double moonElongationDeg = 0.0;
	if (sun)
	{
		const Vec3d sunFromMoon = normalized(sunGeo - moonGeo);
		const Vec3d earthFromMoon = normalized(obs - moonGeo);
		moonIllumination = (1.0 + clampDouble(sunFromMoon.dot(earthFromMoon), -1.0, 1.0)) * 0.5;
		const Vec3d sunTopo = sunGeo - obs;
		moonElongationDeg = angleBetween(moonTopo, sunTopo) * RAD2DEG;
	}
	const double sepRad = std::max(0.0, minSepRad);
	const double radiusRad = std::asin(clampDouble(job.moonEphem.radiusKm / moonDist, -1.0, 1.0));
	const double contactPa = positionAngleDeg(moonTopo, starDir);
	const double cuspAngle = std::acos(clampDouble(sepRad / std::max(1e-9, radiusRad), -1.0, 1.0)) * RAD2DEG;
	// Topocentric relative motion of the Moon against the star on the sky plane,
	// expressed as celestial position angles (north through east). The diagram
	// uses this instead of a fixed horizontal track.
	const double skyDtDays = 60.0 / SECONDS_PER_DAY;
	const Vec3d moonBefore = normalized(job.moonEphem.at(jd - skyDtDays) - observerGeocentricKm(job.site, jd - skyDtDays));
	const Vec3d moonAfter = normalized(job.moonEphem.at(jd + skyDtDays) - observerGeocentricKm(job.site, jd + skyDtDays));
	const Vec3d skyMotion = moonAfter - moonBefore;
	double skyTrackPaDeg = equatorialPositionAngle(starDir, starDir + skyMotion);
	double skyOffsetPaDeg = equatorialPositionAngle(starDir, normalized(moonTopo));
	if (skyMotion.norm() <= 1e-12) skyTrackPaDeg = skyOffsetPaDeg + 90.0;
	while (skyTrackPaDeg >= 360.0) skyTrackPaDeg -= 360.0;
	while (skyTrackPaDeg < 0.0) skyTrackPaDeg += 360.0;
	while (skyOffsetPaDeg >= 360.0) skyOffsetPaDeg -= 360.0;
	while (skyOffsetPaDeg < 0.0) skyOffsetPaDeg += 360.0;
	const double durationSec = std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY);
	const QString name = starDisplayName(rec);
	const double jdRounded = roundJdToSecond(jd);
	const QString id = QStringLiteral("occl:lunar-occultation:") + slugKey(name) + QStringLiteral(":moon:") +
		utcToken(jdRounded);
	const double raDeg = starRaRad(rec) * RAD2DEG;
	const double decDeg = starDecRad(rec) * RAD2DEG;
	QString confidence = nearGraze ? QStringLiteral("low") : (targetAltDeg < 15.0 ? QStringLiteral("medium") : QStringLiteral("high"));

	event["id"] = id;
	event["kind"] = QStringLiteral("lunar-occultation");
	event["source"] = QStringLiteral("local");
	event["subtype"] = QStringLiteral("lunar");
	event["jd"] = jdRounded;
	event["greatestJdUTC"] = greatestJd;
	event["maxJd"] = greatestJd;
	event["ingressJd"] = ingressJd;
	event["egressJd"] = egressJd;
	event["durationSec"] = durationSec;
	event["localDurationSec"] = durationSec;
	event["separationArcsec"] = sepRad * RAD2DEG * 3600.0;
	event["separationDeg"] = sepRad * RAD2DEG;
	event["target"] = name;
	event["targetId"] = (rec.flags & 1u) ? QStringLiteral("HIP %1").arg(rec.id) : QStringLiteral("Gaia DR3 %1").arg(rec.id);
	event["targetRaDeg"] = raDeg;
	event["targetDecDeg"] = decDeg;
	event["targetMag"] = mag;
	event["occulter"] = QStringLiteral("Moon");
	event["occulterId"] = QStringLiteral("moon");
	event["occulterAngularDiameterArcsec"] = angularDiameterArcsec;
	event["occulterDistanceAu"] = moonDist / AU_KM_VALUE;
	event["targetAltitudeDeg"] = targetAltDeg;
	event["targetAzimuthDeg"] = targetAzDeg;
	event["moonAltitudeDeg"] = moonAltDeg;
	event["sunAltitudeDeg"] = sunAltDeg;
	event["moonIllumination"] = moonIllumination;
	event["moonElongationDeg"] = moonElongationDeg;
	const Vec3d moonUnit = normalized(moonGeo);
	const double moonRa = std::atan2(moonUnit[1], moonUnit[0]);
	const double moonDec = std::asin(clampDouble(moonUnit[2], -1.0, 1.0));
	double subLunarLonDeg = (moonRa - gmstAngle(jd)) * RAD2DEG;
	while (subLunarLonDeg > 180.0) subLunarLonDeg -= 360.0;
	while (subLunarLonDeg < -180.0) subLunarLonDeg += 360.0;
	event["subLunarLatDeg"] = moonDec * RAD2DEG;
	event["subLunarLonDeg"] = subLunarLonDeg;
	event["contactPaDeg"] = contactPa;
	event["cuspAngleDeg"] = cuspAngle;
	event["skyTrackPositionAngleDeg"] = skyTrackPaDeg;
	event["skyOffsetPositionAngleDeg"] = skyOffsetPaDeg;
	event["minimumSeparationDeg"] = sepRad * RAD2DEG;
	event["observerAltitudeM"] = job.site.altKm * 1000.0;
	event["nearGraze"] = nearGraze;
	event["grazeCandidate"] = nearGraze;
	event["localVisible"] = targetAltDeg > 0.0;
	event["confidence"] = confidence;
	event["dataEpoch"] = QStringLiteral("lunar-stars-v1 / ELP82 mean-limb");
	event["revision"] = QStringLiteral("lunar-stars-v1|elp82|mean-limb");
	event["note"] = nearGraze
		? QStringLiteral("mean-limb; near-graze candidate (limb terrain needed to confirm)")
		: QStringLiteral("mean-limb; total occultation");
	event["supportsLocalRecompute"] = true;
	event["geometryAvailable"] = false;
	QJsonObject targetObj;
	targetObj["id"] = event.value("targetId");
	targetObj["name"] = name;
	targetObj["raDeg"] = raDeg;
	targetObj["decDeg"] = decDeg;
	targetObj["mag"] = mag;
	event["targetObject"] = targetObj;
	QJsonObject occulterObj;
	occulterObj["id"] = QStringLiteral("moon");
	occulterObj["name"] = QStringLiteral("Moon");
	occulterObj["angularDiameterArcsec"] = angularDiameterArcsec;
	event["occulterObject"] = occulterObj;
	return event;
}

void finalizeLunarGraze(LunarPredictJob& job, int starIndex, const LunarStarState& state,
	StelCore* core, const PlanetP& earth, const PlanetP& sun)
{
	if (state.inside || state.grazeReported || !std::isfinite(state.minF)) return;
	if (state.minF <= 0.0 || state.minF > LUNAR_GRAZE_TOLERANCE_RAD || state.minJd <= 0.0) return;
	const QJsonObject event = buildLunarPredictionEvent(*job.index, starIndex, state.minJd, state.minJd,
		state.minJd, state.minSep, true, job, core, earth, sun);
	if (!event.isEmpty()) job.events.append(event);
}

void processLunarStep(LunarPredictJob& job, double jd, StelCore* core, const PlanetP& earth, const PlanetP& sun)
{
	if (!job.index || !job.index->loaded || !job.moonEphem.valid) return;
	const double deltaT = core->computeDeltaT(jd);
	const double jde = jd + deltaT / SECONDS_PER_DAY;
	const Vec3d aberration = aberrationForEarth(earth, jde);
	const Mat4d toEq = vsopToEqMatrix(jde);
	const Vec3d moonGeo = job.moonEphem.at(jd);
	const Vec3d obs = observerGeocentricKm(job.site, jd);
	const Vec3d moonTopo = moonGeo - obs;
	const double moonDist = moonTopo.norm();
	if (!std::isfinite(moonDist) || moonDist <= 1.0) return;
	const double radius = std::asin(clampDouble(job.moonEphem.radiusKm / moonDist, -1.0, 1.0));
	const Vec3d moonTopoDir = normalized(moonTopo);
	// A star can be occulted during this step if it lies within the lunar disk
	// plus the topocentric lunar motion over one step (~0.15 deg: orbital motion
	// + diurnal parallax) plus a little safety margin. Using the topocentric
	// direction instead of the geocentric one shrinks the candidate cone ~6x.
	const double searchRad = radius + (0.35 * DEG2RAD);
	const double cosSearch = std::cos(std::min(searchRad, M_PI * 0.5));
	const double moonRa = std::atan2(moonTopoDir[1], moonTopoDir[0]);
	const double moonDec = std::asin(clampDouble(moonTopoDir[2], -1.0, 1.0));
	const double cosDec = std::max(0.2, std::cos(moonDec));
	// The index stores J2000 coordinates while the lunar direction is of date;
	// widen the RA window by a precession-safe margin (about 0.4 deg at 2026,
	// growing over decades) plus proper motion so no candidate is dropped.
	double halfRad = (searchRad + 1.0 * DEG2RAD) / cosDec;
	if (halfRad > 6.0 * DEG2RAD) halfRad = 6.0 * DEG2RAD;
	const qint64 moonRaUnit = qint64(std::llround((moonRa / (2.0 * M_PI)) * 129600000.0));
	const qint64 halfUnits = qint64(std::ceil((halfRad * RAD2DEG) * 360000.0)) + 4;
	const qint64 totalUnits = 129600000;
	qint64 low = (moonRaUnit - halfUnits) % totalUnits;
	if (low < 0) low += totalUnits;
	qint64 high = (moonRaUnit + halfUnits) % totalUnits;
	if (high < 0) high += totalUnits;
	QVector<int> candidateIndices;
	findRaRange(job.index->records, static_cast<quint32>(low), static_cast<quint32>(high), candidateIndices);
	if (candidateIndices.isEmpty()) return;
	const double dyrs = (jde - STAR_INDEX_EPOCH) / 365.25;
	Q_UNUSED(dyrs);
	for (int starIndex : candidateIndices)
	{
		if (starIndex < 0 || starIndex >= job.approxDateUnits.size()) continue;
		const Vec3d& approxUnit = job.approxDateUnits.at(starIndex);
		if (approxUnit.dot(moonTopoDir) < cosSearch) continue;
		LunarEval eval = evaluateLunarStar(*job.index, starIndex, jd, jde, job.moonEphem, job.site, aberration, toEq);
		if (!eval.valid) continue;
		const double f = eval.sepRad - eval.radiusRad;
		LunarStarState& st = job.states[starIndex];
		if (!st.havePrev || jd - st.prevJd > job.stepDays * 3.5)
		{
			if (st.havePrev) finalizeLunarGraze(job, starIndex, st, core, earth, sun);
			st = LunarStarState();
			st.havePrev = true;
			st.prevJd = jd;
			st.prevF = f;
			st.minF = f;
			st.minJd = jd;
			st.minSep = eval.sepRad;
			if (f < 0.0)
			{
				st.inside = true;
				st.ingressJd = jd;
			}
			continue;
		}
		if (f < st.minF)
		{
			st.minF = f;
			st.minJd = jd;
			st.minSep = eval.sepRad;
		}
		if (st.prevF >= 0.0 && f < 0.0)
		{
			// refine ingress root by bisection
			double lo = st.prevJd, hi = jd;
			for (int it = 0; it < 32; ++it)
			{
				const double mid = 0.5 * (lo + hi);
				const LunarEval e = evaluateLunarStar(*job.index, starIndex, mid, mid + deltaT / SECONDS_PER_DAY,
					job.moonEphem, job.site, aberration, toEq);
				if (!e.valid) break;
				if (e.sepRad - e.radiusRad < 0.0) hi = mid; else lo = mid;
				if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
			}
			st.ingressJd = 0.5 * (lo + hi);
			st.inside = true;
		}
		else if (st.prevF < 0.0 && f >= 0.0)
		{
			if (st.inside)
			{
				double lo = st.prevJd, hi = jd;
				for (int it = 0; it < 32; ++it)
				{
					const double mid = 0.5 * (lo + hi);
					const LunarEval e = evaluateLunarStar(*job.index, starIndex, mid, mid + deltaT / SECONDS_PER_DAY,
						job.moonEphem, job.site, aberration, toEq);
					if (!e.valid) break;
					if (e.sepRad - e.radiusRad < 0.0) lo = mid; else hi = mid;
					if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
				}
				const double egress = 0.5 * (lo + hi);
				const double greatest = st.minJd > 0.0 ? st.minJd : 0.5 * (st.ingressJd + egress);
				const double minSep = st.minSep > 0.0 ? st.minSep : std::max(0.0, eval.sepRad - eval.radiusRad);
				const bool nearGraze = st.minF >= -LUNAR_GRAZE_TOLERANCE_RAD;
				const QJsonObject event = buildLunarPredictionEvent(*job.index, starIndex,
					st.ingressJd, egress, greatest, minSep, nearGraze, job, core, earth, sun);
				if (!event.isEmpty()) job.events.append(event);
				st.inside = false;
				st.ingressJd = 0.0;
				st.minF = std::numeric_limits<double>::infinity();
				st.minJd = 0.0;
				st.minSep = 0.0;
				st.grazeReported = false;
			}
		}
		else if (!st.inside && st.minF > 0.0 && st.minF <= LUNAR_GRAZE_TOLERANCE_RAD && st.prevF < f)
		{
			// local minimum near the limb; report once when f starts increasing
			if (!st.grazeReported)
			{
				const QJsonObject event = buildLunarPredictionEvent(*job.index, starIndex,
					st.minJd, st.minJd, st.minJd, st.minSep, true, job, core, earth, sun);
				if (!event.isEmpty())
				{
					job.events.append(event);
					st.grazeReported = true;
				}
			}
		}
		st.prevJd = jd;
		st.prevF = f;
	}
}

QJsonObject parsePredictionRequest(const QJsonObject& req, bool& ok, QString& error)
{
	QJsonObject parsed;
	ok = false;
	QString kindRaw = req.value("kind").toString().trimmed().toLower();
	const QString occulterRaw = req.value("occulter").toString().trimmed().toLower();
	const QString targetRaw = req.value("targetType").toString().trimmed().toLower();
	if (kindRaw.isEmpty() && !occulterRaw.isEmpty())
	{
		if (occulterRaw == QLatin1String("moon") || occulterRaw == QLatin1String("lunar"))
			kindRaw = (targetRaw == QLatin1String("planet") || targetRaw == QLatin1String("planets"))
				? QStringLiteral("lunar-planet-occultation") : QStringLiteral("lunar-occultation");
		else if (occulterRaw == QLatin1String("planet") || occulterRaw == QLatin1String("planetary"))
			kindRaw = (targetRaw == QLatin1String("satellite") || targetRaw == QLatin1String("satellites"))
				? QStringLiteral("planet-satellite-occultation") : QStringLiteral("planet-star-occultation");
		else if (occulterRaw == QLatin1String("asteroid")) kindRaw = QStringLiteral("asteroid-occultation");
	}
	if (kindRaw.isEmpty()) kindRaw = QStringLiteral("lunar-occultation");
	QString kind = QStringLiteral("lunar-occultation");
	if (kindRaw == QLatin1String("lunar") || kindRaw == QLatin1String("lunar-occultation") ||
		kindRaw == QLatin1String("moon")) kind = QStringLiteral("lunar-occultation");
	else if (kindRaw == QLatin1String("lunar-planet") || kindRaw == QLatin1String("lunar-planet-occultation") ||
		kindRaw == QLatin1String("moon-planet")) kind = QStringLiteral("lunar-planet-occultation");
	else if (kindRaw == QLatin1String("asteroid") || kindRaw == QLatin1String("asteroid-occultation"))
		kind = QStringLiteral("asteroid-occultation");
	else if (kindRaw == QLatin1String("planet-satellite") || kindRaw == QLatin1String("planet-satellite-occultation") ||
		kindRaw == QLatin1String("planet-moon") || kindRaw == QLatin1String("planetary-satellite-occultation"))
		kind = QStringLiteral("planet-satellite-occultation");
	else if (kindRaw == QLatin1String("planet-star") || kindRaw == QLatin1String("planet-star-occultation") ||
		kindRaw == QLatin1String("planet-occults-star") || kindRaw == QLatin1String("planetary-star-occultation"))
		kind = QStringLiteral("planet-star-occultation");
	else { error = QStringLiteral("unsupported prediction kind"); return parsed; }
	const double lat = req.contains("latitude") ? req.value("latitude").toDouble() : jsonNumber(req, "lat");
	const double lon = req.contains("longitude") ? req.value("longitude").toDouble() : jsonNumber(req, "lon");
	double altM = jsonNumber(req, "altitudeM", 0.0);
	if (!std::isfinite(altM)) altM = 0.0;
	const double fromJd = jsonNumber(req, "fromJd", 0.0);
	const double toJd = jsonNumber(req, "toJd", 0.0);
	if (!std::isfinite(lat) || lat < -90.0 || lat > 90.0 || !std::isfinite(lon) || lon < -180.0 || lon > 180.0)
	{
		error = QStringLiteral("invalid latitude or longitude");
		return parsed;
	}
	if (!std::isfinite(fromJd) || fromJd < 2400000.0 || !std::isfinite(toJd) || toJd <= fromJd)
	{
		error = QStringLiteral("invalid time range");
		return parsed;
	}
	if (toJd - fromJd > 400.0) { error = QStringLiteral("time range exceeds 400 days"); return parsed; }
	double magLimit = jsonNumber(req, "magLimit", kind == QLatin1String("lunar-occultation") ? 9.0 : 11.0);
	if (!std::isfinite(magLimit)) magLimit = 9.0;
	magLimit = clampDouble(magLimit, 3.0, 13.0);
	double minAlt = jsonNumber(req, "minAltitudeDeg", 10.0);
	if (!std::isfinite(minAlt)) minAlt = 10.0;
	minAlt = clampDouble(minAlt, -90.0, 90.0);
	double maxSunAlt = jsonNumber(req, "maxSunAltitudeDeg", -6.0);
	if (!std::isfinite(maxSunAlt)) maxSunAlt = -6.0;
	maxSunAlt = clampDouble(maxSunAlt, -90.0, 90.0);
	parsed["kind"] = kind;
	parsed["latitude"] = lat;
	parsed["longitude"] = lon;
	parsed["altitudeM"] = altM;
	parsed["fromJd"] = fromJd;
	parsed["toJd"] = toJd;
	parsed["magLimit"] = magLimit;
	parsed["minAltitudeDeg"] = minAlt;
	parsed["maxSunAltitudeDeg"] = maxSunAlt;
	parsed["maxDistanceKm"] = jsonNumber(req, "maxDistanceKm", 300.0);
	parsed["minDurationSec"] = jsonNumber(req, "minDurationSec", 0.0);
	parsed["minDiameterKm"] = jsonNumber(req, "minDiameterKm", 0.0);
	parsed["minDropMag"] = jsonNumber(req, "minDropMag", 0.0);
	parsed["objectQuery"] = req.value("objectQuery").toString();
	ok = true;
	return parsed;
}

QString predictionCacheKey(const QJsonObject& req)
{
	return QStringLiteral("%1|%2|%3|%4|%5|%6|%7|%8|%9|%10|%11|%12|%13|%14")
		.arg(req.value("kind").toString())
		.arg(req.value("latitude").toDouble(), 0, 'f', 4)
		.arg(req.value("longitude").toDouble(), 0, 'f', 4)
		.arg(req.value("altitudeM").toDouble(), 0, 'f', 1)
		.arg(req.value("fromJd").toDouble(), 0, 'f', 5)
		.arg(req.value("toJd").toDouble(), 0, 'f', 5)
		.arg(req.value("magLimit").toDouble(), 0, 'f', 2)
		.arg(req.value("minAltitudeDeg").toDouble(), 0, 'f', 1)
		.arg(req.value("maxSunAltitudeDeg").toDouble(), 0, 'f', 1)
		.arg(req.value("maxDistanceKm").toDouble(), 0, 'f', 1)
		.arg(req.value("minDurationSec").toDouble(), 0, 'f', 1)
		.arg(req.value("minDiameterKm").toDouble(), 0, 'f', 1)
		.arg(req.value("minDropMag").toDouble(), 0, 'f', 2)
		.arg(req.value("objectQuery").toString());
}

bool initLunarPredictJob(LunarPredictJob& job, const QJsonObject& req, StelCore* core, const PlanetP& earth, QString& error)
{
	job.key = predictionCacheKey(req);
	job.kind = req.value("kind").toString();
	job.fromJd = req.value("fromJd").toDouble();
	job.toJd = req.value("toJd").toDouble();
	job.latitude = req.value("latitude").toDouble();
	job.longitude = req.value("longitude").toDouble();
	job.altKm = clampDouble(req.value("altitudeM").toDouble() / 1000.0, -0.5, 20.0);
	job.magLimit = req.value("magLimit").toDouble();
	job.minAltitudeDeg = req.value("minAltitudeDeg").toDouble();
	job.maxSunAltitudeDeg = req.value("maxSunAltitudeDeg").toDouble();
	job.site = Site{job.latitude, wrapLon(job.longitude), job.altKm};
	job.index = &g_lunarStarIndex;
	if (!loadStarIndex(*job.index, QStringLiteral("lunar-stars-v1.bin")))
	{
		error = job.index->error;
		return false;
	}
	if (!earth) { error = QStringLiteral("Earth ephemeris unavailable"); return false; }
	job.timer.start();
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP moon = ssys ? ssys->getMoon() : PlanetP();
	job.moonEphem = buildLunarEphemerisFast(moon, core, job.fromJd - 0.01, job.toJd + 0.01, PREDICT_STEP_SECONDS);
	if (!job.moonEphem.valid)
	{
		error = QStringLiteral("lunar ephemeris unavailable");
		return false;
	}
	job.stepDays = PREDICT_STEP_SECONDS / SECONDS_PER_DAY;
	job.totalSteps = std::max(2, static_cast<int>(std::ceil((job.toJd - job.fromJd) / job.stepDays)) + 1);
	job.totalDays = std::max(1, static_cast<int>(std::ceil(job.toJd - job.fromJd)));
	job.nextStep = 0;
	job.progressDays = 0;
	job.done = false;
	job.events = QJsonArray();
	job.states.clear();
	// Approximate date-frame unit vectors at mid-range for fast cone prefilter.
	const double midJd = 0.5 * (job.fromJd + job.toJd);
	const double midJde = midJd + core->computeDeltaT(midJd) / SECONDS_PER_DAY;
	const Mat4d toEq = vsopToEqMatrix(midJde);
	const double eps0 = 23.439291111 * DEG2RAD;
	const double ce = std::cos(eps0);
	const double se = std::sin(eps0);
	const int n = job.index->records.size();
	job.approxDateUnits.resize(n);
	for (int i = 0; i < n; ++i)
	{
		const Vec3d u = starJ2000Unit(job.index->records.at(i));
		const Vec3d ecl(u[0], u[1] * ce + u[2] * se, -u[1] * se + u[2] * ce);
		job.approxDateUnits[i] = normalized(toEq * ecl);
	}
	return true;
}

QJsonArray sortedEventsArray(const QJsonArray& input)
{
	QVector<QJsonObject> list;
	for (const QJsonValue& v : input)
	{
		if (v.isObject()) list.append(v.toObject());
	}
	std::sort(list.begin(), list.end(), [](const QJsonObject& a, const QJsonObject& b) {
		const double ja = a.value("jd").toDouble();
		const double jb = b.value("jd").toDouble();
		if (ja != jb) return ja < jb;
		return a.value("id").toString() < b.value("id").toString();
	});
	QJsonArray out;
	QSet<QString> seen;
	for (const QJsonObject& e : list)
	{
		const QString id = e.value("id").toString();
		if (id.isEmpty() || seen.contains(id)) continue;
		seen.insert(id);
		out.append(e);
	}
	return out;
}

QJsonObject buildPredictorResult(const LunarPredictJob& job, StelCore* core, const PlanetP& earth, const PlanetP& sun, bool pending)
{
	QJsonObject result;
	result["ok"] = !pending;
	if (pending) result["error"] = QStringLiteral("pending");
	result["kind"] = job.kind;
	result["requestId"] = QStringLiteral("occ-local-%1").arg(QDateTime::currentMSecsSinceEpoch());
	result["generatedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	if (pending)
	{
		result["pending"] = true;
		result["progress"] = job.progressDays;
		result["total"] = job.totalDays;
		result["completed"] = 0;
		return result;
	}
	QJsonArray raw = job.events;
	QJsonArray sorted = sortedEventsArray(raw);
	result["pending"] = false;
	result["events"] = sorted;
	result["count"] = sorted.size();
	result["local"] = true;
	result["networkUsed"] = false;
	result["dataEpoch"] = QStringLiteral("lunar-stars-v1 / ELP82 mean-limb");
	result["limbModel"] = QStringLiteral("mean-limb");
	result["source"] = QJsonObject{
		{"provider", "local-lunar-ephemeris"},
		{"product", "Stellarium local occultation predictor"},
		{"version", "lunar-stars-v1|elp82|mean-limb"},
		{"license", "bundled catalog terms"},
		{"attribution", "ESA/Gaia/DPAC; Hipparcos; ELP2000-82B"}
	};
	result["elapsedMs"] = job.timer.elapsed();
	return result;
}

// -------------------- Asteroid local prediction (V1) --------------------
constexpr double AST_AU3_MU_SUN = 2.9591220828559115e-4;
constexpr double AST_ECL_EPS0 = 23.439291111 * DEG2RAD;

struct AsteroidElements
{
	double epochJd = 0.0;
	double a = 2.5;
	double e = 0.0;
	double iDeg = 0.0;
	double nodeDeg = 0.0;
	double argPeriDeg = 0.0;
	double meanAnomalyDeg = 0.0;
	double meanMotionDegPerDay = 0.25;
};

struct AsteroidPackEntry
{
	QString id;
	int number = 0;
	QString name;
	QString designation;
	QString label;
	double h = 15.0;
	double g = 0.15;
	double diameterKm = 0.0;
	bool diameterKnown = false;
	QString diameterSource;
	QVector<AsteroidElements> elements;
};

struct AsteroidPack
{
	bool loaded = false;
	bool attempted = false;
	QString error;
	QVector<AsteroidPackEntry> entries;
	QString sha256;
	QString revision;
	double coverageFromJd = 0.0;
	double coverageToJd = 0.0;
	double epochJdMin = 0.0;
	double epochJdMax = 0.0;
	int knownDiameterCount = 0;
	QString provider;
	QString product;
	QString version;
	QString license;
	QString attribution;
	QString notes;
};

static AsteroidPack g_asteroidPack;
static QJsonObject g_asteroidPackMeta;

struct AsteroidPlanetGrid
{
	bool ready = false;
	bool failed = false;
	bool started = false;
	double startJde = 0.0;
	double stepDays = 10.0;
	int count = 0;
	int nextTime = 0;
	QVector<Vec3d> pos;
	QVector<Vec3d> vel;
	QVector<PlanetP> planets;
};

struct AsteroidSkyGrid
{
	bool built = false;
	const QVector<StarRecord>* records = nullptr;
	int raBins = 720;
	int decBins = 360;
	QVector<int> starts;
	QVector<int> indices;

	void build(const StarIndexData& index)
	{
		if (built && records == &index.records) return;
		records = &index.records;
		const int cells = raBins * decBins;
		QVector<int> counts(cells + 1, 0);
		const int n = index.records.size();
		QVector<int> cellOf;
		cellOf.reserve(n);
		for (int i = 0; i < n; ++i)
		{
			const StarRecord& rec = index.records.at(i);
			const double raDeg = starRaRad(rec) * RAD2DEG;
			const double decDeg = clampDouble(starDecRad(rec) * RAD2DEG, -89.999, 89.999);
			int rb = static_cast<int>(std::floor(raDeg * (raBins / 360.0)));
			rb = ((rb % raBins) + raBins) % raBins;
			int db = static_cast<int>(std::floor((decDeg + 90.0) * (decBins / 180.0)));
			db = qBound(0, db, decBins - 1);
			const int cell = db * raBins + rb;
			cellOf.append(cell);
			counts[cell + 1] += 1;
		}
		for (int c = 0; c < cells; ++c) counts[c + 1] += counts[c];
		starts = counts;
		indices.resize(n);
		QVector<int> cursor = counts;
		for (int i = 0; i < n; ++i)
		{
			const int cell = cellOf.at(i);
			const int pos = cursor[cell];
			indices[pos] = i;
			cursor[cell] = pos + 1;
		}
		built = true;
	}
};

static AsteroidSkyGrid g_asteroidSkyGrid;

struct AsteroidPredictJob
{
	QString key;
	QString kind = QStringLiteral("asteroid-occultation");
	QJsonObject req;
	double fromJd = 0.0;
	double toJd = 0.0;
	double fromJde = 0.0;
	double toJde = 0.0;
	double latitude = 0.0;
	double longitude = 0.0;
	double altKm = 0.0;
	Site site;
	double magLimit = 11.0;
	double minAltitudeDeg = 10.0;
	double maxSunAltitudeDeg = -6.0;
	double maxDistanceKm = 300.0;
	double minDurationSec = 0.0;
	double minDiameterKm = 0.0;
	double minDropMag = 0.0;
	QString objectQuery;
	int totalDays = 1;
	int progressDays = 0;
	int totalObjects = 0;
	int processedObjects = 0;
	QVector<int> candidates;
	int nextCandidate = 0;
	QJsonArray events;
	QElapsedTimer timer;
	AsteroidPlanetGrid grid;
	bool skyReady = false;
	bool gridPhaseDone = false;
	double deltaTSeconds = 0.0;
};

static AsteroidPredictJob* g_asteroidPredictJob = nullptr;

void loadAsteroidPack()
{
	if (g_asteroidPack.attempted) return;
	g_asteroidPack.attempted = true;
	g_asteroidPack.epochJdMin = 0.0;
	g_asteroidPack.epochJdMax = 0.0;
	const QString path = findOccultationDataFile(QStringLiteral("asteroid-pack-v1.json"));
	if (path.isEmpty())
	{
		g_asteroidPack.error = QStringLiteral("asteroid pack not found: asteroid-pack-v1.json");
		return;
	}
	QFile file(path);
	if (!file.open(QIODevice::ReadOnly))
	{
		g_asteroidPack.error = QStringLiteral("asteroid pack cannot be opened");
		return;
	}
	QJsonParseError err;
	const QJsonDocument doc = QJsonDocument::fromJson(file.readAll(), &err);
	if (err.error != QJsonParseError::NoError || !doc.isObject())
	{
		g_asteroidPack.error = QStringLiteral("asteroid pack JSON is invalid");
		return;
	}
	const QJsonObject root = doc.object();
	if (root.value("schemaVersion").toInt(0) != 1 || root.value("kind").toString() != QLatin1String("asteroid-pack"))
	{
		g_asteroidPack.error = QStringLiteral("asteroid pack schema is unsupported");
		return;
	}
	const QJsonArray arr = root.value("entries").toArray();
	for (const QJsonValue& v : arr)
	{
		if (!v.isObject()) continue;
		const QJsonObject o = v.toObject();
		AsteroidPackEntry entry;
		entry.id = o.value("id").toString();
		entry.number = o.value("number").toInt(0);
		entry.name = o.value("name").toString();
		entry.designation = o.value("designation").toString();
		entry.label = o.value("label").toString(entry.name);
		entry.h = o.value("absoluteMagnitude").toDouble(15.0);
		entry.g = o.value("slopeParameter").toDouble(0.15);
		entry.diameterKm = o.value("diameterKm").toDouble(0.0);
		entry.diameterKnown = o.value("diameterKnown").toBool(false);
		entry.diameterSource = o.value("diameterSource").toString();
		const QJsonArray els = o.value("elements").toArray();
		for (const QJsonValue& ev : els)
		{
			if (!ev.isObject()) continue;
			const QJsonObject eo = ev.toObject();
			AsteroidElements el;
			el.epochJd = eo.value("epochJd").toDouble(0.0);
			el.a = eo.value("semiMajorAxisAu").toDouble(0.0);
			el.e = eo.value("eccentricity").toDouble(0.0);
			el.iDeg = eo.value("inclinationDeg").toDouble(0.0);
			el.nodeDeg = eo.value("ascendingNodeDeg").toDouble(0.0);
			el.argPeriDeg = eo.value("argPericenterDeg").toDouble(0.0);
			el.meanAnomalyDeg = eo.value("meanAnomalyDeg").toDouble(0.0);
			el.meanMotionDegPerDay = eo.value("meanMotionDegPerDay").toDouble(0.0);
			if (el.epochJd <= 0.0 || el.a <= 0.0 || el.e < 0.0 || el.e >= 1.0 ||
				!std::isfinite(el.a) || !std::isfinite(el.meanMotionDegPerDay))
				continue;
			entry.elements.append(el);
			g_asteroidPack.epochJdMin = g_asteroidPack.epochJdMin <= 0.0 ? el.epochJd : std::min(g_asteroidPack.epochJdMin, el.epochJd);
			g_asteroidPack.epochJdMax = std::max(g_asteroidPack.epochJdMax, el.epochJd);
		}
		if (entry.elements.isEmpty()) continue;
		if (entry.diameterKm <= 0.0 || !std::isfinite(entry.diameterKm))
		{
			if (entry.h < 90.0)
				entry.diameterKm = 1329.0 / std::sqrt(0.15) * std::pow(10.0, -entry.h / 5.0);
			else
				entry.diameterKm = 10.0;
			entry.diameterKnown = false;
		}
		if (entry.diameterKnown) g_asteroidPack.knownDiameterCount += 1;
		g_asteroidPack.entries.append(entry);
	}
	if (g_asteroidPack.entries.isEmpty())
	{
		g_asteroidPack.error = QStringLiteral("asteroid pack has no valid entries");
		return;
	}
	const QString metaName = QStringLiteral("asteroid-pack-v1.meta.json");
	const QString metaPath = findOccultationDataFile(metaName);
	if (!metaPath.isEmpty())
	{
		QFile mf(metaPath);
		if (mf.open(QIODevice::ReadOnly))
		{
			QJsonParseError metaErr;
			const QJsonDocument metaDoc = QJsonDocument::fromJson(mf.readAll(), &metaErr);
			if (metaErr.error == QJsonParseError::NoError && metaDoc.isObject())
			{
				g_asteroidPackMeta = metaDoc.object();
				g_asteroidPack.sha256 = g_asteroidPackMeta.value("sha256").toString();
				g_asteroidPack.coverageFromJd = g_asteroidPackMeta.value("coverageFromJd").toDouble(0.0);
				g_asteroidPack.coverageToJd = g_asteroidPackMeta.value("coverageToJd").toDouble(0.0);
				const QJsonObject src = g_asteroidPackMeta.value("source").toObject();
				g_asteroidPack.provider = src.value("provider").toString();
				g_asteroidPack.product = src.value("product").toString();
				g_asteroidPack.version = src.value("version").toString();
				g_asteroidPack.license = src.value("license").toString();
				g_asteroidPack.attribution = src.value("attribution").toString();
				g_asteroidPack.notes = g_asteroidPackMeta.value("notes").toString();
			}
		}
	}
	if (g_asteroidPack.version.isEmpty()) g_asteroidPack.version = QStringLiteral("asteroid-pack-v1");
	g_asteroidPack.revision = QStringLiteral("asteroid-pack-v1|%1|nbody").arg(g_asteroidPack.sha256.left(12));
	g_asteroidPack.loaded = true;
}

QJsonObject asteroidPackStatus()
{
	loadAsteroidPack();
	QJsonObject info;
	info["kind"] = QStringLiteral("asteroid-pack");
	info["file"] = QStringLiteral("asteroid-pack-v1.json");
	info["available"] = g_asteroidPack.loaded;
	if (!g_asteroidPack.loaded)
	{
		info["error"] = g_asteroidPack.error.isEmpty() ? QStringLiteral("asteroid pack unavailable") : g_asteroidPack.error;
		return info;
	}
	info["count"] = g_asteroidPack.entries.size();
	info["knownDiameterCount"] = g_asteroidPack.knownDiameterCount;
	info["estimatedDiameterCount"] = g_asteroidPack.entries.size() - g_asteroidPack.knownDiameterCount;
	info["epochJdMin"] = g_asteroidPack.epochJdMin;
	info["epochJdMax"] = g_asteroidPack.epochJdMax;
	info["coverageFromJd"] = g_asteroidPack.coverageFromJd;
	info["coverageToJd"] = g_asteroidPack.coverageToJd;
	info["sha256"] = g_asteroidPack.sha256;
	info["indexVersion"] = g_asteroidPack.version;
	info["notes"] = g_asteroidPack.notes;
	info["source"] = QJsonObject{
		{"provider", g_asteroidPack.provider},
		{"product", g_asteroidPack.product},
		{"version", g_asteroidPack.version},
		{"license", g_asteroidPack.license},
		{"attribution", g_asteroidPack.attribution}
	};
	return info;
}

const AsteroidElements& pickAsteroidElements(const AsteroidPackEntry& entry, double jd)
{
	int best = 0;
	double bestDiff = std::numeric_limits<double>::infinity();
	for (int i = 0; i < entry.elements.size(); ++i)
	{
		const double diff = std::abs(entry.elements.at(i).epochJd - jd);
		if (diff < bestDiff) { bestDiff = diff; best = i; }
	}
	return entry.elements.at(best);
}

void asteroidElementsState(const AsteroidElements& el, double jde, Vec3d& r, Vec3d& v)
{
	const double a = el.a;
	const double e = clampDouble(el.e, 0.0, 0.999999);
	const double n = std::sqrt(AST_AU3_MU_SUN / (a * a * a));
	const double M = (el.meanAnomalyDeg * DEG2RAD) + n * (jde - el.epochJd);
	double E = M;
	for (int it = 0; it < 12; ++it)
	{
		const double f = E - e * std::sin(E) - M;
		const double fp = 1.0 - e * std::cos(E);
		if (std::abs(fp) < 1e-12) break;
		const double d = f / fp;
		E -= d;
		if (std::abs(d) < 1e-13) break;
	}
	const double cosE = std::cos(E);
	const double sinE = std::sin(E);
	const double sq = std::sqrt(1.0 - e * e);
	const double xp = a * (cosE - e);
	const double yp = a * sq * sinE;
	const double edot = n / (1.0 - e * cosE);
	const double vxp = -a * sinE * edot;
	const double vyp = a * sq * cosE * edot;
	const double ci = std::cos(el.iDeg * DEG2RAD), si = std::sin(el.iDeg * DEG2RAD);
	const double cn = std::cos(el.nodeDeg * DEG2RAD), sn = std::sin(el.nodeDeg * DEG2RAD);
	const double cw = std::cos(el.argPeriDeg * DEG2RAD), sw = std::sin(el.argPeriDeg * DEG2RAD);
	const Vec3d px(cn * cw - sn * sw * ci, sn * cw + cn * sw * ci, sw * si);
	const Vec3d py(-cn * sw - sn * cw * ci, -sn * sw + cn * cw * ci, cw * si);
	r = px * xp + py * yp;
	v = px * vxp + py * vyp;
}

void asteroidGridPlanetState(const AsteroidPlanetGrid& grid, int planet, double jde, Vec3d& pos, Vec3d* velOut = nullptr)
{
	if (grid.count <= 0 || grid.planets.isEmpty()) { pos.set(0,0,0); if (velOut) velOut->set(0,0,0); return; }
	const double f = clampDouble((jde - grid.startJde) / grid.stepDays, 0.0, double(grid.count - 1));
	int i0 = static_cast<int>(std::floor(f));
	if (i0 >= grid.count - 1) i0 = grid.count - 2;
	if (i0 < 0) i0 = 0;
	const double s = f - i0;
	const int nPlanets = grid.planets.size();
	const Vec3d p0 = grid.pos.at(i0 * nPlanets + planet);
	const Vec3d p1 = grid.pos.at((i0 + 1) * nPlanets + planet);
	const Vec3d v0 = grid.vel.at(i0 * nPlanets + planet);
	const Vec3d v1 = grid.vel.at((i0 + 1) * nPlanets + planet);
	const double dt = grid.stepDays;
	const double s2 = s * s, s3 = s2 * s;
	const double h00 = 2.0 * s3 - 3.0 * s2 + 1.0;
	const double h10 = s3 - 2.0 * s2 + s;
	const double h01 = -2.0 * s3 + 3.0 * s2;
	const double h11 = s3 - s2;
	pos = p0 * h00 + v0 * (h10 * dt) + p1 * h01 + v1 * (h11 * dt);
	if (velOut)
	{
		const double dh00 = 6.0 * s2 - 6.0 * s;
		const double dh10 = 3.0 * s2 - 4.0 * s + 1.0;
		const double dh01 = -6.0 * s2 + 6.0 * s;
		const double dh11 = 3.0 * s2 - 2.0 * s;
		*velOut = (p0 * dh00 + v0 * (dh10 * dt) + p1 * dh01 + v1 * (dh11 * dt)) * (1.0 / dt);
	}
}

Vec3d asteroidAcceleration(const Vec3d& r, double jde, const AsteroidPlanetGrid& grid)
{
	const double rn = r.norm();
	Vec3d acc(0.0, 0.0, 0.0);
	if (!std::isfinite(rn) || rn < 1e-6) return acc;
	acc = r * (-AST_AU3_MU_SUN / (rn * rn * rn));
	static const double GM_RATIO[8] = {
		1.66012e-7, 2.44784e-6, 3.04043e-6, 3.22715e-7,
		9.54792e-4, 2.85886e-4, 4.36624e-5, 5.15139e-5
	};
	for (int p = 0; p < grid.planets.size() && p < 8; ++p)
	{
		Vec3d rp;
		asteroidGridPlanetState(grid, p, jde, rp, nullptr);
		const Vec3d d = rp - r;
		const double dn = d.norm();
		const double rpn = rp.norm();
		if (dn < 1e-7 || rpn < 1e-7) continue;
		const double mu = AST_AU3_MU_SUN * GM_RATIO[p];
		acc += d * (mu / (dn * dn * dn)) - rp * (mu / (rpn * rpn * rpn));
	}
	return acc;
}

void asteroidRk4Step(Vec3d& r, Vec3d& v, double t, double h, const AsteroidPlanetGrid& grid)
{
	if (std::abs(h) < 1e-9) return;
	const Vec3d k1r = v;
	const Vec3d k1v = asteroidAcceleration(r, t, grid);
	const Vec3d k2r = v + k1v * (0.5 * h);
	const Vec3d k2v = asteroidAcceleration(r + k1r * (0.5 * h), t + 0.5 * h, grid);
	const Vec3d k3r = v + k2v * (0.5 * h);
	const Vec3d k3v = asteroidAcceleration(r + k2r * (0.5 * h), t + 0.5 * h, grid);
	const Vec3d k4r = v + k3v * h;
	const Vec3d k4v = asteroidAcceleration(r + k3r * h, t + h, grid);
	r += (k1r + k2r * 2.0 + k3r * 2.0 + k4r) * (h / 6.0);
	v += (k1v + k2v * 2.0 + k3v * 2.0 + k4v) * (h / 6.0);
}

bool asteroidHermite(const QVector<Vec3d>& pos, const QVector<Vec3d>& vel, double t0, double dt, double jde,
	Vec3d& posOut, Vec3d& velOut)
{
	if (pos.size() < 2 || vel.size() != pos.size()) return false;
	const double f = (jde - t0) / dt;
	if (f < 0.0 || f > pos.size() - 1) return false;
	int i0 = static_cast<int>(std::floor(f));
	if (i0 >= pos.size() - 1) i0 = pos.size() - 2;
	if (i0 < 0) i0 = 0;
	const double s = f - i0;
	const double s2 = s * s, s3 = s2 * s;
	const double h00 = 2.0 * s3 - 3.0 * s2 + 1.0;
	const double h10 = s3 - 2.0 * s2 + s;
	const double h01 = -2.0 * s3 + 3.0 * s2;
	const double h11 = s3 - s2;
	posOut = pos.at(i0) * h00 + vel.at(i0) * (h10 * dt) + pos.at(i0 + 1) * h01 + vel.at(i0 + 1) * (h11 * dt);
	const double dh00 = 6.0 * s2 - 6.0 * s;
	const double dh10 = 3.0 * s2 - 4.0 * s + 1.0;
	const double dh01 = -6.0 * s2 + 6.0 * s;
	const double dh11 = 3.0 * s2 - 2.0 * s;
	velOut = (pos.at(i0) * dh00 + vel.at(i0) * (dh10 * dt) + pos.at(i0 + 1) * dh01 + vel.at(i0 + 1) * (dh11 * dt)) * (1.0 / dt);
	return true;
}

Vec3d asteroidGeocentricJ2000Equatorial(const AsteroidPackEntry& entry, const AsteroidElements& el,
	bool nbody, const QVector<Vec3d>& astPos, const QVector<Vec3d>& astVel, double nodeT0, double nodeDt,
	const AsteroidPlanetGrid& grid, double jd, double* rangeAuOut = nullptr)
{
	const double deltaT = 69.2; // adequate for asteroid direction/timing parity with Stellarium deltaT
	const double jde = jd + deltaT / SECONDS_PER_DAY;
	Vec3d earth(0,0,0);
	if (grid.ready) asteroidGridPlanetState(grid, 2, jde, earth, nullptr);
	else
	{
		SolarSystem* ssys = GETSTELMODULE(SolarSystem);
		PlanetP ep = ssys ? ssys->getEarth() : PlanetP();
		Vec3d ev;
		if (ep) helioState(ep, jde, earth, ev);
	}
	Vec3d ast(0,0,0), astV(0,0,0);
	double lt = 0.0;
	for (int it = 0; it < 3; ++it)
	{
		if (nbody)
		{
			Vec3d p, v;
			if (!asteroidHermite(astPos, astVel, nodeT0, nodeDt, jde - lt, p, v)) asteroidElementsState(el, jde - lt, p, v);
			ast = p;
			astV = v;
		}
		else asteroidElementsState(el, jde - lt, ast, astV);
		lt = (ast - earth).norm() * (AU_KM_VALUE / (SPEED_OF_LIGHT * SECONDS_PER_DAY));
	}
	const Vec3d geoEcl = ast - earth;
	if (rangeAuOut) *rangeAuOut = geoEcl.norm();
	const Vec3d eq(geoEcl[0], geoEcl[1] * std::cos(AST_ECL_EPS0) - geoEcl[2] * std::sin(AST_ECL_EPS0),
		geoEcl[1] * std::sin(AST_ECL_EPS0) + geoEcl[2] * std::cos(AST_ECL_EPS0));
	return normalized(eq);
}

struct AsteroidTopoEval
{
	bool valid = false;
	double sepRad = 0.0;
	double angRadiusRad = 0.0;
	double rangeKm = 0.0;
	double sepArcsec = 0.0;
	Vec3d starDir;
	Vec3d astGeoEqKm;
	Vec3d topoDir;
	Vec3d astHelio;
	Vec3d earthPos;
};

AsteroidTopoEval evaluateAsteroidTopo(const StarRecord& starRec, const AsteroidPackEntry& entry,
	const AsteroidElements& el, bool nbody, const QVector<Vec3d>& astPos, const QVector<Vec3d>& astVel,
	double nodeT0, double nodeDt, const AsteroidPlanetGrid& grid, const Site& site, double jd)
{
	AsteroidTopoEval out;
	const double jde = jd + 69.2 / SECONDS_PER_DAY;
	Vec3d earth(0,0,0), earthVel(0,0,0);
	if (grid.ready) asteroidGridPlanetState(grid, 2, jde, earth, &earthVel);
	else
	{
		SolarSystem* ssys = GETSTELMODULE(SolarSystem);
		PlanetP ep = ssys ? ssys->getEarth() : PlanetP();
		if (ep) helioState(ep, jde, earth, earthVel);
	}
	Vec3d ast(0,0,0), astV(0,0,0);
	double lt = 0.0;
	for (int it = 0; it < 3; ++it)
	{
		if (nbody)
		{
			Vec3d p, v;
			if (!asteroidHermite(astPos, astVel, nodeT0, nodeDt, jde - lt, p, v)) asteroidElementsState(el, jde - lt, p, v);
			ast = p;
			astV = v;
		}
		else asteroidElementsState(el, jde - lt, ast, astV);
		lt = (ast - earth).norm() * (AU_KM_VALUE / (SPEED_OF_LIGHT * SECONDS_PER_DAY));
	}
	const Vec3d geoEcl = ast - earth;
	const Mat4d toEq = vsopToEqMatrix(jde);
	const Vec3d geoEqKm = (toEq * geoEcl) * AU_KM_VALUE;
	const Vec3d obs = observerGeocentricKm(site, jd);
	const Vec3d topo = geoEqKm - obs;
	const double rangeKm = topo.norm();
	if (!std::isfinite(rangeKm) || rangeKm <= 1.0) return out;
	const Vec3d topoDir = normalized(topo);
	const double cAuPerDay = SPEED_OF_LIGHT * SECONDS_PER_DAY / AU;
	const Vec3d aberration = (toEq * earthVel) / cAuPerDay;
	out.starDir = starDateDirectionFast(starRec, jde, aberration, toEq);
	out.astGeoEqKm = geoEqKm;
	out.topoDir = normalized(topoDir + aberration);
	out.astHelio = ast;
	out.earthPos = earth;
	out.rangeKm = rangeKm;
	out.angRadiusRad = std::asin(clampDouble((entry.diameterKm * 0.5) / rangeKm, -1.0, 1.0));
	out.sepRad = angleBetween(out.starDir, out.topoDir);
	out.sepArcsec = out.sepRad * RAD2DEG * 3600.0;
	out.valid = std::isfinite(out.sepRad);
	return out;
}

bool asteroidWgs84Intersect(const Vec3d& originKm, const Vec3d& dirUnit, double jd, Vec3d* hitKm)
{
	// Ellipsoid aligned with the mean equator/equinox of date (z = celestial pole).
	const double a = EARTH_EQ_KM;
	const double b = EARTH_EQ_KM * (1.0 - EARTH_FLATTENING);
	const double ia2 = 1.0 / (a * a);
	const double ib2 = 1.0 / (b * b);
	const Vec3d o = originKm;
	const Vec3d d = dirUnit;
	const double qa = d[0] * d[0] * ia2 + d[1] * d[1] * ia2 + d[2] * d[2] * ib2;
	const double qb = 2.0 * (o[0] * d[0] * ia2 + o[1] * d[1] * ia2 + o[2] * d[2] * ib2);
	const double qc = o[0] * o[0] * ia2 + o[1] * o[1] * ia2 + o[2] * o[2] * ib2 - 1.0;
	const double disc = qb * qb - 4.0 * qa * qc;
	if (qa <= 1e-18 || disc < 0.0) return false;
	const double sq = std::sqrt(disc);
	const double t1 = (-qb - sq) / (2.0 * qa);
	const double t2 = (-qb + sq) / (2.0 * qa);
	const double t = std::min(t1, t2) > 0.0 ? std::min(t1, t2) : std::max(t1, t2);
	if (!std::isfinite(t) || t <= 0.0) return false;
	if (hitKm) *hitKm = o + d * t;
	return true;
}

GeoPoint asteroidEcefToGeo(const Vec3d& eqKm, double jd)
{
	const double rho = std::hypot(eqKm[0], eqKm[1]);
	const double lon = std::atan2(eqKm[1], eqKm[0]) - gmstAngle(jd);
	const double e2 = 1.0 - std::pow(1.0 - EARTH_FLATTENING, 2.0);
	const double lat = std::atan2(eqKm[2], rho * (1.0 - e2));
	GeoPoint g;
	g.lat = lat * RAD2DEG;
	g.lon = wrapLon(lon * RAD2DEG);
	return g;
}

double asteroidPhaseMag(double h, double g, double rAu, double deltaAu, double phaseAngleRad)
{
	if (!std::isfinite(h) || rAu <= 0.0 || deltaAu <= 0.0) return 99.0;
	const double tanHalf = std::tan(clampDouble(phaseAngleRad, 0.0, M_PI * 0.98) * 0.5);
	const double phi1 = std::exp(-3.33 * std::pow(tanHalf, 0.63));
	const double phi2 = std::exp(-1.87 * std::pow(tanHalf, 1.22));
	const double gg = clampDouble(g, 0.0, 1.0);
	const double phase = -2.5 * std::log10(std::max(1e-12, (1.0 - gg) * phi1 + gg * phi2));
	return h + 5.0 * std::log10(rAu * deltaAu) + phase;
}

QJsonObject buildAsteroidEventJson(const AsteroidPackEntry& entry, const AsteroidElements& el, const StarRecord& starRec,
	bool nbody, const AsteroidTopoEval& minEval, const Vec3d& starDir, const Vec3d& astGeoEqKm,
	const Vec3d& astHelio, const Vec3d& earthPos, double topoRangeKm, const Site& site,
	double ingressJd, double egressJd, double greatestJd, bool inBand, double distanceToCenterKm,
	const QVector<Vec3d>& astPos, const QVector<Vec3d>& astVel, double nodeT0, double nodeDt,
	const AsteroidPlanetGrid& grid, StelCore* core, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& moon, const QString& packRevision, double epochAgeDays)
{
	QJsonObject event;
	const double jd = greatestJd;
	const double jde = jd + 69.2 / SECONDS_PER_DAY;
	const double durationSec = inBand ? std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY) : 0.0;
	const Vec3d obs = observerGeocentricKm(site, jd);
	Vec3d up, east, north;
	siteBasis(site, jd, up, east, north);
	const double targetAltDeg = directionAltRad(starDir, up) * RAD2DEG;
	const double targetAzDeg = directionAzRad(starDir, east, north) * RAD2DEG;
	const double sepRad = minEval.sepRad;
	const double sepArcsec = sepRad * RAD2DEG * 3600.0;
	const double rangeAu = topoRangeKm / AU_KM_VALUE;
	const double radiusKm = entry.diameterKm * 0.5;
	const double angDiameterArcsec = 2.0 * std::asin(clampDouble(radiusKm / topoRangeKm, -1.0, 1.0)) * RAD2DEG * 3600.0;
	// Apparent brightness from H-G and phase angle.
	double astMag = 99.0;
	if (earth)
	{
		const Vec3d rHelio = astHelio;
		const double rAu = rHelio.norm();
		const Vec3d observerHelio = earthPos;
		const Vec3d astToSun = rHelio * -1.0;
		const Vec3d astToEarth = observerHelio - rHelio;
		const double cosPhase = clampDouble(normalized(astToSun).dot(normalized(astToEarth)), -1.0, 1.0);
		const double phaseRad = std::acos(cosPhase);
		astMag = asteroidPhaseMag(entry.h, entry.g, rAu, rangeAu, phaseRad);
	}
	const double starMagVal = starMag(starRec);
	double dropMag = 0.0;
	if (astMag < 90.0 && std::isfinite(starMagVal))
	{
		const double fluxRatio = std::pow(10.0, -0.4 * (astMag - starMagVal));
		dropMag = 2.5 * std::log10(1.0 + fluxRatio);
	}
	const double sunAltDeg = sun ? horizontalAltRad(bodyGeocentricKm(core, earth, sun, jd), obs, up) * RAD2DEG : 0.0;
	const double moonAltDeg = moon ? horizontalAltRad(bodyGeocentricKm(core, earth, moon, jd), obs, up) * RAD2DEG : 0.0;
	double moonIllum = 0.0;
	if (sun && moon)
	{
		const Vec3d moonGeo = bodyGeocentricKm(core, earth, moon, jd);
		const Vec3d sunGeo = bodyGeocentricKm(core, earth, sun, jd);
		const Vec3d sunFromMoon = normalized(sunGeo - moonGeo);
		const Vec3d earthFromMoon = normalized(obs - moonGeo);
		moonIllum = (1.0 + clampDouble(sunFromMoon.dot(earthFromMoon), -1.0, 1.0)) * 0.5;
	}
	// Topocentric apparent RA/Dec of the asteroid and its rates.
	const Vec3d astTopo = astGeoEqKm - obs;
	const double astRa = std::atan2(astTopo[1], astTopo[0]) * RAD2DEG;
	const double astDec = std::asin(clampDouble(normalized(astTopo)[2], -1.0, 1.0)) * RAD2DEG;
	double raRate = 0.0, decRate = 0.0;
	{
		const double hHours = 0.5;
		const double h = hHours / 24.0;
		const AsteroidTopoEval ep = evaluateAsteroidTopo(starRec, entry, el, nbody, astPos, astVel, nodeT0, nodeDt, grid, site, jd + h);
		const AsteroidTopoEval em = evaluateAsteroidTopo(starRec, entry, el, nbody, astPos, astVel, nodeT0, nodeDt, grid, site, jd - h);
		if (ep.valid && em.valid)
		{
			const double raP = std::atan2(ep.astGeoEqKm[1], ep.astGeoEqKm[0]) * RAD2DEG;
			const double raM = std::atan2(em.astGeoEqKm[1], em.astGeoEqKm[0]) * RAD2DEG;
			double dra = raP - raM;
			while (dra > 180.0) dra -= 360.0;
			while (dra < -180.0) dra += 360.0;
			raRate = dra / (2.0 * hHours);
			const double decP = std::asin(clampDouble(normalized(ep.astGeoEqKm - observerGeocentricKm(site, jd + h))[2], -1.0, 1.0)) * RAD2DEG;
			const double decM = std::asin(clampDouble(normalized(em.astGeoEqKm - observerGeocentricKm(site, jd - h))[2], -1.0, 1.0)) * RAD2DEG;
			decRate = (decP - decM) / (2.0 * hHours);
		}
	}
	// Central chord duration and shadow band geometry (WGS84 ellipsoid intersection).
	const double relSpeedKmS = (raRate != 0.0 || decRate != 0.0)
		? (std::hypot(raRate * std::cos(astDec * DEG2RAD), decRate) * DEG2RAD * topoRangeKm / 3600.0)
		: 0.0;
	const double maxDurationSec = relSpeedKmS > 1e-6 ? (entry.diameterKm / relSpeedKmS) : 0.0;
	QJsonArray centralPath;
	QJsonArray northLimit;
	QJsonArray southLimit;
	if (nbody && grid.ready)
	{
		Vec3d earthPosJde, earthVelJde;
		asteroidGridPlanetState(grid, 2, jde, earthPosJde, &earthVelJde);
		Vec3d pole(0.0, 0.0, 1.0);
		Vec3d northDir = pole - starDir * pole.dot(starDir);
		if (northDir.norm() < 1e-6) northDir = Vec3d(1.0, 0.0, 0.0);
		northDir = normalized(northDir);
		// Sample the shadow axis around the event time; the Earth sweeps through the
		// cylinder over several minutes, so +/- 20 min is enough for typical objects.
		const int samples = 25;
		for (int i = 0; i < samples; ++i)
		{
			const double tj = jd + (i - (samples - 1) * 0.5) * (40.0 / (samples - 1)) / 1440.0;
			const double jdeT = tj + 69.2 / SECONDS_PER_DAY;
			Vec3d earthT(0,0,0);
			asteroidGridPlanetState(grid, 2, jdeT, earthT, nullptr);
			Vec3d astT(0,0,0), astVT(0,0,0);
			double lt = 0.0;
			for (int it = 0; it < 3; ++it)
			{
				if (nbody)
				{
					Vec3d p, v;
					if (!asteroidHermite(astPos, astVel, nodeT0, nodeDt, jdeT - lt, p, v)) asteroidElementsState(el, jdeT - lt, p, v);
					astT = p; astVT = v;
				}
				else asteroidElementsState(el, jdeT - lt, astT, astVT);
				lt = (astT - earthT).norm() * (AU_KM_VALUE / (SPEED_OF_LIGHT * SECONDS_PER_DAY));
			}
			const Vec3d astEq = (vsopToEqMatrix(jdeT) * (astT - earthT)) * AU_KM_VALUE;
			Vec3d hit;
			if (asteroidWgs84Intersect(astEq, starDir * -1.0, tj, &hit))
			{
				const GeoPoint g = asteroidEcefToGeo(hit, tj);
				QJsonArray pt;
				pt.append(g.lat);
				pt.append(g.lon);
				centralPath.append(pt);
			}
			Vec3d hitN, hitS;
			if (asteroidWgs84Intersect(astEq + northDir * radiusKm, starDir * -1.0, tj, &hitN))
			{
				const GeoPoint g = asteroidEcefToGeo(hitN, tj);
				QJsonArray pt;
				pt.append(g.lat);
				pt.append(g.lon);
				northLimit.append(pt);
			}
			if (asteroidWgs84Intersect(astEq - northDir * radiusKm, starDir * -1.0, tj, &hitS))
			{
				const GeoPoint g = asteroidEcefToGeo(hitS, tj);
				QJsonArray pt;
				pt.append(g.lat);
				pt.append(g.lon);
				southLimit.append(pt);
			}
		}
	}
	// Contact position angle and cusp-like angle at disappearance.
	const double contactPa = positionAngleDeg(minEval.topoDir, starDir);
	const double relSep = std::max(0.0, sepRad);
	const double cuspAngle = std::acos(clampDouble(relSep / std::max(1e-12, minEval.angRadiusRad), -1.0, 1.0)) * RAD2DEG;
	const QString starName = starDisplayName(starRec);
	const double jdRounded = roundJdToSecond(jd);
	const QString id = QStringLiteral("occl:asteroid-occultation:") + slugKey(starName) + QStringLiteral(":") +
		(entry.number > 0 ? QString::number(entry.number) : slugKey(entry.id)) + QStringLiteral(":") + utcToken(jdRounded);
	QString confidence = QStringLiteral("low");
	if (!nbody) confidence = epochAgeDays > 1500.0 ? QStringLiteral("stale") : QStringLiteral("low");
	else if (epochAgeDays <= 365.0) confidence = entry.diameterKnown ? QStringLiteral("medium") : QStringLiteral("low");
	else if (epochAgeDays <= 1095.0) confidence = QStringLiteral("low");
	else confidence = QStringLiteral("stale");

	event["id"] = id;
	event["kind"] = QStringLiteral("asteroid-occultation");
	event["source"] = QStringLiteral("local");
	event["subtype"] = QStringLiteral("asteroid");
	event["jd"] = jdRounded;
	event["greatestJdUTC"] = greatestJd;
	event["maxJd"] = greatestJd;
	if (inBand)
	{
		event["ingressJd"] = ingressJd;
		event["egressJd"] = egressJd;
	}
	event["durationSec"] = durationSec;
	event["localDurationSec"] = durationSec;
	event["maxDurationSec"] = maxDurationSec;
	event["separationArcsec"] = sepArcsec;
	event["target"] = starName;
	event["targetId"] = (starRec.flags & 1u) ? QStringLiteral("HIP %1").arg(starRec.id)
		: QStringLiteral("Gaia DR3 %1").arg(starRec.id);
	const double targetRaDeg = starRaRad(starRec) * RAD2DEG;
	const double targetDecDeg = starDecRad(starRec) * RAD2DEG;
	event["targetRaDeg"] = targetRaDeg;
	event["targetDecDeg"] = targetDecDeg;
	event["targetMag"] = starMagVal;
	event["occulter"] = entry.label;
	event["occulterId"] = entry.number > 0 ? QString::number(entry.number) : entry.id;
	event["occulterName"] = entry.name;
	event["occulterRaDeg"] = astRa;
	event["occulterDecDeg"] = astDec;
	event["occulterRaRateDegPerHour"] = raRate;
	event["occulterDecRateDegPerHour"] = decRate;
	event["occulterDiameterKm"] = entry.diameterKm;
	event["diameterKnown"] = entry.diameterKnown;
	event["diameterSource"] = entry.diameterSource;
	event["occulterDistanceAu"] = rangeAu;
	event["occulterAngularDiameterArcsec"] = angDiameterArcsec;
	event["occulterMag"] = astMag;
	event["dropMag"] = dropMag;
	event["bandWidthKm"] = entry.diameterKm;
	event["distanceToCenterKm"] = distanceToCenterKm;
	event["inBand"] = inBand;
	event["targetAltitudeDeg"] = targetAltDeg;
	event["targetAzimuthDeg"] = targetAzDeg;
	event["sunAltitudeDeg"] = sunAltDeg;
	event["moonAltitudeDeg"] = moonAltDeg;
	event["moonIllumination"] = moonIllum;
	event["contactPaDeg"] = contactPa;
	event["cuspAngleDeg"] = cuspAngle;
	event["localVisible"] = inBand && targetAltDeg > 0.0;
	event["inBandVisible"] = inBand && targetAltDeg > 0.0;
	event["nearGraze"] = false;
	event["centralPath"] = centralPath;
	event["northLimit"] = northLimit;
	event["southLimit"] = southLimit;
	event["geometryAvailable"] = centralPath.size() >= 2;
	event["confidence"] = confidence;
	event["dataEpoch"] = QStringLiteral("asteroid-pack-v1|epoch %1|%2")
		.arg(el.epochJd, 0, 'f', 1).arg(nbody ? QStringLiteral("nbody") : QStringLiteral("kepler"));
	event["dataEpochAgeDays"] = epochAgeDays;
	event["revision"] = packRevision;
	event["note"] = QStringLiteral("equivalent circular shape; %1; %2; no sigma/Rank")
		.arg(entry.diameterKnown ? QStringLiteral("diameter from bundled source") : QStringLiteral("diameter estimated from H/albedo"))
		.arg(nbody ? QStringLiteral("Sun+planet N-body") : QStringLiteral("Kepler fallback (epoch too old)"));
	event["supportsLocalRecompute"] = true;
	QJsonObject targetObj;
	targetObj["id"] = event.value("targetId");
	targetObj["name"] = starName;
	targetObj["raDeg"] = targetRaDeg;
	targetObj["decDeg"] = targetDecDeg;
	targetObj["mag"] = starMagVal;
	event["targetObject"] = targetObj;
	QJsonObject occulterObj;
	occulterObj["id"] = event.value("occulterId");
	occulterObj["name"] = entry.label;
	occulterObj["diameterKm"] = entry.diameterKm;
	occulterObj["angularDiameterArcsec"] = angDiameterArcsec;
	occulterObj["mag"] = astMag;
	occulterObj["distanceAu"] = rangeAu;
	event["occulterObject"] = occulterObj;
	return event;
}

bool initAsteroidPredictJob(AsteroidPredictJob& job, const QJsonObject& req, StelCore* core, QString& error)
{
	job.fromJd = req.value("fromJd").toDouble();
	job.toJd = req.value("toJd").toDouble();
	job.fromJde = job.fromJd;
	job.toJde = job.toJd;
	job.latitude = req.value("latitude").toDouble();
	job.longitude = req.value("longitude").toDouble();
	job.altKm = clampDouble(req.value("altitudeM").toDouble(0.0) / 1000.0, -0.5, 20.0);
	job.site = Site{job.latitude, wrapLon(job.longitude), job.altKm};
	job.magLimit = req.value("magLimit").toDouble(10.0);
	job.minAltitudeDeg = req.value("minAltitudeDeg").toDouble(10.0);
	job.maxSunAltitudeDeg = req.value("maxSunAltitudeDeg").toDouble(-6.0);
	job.maxDistanceKm = req.value("maxDistanceKm").toDouble(300.0);
	job.minDurationSec = req.value("minDurationSec").toDouble(0.0);
	job.minDiameterKm = req.value("minDiameterKm").toDouble(0.0);
	job.minDropMag = req.value("minDropMag").toDouble(0.0);
	job.objectQuery = req.value("objectQuery").toString().trimmed();
	job.totalDays = std::max(1, static_cast<int>(std::ceil(job.toJd - job.fromJd)));
	job.events = QJsonArray();
	job.progressDays = 0;
	job.processedObjects = 0;
	job.nextCandidate = 0;
	job.skyReady = false;
	job.gridPhaseDone = false;
	loadAsteroidPack();
	if (!g_asteroidPack.loaded)
	{
		error = g_asteroidPack.error.isEmpty() ? QStringLiteral("asteroid pack unavailable") : g_asteroidPack.error;
		return false;
	}
	if (!loadStarIndex(g_skyStarIndex, QStringLiteral("sky-stars-v1.bin")))
	{
		error = g_skyStarIndex.error;
		return false;
	}
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	if (!core || !ssys) { error = QStringLiteral("solar system unavailable"); return false; }
	job.grid.planets.clear();
	static const char* names[8] = {"Mercury","Venus","Earth","Mars","Jupiter","Saturn","Uranus","Neptune"};
	for (int i = 0; i < 8; ++i)
	{
		PlanetP p = ssys->searchByEnglishName(QString::fromLatin1(names[i]));
		if (!p && i == 2) p = ssys->getEarth();
		if (!p) { error = QStringLiteral("major planet ephemeris unavailable"); return false; }
		job.grid.planets.append(p);
	}
	// Filter the pack entries by the user's object/diameter query before choosing
	// the grid range, so a handful of old objects do not force a decade grid.
	job.candidates.clear();
	const QString queryLower = job.objectQuery.toLower();
	for (int i = 0; i < g_asteroidPack.entries.size(); ++i)
	{
		const AsteroidPackEntry& entry = g_asteroidPack.entries.at(i);
		if (job.minDiameterKm > 0.0 && entry.diameterKm < job.minDiameterKm) continue;
		if (queryLower.length() > 0)
		{
			const QString hay = (entry.label + ' ' + entry.name + ' ' + entry.designation + ' ' +
				(entry.number > 0 ? QString::number(entry.number) : entry.id)).toLower();
			if (!hay.contains(queryLower)) continue;
		}
		job.candidates.append(i);
	}
	job.totalObjects = job.candidates.size();
	// Grid range covers recent epochs used by N-body; old epochs fall back to Kepler.
	double minEpoch = job.fromJde - 2.0;
	double maxEpoch = job.toJde + 2.0;
	bool anyNbody = false;
	for (int i = 0; i < job.candidates.size(); ++i)
	{
		const AsteroidPackEntry& entry = g_asteroidPack.entries.at(job.candidates.at(i));
		const AsteroidElements& el = pickAsteroidElements(entry, job.fromJd);
		const double diff = el.epochJd - job.fromJde;
		const bool useNbody = diff >= -1200.0 && diff <= 1200.0;
		if (!useNbody) continue;
		anyNbody = true;
		minEpoch = std::min(minEpoch, el.epochJd);
		maxEpoch = std::max(maxEpoch, el.epochJd);
	}
	job.grid.started = false;
	job.grid.ready = false;
	job.grid.failed = false;
	if (anyNbody)
	{
		job.grid.stepDays = 10.0;
		job.grid.startJde = minEpoch - 2.0;
		const double span = std::max(1.0, maxEpoch - job.grid.startJde);
		job.grid.count = qBound(2, static_cast<int>(std::ceil(span / job.grid.stepDays)) + 1, 400);
		job.grid.pos.resize(job.grid.count * job.grid.planets.size());
		job.grid.vel.resize(job.grid.count * job.grid.planets.size());
		job.grid.nextTime = 0;
		job.grid.started = true;
	}
	else
	{
		job.gridPhaseDone = true;
	}
	job.timer.start();
	return true;
}

bool advanceAsteroidGrid(AsteroidPredictJob& job, qint64 budgetMs)
{
	if (job.gridPhaseDone) return true;
	QElapsedTimer slice;
	slice.start();
	const int planets = job.grid.planets.size();
	while (job.grid.nextTime < job.grid.count)
	{
		const int k = job.grid.nextTime;
		const double jde = job.grid.startJde + k * job.grid.stepDays;
		for (int p = 0; p < planets; ++p)
		{
			Vec3d pos, vel;
			if (!helioState(job.grid.planets.at(p), jde, pos, vel))
			{
				job.grid.failed = true;
				job.gridPhaseDone = true;
				return false;
			}
			job.grid.pos[k * planets + p] = pos;
			job.grid.vel[k * planets + p] = vel;
		}
		++job.grid.nextTime;
		if (slice.elapsed() >= budgetMs) break;
	}
	if (job.grid.nextTime >= job.grid.count)
	{
		job.grid.ready = true;
		job.gridPhaseDone = true;
	}
	return job.gridPhaseDone;
}

QJsonObject buildAsteroidResult(const AsteroidPredictJob& job, bool pending)
{
	QJsonObject result;
	result["ok"] = !pending;
	if (pending) result["error"] = QStringLiteral("pending");
	result["kind"] = job.kind.isEmpty() ? QStringLiteral("asteroid-occultation") : job.kind;
	result["requestId"] = QStringLiteral("occ-local-%1").arg(QDateTime::currentMSecsSinceEpoch());
	result["generatedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	if (pending)
	{
		result["pending"] = true;
		result["progress"] = job.processedObjects;
		result["total"] = job.totalObjects;
		result["completed"] = 0;
		result["unit"] = QStringLiteral("objects");
		return result;
	}
	const QJsonArray sorted = sortedEventsArray(job.events);
	result["pending"] = false;
	result["events"] = sorted;
	result["count"] = sorted.size();
	result["local"] = true;
	result["networkUsed"] = false;
	result["limbModel"] = QStringLiteral("equivalent-circular");
	result["dataEpoch"] = QStringLiteral("asteroid-pack-v1|nbody");
	result["source"] = QJsonObject{
		{"provider", "local-asteroid-nbody"},
		{"product", "Stellarium local occultation predictor"},
		{"version", g_asteroidPack.version.isEmpty() ? QStringLiteral("asteroid-pack-v1|nbody") : g_asteroidPack.version + QStringLiteral("|nbody")},
		{"license", g_asteroidPack.license.isEmpty() ? QStringLiteral("bundled data terms; verify before redistribution") : g_asteroidPack.license},
		{"attribution", g_asteroidPack.attribution.isEmpty() ? QStringLiteral("ssystem_minor.ini; JPL Horizons (1-4)") : g_asteroidPack.attribution}
	};
	result["revision"] = g_asteroidPack.revision;
	result["elapsedMs"] = job.timer.elapsed();
	return result;
}

QJsonObject predictLocalAsteroid(StelCore* core, const QJsonObject& parsed)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core) { result["error"] = QStringLiteral("core unavailable"); return result; }
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	const PlanetP sun = ssys ? ssys->getSun() : PlanetP();
	const PlanetP moon = ssys ? ssys->getMoon() : PlanetP();
	const QString key = predictionCacheKey(parsed);
	if (!g_asteroidPredictJob || g_asteroidPredictJob->key != key)
	{
		delete g_asteroidPredictJob;
		g_asteroidPredictJob = new AsteroidPredictJob;
		g_asteroidPredictJob->key = key;
		g_asteroidPredictJob->kind = QStringLiteral("asteroid-occultation");
		QString initError;
		if (!initAsteroidPredictJob(*g_asteroidPredictJob, parsed, core, initError))
		{
			const QString err = initError;
			delete g_asteroidPredictJob;
			g_asteroidPredictJob = nullptr;
			result["error"] = err;
			return result;
		}
	}
	AsteroidPredictJob& job = *g_asteroidPredictJob;
	QElapsedTimer sliceTimer;
	sliceTimer.start();
	if (!job.gridPhaseDone)
	{
		const bool done = advanceAsteroidGrid(job, 40);
		if (!done)
		{
			result = buildAsteroidResult(job, true);
			return result;
		}
		if (job.grid.failed)
		{
			delete g_asteroidPredictJob;
			g_asteroidPredictJob = nullptr;
			result["error"] = QStringLiteral("planet ephemeris unavailable for asteroid integration");
			return result;
		}
	}
	if (!job.skyReady)
	{
		g_asteroidSkyGrid.build(g_skyStarIndex);
		job.skyReady = true;
	}
	while (job.nextCandidate < job.candidates.size())
	{
		const int packIndex = job.candidates.at(job.nextCandidate);
		const AsteroidPackEntry& entry = g_asteroidPack.entries.at(packIndex);
		const AsteroidElements& el = pickAsteroidElements(entry, job.fromJd);
		const double diff = el.epochJd - job.fromJde;
		bool nbody = job.grid.ready && diff >= -1200.0 && diff <= 1200.0;
		// Prepare the asteroid state trajectory over the requested window.
		QVector<Vec3d> astPos, astVel;
		const double nodeT0 = job.fromJd - 0.1;
		const double nodeDt = 0.5;
		const int nodeCount = std::max(2, static_cast<int>(std::ceil((job.toJd + 0.1 - nodeT0) / nodeDt)) + 1);
		if (nbody)
		{
			const double epochJde = el.epochJd;
			Vec3d r, v;
			asteroidElementsState(el, epochJde, r, v);
			double t = epochJde;
			// Integrate from the osculating epoch to the start of the window.
			const double startJde = nodeT0;
			while (std::abs(startJde - t) > 1e-6)
			{
				double h = startJde - t;
				const double maxStep = 5.0;
				if (std::abs(h) > maxStep) h = h > 0.0 ? maxStep : -maxStep;
				asteroidRk4Step(r, v, t, h, job.grid);
				t += h;
			}
			astPos.reserve(nodeCount);
			astVel.reserve(nodeCount);
			astPos.append(r);
			astVel.append(v);
			for (int k = 1; k < nodeCount; ++k)
			{
				asteroidRk4Step(r, v, t, nodeDt, job.grid);
				t += nodeDt;
				astPos.append(r);
				astVel.append(v);
			}
		}
		// Geocentric J2000 prefilter path nodes (light-time included).
		struct PathNode { double jd; Vec3d unit; };
		QVector<PathNode> path;
		const double pathStep = 0.25;
		const int pathCount = std::max(2, static_cast<int>(std::ceil((job.toJd - job.fromJd) / pathStep)) + 1);
		path.reserve(pathCount);
		// Star magnitude is checked below; R_ast/Δ + maxDistance/Δ + parallax gives the
		// search tube radius in degrees.
		for (int k = 0; k < pathCount; ++k)
		{
			const double jd = std::min(job.toJd, job.fromJd + k * pathStep);
			double rangeAu = 1.0;
			const Vec3d u = asteroidGeocentricJ2000Equatorial(entry, el, nbody, astPos, astVel, nodeT0, nodeDt, job.grid, jd, &rangeAu);
			PathNode node;
			node.jd = jd;
			node.unit = u;
			path.append(node);
		}
		QHash<int, double> candidateStars;
		QHash<int, double> candidateBestDist;
		for (int k = 0; k + 1 < path.size(); ++k)
		{
			const double jd0 = path.at(k).jd;
			const double jd1 = path.at(k + 1).jd;
			const Vec3d u0 = path.at(k).unit;
			const Vec3d u1 = path.at(k + 1).unit;
			if (u0.norm() < 0.5 || u1.norm() < 0.5) continue;
			const Vec3d mid = normalized(u0 + u1);
			const double raMid = std::atan2(mid[1], mid[0]);
			const double decMid = std::asin(clampDouble(mid[2], -1.0, 1.0));
			const Vec3d eastBasis(-std::sin(raMid), std::cos(raMid), 0.0);
			const Vec3d northBasis(-std::sin(decMid) * std::cos(raMid), -std::sin(decMid) * std::sin(raMid), std::cos(decMid));
			auto tangent = [&](const Vec3d& u, double& xDeg, double& yDeg) {
				const Vec3d d = u - mid * u.dot(mid);
				xDeg = d.dot(eastBasis) * RAD2DEG;
				yDeg = d.dot(northBasis) * RAD2DEG;
			};
			double ax, ay, bx, by;
			tangent(u0, ax, ay);
			tangent(u1, bx, by);
			// Approximate geocentric distance and search radius from the asteroid's
			// precomputed heliocentric state and Earth position.
			double rangeAu = 2.0;
			const double jdeMid = 0.5 * (jd0 + jd1) + 69.2 / SECONDS_PER_DAY;
			Vec3d earthPos, astState(0,0,0), astVel2(0,0,0);
			if (job.grid.ready) asteroidGridPlanetState(job.grid, 2, jdeMid, earthPos, nullptr);
			else if (earth) { Vec3d ev; helioState(earth, jdeMid, earthPos, ev); }
			double lt = 0.0;
			for (int it = 0; it < 3; ++it)
			{
				if (nbody)
				{
					Vec3d p, vv;
					if (!asteroidHermite(astPos, astVel, nodeT0, nodeDt, jdeMid - lt, p, vv)) asteroidElementsState(el, jdeMid - lt, p, vv);
					astState = p; astVel2 = vv;
				}
				else asteroidElementsState(el, jdeMid - lt, astState, astVel2);
				lt = (astState - earthPos).norm() * (AU_KM_VALUE / (SPEED_OF_LIGHT * SECONDS_PER_DAY));
			}
			rangeAu = std::max(1e-4, (astState - earthPos).norm());
			const double rangeKm = rangeAu * AU_KM_VALUE;
			const double parallaxDeg = (EARTH_EQ_KM / rangeKm) * RAD2DEG;
			const double marginDeg = std::min(2.0,
				parallaxDeg + ((entry.diameterKm * 0.5 + job.maxDistanceKm) / rangeKm) * RAD2DEG + 0.005);
			double minX = std::min(ax, bx) - marginDeg;
			double maxX = std::max(ax, bx) + marginDeg;
			double minY = std::min(ay, by) - marginDeg;
			double maxY = std::max(ay, by) + marginDeg;
			const double raCenterDeg = raMid * RAD2DEG;
			const double cosDec = std::max(0.05, std::cos(decMid));
			const double marginRaDeg = marginDeg / cosDec + 0.01;
			const double raLowDeg = raCenterDeg + minX / cosDec - marginRaDeg;
			const double raHighDeg = raCenterDeg + maxX / cosDec + marginRaDeg;
			const double decLowDeg = clampDouble(decMid * RAD2DEG + minY - marginDeg - 0.01, -90.0, 90.0);
			const double decHighDeg = clampDouble(decMid * RAD2DEG + maxY + marginDeg + 0.01, -90.0, 90.0);
			auto raToBin = [&](double deg) {
				const double wrapped = deg - 360.0 * std::floor(deg / 360.0);
				return qBound(0, static_cast<int>(std::floor(wrapped * (g_asteroidSkyGrid.raBins / 360.0))), g_asteroidSkyGrid.raBins - 1);
			};
			const int raBin0 = raToBin(raLowDeg);
			const int raBin1 = raToBin(raHighDeg);
			const int decBin0 = qBound(0, static_cast<int>(std::floor((decLowDeg + 90.0) * (g_asteroidSkyGrid.decBins / 180.0))), g_asteroidSkyGrid.decBins - 1);
			const int decBin1 = qBound(0, static_cast<int>(std::floor((decHighDeg + 90.0) * (g_asteroidSkyGrid.decBins / 180.0))), g_asteroidSkyGrid.decBins - 1);
			const QVector<StarRecord>& records = g_skyStarIndex.records;
			for (int db = decBin0; db <= decBin1; ++db)
			{
				const int raSteps = (raBin1 - raBin0 + g_asteroidSkyGrid.raBins) % g_asteroidSkyGrid.raBins;
				for (int step = 0; step <= raSteps; ++step)
				{
					const int rb = (raBin0 + step) % g_asteroidSkyGrid.raBins;
					const int cell = db * g_asteroidSkyGrid.raBins + rb;
					const int start = g_asteroidSkyGrid.starts.at(cell);
					const int end = g_asteroidSkyGrid.starts.at(cell + 1);
					for (int ii = start; ii < end; ++ii)
					{
						const int starIndex = g_asteroidSkyGrid.indices.at(ii);
						if (starIndex < 0 || starIndex >= records.size()) continue;
						const StarRecord& rec = records.at(starIndex);
						if (starMag(rec) > job.magLimit + 1e-6) continue;
						const double sra = starRaRad(rec);
						const double sdec = starDecRad(rec);
						const Vec3d starVec(std::cos(sdec) * std::cos(sra), std::cos(sdec) * std::sin(sra), std::sin(sdec));
						double sx, sy;
						tangent(starVec, sx, sy);
						const double vx = bx - ax, vy = by - ay;
						const double len2 = vx * vx + vy * vy;
						double f = 0.0;
						if (len2 > 1e-16) f = clampDouble(((sx - ax) * vx + (sy - ay) * vy) / len2, 0.0, 1.0);
						const double px = ax + f * vx, py = ay + f * vy;
						const double dist = std::hypot(sx - px, sy - py);
						if (dist > marginDeg) continue;
						const double jdApprox = jd0 + f * (jd1 - jd0);
						const auto it = candidateBestDist.find(starIndex);
						if (it == candidateBestDist.end() || dist < it.value())
						{
							candidateBestDist.insert(starIndex, dist);
							candidateStars.insert(starIndex, jdApprox);
						}
					}
				}
			}
		}
		// Exact topocentric refinement for each candidate star.
		for (auto it = candidateStars.constBegin(); it != candidateStars.constEnd(); ++it)
		{
			const int starIndex = it.key();
			if (starIndex < 0 || starIndex >= g_skyStarIndex.records.size()) continue;
			const StarRecord& rec = g_skyStarIndex.records.at(starIndex);
			if (starMag(rec) > job.magLimit + 1e-6) continue;
			const double jdApprox = it.value();
			auto evalSep = [&](double jd, AsteroidTopoEval* outPtr) -> double {
				const AsteroidTopoEval ev = evaluateAsteroidTopo(rec, entry, el, nbody, astPos, astVel, nodeT0, nodeDt, job.grid, job.site, jd);
				if (outPtr) *outPtr = ev;
				return ev.valid ? ev.sepRad : std::numeric_limits<double>::infinity();
			};
			// Estimate the geocentric relative angular velocity to set the local
			// topocentric search half-window around the prefiltered closest approach.
			const double hProbe = 120.0 / SECONDS_PER_DAY;
			const Vec3d ua = asteroidGeocentricJ2000Equatorial(entry, el, nbody, astPos, astVel, nodeT0, nodeDt, job.grid, jdApprox + hProbe);
			const Vec3d ub = asteroidGeocentricJ2000Equatorial(entry, el, nbody, astPos, astVel, nodeT0, nodeDt, job.grid, jdApprox - hProbe);
			const double probeSpeed = angleBetween(ua, ub) / (2.0 * hProbe); // rad/day
			const AsteroidTopoEval midEv0 = evaluateAsteroidTopo(rec, entry, el, nbody, astPos, astVel, nodeT0, nodeDt, job.grid, job.site, jdApprox);
			const double rangeKm = midEv0.valid ? midEv0.rangeKm : 3e8;
			const double parallaxRad = EARTH_EQ_KM / std::max(1e6, rangeKm);
			const double allowedRad = std::asin(clampDouble((entry.diameterKm * 0.5 + job.maxDistanceKm) / std::max(1e6, rangeKm), -0.99, 0.99));
			const double marginRad = allowedRad + parallaxRad + 1.0 * ARCSEC2RAD;
			double halfWindowDays = probeSpeed > 1e-12 ? marginRad / probeSpeed : 0.25;
			halfWindowDays = clampDouble(halfWindowDays * 1.6, 120.0 / SECONDS_PER_DAY, 1.0);
			const double tStart = clampDouble(jdApprox - halfWindowDays, job.fromJd - 0.01, job.toJd + 0.01);
			const double tEnd = clampDouble(jdApprox + halfWindowDays, job.fromJd - 0.01, job.toJd + 0.01);
			const int samples = 49;
			double bestSep = std::numeric_limits<double>::infinity();
			double bestJd = jdApprox;
			AsteroidTopoEval bestEval;
			double prevSep = std::numeric_limits<double>::infinity();
			double prevJd = tStart;
			for (int si = 0; si < samples; ++si)
			{
				const double jdS = tStart + (tEnd - tStart) * (double(si) / (samples - 1));
				const double sep = evalSep(jdS, nullptr);
				if (sep < bestSep)
				{
					bestSep = sep;
					bestJd = jdS;
					evalSep(jdS, &bestEval);
				}
				if (si > 0 && si < samples - 1)
				{
					const double nextSep = evalSep(tStart + (tEnd - tStart) * (double(si + 1) / (samples - 1)), nullptr);
					if (sep <= prevSep && sep <= nextSep)
					{
						// Golden-section refinement around this local minimum.
						double lo = prevJd;
						double hi = tStart + (tEnd - tStart) * (double(si + 1) / (samples - 1));
						const double gr = 0.6180339887498949;
						double x1 = hi - gr * (hi - lo);
						double x2 = lo + gr * (hi - lo);
						double f1 = evalSep(x1, nullptr);
						double f2 = evalSep(x2, nullptr);
						for (int iter = 0; iter < 42; ++iter)
						{
							if (f1 < f2)
							{
								hi = x2; x2 = x1; f2 = f1;
								x1 = hi - gr * (hi - lo);
								f1 = evalSep(x1, nullptr);
							}
							else
							{
								lo = x1; x1 = x2; f1 = f2;
								x2 = lo + gr * (hi - lo);
								f2 = evalSep(x2, nullptr);
							}
							if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
						}
						const double jdMin = 0.5 * (lo + hi);
						const double sepMin = evalSep(jdMin, nullptr);
						if (sepMin < bestSep)
						{
							bestSep = sepMin;
							bestJd = jdMin;
							evalSep(jdMin, &bestEval);
						}
					}
				}
				prevSep = sep;
				prevJd = jdS;
			}
			if (!bestEval.valid) continue;
			if (bestSep > allowedRad) continue;
			if (bestJd < job.fromJd || bestJd > job.toJd) continue;
			const double eventRangeKm = std::isfinite(bestEval.rangeKm) && bestEval.rangeKm > 1.0 ? bestEval.rangeKm : rangeKm;
			const double distanceKm = bestSep * eventRangeKm;
			const bool inBand = bestSep <= bestEval.angRadiusRad;
			// Apply local server-side filters before constructing the full event.
			if (!inBand && job.minDurationSec > 0.001) continue;
			double ingressJd = bestJd;
			double egressJd = bestJd;
			double durationSec = 0.0;
			if (inBand)
			{
				const double radius = bestEval.angRadiusRad;
				auto findRoot = [&](double dir) -> double {
					double reach = 0.0;
					const double maxReach = 3600.0 / SECONDS_PER_DAY;
					double step = 1.0 / SECONDS_PER_DAY;
					double lastInside = bestJd;
					double firstOutside = 0.0;
					bool found = false;
					while (reach < maxReach)
					{
						reach += step;
						const double tj = bestJd + dir * reach;
						const double sep = evalSep(tj, nullptr);
						if (sep > radius)
						{
							firstOutside = tj;
							found = true;
							break;
						}
						lastInside = tj;
						step = std::min(step * 1.5, 120.0 / SECONDS_PER_DAY);
					}
					if (!found) return bestJd + dir * maxReach;
					double lo = lastInside, hi = firstOutside;
					for (int iter = 0; iter < 32; ++iter)
					{
						const double mid = 0.5 * (lo + hi);
						const double sep = evalSep(mid, nullptr);
						if (sep < radius) lo = mid; else hi = mid;
						if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
					}
					return 0.5 * (lo + hi);
				};
				ingressJd = findRoot(-1.0);
				egressJd = findRoot(1.0);
				durationSec = std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY);
				if (job.minDurationSec > 0.0 && durationSec + 1e-6 < job.minDurationSec) continue;
			}
			const double sepArcsec = bestSep * RAD2DEG * 3600.0;
			Q_UNUSED(sepArcsec);
			const double epochAgeDays = std::abs(bestJd - el.epochJd);
			const QJsonObject event = buildAsteroidEventJson(entry, el, rec, nbody, bestEval, bestEval.starDir,
				bestEval.astGeoEqKm, bestEval.astHelio, bestEval.earthPos, eventRangeKm, job.site,
				ingressJd, egressJd, bestJd, inBand, distanceKm, astPos, astVel, nodeT0, nodeDt, job.grid,
				core, earth, sun, moon, g_asteroidPack.revision, epochAgeDays);
			if (event.isEmpty()) continue;
			const double targetAlt = event.value("targetAltitudeDeg").toDouble(-90.0);
			const double sunAlt = event.value("sunAltitudeDeg").toDouble(90.0);
			const double dropMag = event.value("dropMag").toDouble(0.0);
			if (targetAlt + 1e-6 < job.minAltitudeDeg) continue;
			if (job.maxSunAltitudeDeg < 89.0 && sunAlt > job.maxSunAltitudeDeg + 1e-6) continue;
			if (dropMag + 1e-6 < job.minDropMag) continue;
			if (!inBand && distanceKm > job.maxDistanceKm + 1e-6) continue;
			job.events.append(event);
		}
		++job.nextCandidate;
		++job.processedObjects;
		job.progressDays = job.totalDays > 0 && job.totalObjects > 0
			? static_cast<int>(std::ceil(double(job.processedObjects) * job.totalDays / job.totalObjects)) : 0;
		if (sliceTimer.elapsed() >= 45 && job.processedObjects >= 1) break;
	}
	if (job.nextCandidate >= job.candidates.size())
	{
		const QJsonObject finalResult = buildAsteroidResult(job, false);
		g_lastLocalPredictions[QStringLiteral("asteroid-occultation")] = finalResult;
		delete g_asteroidPredictJob;
		g_asteroidPredictJob = nullptr;
		return finalResult;
	}
	return buildAsteroidResult(job, true);
}

// -------------------- Lunar planet occultation prediction --------------------
struct PlanetLunarSpec
{
	const char* key;
	const char* name;
	double mag;
};

static const PlanetLunarSpec kPlanetLunarSpecs[] = {
	{"mercury", "Mercury", -0.4},
	{"venus", "Venus", -4.4},
	{"mars", "Mars", -1.5},
	{"jupiter", "Jupiter", -2.2},
	{"saturn", "Saturn", 0.5},
	{"uranus", "Uranus", 5.7},
	{"neptune", "Neptune", 7.8}
};

struct LunarPlanetTarget
{
	QString key;
	QString name;
	double mag = 0.0;
	TargetEphemeris ephem;
};

struct LunarPlanetState
{
	double prevJd = 0.0;
	double prevF = 0.0;
	bool havePrev = false;
	bool inside = false;
	double ingressJd = 0.0;
	double minF = std::numeric_limits<double>::infinity();
	double minJd = 0.0;
	double minSep = 0.0;
	bool grazeReported = false;
};

struct LunarPlanetPredictJob
{
	QString key;
	QString kind = QStringLiteral("lunar-planet-occultation");
	double fromJd = 0.0;
	double toJd = 0.0;
	double latitude = 0.0;
	double longitude = 0.0;
	double altKm = 0.0;
	double magLimit = 10.0;
	double minAltitudeDeg = 10.0;
	double maxSunAltitudeDeg = -6.0;
	Site site;
	double stepDays = PREDICT_STEP_SECONDS / SECONDS_PER_DAY;
	int totalSteps = 1;
	int nextStep = 0;
	int progressDays = 0;
	int totalDays = 1;
	TargetEphemeris moonEphem;
	QVector<LunarPlanetTarget> targets;
	QVector<LunarPlanetState> states;
	QJsonArray events;
	bool done = false;
	QElapsedTimer timer;
};

static LunarPlanetPredictJob* g_lunarPlanetPredictJob = nullptr;

struct LunarPlanetEval
{
	bool valid = false;
	double sepRad = 0.0;
	double moonRadiusRad = 0.0;
	double planetRadiusRad = 0.0;
	Vec3d moonTopo;
	Vec3d planetTopo;
	Vec3d planetDir;
};

LunarPlanetEval evaluateLunarPlanet(const LunarPlanetPredictJob& job, const LunarPlanetTarget& target, double jd)
{
	LunarPlanetEval out;
	if (!job.moonEphem.valid || !target.ephem.valid) return out;
	const Vec3d moonGeo = job.moonEphem.at(jd);
	const Vec3d planetGeo = target.ephem.at(jd);
	const Vec3d obs = observerGeocentricKm(job.site, jd);
	out.moonTopo = moonGeo - obs;
	out.planetTopo = planetGeo - obs;
	const double moonDist = out.moonTopo.norm();
	const double planetDist = out.planetTopo.norm();
	if (!std::isfinite(moonDist) || moonDist <= 1.0 || !std::isfinite(planetDist) || planetDist <= 1.0) return out;
	out.moonRadiusRad = std::asin(clampDouble(job.moonEphem.radiusKm / moonDist, -1.0, 1.0));
	out.planetRadiusRad = std::asin(clampDouble(target.ephem.radiusKm / planetDist, -1.0, 1.0));
	out.planetDir = normalized(out.planetTopo);
	out.sepRad = angleBetween(normalized(out.moonTopo), out.planetDir);
	if (!std::isfinite(out.sepRad)) return out;
	out.valid = true;
	return out;
}

QJsonObject buildLunarPlanetPredictionEvent(const LunarPlanetPredictJob& job, int targetIndex,
	double ingressJd, double egressJd, double greatestJd, double minSepRad, bool nearGraze,
	StelCore* core, const PlanetP& earth, const PlanetP& sun)
{
	QJsonObject event;
	if (targetIndex < 0 || targetIndex >= job.targets.size()) return event;
	const LunarPlanetTarget& target = job.targets.at(targetIndex);
	const double jd = greatestJd;
	const double jde = jd + core->computeDeltaT(jd) / SECONDS_PER_DAY;
	const Vec3d moonGeo = job.moonEphem.at(jd);
	const Vec3d planetGeo = target.ephem.at(jd);
	const Vec3d obs = observerGeocentricKm(job.site, jd);
	const Vec3d moonTopo = moonGeo - obs;
	const Vec3d planetTopo = planetGeo - obs;
	const double moonDist = moonTopo.norm();
	const double planetDist = planetTopo.norm();
	if (!std::isfinite(moonDist) || moonDist <= 1.0 || !std::isfinite(planetDist) || planetDist <= 1.0)
		return event;
	const Vec3d moonDir = normalized(moonTopo);
	const Vec3d planetDir = normalized(planetTopo);
	const Vec3d sunGeo = sun ? bodyGeocentricKm(core, earth, sun, jd) : Vec3d(0.0, 0.0, 0.0);
	Vec3d up(0.0, 0.0, 1.0), east(0.0, 1.0, 0.0), north(1.0, 0.0, 0.0);
	siteBasis(job.site, jd, up, east, north);
	const double targetAltDeg = directionAltRad(planetDir, up) * RAD2DEG;
	const double targetAzDeg = directionAzRad(planetDir, east, north) * RAD2DEG;
	const double moonAltDeg = horizontalAltRad(moonGeo, obs, up) * RAD2DEG;
	const double sunAltDeg = sun ? horizontalAltRad(sunGeo, obs, up) * RAD2DEG : 0.0;
	if (targetAltDeg < job.minAltitudeDeg - 1e-6) return event;
	if (job.maxSunAltitudeDeg < 89.0 && sunAltDeg > job.maxSunAltitudeDeg + 1e-6) return event;
	if (target.mag > job.magLimit + 1e-6) return event;

	const double moonAngDiameterArcsec = 2.0 * std::asin(clampDouble(job.moonEphem.radiusKm / moonDist, -1.0, 1.0)) * RAD2DEG * 3600.0;
	const double planetAngDiameterArcsec = 2.0 * std::asin(clampDouble(target.ephem.radiusKm / planetDist, -1.0, 1.0)) * RAD2DEG * 3600.0;
	double moonIllumination = 0.0;
	double moonElongationDeg = 0.0;
	if (sun)
	{
		const Vec3d sunFromMoon = normalized(sunGeo - moonGeo);
		const Vec3d earthFromMoon = normalized(obs - moonGeo);
		moonIllumination = (1.0 + clampDouble(sunFromMoon.dot(earthFromMoon), -1.0, 1.0)) * 0.5;
		moonElongationDeg = angleBetween(moonTopo, sunGeo - obs) * RAD2DEG;
	}
	const double sepRad = std::max(0.0, minSepRad);
	const double moonRadiusRad = std::asin(clampDouble(job.moonEphem.radiusKm / moonDist, -1.0, 1.0));
	const double contactPa = positionAngleDeg(moonDir, planetDir);
	const double cuspAngle = std::acos(clampDouble(sepRad / std::max(1e-9, moonRadiusRad), -1.0, 1.0)) * RAD2DEG;
	const double durationSec = std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY);
	const double jdRounded = roundJdToSecond(jd);
	const QString id = QStringLiteral("occl:lunar-planet-occultation:") + slugKey(target.key) +
		QStringLiteral(":moon:") + utcToken(jdRounded);
	const double planetRaDeg = std::atan2(planetDir[1], planetDir[0]) * RAD2DEG;
	const double planetDecDeg = std::asin(clampDouble(planetDir[2], -1.0, 1.0)) * RAD2DEG;
	const QString confidence = nearGraze ? QStringLiteral("low")
		: (targetAltDeg < 15.0 ? QStringLiteral("medium") : QStringLiteral("high"));
	const Vec3d moonUnit = normalized(moonGeo);
	const double moonRa = std::atan2(moonUnit[1], moonUnit[0]);
	const double moonDec = std::asin(clampDouble(moonUnit[2], -1.0, 1.0));
	double subLunarLonDeg = (moonRa - gmstAngle(jd)) * RAD2DEG;
	while (subLunarLonDeg > 180.0) subLunarLonDeg -= 360.0;
	while (subLunarLonDeg < -180.0) subLunarLonDeg += 360.0;

	event["id"] = id;
	event["kind"] = QStringLiteral("lunar-planet-occultation");
	event["source"] = QStringLiteral("local");
	event["subtype"] = QStringLiteral("planet");
	event["jd"] = jdRounded;
	event["greatestJdUTC"] = greatestJd;
	event["maxJd"] = greatestJd;
	event["ingressJd"] = ingressJd;
	event["egressJd"] = egressJd;
	event["durationSec"] = durationSec;
	event["localDurationSec"] = durationSec;
	event["separationArcsec"] = sepRad * RAD2DEG * 3600.0;
	event["separationDeg"] = sepRad * RAD2DEG;
	event["target"] = target.name;
	event["targetId"] = QStringLiteral("planet:") + target.key;
	event["targetRaDeg"] = planetRaDeg;
	event["targetDecDeg"] = planetDecDeg;
	event["targetMag"] = target.mag;
	event["targetAngularDiameterArcsec"] = planetAngDiameterArcsec;
	event["occulter"] = QStringLiteral("Moon");
	event["occulterId"] = QStringLiteral("moon");
	event["occulterAngularDiameterArcsec"] = moonAngDiameterArcsec;
	event["occulterDistanceAu"] = moonDist / AU_KM_VALUE;
	event["targetAltitudeDeg"] = targetAltDeg;
	event["targetAzimuthDeg"] = targetAzDeg;
	event["moonAltitudeDeg"] = moonAltDeg;
	event["sunAltitudeDeg"] = sunAltDeg;
	event["moonIllumination"] = moonIllumination;
	event["moonElongationDeg"] = moonElongationDeg;
	event["subLunarLatDeg"] = moonDec * RAD2DEG;
	event["subLunarLonDeg"] = subLunarLonDeg;
	event["contactPaDeg"] = contactPa;
	event["cuspAngleDeg"] = cuspAngle;
	event["nearGraze"] = nearGraze;
	event["grazeCandidate"] = nearGraze;
	event["localVisible"] = targetAltDeg > 0.0;
	event["confidence"] = confidence;
	event["dataEpoch"] = QStringLiteral("ELP2000-82B moon + VSOP87 planets / mean-limb");
	event["revision"] = QStringLiteral("lunar-planet-v1|elp82|mean-limb");
	event["note"] = nearGraze
		? QStringLiteral("lunar mean limb; planet near-graze candidate")
		: QStringLiteral("lunar mean limb; planet occultation (external contacts)");
	event["supportsLocalRecompute"] = true;
	event["geometryAvailable"] = false;
	QJsonObject targetObj;
	targetObj["id"] = event.value("targetId");
	targetObj["name"] = target.name;
	targetObj["raDeg"] = planetRaDeg;
	targetObj["decDeg"] = planetDecDeg;
	targetObj["mag"] = target.mag;
	event["targetObject"] = targetObj;
	QJsonObject occulterObj;
	occulterObj["id"] = QStringLiteral("moon");
	occulterObj["name"] = QStringLiteral("Moon");
	occulterObj["angularDiameterArcsec"] = moonAngDiameterArcsec;
	event["occulterObject"] = occulterObj;
	return event;
}

void finalizeLunarPlanetGraze(LunarPlanetPredictJob& job, int targetIndex, const LunarPlanetState& state,
	StelCore* core, const PlanetP& earth, const PlanetP& sun)
{
	if (state.inside || state.grazeReported || !std::isfinite(state.minF)) return;
	if (state.minF <= 0.0 || state.minF > LUNAR_GRAZE_TOLERANCE_RAD || state.minJd <= 0.0) return;
	const QJsonObject event = buildLunarPlanetPredictionEvent(job, targetIndex, state.minJd, state.minJd,
		state.minJd, state.minSep, true, core, earth, sun);
	if (!event.isEmpty()) job.events.append(event);
}

void processLunarPlanetStep(LunarPlanetPredictJob& job, double jd, StelCore* core, const PlanetP& earth, const PlanetP& sun)
{
	if (!job.moonEphem.valid || job.targets.isEmpty()) return;
	for (int ti = 0; ti < job.targets.size(); ++ti)
	{
		const LunarPlanetTarget& target = job.targets.at(ti);
		const LunarPlanetEval eval = evaluateLunarPlanet(job, target, jd);
		if (!eval.valid) continue;
		const double f = eval.sepRad - (eval.moonRadiusRad + eval.planetRadiusRad);
		LunarPlanetState& st = job.states[ti];
		if (!st.havePrev || jd - st.prevJd > job.stepDays * 3.5)
		{
			if (st.havePrev) finalizeLunarPlanetGraze(job, ti, st, core, earth, sun);
			st = LunarPlanetState();
			st.havePrev = true;
			st.prevJd = jd;
			st.prevF = f;
			st.minF = f;
			st.minJd = jd;
			st.minSep = eval.sepRad;
			if (f < 0.0)
			{
				st.inside = true;
				st.ingressJd = jd;
			}
			continue;
		}
		if (f < st.minF)
		{
			st.minF = f;
			st.minJd = jd;
			st.minSep = eval.sepRad;
		}
		if (st.prevF >= 0.0 && f < 0.0)
		{
			double lo = st.prevJd, hi = jd;
			for (int it = 0; it < 32; ++it)
			{
				const double mid = 0.5 * (lo + hi);
				const LunarPlanetEval e = evaluateLunarPlanet(job, target, mid);
				if (!e.valid) break;
				if (e.sepRad - (e.moonRadiusRad + e.planetRadiusRad) < 0.0) hi = mid;
				else lo = mid;
				if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
			}
			st.ingressJd = 0.5 * (lo + hi);
			st.inside = true;
		}
		else if (st.prevF < 0.0 && f >= 0.0)
		{
			if (st.inside)
			{
				double lo = st.prevJd, hi = jd;
				for (int it = 0; it < 32; ++it)
				{
					const double mid = 0.5 * (lo + hi);
					const LunarPlanetEval e = evaluateLunarPlanet(job, target, mid);
					if (!e.valid) break;
					if (e.sepRad - (e.moonRadiusRad + e.planetRadiusRad) < 0.0) lo = mid;
					else hi = mid;
					if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
				}
				const double egress = 0.5 * (lo + hi);
				const double greatest = st.minJd > 0.0 ? st.minJd : 0.5 * (st.ingressJd + egress);
				const double minSep = st.minSep > 0.0 ? st.minSep : std::max(0.0, eval.sepRad - (eval.moonRadiusRad + eval.planetRadiusRad));
				const bool nearGraze = st.minF >= -LUNAR_GRAZE_TOLERANCE_RAD;
				const QJsonObject event = buildLunarPlanetPredictionEvent(job, ti,
					st.ingressJd, egress, greatest, minSep, nearGraze, core, earth, sun);
				if (!event.isEmpty()) job.events.append(event);
				st.inside = false;
				st.ingressJd = 0.0;
				st.minF = std::numeric_limits<double>::infinity();
				st.minJd = 0.0;
				st.minSep = 0.0;
				st.grazeReported = false;
			}
		}
		else if (!st.inside && st.minF > 0.0 && st.minF <= LUNAR_GRAZE_TOLERANCE_RAD && st.prevF < f)
		{
			if (!st.grazeReported)
			{
				const QJsonObject event = buildLunarPlanetPredictionEvent(job, ti,
					st.minJd, st.minJd, st.minJd, st.minSep, true, core, earth, sun);
				if (!event.isEmpty())
				{
					job.events.append(event);
					st.grazeReported = true;
				}
			}
		}
		st.prevJd = jd;
		st.prevF = f;
	}
}

bool initLunarPlanetPredictJob(LunarPlanetPredictJob& job, const QJsonObject& req, StelCore* core,
	const PlanetP& earth, QString& error)
{
	job.key = predictionCacheKey(req);
	job.kind = QStringLiteral("lunar-planet-occultation");
	job.fromJd = req.value("fromJd").toDouble();
	job.toJd = req.value("toJd").toDouble();
	job.latitude = req.value("latitude").toDouble();
	job.longitude = req.value("longitude").toDouble();
	job.altKm = clampDouble(req.value("altitudeM").toDouble() / 1000.0, -0.5, 20.0);
	job.magLimit = req.value("magLimit").toDouble();
	job.minAltitudeDeg = req.value("minAltitudeDeg").toDouble();
	job.maxSunAltitudeDeg = req.value("maxSunAltitudeDeg").toDouble();
	job.site = Site{job.latitude, wrapLon(job.longitude), job.altKm};
	if (!earth) { error = QStringLiteral("Earth ephemeris unavailable"); return false; }
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP moon = ssys ? ssys->getMoon() : PlanetP();
	if (!moon) { error = QStringLiteral("lunar ephemeris unavailable"); return false; }
	job.moonEphem = buildLunarEphemerisFast(moon, core, job.fromJd - 0.01, job.toJd + 0.01, PREDICT_STEP_SECONDS);
	if (!job.moonEphem.valid)
	{
		error = QStringLiteral("lunar ephemeris unavailable");
		return false;
	}
	job.targets.clear();
	for (const PlanetLunarSpec& spec : kPlanetLunarSpecs)
	{
		const QString key = QString::fromLatin1(spec.key);
		TargetEphemeris ephem = buildTargetEphemeris(core, earth, key, job.fromJd - 0.01, job.toJd + 0.01, 600.0);
		if (!ephem.valid || !std::isfinite(ephem.radiusKm) || ephem.radiusKm <= 0.0) continue;
		LunarPlanetTarget target;
		target.key = key;
		target.name = QString::fromLatin1(spec.name);
		target.mag = spec.mag;
		target.ephem = ephem;
		job.targets.append(target);
	}
	if (job.targets.isEmpty())
	{
		error = QStringLiteral("planet ephemerides unavailable");
		return false;
	}
	job.states.resize(job.targets.size());
	job.stepDays = PREDICT_STEP_SECONDS / SECONDS_PER_DAY;
	job.totalSteps = std::max(2, static_cast<int>(std::ceil((job.toJd - job.fromJd) / job.stepDays)) + 1);
	job.totalDays = std::max(1, static_cast<int>(std::ceil(job.toJd - job.fromJd)));
	job.nextStep = 0;
	job.progressDays = 0;
	job.done = false;
	job.events = QJsonArray();
	job.timer.start();
	return true;
}

QJsonObject buildLunarPlanetResult(const LunarPlanetPredictJob& job, bool pending)
{
	QJsonObject result;
	result["ok"] = !pending;
	if (pending) result["error"] = QStringLiteral("pending");
	result["kind"] = job.kind;
	result["requestId"] = QStringLiteral("occ-local-%1").arg(QDateTime::currentMSecsSinceEpoch());
	result["generatedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	if (pending)
	{
		result["pending"] = true;
		result["progress"] = job.progressDays;
		result["total"] = job.totalDays;
		result["completed"] = 0;
		result["unit"] = QStringLiteral("days");
		return result;
	}
	const QJsonArray sorted = sortedEventsArray(job.events);
	result["pending"] = false;
	result["events"] = sorted;
	result["count"] = sorted.size();
	result["local"] = true;
	result["networkUsed"] = false;
	result["limbModel"] = QStringLiteral("mean-limb");
	result["dataEpoch"] = QStringLiteral("ELP2000-82B moon + VSOP87 planets / mean limb");
	result["revision"] = QStringLiteral("lunar-planet-v1|elp82|mean-limb");
	result["source"] = QJsonObject{
		{"provider", "local-planet-ephemeris"},
		{"product", "Stellarium local lunar-planet occultation predictor"},
		{"version", "lunar-planet-v1|elp82|mean-limb"},
		{"license", "bundled ephemeris terms"},
		{"attribution", "ELP2000-82B; VSOP87; IAU planetary radii"}
	};
	result["elapsedMs"] = job.timer.elapsed();
	return result;
}

QJsonObject predictLocalLunarPlanets(StelCore* core, const QJsonObject& parsed)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core) { result["error"] = QStringLiteral("core unavailable"); return result; }
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	const PlanetP sun = ssys ? ssys->getSun() : PlanetP();
	if (!earth || !sun) { result["error"] = QStringLiteral("Earth ephemeris unavailable"); return result; }
	const QString key = predictionCacheKey(parsed);
	if (!g_lunarPlanetPredictJob || g_lunarPlanetPredictJob->key != key)
	{
		delete g_lunarPlanetPredictJob;
		g_lunarPlanetPredictJob = new LunarPlanetPredictJob;
		QString initError;
		if (!initLunarPlanetPredictJob(*g_lunarPlanetPredictJob, parsed, core, earth, initError))
		{
			const QString error = initError;
			delete g_lunarPlanetPredictJob;
			g_lunarPlanetPredictJob = nullptr;
			result["error"] = error;
			return result;
		}
	}
	LunarPlanetPredictJob& job = *g_lunarPlanetPredictJob;
	QElapsedTimer sliceTimer;
	sliceTimer.start();
	int processed = 0;
	while (job.nextStep < job.totalSteps)
	{
		const double jd = job.nextStep + 1 >= job.totalSteps
			? job.toJd : job.fromJd + double(job.nextStep) * job.stepDays;
		processLunarPlanetStep(job, jd, core, earth, sun);
		++job.nextStep;
		++processed;
		job.progressDays = std::min(job.totalDays, static_cast<int>(std::ceil(jd - job.fromJd)));
		if (sliceTimer.elapsed() >= 45 && processed >= 1) break;
	}
	if (job.nextStep >= job.totalSteps)
	{
		for (int i = 0; i < job.states.size(); ++i)
			finalizeLunarPlanetGraze(job, i, job.states.at(i), core, earth, sun);
		job.done = true;
		result = buildLunarPlanetResult(job, false);
		g_lastLocalPredictions[job.kind] = result;
		delete g_lunarPlanetPredictJob;
		g_lunarPlanetPredictJob = nullptr;
		return result;
	}
	return buildLunarPlanetResult(job, true);
}

// -------------------- Planet-satellite occultation prediction --------------------
struct PlanetSatSpec
{
	const char* planet;
	const char* moon;
};

static const PlanetSatSpec kPlanetSatSpecs[] = {
	{"Jupiter", "Io"}, {"Jupiter", "Europa"}, {"Jupiter", "Ganymede"}, {"Jupiter", "Callisto"},
	{"Saturn", "Mimas"}, {"Saturn", "Enceladus"}, {"Saturn", "Tethys"}, {"Saturn", "Dione"},
	{"Saturn", "Rhea"}, {"Saturn", "Titan"}, {"Saturn", "Hyperion"}, {"Saturn", "Iapetus"},
	{"Uranus", "Miranda"}, {"Uranus", "Ariel"}, {"Uranus", "Umbriel"}, {"Uranus", "Titania"}, {"Uranus", "Oberon"},
	{"Neptune", "Triton"}, {"Neptune", "Proteus"},
	{"Mars", "Phobos"}, {"Mars", "Deimos"},
	{"Pluto", "Charon"}
};

struct PlanetSatBody
{
	QString planetKey;
	QString planetName;
	QString moonKey;
	QString moonName;
	PlanetP moon;
	TargetEphemeris planetEphem;
	double planetRadiusKm = 0.0;
	double moonRadiusKm = 0.0;
	double planetMag = 0.0;
};

struct PlanetSatState
{
	double prevJd = 0.0;
	bool havePrev = false;
	bool inside = false;
	double ingressJd = 0.0;
	double minJd = 0.0;
	double minSep = 0.0;
};

struct PlanetSatPredictJob
{
	QString key;
	QString kind = QStringLiteral("planet-satellite-occultation");
	double fromJd = 0.0;
	double toJd = 0.0;
	double latitude = 0.0;
	double longitude = 0.0;
	double altKm = 0.0;
	Site site;
	double minAltitudeDeg = 10.0;
	double maxSunAltitudeDeg = -6.0;
	double minDurationSec = 0.0;
	QString objectQuery;
	double stepDays = 600.0 / SECONDS_PER_DAY;
	int totalSteps = 1;
	int nextStep = 0;
	int progressDays = 0;
	int totalDays = 1;
	QVector<PlanetSatBody> bodies;
	QVector<PlanetSatState> states;
	QJsonArray events;
	QElapsedTimer timer;
};

static PlanetSatPredictJob* g_planetSatPredictJob = nullptr;

double planetSatPlanetMagnitude(const QString& planetName)
{
	if (planetName == QLatin1String("Jupiter")) return -2.2;
	if (planetName == QLatin1String("Saturn")) return 0.5;
	if (planetName == QLatin1String("Uranus")) return 5.7;
	if (planetName == QLatin1String("Neptune")) return 7.8;
	if (planetName == QLatin1String("Mars")) return -1.5;
	if (planetName == QLatin1String("Pluto")) return 14.5;
	return 0.0;
}

struct PlanetSatEval
{
	bool valid = false;
	bool behind = false;
	double sepRad = 0.0;
	double planetRadiusRad = 0.0;
	double moonRadiusRad = 0.0;
	Vec3d planetGeo;
	Vec3d satGeo;
	Vec3d planetTopo;
	Vec3d satTopo;
	Vec3d planetDir;
	Vec3d satDir;
};

PlanetSatEval evaluatePlanetSat(StelCore* core, const PlanetSatPredictJob& job, const PlanetSatBody& body, double jd)
{
	PlanetSatEval out;
	if (!core || !body.moon || !body.planetEphem.valid) return out;
	const double jde = jd + core->computeDeltaT(jd) / SECONDS_PER_DAY;
	const Vec3d planetGeo = body.planetEphem.at(jd);
	const double planetDistGeo = planetGeo.norm();
	if (!std::isfinite(planetDistGeo) || planetDistGeo <= 1.0) return out;
	const double ltDays = planetDistGeo / (SPEED_OF_LIGHT * SECONDS_PER_DAY);
	const double emitJde = jde - ltDays;
	Vec3d relEcl(0.0, 0.0, 0.0), relVel(0.0, 0.0, 0.0);
	body.moon->computePosition(emitJde, relEcl, relVel);
	if (!std::isfinite(relEcl[0]) || !std::isfinite(relEcl[1]) || !std::isfinite(relEcl[2])) return out;
	const Vec3d relEqKm = (vsopToEqMatrix(emitJde) * relEcl) * AU;
	const Vec3d obs = observerGeocentricKm(job.site, jd);
	out.planetGeo = planetGeo;
	out.satGeo = planetGeo + relEqKm;
	out.planetTopo = planetGeo - obs;
	out.satTopo = out.satGeo - obs;
	const double planetDist = out.planetTopo.norm();
	const double satDist = out.satTopo.norm();
	if (!std::isfinite(planetDist) || planetDist <= 1.0 || !std::isfinite(satDist) || satDist <= 1.0) return out;
	out.planetDir = normalized(out.planetTopo);
	out.satDir = normalized(out.satTopo);
	out.sepRad = angleBetween(out.planetDir, out.satDir);
	if (!std::isfinite(out.sepRad)) return out;
	out.planetRadiusRad = std::asin(clampDouble(body.planetRadiusKm / planetDist, -1.0, 1.0));
	out.moonRadiusRad = std::asin(clampDouble(body.moonRadiusKm / satDist, -1.0, 1.0));
	out.behind = (out.satGeo - out.planetGeo).dot(out.planetGeo - obs) > 0.0;
	out.valid = true;
	return out;
}

QJsonObject buildPlanetSatEvent(const PlanetSatPredictJob& job, int bodyIndex, StelCore* core,
	const PlanetP& earth, const PlanetP& sun, const PlanetP& earthMoon,
	double ingressJd, double egressJd, double greatestJd, double minSepRad)
{
	QJsonObject event;
	if (bodyIndex < 0 || bodyIndex >= job.bodies.size()) return event;
	const PlanetSatBody& body = job.bodies.at(bodyIndex);
	const PlanetSatEval eval = evaluatePlanetSat(core, job, body, greatestJd);
	if (!eval.valid) return event;
	const double jd = greatestJd;
	const double planetDist = eval.planetTopo.norm();
	const double satDist = eval.satTopo.norm();
	if (!std::isfinite(planetDist) || planetDist <= 1.0 || !std::isfinite(satDist) || satDist <= 1.0) return event;
	const Vec3d obs = observerGeocentricKm(job.site, jd);
	const Vec3d sunGeo = sun ? bodyGeocentricKm(core, earth, sun, jd) : Vec3d(0.0, 0.0, 0.0);
	Vec3d up(0.0, 0.0, 1.0), east(0.0, 1.0, 0.0), north(1.0, 0.0, 0.0);
	siteBasis(job.site, jd, up, east, north);
	const double targetAltDeg = directionAltRad(eval.satDir, up) * RAD2DEG;
	const double targetAzDeg = directionAzRad(eval.satDir, east, north) * RAD2DEG;
	const double sunAltDeg = sun ? horizontalAltRad(sunGeo, obs, up) * RAD2DEG : 0.0;
	if (targetAltDeg < job.minAltitudeDeg - 1e-6) return event;
	if (job.maxSunAltitudeDeg < 89.0 && sunAltDeg > job.maxSunAltitudeDeg + 1e-6) return event;
	const double durationSec = std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY);
	if (job.minDurationSec > 0.0 && durationSec + 1e-6 < job.minDurationSec) return event;
	double moonIllumination = 0.0;
	double moonAltDeg = 0.0;
	if (sun && earthMoon)
	{
		const Vec3d moonGeo = bodyGeocentricKm(core, earth, earthMoon, jd);
		const Vec3d sunFromMoon = normalized(sunGeo - moonGeo);
		const Vec3d earthFromMoon = normalized(obs - moonGeo);
		moonIllumination = (1.0 + clampDouble(sunFromMoon.dot(earthFromMoon), -1.0, 1.0)) * 0.5;
		moonAltDeg = horizontalAltRad(moonGeo, obs, up) * RAD2DEG;
	}
	const double planetAngDiameterArcsec = 2.0 * eval.planetRadiusRad * RAD2DEG * 3600.0;
	const double moonAngDiameterArcsec = 2.0 * eval.moonRadiusRad * RAD2DEG * 3600.0;
	const double sepRad = std::max(0.0, minSepRad);
	const double jdRounded = roundJdToSecond(jd);
	const QString id = QStringLiteral("occl:planet-satellite-occultation:") + slugKey(body.moonName) +
		QStringLiteral(":") + slugKey(body.planetName) + QStringLiteral(":") + utcToken(jdRounded);
	const double satRaDeg = std::atan2(eval.satDir[1], eval.satDir[0]) * RAD2DEG;
	const double satDecDeg = std::asin(clampDouble(eval.satDir[2], -1.0, 1.0)) * RAD2DEG;
	const double contactPa = positionAngleDeg(eval.planetDir, eval.satDir);

	event["id"] = id;
	event["kind"] = QStringLiteral("planet-satellite-occultation");
	event["source"] = QStringLiteral("local");
	event["subtype"] = QStringLiteral("planet-satellite");
	event["jd"] = jdRounded;
	event["greatestJdUTC"] = greatestJd;
	event["maxJd"] = greatestJd;
	event["ingressJd"] = ingressJd;
	event["egressJd"] = egressJd;
	event["durationSec"] = durationSec;
	event["localDurationSec"] = durationSec;
	event["separationArcsec"] = sepRad * RAD2DEG * 3600.0;
	event["separationDeg"] = sepRad * RAD2DEG;
	event["target"] = body.moonName;
	event["targetId"] = QStringLiteral("moon:") + body.moonKey;
	event["targetRaDeg"] = satRaDeg;
	event["targetDecDeg"] = satDecDeg;
	event["targetAngularDiameterArcsec"] = moonAngDiameterArcsec;
	event["occulter"] = body.planetName;
	event["occulterId"] = QStringLiteral("planet:") + body.planetKey;
	event["occulterMag"] = body.planetMag;
	event["occulterAngularDiameterArcsec"] = planetAngDiameterArcsec;
	event["occulterDistanceAu"] = planetDist / AU_KM_VALUE;
	event["targetAltitudeDeg"] = targetAltDeg;
	event["targetAzimuthDeg"] = targetAzDeg;
	event["moonAltitudeDeg"] = moonAltDeg;
	event["sunAltitudeDeg"] = sunAltDeg;
	event["moonIllumination"] = moonIllumination;
	event["contactPaDeg"] = contactPa;
	event["localVisible"] = targetAltDeg > 0.0;
	event["confidence"] = durationSec >= 60.0 ? QStringLiteral("high") : QStringLiteral("medium");
	event["dataEpoch"] = QStringLiteral("planet-satellite-v1 / major moons");
	event["revision"] = QStringLiteral("planet-satellite-v1");
	event["note"] = QStringLiteral("planet occults its satellite; geometric disk (rings/atmosphere ignored)");
	event["supportsLocalRecompute"] = false;
	event["geometryAvailable"] = false;
	QJsonObject targetObj;
	targetObj["id"] = event.value("targetId");
	targetObj["name"] = body.moonName;
	targetObj["raDeg"] = satRaDeg;
	targetObj["decDeg"] = satDecDeg;
	event["targetObject"] = targetObj;
	QJsonObject occulterObj;
	occulterObj["id"] = event.value("occulterId");
	occulterObj["name"] = body.planetName;
	occulterObj["angularDiameterArcsec"] = planetAngDiameterArcsec;
	occulterObj["mag"] = body.planetMag;
	event["occulterObject"] = occulterObj;
	return event;
}

void processPlanetSatStep(PlanetSatPredictJob& job, double jd, StelCore* core,
	const PlanetP& earth, const PlanetP& sun, const PlanetP& earthMoon)
{
	for (int bi = 0; bi < job.bodies.size(); ++bi)
	{
		const PlanetSatBody& body = job.bodies.at(bi);
		const PlanetSatEval eval = evaluatePlanetSat(core, job, body, jd);
		if (!eval.valid) continue;
		const double f = eval.sepRad - (eval.planetRadiusRad + eval.moonRadiusRad);
		const bool inside = eval.behind && f < 0.0;
		PlanetSatState& st = job.states[bi];
		if (!st.havePrev || jd - st.prevJd > job.stepDays * 3.5)
		{
			st = PlanetSatState();
			st.havePrev = true;
			st.prevJd = jd;
			if (inside)
			{
				st.inside = true;
				st.ingressJd = jd;
				st.minJd = jd;
				st.minSep = eval.sepRad;
			}
			continue;
		}
		if (inside && st.inside && eval.sepRad < st.minSep)
		{
			st.minSep = eval.sepRad;
			st.minJd = jd;
		}
		if (!st.inside && inside)
		{
			double lo = st.prevJd, hi = jd;
			for (int it = 0; it < 36; ++it)
			{
				const double mid = 0.5 * (lo + hi);
				const PlanetSatEval e = evaluatePlanetSat(core, job, body, mid);
				if (!e.valid) break;
				const bool midInside = e.behind && e.sepRad - (e.planetRadiusRad + e.moonRadiusRad) < 0.0;
				if (midInside) hi = mid; else lo = mid;
				if ((hi - lo) * SECONDS_PER_DAY < 0.01) break;
			}
			st.ingressJd = 0.5 * (lo + hi);
			st.inside = true;
			st.minJd = jd;
			st.minSep = eval.sepRad;
		}
		else if (st.inside && !inside)
		{
			double lo = st.prevJd, hi = jd;
			for (int it = 0; it < 36; ++it)
			{
				const double mid = 0.5 * (lo + hi);
				const PlanetSatEval e = evaluatePlanetSat(core, job, body, mid);
				if (!e.valid) break;
				const bool midInside = e.behind && e.sepRad - (e.planetRadiusRad + e.moonRadiusRad) < 0.0;
				if (midInside) lo = mid; else hi = mid;
				if ((hi - lo) * SECONDS_PER_DAY < 0.01) break;
			}
			const double egress = 0.5 * (lo + hi);
			double a = std::max(job.fromJd, st.minJd - job.stepDays);
			double b = std::min(job.toJd, st.minJd + job.stepDays);
			double bestJd = st.minJd;
			double bestSep = st.minSep;
			auto sepAt = [&](double t) {
				const PlanetSatEval e = evaluatePlanetSat(core, job, body, t);
				return e.valid ? e.sepRad : std::numeric_limits<double>::infinity();
			};
			if (b > a)
			{
				const double phi = 0.6180339887498949;
				double x1 = b - phi * (b - a);
				double x2 = a + phi * (b - a);
				double f1 = sepAt(x1);
				double f2 = sepAt(x2);
				for (int it = 0; it < 24; ++it)
				{
					if (f1 <= f2)
					{
						b = x2; x2 = x1; f2 = f1;
						x1 = b - phi * (b - a); f1 = sepAt(x1);
					}
					else
					{
						a = x1; x1 = x2; f1 = f2;
						x2 = a + phi * (b - a); f2 = sepAt(x2);
					}
					if ((b - a) * SECONDS_PER_DAY < 0.01) break;
				}
				bestJd = 0.5 * (a + b);
				bestSep = sepAt(bestJd);
				if (!std::isfinite(bestSep)) { bestJd = st.minJd; bestSep = st.minSep; }
			}
			const QJsonObject event = buildPlanetSatEvent(job, bi, core, earth, sun, earthMoon,
				st.ingressJd, egress, bestJd, bestSep);
			if (!event.isEmpty()) job.events.append(event);
			st.inside = false;
			st.ingressJd = 0.0;
			st.minJd = 0.0;
			st.minSep = 0.0;
		}
		st.prevJd = jd;
	}
}

bool initPlanetSatPredictJob(PlanetSatPredictJob& job, const QJsonObject& req, StelCore* core,
	const PlanetP& earth, QString& error)
{
	job.key = predictionCacheKey(req);
	job.kind = QStringLiteral("planet-satellite-occultation");
	job.fromJd = req.value("fromJd").toDouble();
	job.toJd = req.value("toJd").toDouble();
	job.latitude = req.value("latitude").toDouble();
	job.longitude = req.value("longitude").toDouble();
	job.altKm = clampDouble(req.value("altitudeM").toDouble() / 1000.0, -0.5, 20.0);
	job.site = Site{job.latitude, wrapLon(job.longitude), job.altKm};
	job.minAltitudeDeg = req.value("minAltitudeDeg").toDouble();
	job.maxSunAltitudeDeg = req.value("maxSunAltitudeDeg").toDouble();
	job.minDurationSec = req.value("minDurationSec").toDouble();
	job.objectQuery = req.value("objectQuery").toString().trimmed();
	if (!earth) { error = QStringLiteral("Earth ephemeris unavailable"); return false; }
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	if (!ssys || !core) { error = QStringLiteral("solar system unavailable"); return false; }
	const QString queryLower = job.objectQuery.toLower();
	QHash<QString, TargetEphemeris> planetEphems;
	job.bodies.clear();
	for (const PlanetSatSpec& spec : kPlanetSatSpecs)
	{
		const QString planetName = QString::fromLatin1(spec.planet);
		const QString moonName = QString::fromLatin1(spec.moon);
		const QString planetKey = planetName.toLower();
		const QString moonKey = moonName.toLower();
		if (queryLower.length() > 0)
		{
			const QString hay = (planetName + ' ' + planetKey + ' ' + moonName + ' ' + moonKey).toLower();
			const QStringList tokens = hay.split(' ', Qt::SkipEmptyParts);
			bool matched = false;
			for (const QString& token : tokens)
			{
				if (token == queryLower || token.startsWith(queryLower)) { matched = true; break; }
			}
			if (!matched) continue;
		}
		if (!planetEphems.contains(planetName))
		{
			const TargetEphemeris ephem = buildTargetEphemeris(core, earth, planetKey, job.fromJd - 0.02, job.toJd + 0.02, 600.0);
			if (!ephem.valid) continue;
			planetEphems.insert(planetName, ephem);
		}
		const PlanetP planet = ssys->searchByEnglishName(planetName);
		const PlanetP moon = ssys->searchByEnglishName(moonName);
		if (!planet || !moon) continue;
		const double planetRadiusKm = planet->getEquatorialRadius() * AU;
		const double moonRadiusKm = moon->getEquatorialRadius() * AU;
		if (!std::isfinite(planetRadiusKm) || planetRadiusKm <= 0.0 ||
			!std::isfinite(moonRadiusKm) || moonRadiusKm <= 0.0) continue;
		PlanetSatBody body;
		body.planetKey = planetKey;
		body.planetName = planetName;
		body.moonKey = moonKey;
		body.moonName = moonName;
		body.moon = moon;
		body.planetEphem = planetEphems.value(planetName);
		body.planetRadiusKm = planetRadiusKm;
		body.moonRadiusKm = moonRadiusKm;
		body.planetMag = planetSatPlanetMagnitude(planetName);
		job.bodies.append(body);
	}
	if (job.bodies.isEmpty())
	{
		error = QStringLiteral("no matching planet-satellite ephemerides available");
		return false;
	}
	job.states.resize(job.bodies.size());
	job.stepDays = 600.0 / SECONDS_PER_DAY;
	job.totalSteps = std::max(2, static_cast<int>(std::ceil((job.toJd - job.fromJd) / job.stepDays)) + 1);
	job.totalDays = std::max(1, static_cast<int>(std::ceil(job.toJd - job.fromJd)));
	job.nextStep = 0;
	job.progressDays = 0;
	job.events = QJsonArray();
	job.timer.start();
	return true;
}

QJsonObject buildPlanetSatResult(const PlanetSatPredictJob& job, bool pending)
{
	QJsonObject result;
	result["ok"] = !pending;
	if (pending) result["error"] = QStringLiteral("pending");
	result["kind"] = job.kind;
	result["requestId"] = QStringLiteral("occ-local-%1").arg(QDateTime::currentMSecsSinceEpoch());
	result["generatedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	if (pending)
	{
		result["pending"] = true;
		result["progress"] = job.progressDays;
		result["total"] = job.totalDays;
		result["completed"] = 0;
		result["unit"] = QStringLiteral("days");
		return result;
	}
	const QJsonArray sorted = sortedEventsArray(job.events);
	result["pending"] = false;
	result["events"] = sorted;
	result["count"] = sorted.size();
	result["local"] = true;
	result["networkUsed"] = false;
	result["limbModel"] = QStringLiteral("geometric-disk");
	result["dataEpoch"] = QStringLiteral("planet-satellite-v1 / major moons");
	result["revision"] = QStringLiteral("planet-satellite-v1");
	result["source"] = QJsonObject{
		{"provider", "local-planet-satellites"},
		{"product", "Stellarium planet-satellite occultation predictor"},
		{"version", "planet-satellite-v1|planet-moons"},
		{"license", "bundled ephemeris terms"},
		{"attribution", "Stellarium major planet/satellite ephemerides (L1, TASS17, GUST86, Kepler)"}
	};
	result["elapsedMs"] = job.timer.elapsed();
	return result;
}

QJsonObject predictLocalPlanetSatellites(StelCore* core, const QJsonObject& parsed)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core) { result["error"] = QStringLiteral("core unavailable"); return result; }
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	const PlanetP sun = ssys ? ssys->getSun() : PlanetP();
	const PlanetP earthMoon = ssys ? ssys->getMoon() : PlanetP();
	if (!earth) { result["error"] = QStringLiteral("Earth ephemeris unavailable"); return result; }
	const QString key = predictionCacheKey(parsed);
	if (!g_planetSatPredictJob || g_planetSatPredictJob->key != key)
	{
		delete g_planetSatPredictJob;
		g_planetSatPredictJob = new PlanetSatPredictJob;
		QString initError;
		if (!initPlanetSatPredictJob(*g_planetSatPredictJob, parsed, core, earth, initError))
		{
			const QString error = initError;
			delete g_planetSatPredictJob;
			g_planetSatPredictJob = nullptr;
			result["error"] = error;
			return result;
		}
	}
	PlanetSatPredictJob& job = *g_planetSatPredictJob;
	QElapsedTimer sliceTimer;
	sliceTimer.start();
	int processed = 0;
	while (job.nextStep < job.totalSteps)
	{
		const double jd = job.nextStep + 1 >= job.totalSteps
			? job.toJd : job.fromJd + double(job.nextStep) * job.stepDays;
		processPlanetSatStep(job, jd, core, earth, sun, earthMoon);
		++job.nextStep;
		++processed;
		job.progressDays = std::min(job.totalDays, static_cast<int>(std::ceil(jd - job.fromJd)));
		if (sliceTimer.elapsed() >= 45 && processed >= 1) break;
	}
	if (job.nextStep >= job.totalSteps)
	{
		result = buildPlanetSatResult(job, false);
		g_lastLocalPredictions[job.kind] = result;
		delete g_planetSatPredictJob;
		g_planetSatPredictJob = nullptr;
		return result;
	}
	return buildPlanetSatResult(job, true);
}

// -------------------- Planet-star occultation prediction --------------------
struct PlanetStarBody
{
	QString key;
	QString name;
	TargetEphemeris ephem;
	double radiusKm = 0.0;
};

struct PlanetStarState
{
	double prevJd = 0.0;
	double prevF = 0.0;
	bool havePrev = false;
	bool inside = false;
	double ingressJd = 0.0;
	double minF = std::numeric_limits<double>::infinity();
	double minJd = 0.0;
	double minSep = 0.0;
	bool grazeReported = false;
};

struct PlanetStarPredictJob
{
	QString key;
	QString kind = QStringLiteral("planet-star-occultation");
	double fromJd = 0.0;
	double toJd = 0.0;
	double latitude = 0.0;
	double longitude = 0.0;
	double altKm = 0.0;
	double magLimit = 11.0;
	double minAltitudeDeg = 10.0;
	double maxSunAltitudeDeg = -6.0;
	QString objectQuery;
	bool queryMatchesPlanet = false;
	Site site;
	double stepDays = PREDICT_STEP_SECONDS / SECONDS_PER_DAY;
	int totalSteps = 1;
	int nextStep = 0;
	int progressDays = 0;
	int totalDays = 1;
	StarIndexData* index = nullptr;
	QVector<PlanetStarBody> planets;
	QVector<Vec3d> approxDateUnits;
	QHash<quint64, PlanetStarState> states;
	QJsonArray events;
	QElapsedTimer timer;
};

static PlanetStarPredictJob* g_planetStarPredictJob = nullptr;

struct PlanetStarEval
{
	bool valid = false;
	double sepRad = 0.0;
	double radiusRad = 0.0;
	Vec3d starDir;
	Vec3d planetGeo;
	Vec3d planetTopo;
	Vec3d planetDir;
};

PlanetStarEval evaluatePlanetStar(const StarIndexData& index, int starIndex, double jd, double jde,
	const PlanetStarBody& body, const Site& site, const Vec3d& aberration, const Mat4d& toEq)
{
	PlanetStarEval out;
	if (starIndex < 0 || starIndex >= index.records.size() || !body.ephem.valid) return out;
	const StarRecord& rec = index.records.at(starIndex);
	out.starDir = starDateDirectionFast(rec, jde, aberration, toEq);
	out.planetGeo = body.ephem.at(jd);
	const Vec3d obs = observerGeocentricKm(site, jd);
	out.planetTopo = out.planetGeo - obs;
	const double dist = out.planetTopo.norm();
	if (!std::isfinite(dist) || dist <= 1.0) return out;
	out.planetDir = normalized(out.planetTopo);
	out.radiusRad = std::asin(clampDouble(body.radiusKm / dist, -1.0, 1.0));
	out.sepRad = angleBetween(out.starDir, out.planetDir);
	if (!std::isfinite(out.sepRad)) return out;
	out.valid = true;
	return out;
}

QJsonObject buildPlanetStarPredictionEvent(const PlanetStarPredictJob& job, int planetIndex, int starIndex,
	double ingressJd, double egressJd, double greatestJd, double minSepRad, bool nearGraze,
	StelCore* core, const PlanetP& earth, const PlanetP& sun, const PlanetP& earthMoon)
{
	QJsonObject event;
	if (!job.index || planetIndex < 0 || planetIndex >= job.planets.size() ||
		starIndex < 0 || starIndex >= job.index->records.size()) return event;
	const PlanetStarBody& body = job.planets.at(planetIndex);
	const StarRecord& rec = job.index->records.at(starIndex);
	const double mag = starMag(rec);
	if (mag > job.magLimit + 1e-6) return event;
	const double jd = greatestJd;
	const double jde = jd + core->computeDeltaT(jd) / SECONDS_PER_DAY;
	const Vec3d aberration = aberrationForEarth(earth, jde);
	const Vec3d starDir = starDateDirection(rec, jde, aberration);
	const Vec3d planetGeo = body.ephem.at(jd);
	const Vec3d obs = observerGeocentricKm(job.site, jd);
	const Vec3d planetTopo = planetGeo - obs;
	const double planetDist = planetTopo.norm();
	if (!std::isfinite(planetDist) || planetDist <= 1.0) return event;
	const Vec3d planetDir = normalized(planetTopo);
	const Vec3d sunGeo = sun ? bodyGeocentricKm(core, earth, sun, jd) : Vec3d(0.0, 0.0, 0.0);
	Vec3d up(0.0, 0.0, 1.0), east(0.0, 1.0, 0.0), north(1.0, 0.0, 0.0);
	siteBasis(job.site, jd, up, east, north);
	const double targetAltDeg = directionAltRad(starDir, up) * RAD2DEG;
	const double targetAzDeg = directionAzRad(starDir, east, north) * RAD2DEG;
	const double sunAltDeg = sun ? horizontalAltRad(sunGeo, obs, up) * RAD2DEG : 0.0;
	if (targetAltDeg < job.minAltitudeDeg - 1e-6) return event;
	if (job.maxSunAltitudeDeg < 89.0 && sunAltDeg > job.maxSunAltitudeDeg + 1e-6) return event;
	const double planetRadiusRad = std::asin(clampDouble(body.radiusKm / planetDist, -1.0, 1.0));
	const double planetAngDiameterArcsec = 2.0 * planetRadiusRad * RAD2DEG * 3600.0;
	double moonIllumination = 0.0;
	double moonAltDeg = 0.0;
	if (sun && earthMoon)
	{
		const Vec3d moonGeo = bodyGeocentricKm(core, earth, earthMoon, jd);
		const Vec3d sunFromMoon = normalized(sunGeo - moonGeo);
		const Vec3d earthFromMoon = normalized(obs - moonGeo);
		moonIllumination = (1.0 + clampDouble(sunFromMoon.dot(earthFromMoon), -1.0, 1.0)) * 0.5;
		moonAltDeg = horizontalAltRad(moonGeo, obs, up) * RAD2DEG;
	}
	const double sepRad = std::max(0.0, minSepRad);
	const double contactPa = positionAngleDeg(planetDir, starDir);
	const double skyDtDays = 60.0 / SECONDS_PER_DAY;
	const Vec3d planetBefore = normalized(body.ephem.at(jd - skyDtDays) - observerGeocentricKm(job.site, jd - skyDtDays));
	const Vec3d planetAfter = normalized(body.ephem.at(jd + skyDtDays) - observerGeocentricKm(job.site, jd + skyDtDays));
	const Vec3d skyMotion = planetAfter - planetBefore;
	double skyTrackPaDeg = equatorialPositionAngle(starDir, starDir + skyMotion);
	double skyOffsetPaDeg = equatorialPositionAngle(starDir, planetDir);
	if (skyMotion.norm() <= 1e-12) skyTrackPaDeg = skyOffsetPaDeg + 90.0;
	while (skyTrackPaDeg >= 360.0) skyTrackPaDeg -= 360.0;
	while (skyTrackPaDeg < 0.0) skyTrackPaDeg += 360.0;
	while (skyOffsetPaDeg >= 360.0) skyOffsetPaDeg -= 360.0;
	while (skyOffsetPaDeg < 0.0) skyOffsetPaDeg += 360.0;
	const double durationSec = std::max(0.0, (egressJd - ingressJd) * SECONDS_PER_DAY);
	const QString name = starDisplayName(rec);
	const double jdRounded = roundJdToSecond(jd);
	const QString id = QStringLiteral("occl:planet-star-occultation:") + slugKey(name) + QStringLiteral(":") +
		slugKey(body.name) + QStringLiteral(":") + utcToken(jdRounded);
	const double starRaDeg = std::atan2(starDir[1], starDir[0]) * RAD2DEG;
	const double starDecDeg = std::asin(clampDouble(starDir[2], -1.0, 1.0)) * RAD2DEG;
	const double starRa = std::atan2(starDir[1], starDir[0]);
	const double starDec = std::asin(clampDouble(starDir[2], -1.0, 1.0));
	double subTargetLonDeg = (starRa - gmstAngle(jd)) * RAD2DEG;
	while (subTargetLonDeg > 180.0) subTargetLonDeg -= 360.0;
	while (subTargetLonDeg < -180.0) subTargetLonDeg += 360.0;
	const QString confidence = nearGraze ? QStringLiteral("low")
		: (targetAltDeg < 15.0 ? QStringLiteral("medium") : QStringLiteral("high"));

	event["id"] = id;
	event["kind"] = QStringLiteral("planet-star-occultation");
	event["source"] = QStringLiteral("local");
	event["subtype"] = QStringLiteral("planet-star");
	event["jd"] = jdRounded;
	event["greatestJdUTC"] = greatestJd;
	event["maxJd"] = greatestJd;
	event["ingressJd"] = ingressJd;
	event["egressJd"] = egressJd;
	event["durationSec"] = durationSec;
	event["localDurationSec"] = durationSec;
	event["separationArcsec"] = sepRad * RAD2DEG * 3600.0;
	event["separationDeg"] = sepRad * RAD2DEG;
	event["target"] = name;
	event["targetId"] = (rec.flags & 1u) ? QStringLiteral("HIP %1").arg(rec.id) : QStringLiteral("Gaia DR3 %1").arg(rec.id);
	event["targetRaDeg"] = starRaDeg;
	event["targetDecDeg"] = starDecDeg;
	event["targetRaJ2000Deg"] = starRaRad(rec) * RAD2DEG;
	event["targetDecJ2000Deg"] = starDecRad(rec) * RAD2DEG;
	event["targetMag"] = mag;
	event["occulter"] = body.name;
	event["occulterId"] = QStringLiteral("planet:") + body.key;
	event["occulterAngularDiameterArcsec"] = planetAngDiameterArcsec;
	event["occulterDistanceAu"] = planetDist / AU_KM_VALUE;
	event["targetAltitudeDeg"] = targetAltDeg;
	event["targetAzimuthDeg"] = targetAzDeg;
	event["moonAltitudeDeg"] = moonAltDeg;
	event["sunAltitudeDeg"] = sunAltDeg;
	event["moonIllumination"] = moonIllumination;
	event["subTargetLatDeg"] = starDec * RAD2DEG;
	event["subTargetLonDeg"] = subTargetLonDeg;
	event["contactPaDeg"] = contactPa;
	event["skyTrackPositionAngleDeg"] = skyTrackPaDeg;
	event["skyOffsetPositionAngleDeg"] = skyOffsetPaDeg;
	event["minimumSeparationDeg"] = sepRad * RAD2DEG;
	event["observerAltitudeM"] = job.site.altKm * 1000.0;
	event["nearGraze"] = nearGraze;
	event["grazeCandidate"] = nearGraze;
	event["localVisible"] = targetAltDeg > 0.0;
	event["confidence"] = confidence;
	event["dataEpoch"] = QStringLiteral("sky-stars-v1 / VSOP87 planets / geometric-disk");
	event["revision"] = QStringLiteral("planet-star-v1|vsop87|sky-stars-v1");
	event["note"] = nearGraze
		? QStringLiteral("planet geometric disk; star near-graze candidate")
		: QStringLiteral("planet geometric disk; star occultation");
	event["supportsLocalRecompute"] = true;
	event["geometryAvailable"] = false;
	QJsonObject targetObj;
	targetObj["id"] = event.value("targetId");
	targetObj["name"] = name;
	targetObj["raDeg"] = starRaDeg;
	targetObj["decDeg"] = starDecDeg;
	targetObj["mag"] = mag;
	event["targetObject"] = targetObj;
	QJsonObject occulterObj;
	occulterObj["id"] = event.value("occulterId");
	occulterObj["name"] = body.name;
	occulterObj["angularDiameterArcsec"] = planetAngDiameterArcsec;
	event["occulterObject"] = occulterObj;
	return event;
}

void finalizePlanetStarGraze(PlanetStarPredictJob& job, quint64 stateKey, const PlanetStarState& state,
	StelCore* core, const PlanetP& earth, const PlanetP& sun, const PlanetP& earthMoon)
{
	if (state.inside || state.grazeReported || !std::isfinite(state.minF)) return;
	if (state.minF <= 0.0 || state.minF > LUNAR_GRAZE_TOLERANCE_RAD || state.minJd <= 0.0) return;
	const int planetIndex = static_cast<int>(stateKey >> 32);
	const int starIndex = static_cast<int>(stateKey & 0xffffffffu);
	const QJsonObject event = buildPlanetStarPredictionEvent(job, planetIndex, starIndex,
		state.minJd, state.minJd, state.minJd, state.minSep, true, core, earth, sun, earthMoon);
	if (!event.isEmpty()) job.events.append(event);
}

void processPlanetStarStep(PlanetStarPredictJob& job, double jd, StelCore* core,
	const PlanetP& earth, const PlanetP& sun, const PlanetP& earthMoon)
{
	if (!job.index || !job.index->loaded || job.planets.isEmpty()) return;
	const double deltaT = core->computeDeltaT(jd);
	const double jde = jd + deltaT / SECONDS_PER_DAY;
	const Vec3d aberration = aberrationForEarth(earth, jde);
	const Mat4d toEq = vsopToEqMatrix(jde);
	for (int pi = 0; pi < job.planets.size(); ++pi)
	{
		const PlanetStarBody& body = job.planets.at(pi);
		if (!body.ephem.valid) continue;
		const Vec3d planetGeo = body.ephem.at(jd);
		const Vec3d obs = observerGeocentricKm(job.site, jd);
		const Vec3d planetTopo = planetGeo - obs;
		const double planetDist = planetTopo.norm();
		if (!std::isfinite(planetDist) || planetDist <= 1.0) continue;
		const Vec3d planetDir = normalized(planetTopo);
		const double radius = std::asin(clampDouble(body.radiusKm / planetDist, -1.0, 1.0));
		const double searchRad = radius + 0.35 * DEG2RAD;
		const double cosSearch = std::cos(std::min(searchRad, M_PI * 0.5));
		const double ra = std::atan2(planetDir[1], planetDir[0]);
		const double dec = std::asin(clampDouble(planetDir[2], -1.0, 1.0));
		const double cosDec = std::max(0.2, std::cos(dec));
		double halfRad = (searchRad + 0.25 * DEG2RAD) / cosDec;
		if (halfRad > 6.0 * DEG2RAD) halfRad = 6.0 * DEG2RAD;
		const qint64 raUnit = qint64(std::llround((ra / (2.0 * M_PI)) * 129600000.0));
		const qint64 halfUnits = qint64(std::ceil((halfRad * RAD2DEG) * 360000.0)) + 4;
		const qint64 totalUnits = 129600000;
		qint64 low = (raUnit - halfUnits) % totalUnits;
		if (low < 0) low += totalUnits;
		qint64 high = (raUnit + halfUnits) % totalUnits;
		if (high < 0) high += totalUnits;
		QVector<int> candidateIndices;
		findRaRange(job.index->records, static_cast<quint32>(low), static_cast<quint32>(high), candidateIndices);
		if (candidateIndices.isEmpty()) continue;
		for (int starIndex : candidateIndices)
		{
			if (starIndex < 0 || starIndex >= job.approxDateUnits.size()) continue;
			if (starMag(job.index->records.at(starIndex)) > job.magLimit + 1e-6) continue;
			const Vec3d& approxUnit = job.approxDateUnits.at(starIndex);
			if (approxUnit.dot(planetDir) < cosSearch) continue;
			if (job.objectQuery.length() > 0 && !job.queryMatchesPlanet)
			{
				const StarRecord& rec = job.index->records.at(starIndex);
				const QString starHay = (starDisplayName(rec) + ' ' + QString::number(rec.id)).toLower();
				if (!starHay.contains(job.objectQuery)) continue;
			}
			const PlanetStarEval eval = evaluatePlanetStar(*job.index, starIndex, jd, jde, body, job.site, aberration, toEq);
			if (!eval.valid) continue;
			const double f = eval.sepRad - eval.radiusRad;
			const quint64 stateKey = (static_cast<quint64>(static_cast<quint32>(pi)) << 32) |
				static_cast<quint32>(starIndex);
			PlanetStarState& st = job.states[stateKey];
			if (!st.havePrev || jd - st.prevJd > job.stepDays * 3.5)
			{
				if (st.havePrev) finalizePlanetStarGraze(job, stateKey, st, core, earth, sun, earthMoon);
				st = PlanetStarState();
				st.havePrev = true;
				st.prevJd = jd;
				st.prevF = f;
				st.minF = f;
				st.minJd = jd;
				st.minSep = eval.sepRad;
				if (f < 0.0)
				{
					st.inside = true;
					st.ingressJd = jd;
				}
				continue;
			}
			if (f < st.minF)
			{
				st.minF = f;
				st.minJd = jd;
				st.minSep = eval.sepRad;
			}
			if (st.prevF >= 0.0 && f < 0.0)
			{
				double lo = st.prevJd, hi = jd;
				for (int it = 0; it < 32; ++it)
				{
					const double mid = 0.5 * (lo + hi);
					const PlanetStarEval e = evaluatePlanetStar(*job.index, starIndex, mid,
						mid + deltaT / SECONDS_PER_DAY, body, job.site, aberration, toEq);
					if (!e.valid) break;
					if (e.sepRad - e.radiusRad < 0.0) hi = mid; else lo = mid;
					if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
				}
				st.ingressJd = 0.5 * (lo + hi);
				st.inside = true;
			}
			else if (st.prevF < 0.0 && f >= 0.0)
			{
				if (st.inside)
				{
					double lo = st.prevJd, hi = jd;
					for (int it = 0; it < 32; ++it)
					{
						const double mid = 0.5 * (lo + hi);
						const PlanetStarEval e = evaluatePlanetStar(*job.index, starIndex, mid,
							mid + deltaT / SECONDS_PER_DAY, body, job.site, aberration, toEq);
						if (!e.valid) break;
						if (e.sepRad - e.radiusRad < 0.0) lo = mid; else hi = mid;
						if ((hi - lo) * SECONDS_PER_DAY < 0.02) break;
					}
					const double egress = 0.5 * (lo + hi);
					const double greatest = st.minJd > 0.0 ? st.minJd : 0.5 * (st.ingressJd + egress);
					const double minSep = st.minSep > 0.0 ? st.minSep : std::max(0.0, eval.sepRad - eval.radiusRad);
					const bool nearGraze = st.minF >= -LUNAR_GRAZE_TOLERANCE_RAD;
					const QJsonObject event = buildPlanetStarPredictionEvent(job, pi, starIndex,
						st.ingressJd, egress, greatest, minSep, nearGraze, core, earth, sun, earthMoon);
					if (!event.isEmpty()) job.events.append(event);
					st.inside = false;
					st.ingressJd = 0.0;
					st.minF = std::numeric_limits<double>::infinity();
					st.minJd = 0.0;
					st.minSep = 0.0;
					st.grazeReported = false;
				}
			}
			else if (!st.inside && st.minF > 0.0 && st.minF <= LUNAR_GRAZE_TOLERANCE_RAD && st.prevF < f)
			{
				if (!st.grazeReported)
				{
					const QJsonObject event = buildPlanetStarPredictionEvent(job, pi, starIndex,
						st.minJd, st.minJd, st.minJd, st.minSep, true, core, earth, sun, earthMoon);
					if (!event.isEmpty())
					{
						job.events.append(event);
						st.grazeReported = true;
					}
				}
			}
			st.prevJd = jd;
			st.prevF = f;
		}
	}
}

bool initPlanetStarPredictJob(PlanetStarPredictJob& job, const QJsonObject& req, StelCore* core,
	const PlanetP& earth, QString& error)
{
	job.key = predictionCacheKey(req);
	job.kind = QStringLiteral("planet-star-occultation");
	job.fromJd = req.value("fromJd").toDouble();
	job.toJd = req.value("toJd").toDouble();
	job.latitude = req.value("latitude").toDouble();
	job.longitude = req.value("longitude").toDouble();
	job.altKm = clampDouble(req.value("altitudeM").toDouble() / 1000.0, -0.5, 20.0);
	job.magLimit = req.value("magLimit").toDouble();
	job.minAltitudeDeg = req.value("minAltitudeDeg").toDouble();
	job.maxSunAltitudeDeg = req.value("maxSunAltitudeDeg").toDouble();
	job.site = Site{job.latitude, wrapLon(job.longitude), job.altKm};
	job.index = &g_skyStarIndex;
	if (!loadStarIndex(*job.index, QStringLiteral("sky-stars-v1.bin")))
	{
		error = job.index->error;
		return false;
	}
	if (!earth) { error = QStringLiteral("Earth ephemeris unavailable"); return false; }
	job.objectQuery = req.value("objectQuery").toString().trimmed().toLower();
	job.planets.clear();
	for (const PlanetLunarSpec& spec : kPlanetLunarSpecs)
	{
		const QString key = QString::fromLatin1(spec.key);
		const QString name = QString::fromLatin1(spec.name);
		const TargetEphemeris ephem = buildTargetEphemeris(core, earth, key,
			job.fromJd - 0.02, job.toJd + 0.02, 600.0);
		if (!ephem.valid || !std::isfinite(ephem.radiusKm) || ephem.radiusKm <= 0.0) continue;
		PlanetStarBody body;
		body.key = key;
		body.name = name;
		body.ephem = ephem;
		body.radiusKm = ephem.radiusKm;
		job.planets.append(body);
	}
	if (job.planets.isEmpty())
	{
		error = QStringLiteral("no matching planetary ephemerides available");
		return false;
	}
	job.queryMatchesPlanet = false;
	if (job.objectQuery.length() > 0)
	{
		for (const PlanetStarBody& body : job.planets)
		{
			const QString hay = (body.name + ' ' + body.key).toLower();
			if (hay.contains(job.objectQuery)) { job.queryMatchesPlanet = true; break; }
		}
		if (job.queryMatchesPlanet)
		{
			QVector<PlanetStarBody> kept;
			for (const PlanetStarBody& body : job.planets)
			{
				const QString hay = (body.name + ' ' + body.key).toLower();
				if (hay.contains(job.objectQuery)) kept.append(body);
			}
			if (!kept.isEmpty()) job.planets = kept;
		}
	}
	job.stepDays = PREDICT_STEP_SECONDS / SECONDS_PER_DAY;
	job.totalSteps = std::max(2, static_cast<int>(std::ceil((job.toJd - job.fromJd) / job.stepDays)) + 1);
	job.totalDays = std::max(1, static_cast<int>(std::ceil(job.toJd - job.fromJd)));
	job.nextStep = 0;
	job.progressDays = 0;
	job.events = QJsonArray();
	job.states.clear();
	job.timer.start();
	const double midJd = 0.5 * (job.fromJd + job.toJd);
	const double midJde = midJd + core->computeDeltaT(midJd) / SECONDS_PER_DAY;
	const Mat4d toEq = vsopToEqMatrix(midJde);
	const double eps0 = 23.439291111 * DEG2RAD;
	const double ce = std::cos(eps0);
	const double se = std::sin(eps0);
	const int n = job.index->records.size();
	job.approxDateUnits.resize(n);
	for (int i = 0; i < n; ++i)
	{
		const Vec3d u = starJ2000Unit(job.index->records.at(i));
		const Vec3d ecl(u[0], u[1] * ce + u[2] * se, -u[1] * se + u[2] * ce);
		job.approxDateUnits[i] = normalized(toEq * ecl);
	}
	return true;
}

QJsonObject buildPlanetStarResult(const PlanetStarPredictJob& job, bool pending)
{
	QJsonObject result;
	result["ok"] = !pending;
	if (pending) result["error"] = QStringLiteral("pending");
	result["kind"] = job.kind;
	result["requestId"] = QStringLiteral("occ-local-%1").arg(QDateTime::currentMSecsSinceEpoch());
	result["generatedAt"] = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
	if (pending)
	{
		result["pending"] = true;
		result["progress"] = job.progressDays;
		result["total"] = job.totalDays;
		result["completed"] = 0;
		result["unit"] = QStringLiteral("days");
		return result;
	}
	const QJsonArray sorted = sortedEventsArray(job.events);
	result["pending"] = false;
	result["events"] = sorted;
	result["count"] = sorted.size();
	result["local"] = true;
	result["networkUsed"] = false;
	result["limbModel"] = QStringLiteral("geometric-disk");
	result["dataEpoch"] = QStringLiteral("sky-stars-v1 / VSOP87 planets");
	result["revision"] = QStringLiteral("planet-star-v1|vsop87|sky-stars-v1");
	result["source"] = QJsonObject{
		{"provider", "local-planet-star-ephemeris"},
		{"product", "Stellarium local planet-star occultation predictor"},
		{"version", "planet-star-v1|vsop87|sky-stars-v1"},
		{"license", "bundled catalog terms"},
		{"attribution", "VSOP87; sky-stars-v1 stellar catalog"}
	};
	result["elapsedMs"] = job.timer.elapsed();
	return result;
}

QJsonObject predictLocalPlanetStars(StelCore* core, const QJsonObject& parsed)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core) { result["error"] = QStringLiteral("core unavailable"); return result; }
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	const PlanetP sun = ssys ? ssys->getSun() : PlanetP();
	const PlanetP earthMoon = ssys ? ssys->getMoon() : PlanetP();
	if (!earth) { result["error"] = QStringLiteral("Earth ephemeris unavailable"); return result; }
	const QString key = predictionCacheKey(parsed);
	if (!g_planetStarPredictJob || g_planetStarPredictJob->key != key)
	{
		delete g_planetStarPredictJob;
		g_planetStarPredictJob = new PlanetStarPredictJob;
		QString initError;
		if (!initPlanetStarPredictJob(*g_planetStarPredictJob, parsed, core, earth, initError))
		{
			const QString error = initError;
			delete g_planetStarPredictJob;
			g_planetStarPredictJob = nullptr;
			result["error"] = error;
			return result;
		}
	}
	PlanetStarPredictJob& job = *g_planetStarPredictJob;
	QElapsedTimer sliceTimer;
	sliceTimer.start();
	int processed = 0;
	while (job.nextStep < job.totalSteps)
	{
		const double jd = job.nextStep + 1 >= job.totalSteps
			? job.toJd : job.fromJd + double(job.nextStep) * job.stepDays;
		processPlanetStarStep(job, jd, core, earth, sun, earthMoon);
		++job.nextStep;
		++processed;
		job.progressDays = std::min(job.totalDays, static_cast<int>(std::ceil(jd - job.fromJd)));
		if (sliceTimer.elapsed() >= 45 && processed >= 1) break;
	}
	if (job.nextStep >= job.totalSteps)
	{
		for (auto it = job.states.constBegin(); it != job.states.constEnd(); ++it)
			finalizePlanetStarGraze(job, it.key(), it.value(), core, earth, sun, earthMoon);
		result = buildPlanetStarResult(job, false);
		g_lastLocalPredictions[job.kind] = result;
		delete g_planetStarPredictJob;
		g_planetStarPredictJob = nullptr;
		return result;
	}
	return buildPlanetStarResult(job, true);
}

} // namespace

QJsonObject predictLocalOccultations(StelCore* core, const QString& arg)
{
	QJsonObject result;
	result["ok"] = false;
	if (!core)
	{
		result["error"] = QStringLiteral("core unavailable");
		return result;
	}
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	if (parseError.error != QJsonParseError::NoError || !doc.isObject())
	{
		result["error"] = QStringLiteral("invalid prediction payload");
		return result;
	}
	const QJsonObject req = doc.object();
	if (req.value("cancel").toBool(false))
	{
		delete g_lunarPredictJob;
		g_lunarPredictJob = nullptr;
		delete g_lunarPlanetPredictJob;
		g_lunarPlanetPredictJob = nullptr;
		delete g_asteroidPredictJob;
		g_asteroidPredictJob = nullptr;
		delete g_planetSatPredictJob;
		g_planetSatPredictJob = nullptr;
		delete g_planetStarPredictJob;
		g_planetStarPredictJob = nullptr;
		result["ok"] = true;
		result["cancelled"] = true;
		return result;
	}
	bool parsedOk = false;
	QString parseErrorText;
	const QJsonObject parsed = parsePredictionRequest(req, parsedOk, parseErrorText);
	if (!parsedOk)
	{
		result["error"] = parseErrorText;
		return result;
	}
	const QString predictedKind = parsed.value("kind").toString();
	if (predictedKind == QLatin1String("asteroid-occultation"))
	{
		delete g_lunarPredictJob;
		g_lunarPredictJob = nullptr;
		delete g_lunarPlanetPredictJob;
		g_lunarPlanetPredictJob = nullptr;
		delete g_planetSatPredictJob;
		g_planetSatPredictJob = nullptr;
		delete g_planetStarPredictJob;
		g_planetStarPredictJob = nullptr;
		return predictLocalAsteroid(core, parsed);
	}
	if (predictedKind == QLatin1String("lunar-planet-occultation"))
	{
		delete g_lunarPredictJob;
		g_lunarPredictJob = nullptr;
		delete g_asteroidPredictJob;
		g_asteroidPredictJob = nullptr;
		delete g_planetSatPredictJob;
		g_planetSatPredictJob = nullptr;
		delete g_planetStarPredictJob;
		g_planetStarPredictJob = nullptr;
		return predictLocalLunarPlanets(core, parsed);
	}
	if (predictedKind == QLatin1String("planet-satellite-occultation"))
	{
		delete g_lunarPredictJob;
		g_lunarPredictJob = nullptr;
		delete g_lunarPlanetPredictJob;
		g_lunarPlanetPredictJob = nullptr;
		delete g_asteroidPredictJob;
		g_asteroidPredictJob = nullptr;
		delete g_planetStarPredictJob;
		g_planetStarPredictJob = nullptr;
		return predictLocalPlanetSatellites(core, parsed);
	}
	if (predictedKind == QLatin1String("planet-star-occultation"))
	{
		delete g_lunarPredictJob;
		g_lunarPredictJob = nullptr;
		delete g_lunarPlanetPredictJob;
		g_lunarPlanetPredictJob = nullptr;
		delete g_asteroidPredictJob;
		g_asteroidPredictJob = nullptr;
		delete g_planetSatPredictJob;
		g_planetSatPredictJob = nullptr;
		return predictLocalPlanetStars(core, parsed);
	}
	if (predictedKind != QLatin1String("lunar-occultation"))
	{
		result["error"] = QStringLiteral("unsupported local prediction kind");
		return result;
	}
	delete g_asteroidPredictJob;
	g_asteroidPredictJob = nullptr;
	delete g_lunarPlanetPredictJob;
	g_lunarPlanetPredictJob = nullptr;
	delete g_planetSatPredictJob;
	g_planetSatPredictJob = nullptr;
	delete g_planetStarPredictJob;
	g_planetStarPredictJob = nullptr;
	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	const PlanetP earth = ssys ? ssys->getEarth() : PlanetP();
	const PlanetP sun = ssys ? ssys->getSun() : PlanetP();
	if (!earth)
	{
		result["error"] = QStringLiteral("Earth ephemeris unavailable");
		return result;
	}
	const QString key = predictionCacheKey(parsed);
	if (!g_lunarPredictJob || g_lunarPredictJob->key != key)
	{
		delete g_lunarPredictJob;
		g_lunarPredictJob = new LunarPredictJob;
		QString initError;
		if (!initLunarPredictJob(*g_lunarPredictJob, parsed, core, earth, initError))
		{
			const QString error = initError;
			delete g_lunarPredictJob;
			g_lunarPredictJob = nullptr;
			result["error"] = error;
			return result;
		}
	}
	LunarPredictJob& job = *g_lunarPredictJob;
	QElapsedTimer sliceTimer;
	sliceTimer.start();
	int processed = 0;
	while (job.nextStep < job.totalSteps)
	{
		const double jd = job.nextStep + 1 >= job.totalSteps
			? job.toJd
			: job.fromJd + double(job.nextStep) * job.stepDays;
		processLunarStep(job, jd, core, earth, sun);
		++job.nextStep;
		++processed;
		job.progressDays = std::min(job.totalDays, static_cast<int>(std::ceil((jd - job.fromJd))));
		if (sliceTimer.elapsed() >= 45 && processed >= 1) break;
	}
	if (job.nextStep >= job.totalSteps)
	{
		for (auto it = job.states.constBegin(); it != job.states.constEnd(); ++it)
		{
			finalizeLunarGraze(job, it.key(), it.value(), core, earth, sun);
		}
		job.done = true;
		result = buildPredictorResult(job, core, earth, sun, false);
		g_lastLocalPredictions[job.kind] = result;
		delete g_lunarPredictJob;
		g_lunarPredictJob = nullptr;
		return result;
	}
	result = buildPredictorResult(job, core, earth, sun, true);
	return result;
}

QJsonObject getLocalOccultationPredictions(const QString& arg)
{
	QJsonObject req;
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	if (parseError.error == QJsonParseError::NoError && doc.isObject()) req = doc.object();
	const QString kind = req.value("kind").toString().trimmed().toLower();
	QJsonArray events;
	QString resultKind;
	if (!kind.isEmpty() && g_lastLocalPredictions.contains(kind))
	{
		const QJsonObject cached = g_lastLocalPredictions.value(kind);
		events = cached.value("events").toArray();
		resultKind = cached.value("kind").toString();
	}
	else if (kind.isEmpty())
	{
		for (auto it = g_lastLocalPredictions.constBegin(); it != g_lastLocalPredictions.constEnd(); ++it)
		{
			const QJsonArray arr = it.value().value("events").toArray();
			for (const QJsonValue& v : arr) events.append(v);
			if (resultKind.isEmpty()) resultKind = it.value().value("kind").toString();
		}
	}
	QJsonObject result;
	result["ok"] = true;
	result["kind"] = resultKind;
	result["count"] = events.size();
	result["events"] = sortedEventsArray(events);
	result["networkUsed"] = false;
	return result;
}

QJsonObject getPredictorDataStatus()
{
	QJsonObject result;
	result["ok"] = true;
	result["networkUsed"] = false;
	QJsonObject lunar = starIndexStatus(QStringLiteral("lunar-stars"));
	lunar["indexVersion"] = QStringLiteral("lunar-stars-v1");
	lunar["ephemeris"] = QStringLiteral("ELP2000-82B");
	lunar["limbModel"] = QStringLiteral("mean-limb");
	result["lunar"] = lunar;
	QJsonObject sky = starIndexStatus(QStringLiteral("sky"));
	sky["indexVersion"] = QStringLiteral("sky-stars-v1");
	sky["limbModel"] = QStringLiteral("mean-limb");
	result["sky"] = sky;
	result["lunarIndex"] = lunar;
	result["skyIndex"] = sky;
	const QJsonObject asteroid = asteroidPackStatus();
	result["asteroid"] = asteroid;
	result["asteroidPack"] = asteroid;
	result["lunarPlanets"] = QJsonObject{
		{"available", true},
		{"kind", "lunar-planet-occultation"},
		{"count", 7},
		{"ephemeris", "ELP2000-82B moon + VSOP87 planets"},
		{"limbModel", "mean-limb"}
	};
	result["planetSatellites"] = QJsonObject{
		{"available", true},
		{"kind", "planet-satellite-occultation"},
		{"count", 22},
		{"ephemeris", "L1/TASS17/GUST86/Kepler major moons"},
		{"limbModel", "geometric-disk"}
	};
	QJsonObject planetStars = sky;
	planetStars["kind"] = QStringLiteral("planet-star-occultation");
	planetStars["planetCount"] = 7;
	planetStars["ephemeris"] = QStringLiteral("VSOP87 planets + sky-stars-v1");
	planetStars["limbModel"] = QStringLiteral("geometric-disk");
	result["planetStars"] = planetStars;
	return result;
}

} // namespace occultation
