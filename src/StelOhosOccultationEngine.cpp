#include "StelOhosOccultationEngine.hpp"

#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSet>
#include <QVector>

#include <algorithm>
#include <cmath>
#include <limits>
#include <memory>

#include "StelApp.hpp"
#include "StelCore.hpp"
#include "StelFileMgr.hpp"
#include "StelModuleMgr.hpp"
#include "StelUtils.hpp"
#include "SolarSystem.hpp"
#include "Planet.hpp"
#include "VecMath.hpp"
#include "planetsephems/precession.h"

#include "../plugins/Satellites/src/Satellite.hpp"
#include "../plugins/Satellites/src/Satellites.hpp"
#include "../plugins/Satellites/src/gsatellite/gSatTEME.hpp"
#include "../plugins/Satellites/src/gsatellite/gTime.hpp"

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

double siteSiderealAngle(double jd, double lonDeg)
{
	return gTime(jd).toThetaLMST(lonDeg * DEG2RAD);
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
	QByteArray idBytes;
	QByteArray line1;
	QByteArray line2;
	std::unique_ptr<gSatTEME> teme;

	bool propagate(double jd, Vec3d& pos, Vec3d& vel)
	{
		if (!valid || !teme) return false;
		teme->setEpoch(jd);
		if (QString::fromLatin1(teme->getPropagationStatus()) != QLatin1String("valid"))
			return false;
		const Vec3d temePos = teme->getPos();
		const Vec3d temeVel = teme->getVel();
		if (!std::isfinite(temePos[0]) || !std::isfinite(temePos[1]) || !std::isfinite(temePos[2])) return false;
		if (!std::isfinite(temeVel[0]) || !std::isfinite(temeVel[1]) || !std::isfinite(temeVel[2])) return false;
		const Mat4d toMeanOfDate = temeToMeanOfDateMatrix(jd);
		pos = toMeanOfDate * temePos;
		vel = toMeanOfDate * temeVel;
		return true;
	}
};

double satelliteDiameterMeters(const SatelliteP& sat)
{
	if (sat.isNull()) return 0.0;
	const QString id = sat->getCatalogNumberString();
	if (id == QLatin1String("25544")) return 109.0; // ISS max span (solar arrays)
	if (id == QLatin1String("48274")) return 50.0;  // CSS Tianhe + docked configuration (conservative)
	if (id == QLatin1String("20580")) return 13.2;  // Hubble Space Telescope length
	if (id == QLatin1String("53807")) return 8.0;   // BlueWalker 3 phased array (~64 m^2, ~8 m span)
	const double rcs = sat->getRcs();
	if (std::isfinite(rcs) && rcs > 0.0) return 2.0 * std::sqrt(rcs / M_PI);
	return 0.0;
}

bool initSatContext(const SatelliteP& sat, SatContext& out)
{
	if (sat.isNull()) return false;
	const QString line1 = sat->getTleLine1();
	const QString line2 = sat->getTleLine2();
	if (line1.trimmed().isEmpty() || line2.trimmed().isEmpty()) return false;
	if (!std::isfinite(sat->getTleEpochJD()) || sat->getTleEpochJD() <= 0.0) return false;
	out.id = sat->getCatalogNumberString();
	out.name = sat->getEnglishName();
	out.tleEpoch = sat->getTleEpoch();
	out.tleEpochJD = sat->getTleEpochJD();
	out.lastUpdated = sat->getLastUpdated();
	out.diameterM = satelliteDiameterMeters(sat);
	out.sizeKnown = out.diameterM > 0.0 && std::isfinite(out.diameterM);
	out.idBytes = out.id.toLatin1();
	out.line1 = line1.toLatin1();
	out.line2 = line2.toLatin1();
	out.line1.truncate(130);
	out.line2.truncate(130);
	out.teme.reset(new gSatTEME(out.idBytes.data(), out.line1.data(), out.line2.data()));
	if (QString::fromLatin1(out.teme->getPropagationStatus()) != QLatin1String("valid"))
	{
		// gSatTEME reports "valid" once propagated; state is checked on first setEpoch.
	}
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
	out["tleAgeDays"] = tMin - sat.tleEpochJD;
	out["confidence"] = confidenceForAge(tMin - sat.tleEpochJD);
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
	const double gs = gTime(jd).toThetaGMST();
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

QJsonObject satelliteSourceJson(const SatContext& sat)
{
	QJsonObject source;
	source["provider"] = QStringLiteral("local-tle-sgp4");
	source["product"] = QStringLiteral("Stellarium satellite transit");
	source["version"] = QStringLiteral("ohos-sgp4");
	source["license"] = QStringLiteral("TLE catalog terms");
	source["attribution"] = QStringLiteral("Satellite TLE catalog (configured sources / local import)");
	source["tleEpoch"] = sat.tleEpoch;
	source["dataFetchedAt"] = sat.lastUpdated.isValid() ? sat.lastUpdated.toUTC().toString(Qt::ISODate) : QString();
	return source;
}

QJsonObject satelliteMetaJson(const SatContext& sat)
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
	meta["dataSource"] = satelliteSourceJson(sat);
	return meta;
}

