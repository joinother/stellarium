/*
 * Stellarium
 * Space Station Official CCSDS OEM High-Precision Ephemeris Propagator
 */

#include "StationOemEphemeris.hpp"

#include "gsatellite/gTime.hpp"
#include "gsatellite/stdsat.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimeZone>
#include <QtMath>

#include <algorithm>
#include <cmath>

namespace
{
constexpr double kMuEarthKm3S2 = 398600.4418;
constexpr double kJ2Earth      = 1.08262668e-3;
constexpr double kReEarthKm    = 6378.137;
constexpr double kArcsecToRad  = M_PI / (180.0 * 3600.0);
constexpr double kDegToRad     = M_PI / 180.0;
constexpr double kMaxInterpGapSec = 3600.0;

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

// Leading 10-term IAU 1980 nutation series (< 0.02 arcsec, < 0.7 m at LEO).
void computeNutationIau1980(double T, double& dPsiRad, double& dEpsRad, double& eps0Rad)
{
	const double T2 = T * T;
	const double T3 = T2 * T;

	eps0Rad = (84381.448 - 46.8150 * T - 0.00059 * T2 + 0.001813 * T3) * kArcsecToRad;

	// Fundamental Delaunay arguments (degrees -> radians)
	const double l  = (134.96298139 + (1325.0 * 360.0 + 198.8673981) * T + 0.0086972 * T2 + T3 / 56250.0) * kDegToRad;
	const double lp = (357.52772333 + (  99.0 * 360.0 + 359.0503400) * T - 0.0001603 * T2 - T3 / 300000.0) * kDegToRad;
	const double F  = ( 93.27191028 + (1342.0 * 360.0 +  82.0175381) * T - 0.0036825 * T2 + T3 / 327270.0) * kDegToRad;
	const double D  = (297.85036306 + (1236.0 * 360.0 + 307.1114800) * T - 0.0019142 * T2 + T3 / 189474.0) * kDegToRad;
	const double Om = (125.04452222 - (   5.0 * 360.0 + 134.1362608) * T + 0.0020708 * T2 + T3 / 450000.0) * kDegToRad;

	struct NutTerm { int ml, mlp, mF, mD, mOm; double s0, s1, c0, c1; }; // 0.0001 arcsec units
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

	dPsiRad = (dPsi0001 * 1e-4) * kArcsecToRad;
	dEpsRad = (dEps0001 * 1e-4) * kArcsecToRad;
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
		track->source = obj.value(QStringLiteral("source")).toString().trimmed();
		track->originator = obj.value(QStringLiteral("originator")).toString().trimmed();
		track->creationDate = obj.value(QStringLiteral("creationDate")).toString().trimmed();
		track->stale = obj.value(QStringLiteral("stale")).toBool(false);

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
				if (!std::isfinite(r) || r < 6450.0 || r > 8500.0 || !std::isfinite(vNorm) || vNorm < 5.5 || vNorm > 9.5)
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
	if (!std::isfinite(h) || h <= 0.0 || h > kMaxInterpGapSec)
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

void j2000ToTeme(double utcJd, const Vec3d& posJ2kKm, const Vec3d& velJ2kKmS,
                 Vec3d& posTemeKm, Vec3d& velTemeKmS)
{
	// Approximate TT Julian centuries since J2000.0 (TT - UTC ~ 69.184 s for modern epochs)
	const double T = ((utcJd + 69.184 / 86400.0) - 2451545.0) / 36525.0;
	const double T2 = T * T;
	const double T3 = T2 * T;

	// IAU 1976 Lieske precession angles
	const double zetaA  = (2306.2181 * T + 0.30188 * T2 + 0.017998 * T3) * kArcsecToRad;
	const double zA     = (2306.2181 * T + 1.09468 * T2 + 0.018203 * T3) * kArcsecToRad;
	const double thetaA = (2004.3109 * T - 0.42665 * T2 - 0.041833 * T3) * kArcsecToRad;

	// IAU 1980 nutation + equation of the equinoxes
	double dPsi = 0.0;
	double dEps = 0.0;
	double eps0 = 0.0;
	computeNutationIau1980(T, dPsi, dEps, eps0);
	const double eps  = eps0 + dEps;
	const double eqEq = dPsi * std::cos(eps0);

	auto rotate = [&](const Vec3d& vJ2k) -> Vec3d {
		// J2000 -> MOD -> TOD -> TEME
		const Vec3d mod  = rotZ(rotY(rotZ(vJ2k, -zetaA), thetaA), -zA);
		const Vec3d tod  = rotX(rotZ(rotX(mod, eps0), -dPsi), -eps);
		return rotZ(tod, eqEq);
	};

	posTemeKm = rotate(posJ2kKm);
	velTemeKmS = rotate(velJ2kKmS);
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

	constexpr double kRadToDeg = 180.0 / M_PI;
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