SatelliteP getSatelliteById(const QString& id)
{
	Satellites* sats = static_cast<Satellites*>(StelApp::getInstance().getModuleMgr().getModule(QStringLiteral("Satellites"), true));
	if (!sats) return SatelliteP();
	return sats->getById(id.trimmed());
}

QString targetKindFromString(const QString& raw)
{
	const QString kind = raw.trimmed().toLower();
	if (kind == QLatin1String("moon") || kind == QLatin1String("lunar")) return QStringLiteral("moon");
	if (kind == QLatin1String("sun") || kind == QLatin1String("solar")) return QStringLiteral("sun");
	if (kind == QLatin1String("mercury") || kind == QLatin1String("venus") || kind == QLatin1String("mars") ||
		kind == QLatin1String("jupiter") || kind == QLatin1String("saturn"))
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
	return QStringLiteral("Sun");
}

QString targetDisplayName(const QString& targetKind)
{
	return targetEnglishName(targetKind);
}

QString targetDisplayNameZh(const QString& targetKind)
{
	if (targetKind == QLatin1String("sun")) return QStringLiteral("太阳");
	if (targetKind == QLatin1String("moon")) return QStringLiteral("月亮");
	if (targetKind == QLatin1String("mercury")) return QStringLiteral("水星");
	if (targetKind == QLatin1String("venus")) return QStringLiteral("金星");
	if (targetKind == QLatin1String("mars")) return QStringLiteral("火星");
	if (targetKind == QLatin1String("jupiter")) return QStringLiteral("木星");
	if (targetKind == QLatin1String("saturn")) return QStringLiteral("土星");
	return QStringLiteral("太阳");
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
		const QString kind = satelliteKindForTarget(targetKind);
		const QString id = QStringLiteral("occl:") + kind + QStringLiteral(":") + targetKind +
			QStringLiteral(":") + sat.id + QStringLiteral(":") + utcToken(eventJd);
		QJsonObject event;
		event["id"] = id;
		event["kind"] = kind;
		event["subtype"] = targetKind;
		const QString satDisplay = sat.name.isEmpty() ? sat.id : sat.name;
		QString eventTitle;
		if (targetKind == QLatin1String("moon")) eventTitle = satDisplay + QStringLiteral(" 凌月");
		else if (targetKind == QLatin1String("sun")) eventTitle = satDisplay + QStringLiteral(" 凌日");
		else eventTitle = satDisplay + QStringLiteral(" 凌") + targetDisplayNameZh(targetKind);
		event["title"] = eventTitle;
		event["jd"] = eventJd;
		event["maxJd"] = maxJd;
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
		event["confidence"] = confidenceForAge(tleAge);
		event["supportsLocalRecompute"] = true;
		event["geometryAvailable"] = true;
		event["geometry"] = eventGeometryJson(geometry.center, geometry.north, geometry.south, &bestPoint);
		event["local"] = local;
		event["source"] = satelliteSourceJson(sat);
		event["revision"] = QStringLiteral("tle-") + QString::number(sat.tleEpochJD, 'f', 6) + QStringLiteral("|geom-1");
		const QJsonObject meta = satelliteMetaJson(sat);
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
	if (kind == QLatin1String("asteroid-occultation") || kind == QLatin1String("asteroid"))
		return QStringLiteral("asteroid-occultation");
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
	for (const char* key : {"note", "timezone", "visibility", "rankLabel", "confidence", "source", "eventRevision"})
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
	const Vec3d starDir = normalized(j2000EqToDateVec(raDecUnit(ra, dec), jde));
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

} // namespace

// -------------------- Public commands --------------------
QJsonObject ohosSatelliteTransitEvents(StelCore* core, const QString& arg)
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
			const SatelliteP sat = getSatelliteById(id);
			if (sat.isNull())
			{
				if (!skippedSatellites.contains(QJsonValue(id))) skippedSatellites.append(id);
				continue;
			}
			SatContext ctx;
			if (!initSatContext(sat, ctx))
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
	result["skippedNoSizeCount"] = skippedSizeCount;
	result["elapsedMs"] = timer.elapsed();
	QJsonArray warnings;
	if (skippedSizeCount > 0) warnings.append(QStringLiteral("satellite-size-unknown"));
	if (timer.elapsed() > 5000) warnings.append(QStringLiteral("scan-truncated"));
	result["warnings"] = warnings;
	return result;
}

QJsonObject ohosSatelliteTransitLocal(StelCore* core, const QString& arg)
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
	const SatelliteP sat = getSatelliteById(satId);
	SatContext ctx;
	if (sat.isNull() || !initSatContext(sat, ctx))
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
	result["satelliteId"] = ctx.id;
	result["satelliteName"] = ctx.name;
	result["targetName"] = targetDisplayName(targetKind);
	result["tleAgeDays"] = local.value("tleAgeDays").toDouble();
	result["confidence"] = local.value("confidence").toString();
	result["tleEpoch"] = ctx.tleEpoch;
	result["tleEpochJD"] = ctx.tleEpochJD;
	result["source"] = satelliteSourceJson(ctx);
	result["revision"] = QStringLiteral("tle-") + QString::number(ctx.tleEpochJD, 'f', 6) + QStringLiteral("|geom-1");
	result["elapsedMs"] = timer.elapsed();
	return result;
}

QJsonObject ohosImportOccultationData(const QString& arg)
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
	if (!schema.isEmpty() && schema != QLatin1String("ohos-occultation-forecast-v1") &&
		!schema.startsWith(QLatin1String("ohos-occultation-forecast")))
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
	newStore["schema"] = QStringLiteral("ohos-occultation-forecast-v1");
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

QJsonObject ohosGetOccultationForecasts(const QString& arg)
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
	result["schema"] = store.value("schema").toString(QStringLiteral("ohos-occultation-forecast-v1"));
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

QJsonObject ohosGetOccultationDataStatus(StelCore* core, const QString& arg)
{
	Q_UNUSED(core);
	Q_UNUSED(arg);
	QJsonObject result;
	QString error;
	const QJsonObject store = readForecastStore(&error);
	QJsonObject forecast;
	forecast["schema"] = store.value("schema").toString(QStringLiteral("ohos-occultation-forecast-v1"));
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

	QJsonObject satellites;
	Satellites* sats = static_cast<Satellites*>(StelApp::getInstance().getModuleMgr().getModule(QStringLiteral("Satellites"), true));
	if (sats)
	{
		satellites["available"] = true;
		satellites["count"] = sats->listAllIds().size();
		satellites["catalogSource"] = sats->getCatalogPath();
		satellites["tleSourceCount"] = sats->getTleSources().size();
		satellites["tleEpochAgeDaysLimit"] = Satellite::getTleEpochAge();
		QJsonArray tracked;
		for (const QString& id : defaultSatelliteIds())
		{
			const SatelliteP sat = sats->getById(id);
			if (sat.isNull()) continue;
			SatContext ctx;
			if (!initSatContext(sat, ctx)) continue;
			QJsonObject item = satelliteMetaJson(ctx);
			item["ageDaysAtNow"] = core ? (core->getJD() - ctx.tleEpochJD) : 0.0;
			item["confidenceAtNow"] = confidenceForAge(core ? (core->getJD() - ctx.tleEpochJD) : 0.0);
			tracked.append(item);
		}
		satellites["tracked"] = tracked;
	}
	else
	{
		satellites["available"] = false;
	}
#ifdef STELLARIUM_OHOS_OFFLINE
	result["offline"] = true;
#else
	result["offline"] = false;
#endif
	QJsonObject sources;
	sources["satellite"] = QJsonObject{{"provider", "local-tle-sgp4"}, {"product", "Satellites plugin bundled/imported TLE catalog"},
		{"license", "TLE catalog terms"}, {"attribution", "CelesTrak mirror / configured sources"}};
	sources["forecast"] = QJsonObject{{"provider", forecast.value("provider")}, {"product", forecast.value("product")},
		{"license", forecast.value("license")}, {"attribution", forecast.value("attribution")}};
	result["ok"] = true;
	result["forecast"] = forecast;
	result["satellites"] = satellites;
	result["sources"] = sources;
	result["networkUsed"] = false;
	return result;
}

QJsonObject ohosComputeOccultationForecastLocal(StelCore* core, const QString& arg)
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
	const QJsonObject store = readForecastStore(&error);
	if (!error.isEmpty())
	{
		result["error"] = error;
		return result;
	}
	QJsonObject event;
	for (const QJsonValue& v : store.value("events").toArray())
	{
		const QJsonObject candidate = v.toObject();
		if (candidate.value("id").toString() == eventId)
		{
			event = candidate;
			break;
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
	else
	{
		result["ok"] = false;
		result["error"] = QStringLiteral("unsupported forecast event kind");
		return result;
	}
	result["elapsedMs"] = timer.elapsed();
	result["revision"] = store.value("revision").toString();
	return result;
}

QJsonObject ohosGetOccultationBand(StelCore* core, const QString& arg)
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
			const SatelliteP sat = getSatelliteById(satId);
			SatContext ctx;
			if (sat.isNull() || !initSatContext(sat, ctx))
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
				result["ok"] = true;
				result["eventId"] = eventId;
				result["kind"] = satelliteKindForTarget(targetKind);
				result["geometry"] = eventGeometryJson(geometry.center, geometry.north, geometry.south, &best);
				result["source"] = QStringLiteral("local-tle-sgp4");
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
