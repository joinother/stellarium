#include "StelOhosAstroJobs.hpp"

#include <QJsonArray>
#include <QJsonValue>

#include <algorithm>
#include <cmath>
#include <limits>

#include "PlanetaryCalendarHelper.hpp"
#include "StelOhosAstroWorker.hpp"
#include "StelUtils.hpp"
#include "core/astro/AstroEclipseGeometry.hpp"
#include "core/astro/AstroTransitGeometry.hpp"
#include "planetsephems/sidereal_time.h"

namespace
{

constexpr double kSynodicMonth = 29.530588853;
constexpr double kReferenceNewMoon = 2451550.09765;
constexpr double kDaysPerMonth = 30.436875;

double sarosForSolar(double jd)
{
	const double brownLunation = std::round((jd - 2423436.40347) / 29.530588);
	const int lunarNumber = static_cast<int>(brownLunation) + 1 - 953;
	const int nodeNumber = lunarNumber + 105;
	const int sarosSeed = 136 + 38 * nodeNumber;
	const int nodeShift = -61 * nodeNumber;
	const int sarosCorrection = qFloor(nodeShift / 358.0 + 0.5 - nodeNumber / (12.0 * 358.0 * 358.0));
	int saros = 1 + ((sarosSeed + sarosCorrection * 223 - 1) % 223);
	if (sarosSeed + sarosCorrection * 223 - 1 < 0) saros -= 223;
	if (saros < -223) saros += 223;
	return saros;
}

double sarosForLunar(double jd)
{
	const double q = std::round((jd - 2423436.40347) / 29.530588 - 0.25);
	const int lunarNumber = static_cast<int>(q) + 1 - 953;
	const int nodeNumber = lunarNumber + 105;
	const int sarosSeed = 148 + 38 * nodeNumber;
	const int nodeShift = -61 * nodeNumber;
	const int sarosCorrection = qFloor(nodeShift / 358.0 + 0.5 - nodeNumber / (12.0 * 358.0 * 358.0));
	int saros = 1 + ((sarosSeed + sarosCorrection * 223 - 1) % 223);
	if (sarosSeed + sarosCorrection * 223 - 1 < 0) saros -= 223;
	if (saros < -223) saros += 223;
	return saros;
}

struct LocalSolarDesktop
{
	bool visible = false;
	bool central = false;
	double maxJd = 0.0;
	double maxMagnitude = 0.0;
	double maxAltitude = 0.0;
	double firstJd = 0.0;
	double lastJd = 0.0;
	bool firstSunrise = false;
	bool lastSunset = false;
	double centralStartJd = 0.0;
	double centralEndJd = 0.0;
	double centralL2 = 0.0;
};

LocalSolarDesktop computeDesktopLocalSolar(const astro::AstroCalcContext& ctx, double seedJD,
	double latDeg, double lonDeg, double altM)
{
	LocalSolarDesktop out;
	double JD = seedJD;
	double magLocal = 0.0;
	double altitudeMideclipse = 0.0;
	double dt = 1.0;
	int iteration = 0;
	astro::LocalSolarEclipseParams eclipseData = astro::localSolarEclipseAt(ctx, JD, 0, false, latDeg, lonDeg, altM);
	while (std::abs(dt) > 0.000001 && iteration < 20)
	{
		eclipseData = astro::localSolarEclipseAt(ctx, JD, 0, false, latDeg, lonDeg, altM);
		dt = eclipseData.dt;
		JD += dt / 24.0;
		++iteration;
		magLocal = eclipseData.magnitude;
		altitudeMideclipse = eclipseData.altitude;
	}
	out.maxJd = JD;
	out.maxMagnitude = magLocal;
	out.maxAltitude = altitudeMideclipse;
	if (!(magLocal > 0.0))
		return out;

	double altitudeFirstcontact = 0.0;
	double altitudeLastcontact = 0.0;
	double JD1 = JD;
	double JDmax = JD;
	double JD4 = JD;
	iteration = 0;
	eclipseData = astro::localSolarEclipseAt(ctx, JD1, -1, false, latDeg, lonDeg, altM);
	dt = eclipseData.dt;
	while (std::abs(dt) > 0.000001 && iteration < 20)
	{
		eclipseData = astro::localSolarEclipseAt(ctx, JD1, -1, false, latDeg, lonDeg, altM);
		dt = eclipseData.dt;
		JD1 += dt / 24.0;
		++iteration;
		altitudeFirstcontact = eclipseData.altitude;
	}
	iteration = 0;
	eclipseData = astro::localSolarEclipseAt(ctx, JD4, 1, false, latDeg, lonDeg, altM);
	dt = eclipseData.dt;
	while (std::abs(dt) > 0.000001 && iteration < 20)
	{
		eclipseData = astro::localSolarEclipseAt(ctx, JD4, 1, false, latDeg, lonDeg, altM);
		dt = eclipseData.dt;
		JD4 += dt / 24.0;
		++iteration;
		altitudeLastcontact = eclipseData.altitude;
	}

	if (!(altitudeMideclipse > -0.3 || altitudeFirstcontact > -0.3 || altitudeLastcontact > -0.3))
		return out;
	out.visible = true;
	out.firstSunrise = altitudeFirstcontact < -0.3;
	out.lastSunset = altitudeLastcontact < -0.3;

	if (altitudeFirstcontact < -0.3 && altitudeLastcontact > -0.3)
	{
		for (int j = 0; j <= 5; ++j)
		{
			eclipseData = astro::localSolarEclipseAt(ctx, JD - 5.0 / 1440.0, 0, false, latDeg, lonDeg, altM);
			const double alt1 = eclipseData.altitude + 0.3;
			eclipseData = astro::localSolarEclipseAt(ctx, JD + 5.0 / 1440.0, 0, false, latDeg, lonDeg, altM);
			const double alt2 = eclipseData.altitude + 0.3;
			const double dts = 0.006944444 * alt1 / (alt2 - alt1);
			JD = JD - 5.0 / 1440.0 - dts;
			eclipseData = astro::localSolarEclipseAt(ctx, JD, 0, false, latDeg, lonDeg, altM);
		}
		if (altitudeMideclipse > -0.3)
		{
			JD1 = JD;
		}
		else
		{
			JD1 = JD;
			JDmax = JD;
			magLocal = eclipseData.magnitude;
		}
	}
	if (altitudeFirstcontact > -0.3 && altitudeLastcontact < -0.3)
	{
		for (int j = 0; j <= 5; ++j)
		{
			eclipseData = astro::localSolarEclipseAt(ctx, JD - 5.0 / 1440.0, 0, false, latDeg, lonDeg, altM);
			const double alt1 = eclipseData.altitude + 0.3;
			eclipseData = astro::localSolarEclipseAt(ctx, JD + 5.0 / 1440.0, 0, false, latDeg, lonDeg, altM);
			const double alt2 = eclipseData.altitude + 0.3;
			const double dts = 0.006944444 * alt1 / (alt2 - alt1);
			JD = JD - 5.0 / 1440.0 - dts;
			eclipseData = astro::localSolarEclipseAt(ctx, JD, 0, false, latDeg, lonDeg, altM);
		}
		if (altitudeMideclipse > -0.3)
		{
			JD4 = JD;
		}
		else
		{
			JD4 = JD;
			JDmax = JD;
			magLocal = eclipseData.magnitude;
		}
	}

	iteration = 0;
	double JD2 = JD;
	eclipseData = astro::localSolarEclipseAt(ctx, JD2, -1, true, latDeg, lonDeg, altM);
	dt = eclipseData.dt;
	while (std::abs(dt) > 0.000001 && iteration < 20)
	{
		eclipseData = astro::localSolarEclipseAt(ctx, JD2, -1, true, latDeg, lonDeg, altM);
		dt = eclipseData.dt;
		JD2 += dt / 24.0;
		++iteration;
	}
	const double C2altitude = eclipseData.altitude;
	iteration = 0;
	double JD3 = JD;
	eclipseData = astro::localSolarEclipseAt(ctx, JD3, 1, true, latDeg, lonDeg, altM);
	dt = eclipseData.dt;
	while (std::abs(dt) > 0.000001 && iteration < 20)
	{
		eclipseData = astro::localSolarEclipseAt(ctx, JD3, 1, true, latDeg, lonDeg, altM);
		dt = eclipseData.dt;
		JD3 += dt / 24.0;
		++iteration;
	}
	const double C3altitude = eclipseData.altitude;
	if (eclipseData.ce > 0.0 && (C2altitude > -0.3 || C3altitude > -0.3))
	{
		out.central = true;
		out.centralL2 = eclipseData.L2;
		if (eclipseData.L2 < 0.0)
			std::swap(JD2, JD3);
		out.centralStartJd = JD2;
		out.centralEndJd = JD3;
	}

	out.maxJd = JDmax;
	out.maxMagnitude = magLocal;
	out.firstJd = JD1;
	out.lastJd = JD4;
	return out;
}

struct OhosSolarMapBesselSample
{
	double jd = 0.0;
	double gmstRad = 0.0;
	Vec3d xAxis, yAxis, sAxis;
	double x0 = 0.0, y0 = 0.0, L1 = 0.0, L2 = 0.0, tanF1 = 0.0, tanF2 = 0.0;
};

double sepAngleRad(const Vec3d& a, const Vec3d& b)
{
	const double an = a.norm();
	const double bn = b.norm();
	if (!(an > 1e-12) || !(bn > 1e-12) || !std::isfinite(an) || !std::isfinite(bn))
		return 10.0;
	return std::acos(std::max(-1.0, std::min(1.0, a.dot(b) / (an * bn))));
}

QJsonObject buildSolarEclipseMap(const astro::AstroCalcContext& ctx, double approxJD)
{
	QJsonObject mapObj;
	if (!ctx.earth || !ctx.sun || !ctx.moon || !std::isfinite(approxJD) || approxJD <= 0.0)
		return mapObj;
	const double eventJD = approxJD;
	const double rE = ctx.earth->getEquatorialRadius();
	const double rS = ctx.sun->getEquatorialRadius();
	const double rM = ctx.moon->getEquatorialRadius();
	auto eqPos = [&](const PlanetP& body, double jd) -> Vec3d {
		return ctx.equinoxEquatorialPosition(body, ctx.earth, jd);
	};
	auto solSepFn = [&](double jd) -> double {
		return sepAngleRad(eqPos(ctx.moon, jd), eqPos(ctx.sun, jd));
	};
	constexpr double invPhi = 0.6180339887498949;
	double lo = eventJD - 0.16, hi = eventJD + 0.16;
	double c = hi - (hi - lo) * invPhi, d = lo + (hi - lo) * invPhi;
	double fc = solSepFn(c), fd = solSepFn(d);
	for (int it = 0; it < 22; ++it)
	{
		if (fc < fd) { hi = d; d = c; fd = fc; c = hi - (hi - lo) * invPhi; fc = solSepFn(c); }
		else { lo = c; c = d; fc = fd; d = lo + (hi - lo) * invPhi; fd = solSepFn(d); }
	}
	const double maxJD = 0.5 * (lo + hi);
	QVector<OhosSolarMapBesselSample> samples;
	samples.reserve(73);
	QJsonArray centralPath;
	QJsonArray centralNorth;
	QJsonArray centralSouth;
	struct CentralTrackSample {
		int sampleIdx;
		double jd;
		double lat;
		double lon;
		double rAxis;
		double rShadow;
		double mag;
	};
	QVector<CentralTrackSample> centralSamples;
	centralSamples.reserve(73);
	bool touchesEarth = false;
	double globalMaxMag = 0.0;
	double bestCentralRAxis = 2.0;
	double greatestLat = 0.0;
	double greatestLon = 0.0;
	double greatestJD = maxJD;
	bool hasGreatest = false;
	double bestLimbMag = -1.0;
	const int sampleCount = 72;
	const double halfWindow = 0.145;
	for (int si = 0; si <= sampleCount; ++si)
	{
		const double t = maxJD - halfWindow + (2.0 * halfWindow * si) / sampleCount;
		const Vec3d eqS = eqPos(ctx.sun, t);
		const Vec3d eqM = eqPos(ctx.moon, t);
		if (!(eqS.norm() > 1e-12) || !(eqM.norm() > 1e-12)) continue;
		const Vec3d diff = eqS - eqM;
		const double diffNorm = diff.norm();
		if (!(diffNorm > 1e-12)) continue;
		const Vec3d sAxis = diff / diffNorm;
		Vec3d xAxis(-sAxis[1], sAxis[0], 0.0);
		if (xAxis.norm() <= 1e-9) xAxis = Vec3d(1.0, 0.0, 0.0);
		else xAxis.normalize();
		const Vec3d yAxis(
			sAxis[1] * xAxis[2] - sAxis[2] * xAxis[1],
			sAxis[2] * xAxis[0] - sAxis[0] * xAxis[2],
			sAxis[0] * xAxis[1] - sAxis[1] * xAxis[0]);
		const double x0 = eqM.dot(xAxis) / rE;
		const double y0 = eqM.dot(yAxis) / rE;
		const double zM = eqM.dot(sAxis) / rE;
		const double sinF1 = qBound(0.0, (rS + rM) / diffNorm, 0.5);
		const double cosF1 = std::sqrt(1.0 - sinF1 * sinF1);
		const double tanF1 = sinF1 / cosF1;
		const double sinF2 = qBound(0.0, (rS - rM) / diffNorm, 0.5);
		const double cosF2 = std::sqrt(1.0 - sinF2 * sinF2);
		const double tanF2 = sinF2 / cosF2;
		const double L1 = zM * tanF1 + (rM / rE) / cosF1;
		const double L2 = zM * tanF2 - (rM / rE) / cosF2;
		const double rAxis = std::hypot(x0, y0);
		if (rAxis < 1.0 + L1)
			touchesEarth = true;
		const double gmstDeg = ctx.siderealTimeDeg(t);
		const double gmstRad = gmstDeg * M_PI / 180.0;
		const int sIdx = samples.size();
		OhosSolarMapBesselSample bs;
		bs.jd = t;
		bs.gmstRad = gmstRad;
		bs.xAxis = xAxis;
		bs.yAxis = yAxis;
		bs.sAxis = sAxis;
		bs.x0 = x0;
		bs.y0 = y0;
		bs.L1 = L1;
		bs.L2 = L2;
		bs.tanF1 = tanF1;
		bs.tanF2 = tanF2;
		samples.append(bs);
		if (rAxis < 0.998)
		{
			const double zeta0 = std::sqrt(1.0 - rAxis * rAxis);
			const Vec3d pC = xAxis * x0 + yAxis * y0 + sAxis * zeta0;
			const double cLat = std::asin(qBound(-1.0, pC[2], 1.0)) * M_180_PI;
			const double cRaDeg = std::atan2(pC[1], pC[0]) * M_180_PI;
			const double cLon = StelUtils::fmodpos(cRaDeg - gmstDeg + 180.0, 360.0) - 180.0;
			QJsonArray pt;
			pt.append(std::round(cLat * 100.0) / 100.0);
			pt.append(std::round(cLon * 100.0) / 100.0);
			centralPath.append(pt);
			const double l2c = L2 - zeta0 * tanF2;
			const double l1c = L1 - zeta0 * tanF1;
			const double magC = l1c / std::max(1e-6, l1c + l2c);
			if (magC > globalMaxMag) globalMaxMag = magC;
			centralSamples.append({sIdx, t, cLat, cLon, rAxis, std::fabs(l2c), magC});
			if (rAxis < bestCentralRAxis)
			{
				bestCentralRAxis = rAxis;
				greatestLat = cLat;
				greatestLon = cLon;
				greatestJD = t;
				hasGreatest = true;
			}
		}
		else if (rAxis < 1.0 + L1)
		{
			const double distLimb = std::max(0.0, rAxis - 1.0);
			const double magLimb = (L1 - distLimb) / std::max(1e-6, L1 + L2);
			if (magLimb > globalMaxMag) globalMaxMag = magLimb;
			if (!hasGreatest && magLimb > bestLimbMag && rAxis > 1e-6)
			{
				bestLimbMag = magLimb;
				const Vec3d pLimb = (xAxis * x0 + yAxis * y0) / rAxis;
				greatestLat = std::asin(qBound(-1.0, pLimb[2], 1.0)) * M_180_PI;
				const double lRaDeg = std::atan2(pLimb[1], pLimb[0]) * M_180_PI;
				greatestLon = StelUtils::fmodpos(lRaDeg - gmstDeg + 180.0, 360.0) - 180.0;
				greatestJD = t;
			}
		}
	}
	for (int ci = 0; ci < centralSamples.size(); ++ci)
	{
		const CentralTrackSample& cs = centralSamples.at(ci);
		const OhosSolarMapBesselSample& bs = samples.at(cs.sampleIdx);
		const int prevIdx = qMax(0, cs.sampleIdx - 1);
		const int nextIdx = qMin(samples.size() - 1, cs.sampleIdx + 1);
		const double vx = samples.at(nextIdx).x0 - samples.at(prevIdx).x0;
		const double vy = samples.at(nextIdx).y0 - samples.at(prevIdx).y0;
		const double vNorm = std::hypot(vx, vy);
		double nx = 0.0, ny = 1.0;
		if (vNorm > 1e-9)
		{
			nx = -vy / vNorm;
			ny = vx / vNorm;
		}
		if (ny < 0.0) { nx = -nx; ny = -ny; }
		const double rEdge = std::max(0.004, cs.rShadow);
		auto projectEdge = [&](double sign) -> QJsonArray {
			double px = bs.x0 + sign * nx * rEdge;
			double py = bs.y0 + sign * ny * rEdge;
			const double pr = std::hypot(px, py);
			if (pr > 0.999)
			{
				px = (px / pr) * 0.999;
				py = (py / pr) * 0.999;
			}
			const double zeta = std::sqrt(std::max(0.0, 1.0 - px * px - py * py));
			const Vec3d pEq = bs.xAxis * px + bs.yAxis * py + bs.sAxis * zeta;
			const double eLat = std::asin(qBound(-1.0, pEq[2], 1.0)) * M_180_PI;
			const double eRaDeg = std::atan2(pEq[1], pEq[0]) * M_180_PI;
			const double eLon = StelUtils::fmodpos(eRaDeg - bs.gmstRad * M_180_PI + 180.0, 360.0) - 180.0;
			QJsonArray pt;
			pt.append(std::round(eLat * 100.0) / 100.0);
			pt.append(std::round(eLon * 100.0) / 100.0);
			return pt;
		};
		centralNorth.append(projectEdge(1.0));
		centralSouth.append(projectEdge(-1.0));
	}
	if (!touchesEarth || globalMaxMag <= 0.01)
		return mapObj;
	QJsonArray besselSamples;
	for (const OhosSolarMapBesselSample& bs : samples)
	{
		const double cg = std::cos(bs.gmstRad);
		const double sg = std::sin(bs.gmstRad);
		QJsonArray row;
		row.append(bs.sAxis[0] * cg + bs.sAxis[1] * sg);
		row.append(-bs.sAxis[0] * sg + bs.sAxis[1] * cg);
		row.append(bs.sAxis[2]);
		row.append(bs.xAxis[0] * cg + bs.xAxis[1] * sg);
		row.append(-bs.xAxis[0] * sg + bs.xAxis[1] * cg);
		row.append(bs.xAxis[2]);
		row.append(bs.yAxis[0] * cg + bs.yAxis[1] * sg);
		row.append(-bs.yAxis[0] * sg + bs.yAxis[1] * cg);
		row.append(bs.yAxis[2]);
		row.append(bs.x0);
		row.append(bs.y0);
		row.append(bs.L1);
		row.append(bs.tanF1);
		row.append(bs.L2);
		row.append(bs.tanF2);
		besselSamples.append(row);
	}
	mapObj["kind"] = "solar";
	mapObj["fieldEncoding"] = "bessel-basis-v1";
	mapObj["besselSamples"] = besselSamples;
	mapObj["centralPath"] = centralPath;
	if (centralNorth.size() >= 2 && centralSouth.size() == centralNorth.size())
	{
		mapObj["centralNorth"] = centralNorth;
		mapObj["centralSouth"] = centralSouth;
	}
	if (hasGreatest || bestLimbMag > 0.0)
	{
		mapObj["greatestLat"] = std::round(greatestLat * 100.0) / 100.0;
		mapObj["greatestLon"] = std::round(greatestLon * 100.0) / 100.0;
		mapObj["greatestJD"] = greatestJD;
	}
	return mapObj;
}

QJsonObject buildLunarEclipseMap(const astro::AstroCalcContext& ctx, double approxJD)
{
	QJsonObject mapObj;
	if (!ctx.earth || !ctx.sun || !ctx.moon || !std::isfinite(approxJD) || approxJD <= 0.0)
		return mapObj;
	const astro::LunarEclipseMaximum maxData = astro::lunarEclipseMaximumAt(ctx, approxJD);
	if (!maxData.valid || maxData.penumbralMagnitude <= 0.05)
		return mapObj;
	const double maxJD = maxData.jd;
	const double p1JD = astro::lunarEclipseContactJd(ctx, maxJD, true, 0);
	const double p4JD = astro::lunarEclipseContactJd(ctx, maxJD, false, 0);
	bool hasUmbral = maxData.umbralMagnitude > 0.0;
	const double u1JD = hasUmbral ? astro::lunarEclipseContactJd(ctx, maxJD, true, 1) : p1JD;
	const double u4JD = hasUmbral ? astro::lunarEclipseContactJd(ctx, maxJD, false, 1) : p4JD;
	const double mainStartJD = hasUmbral ? u1JD : p1JD;
	const double mainEndJD = hasUmbral ? u4JD : p4JD;
	auto subPointFor = [&](double jd, double& outLat, double& outLon) -> bool {
		const Vec3d eq = ctx.equinoxEquatorialPosition(ctx.moon, ctx.earth, jd);
		const double eqN = eq.norm();
		if (!std::isfinite(eqN) || eqN <= 1e-12) return false;
		const double gmstDeg = ctx.siderealTimeDeg(jd);
		const double raDeg = std::atan2(eq[1], eq[0]) * M_180_PI;
		outLat = std::asin(qBound(-1.0, eq[2] / eqN, 1.0)) * M_180_PI;
		outLon = StelUtils::fmodpos(raDeg - gmstDeg + 180.0, 360.0) - 180.0;
		return true;
	};
	QJsonArray subPts;
	const QVector<double> contactJDs = {p1JD, mainStartJD, maxJD, mainEndJD, p4JD};
	for (double cjd : contactJDs)
	{
		double slat = 0.0, slon = 0.0;
		if (subPointFor(cjd, slat, slon))
		{
			QJsonArray pt;
			pt.append(std::round(slat * 10.0) / 10.0);
			pt.append(std::round(slon * 10.0) / 10.0);
			subPts.append(pt);
		}
	}
	if (subPts.isEmpty())
		return mapObj;
	mapObj["kind"] = "lunar";
	mapObj["subLunarPoints"] = subPts;
	return mapObj;
}

double epochMillis(double jd)
{
	return std::round((jd - 2440587.5) * 86400000.0);
}

double solarObscurationFraction(const astro::LocalSolarEclipseParams& peak, bool central, bool total, double kRatio)
{
	if (!(peak.magnitude > 0.0))
		return 0.0;
	if (central)
		return total ? 1.0 : qBound(0.0, kRatio * kRatio, 1.0);
	const double denom = std::max(1e-6, peak.L1 + peak.L2);
	const double dist = std::max(0.0, peak.L1 - peak.magnitude * denom);
	const double dNorm = (2.0 * dist) / denom;
	const double r1 = 1.0;
	const double r2 = kRatio;
	if (dNorm >= r1 + r2)
		return 0.0;
	if (dNorm <= std::fabs(r1 - r2))
		return (r2 >= r1) ? 1.0 : qBound(0.0, r2 * r2, 1.0);
	const double a1 = std::acos(qBound(-1.0, (dNorm * dNorm + r1 * r1 - r2 * r2) / (2.0 * dNorm * r1), 1.0));
	const double a2 = std::acos(qBound(-1.0, (dNorm * dNorm + r2 * r2 - r1 * r1) / (2.0 * dNorm * r2), 1.0));
	const double tri = 0.5 * std::sqrt(std::max(0.0,
		(-dNorm + r1 + r2) * (dNorm + r1 - r2) * (dNorm - r1 + r2) * (dNorm + r1 + r2)));
	return qBound(0.0, (r1 * r1 * a1 + r2 * r2 * a2 - tri) / M_PI, 1.0);
}

QJsonObject errorResult(const QString& message)
{
	QJsonObject r;
	r["ok"] = false;
	r["error"] = message;
	return r;
}

Vec3d contextDirectionFrom(const astro::AstroCalcContext& ctx, const PlanetP& observer,
	const PlanetP& target, double jd)
{
	bool ok = false;
	const Vec3d dir = astro::transitDirectionVsop(ctx, observer, target, jd, &ok);
	if (!ok)
		return Vec3d(std::numeric_limits<double>::quiet_NaN());
	return dir;
}

double contextTopocentricAlt(const astro::AstroCalcContext& ctx, const PlanetP& observer,
	const PlanetP& target, double jd, double latDeg, double lonDeg)
{
	if (!observer || !target)
		return std::numeric_limits<double>::quiet_NaN();
	if (observer == ctx.earth)
		return ctx.geometricAltitudeDeg(ctx.equinoxEquatorialPosition(target, observer, jd),
			observer, jd, latDeg, lonDeg);
	const Vec3d dir = contextDirectionFrom(ctx, observer, target, jd);
	const double dNorm = dir.norm();
	if (!std::isfinite(dNorm) || dNorm <= 1e-12)
		return std::numeric_limits<double>::quiet_NaN();
	const Mat4d toEq = ctx.observerRotEquatorialToVsop87.transpose();
	const Vec3d eq = toEq * (dir / dNorm);
	const double eqNorm = eq.norm();
	if (!std::isfinite(eqNorm) || eqNorm <= 1e-12)
		return std::numeric_limits<double>::quiet_NaN();
	const double ra = std::atan2(eq[1], eq[0]);
	const double dec = std::asin(qBound(-1.0, eq[2] / eqNorm, 1.0));
	const double lstRad = (ctx.observerSiderealTimeDeg(jd) + lonDeg) * M_PI / 180.0;
	const double latRad = latDeg * M_PI / 180.0;
	const double ha = lstRad - ra;
	const double sinAlt = std::sin(latRad) * std::sin(dec) + std::cos(latRad) * std::cos(dec) * std::cos(ha);
	return std::asin(qBound(-1.0, sinAlt, 1.0)) * M_180_PI;
}

} // namespace

QJsonObject ohosBuildEarthEclipsesJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control)
{
	if (!ctx.earth || !ctx.sun || !ctx.moon)
		return errorResult(QStringLiteral("solar system ephemeris unavailable"));
	const QString observerName = ctx.formatting.planetName.isEmpty() ? QStringLiteral("Earth") : ctx.formatting.planetName;
	if (observerName != QLatin1String("Earth"))
		return errorResult(QStringLiteral("earth eclipse worker requires Earth observer"));

	int months = options.value("months").toInt(36);
	months = qBound(1, months, 60);
	QString kind = options.value("kind").toString().trimmed().toLower();
	if (kind != "solar" && kind != "lunar" && kind != "all")
		kind = "all";
	const bool wantSolar = (kind == "all" || kind == "solar");
	const bool wantLunar = (kind == "all" || kind == "lunar");
	double startJD = options.value("jd").toDouble(0.0);
	if (!(std::isfinite(startJD) && startJD > 0.0))
		startJD = ctx.currentJd;
	const double limitJD = startJD + months * kDaysPerMonth;
	const double latDeg = ctx.formatting.latitude;
	const double lonDeg = ctx.formatting.longitude;
	const double altM = ctx.formatting.altitudeM;

	QJsonArray events;
	const int firstLunation = static_cast<int>(std::floor((startJD - kReferenceNewMoon) / kSynodicMonth)) - 1;
	const int totalLunations = std::max(1, static_cast<int>(std::ceil((limitJD - startJD) / kSynodicMonth)) + 3);
	control.setExposeTotalLunations(true);
	control.setProgress(0, totalLunations);

	for (int lun = 0; lun < totalLunations; ++lun)
	{
		if (control.isCancelled())
		{
			QJsonObject cancelled;
			cancelled["ok"] = false;
			cancelled["error"] = "cancelled";
			return cancelled;
		}
		const double estimate = kReferenceNewMoon + (firstLunation + lun) * kSynodicMonth;
		if (wantSolar)
		{
			const double newMoonJD = astro::solarJDofMinimumDistance(ctx, estimate);
			if (newMoonJD >= startJD && newMoonJD <= limitJD)
			{
				const astro::SolarEclipseData data = astro::solarEclipseDataAt(ctx, newMoonJD);
				if (data.magnitude > 0.0)
				{
					const astro::SolarBesselElements bessel = astro::solarBesselAt(ctx, newMoonJD);
					double gamma = std::sqrt(bessel.x * bessel.x + bessel.y * bessel.y);
					if (bessel.y < 0.0)
						gamma = -gamma;
					// Desktop AstroCalcDialog::generateSolarEclipses() classification.
					QString type = QStringLiteral("偏食");
					const double absGamma = std::abs(gamma);
					if (absGamma > 0.9972 && absGamma < (1.5433 + bessel.L2))
					{
						if (absGamma < 0.9972 + std::abs(bessel.L2) && data.dRatio > 1.0)
							type = QStringLiteral("全食");
						else if (absGamma < 0.9972 + std::abs(bessel.L2) && data.dRatio < 1.0)
							type = QStringLiteral("环食");
					}
					else
					{
						if (bessel.L2 < 0.0)
							type = QStringLiteral("全食");
						else if (bessel.L2 > 0.0047)
							type = QStringLiteral("环食");
						else if (bessel.L2 > 0.0 && bessel.L2 < 0.0047)
						{
							if (bessel.L2 < 0.00464 * std::sqrt(std::max(0.0, 1.0 - gamma * gamma)))
								type = QStringLiteral("中心食");
							else
								type = QStringLiteral("环食");
						}
						else if (data.duration < 0.0)
							type = QStringLiteral("全食");
						else if (data.duration > 0.0)
							type = QStringLiteral("环食");
						else if (data.magnitude >= 1.0)
							type = QStringLiteral("中心食");
					}
					QJsonObject ev;
					ev["kind"] = "solar";
					ev["type"] = type;
					ev["jd"] = newMoonJD;
					ev["date"] = ctx.formatLocalIso(newMoonJD);
					ev["magnitude"] = data.magnitude;
					ev["pathWidthKm"] = data.pathWidth;
					ev["gamma"] = gamma;
					ev["saros"] = sarosForSolar(newMoonJD);
					ev["durationMin"] = data.duration;
					ev["centralLat"] = data.latDeg;
					ev["centralLng"] = data.lngDeg;

					const LocalSolarDesktop local = computeDesktopLocalSolar(ctx, newMoonJD, latDeg, lonDeg, altM);
					ev["localVisible"] = local.visible;
					if (local.visible)
					{
						ev["localMagnitude"] = local.maxMagnitude;
						ev["localMax"] = ctx.formatLocalIso(local.maxJd);
						const astro::LocalSolarEclipseParams maxParams = astro::localSolarEclipseAt(
							ctx, local.maxJd, 0, false, latDeg, lonDeg, altM);
						ev["localSunAltitude"] = maxParams.altitude;
						ev["localFirstContact"] = ctx.formatLocalIso(local.firstJd);
						ev["localLastContact"] = ctx.formatLocalIso(local.lastJd);
						ev["localFirstContactLabel"] = local.firstSunrise ? QStringLiteral("日出") : QStringLiteral("初亏");
						ev["localLastContactLabel"] = local.lastSunset ? QStringLiteral("日落") : QStringLiteral("复圆");
						if (local.central)
						{
							ev["localCentralType"] = local.centralL2 < 0.0 ? QStringLiteral("全食") : QStringLiteral("环食");
							ev["localCentralStart"] = ctx.formatLocalIso(local.centralStartJd);
							ev["localCentralEnd"] = ctx.formatLocalIso(local.centralEndJd);
						}
					}
					events.append(ev);
				}
			}
		}
		if (wantLunar)
		{
			const double approximateFullMoon = estimate + kSynodicMonth * 0.5;
			const astro::LunarEclipseMaximum maxData = astro::lunarEclipseMaximumAt(ctx, approximateFullMoon);
			if (maxData.valid && maxData.jd >= startJD && maxData.jd <= limitJD && maxData.penumbralMagnitude > 0.0)
			{
				QString type = QStringLiteral("半影食");
				if (maxData.umbralMagnitude >= 1.0) type = QStringLiteral("全食");
				else if (maxData.umbralMagnitude > 0.0) type = QStringLiteral("偏食");
				const Vec3d moonEq = ctx.equinoxEquatorialPosition(ctx.moon, ctx.earth, maxData.jd);
				const double altitudeDeg = ctx.equatorialAltitudeDeg(moonEq, ctx.earth, maxData.jd, latDeg, lonDeg);
				QString visibility = QStringLiteral("不可见");
				if (altitudeDeg >= 45.0) visibility = QStringLiteral("观测条件极佳");
				else if (altitudeDeg >= 30.0) visibility = QStringLiteral("观测条件良好");
				else if (altitudeDeg >= 0.0) visibility = QStringLiteral("月亮较低");
				if (maxData.umbralMagnitude < 1.0 && maxData.penumbralMagnitude < 0.7)
					visibility = QStringLiteral("不易肉眼观测");
				if (altitudeDeg < 0.0)
					visibility = QStringLiteral("不可见");

				QJsonObject ev;
				ev["kind"] = "lunar";
				ev["type"] = type;
				ev["jd"] = maxData.jd;
				ev["date"] = ctx.formatLocalIso(maxData.jd);
				ev["magnitude"] = maxData.umbralMagnitude > 0.0 ? maxData.umbralMagnitude : maxData.penumbralMagnitude;
				ev["saros"] = sarosForLunar(maxData.jd);
				ev["gamma"] = maxData.gamma;
				ev["penumbralMagnitude"] = maxData.penumbralMagnitude;
				ev["umbralMagnitude"] = maxData.umbralMagnitude;
				ev["localMoonAltitude"] = altitudeDeg;
				ev["visibility"] = visibility;
				events.append(ev);
			}
		}
		control.setProgress(lun + 1, totalLunations);
	}

	QVector<QJsonObject> sorted;
	sorted.reserve(events.size());
	for (const QJsonValue& v : events)
		if (v.isObject()) sorted.append(v.toObject());
	std::sort(sorted.begin(), sorted.end(), [](const QJsonObject& a, const QJsonObject& b) {
		return a.value("jd").toDouble() < b.value("jd").toDouble();
	});
	QJsonArray filtered;
	for (const QJsonObject& ev : sorted)
	{
		if (kind != "all" && ev.value("kind").toString() != kind)
			continue;
		filtered.append(ev);
	}
	const auto& meta = PlanetaryCalendarHelper::metaForPlanet("Earth");
	QJsonObject result;
	result["ok"] = true;
	result["kind"] = kind;
	result["observerPlanet"] = "Earth";
	result["observerPlanetZh"] = QString::fromUtf8(meta.nameZh);
	result["eclipses"] = filtered;
	return result;
}

QJsonObject ohosBuildEarthPlanetaryTransitsJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control)
{
	if (!ctx.earth || !ctx.sun)
		return errorResult(QStringLiteral("solar system ephemeris unavailable"));
	const int years = qBound(1, options.value("years").toInt(20), 100);
	double startJD = options.value("jd").toDouble(0.0);
	if (!(std::isfinite(startJD) && startJD > 0.0))
		startJD = ctx.currentJd;
	const double stopJD = startJD + static_cast<double>(years) * 365.2425;
	const double latDeg = ctx.formatting.latitude;
	const double lonDeg = ctx.formatting.longitude;
	const double altM = ctx.formatting.altitudeM;

	struct Candidate
	{
		const char* name;
		const char* nameZh;
		double referenceJD;
		double synodicPeriod;
	};
	const Candidate candidates[2] = {
		{"Mercury", "水星", 2451612.023, 115.8774771},
		{"Venus", "金星", 2451996.706, 583.921361}
	};
	int totalConjunctions = 0;
	for (const Candidate& candidate : candidates)
	{
		const int conjunctions = static_cast<int>(std::ceil((stopJD - startJD) / candidate.synodicPeriod)) + 3;
		totalConjunctions += std::max(1, conjunctions);
	}
	control.setExposeTotalLunations(false);
	control.setProgress(0, totalConjunctions, QStringLiteral("conjunction"));

	QVector<QJsonObject> transits;
	int doneConjunctions = 0;
	for (const Candidate& candidate : candidates)
	{
		const PlanetP object = ctx.searchByEnglishName(QString::fromLatin1(candidate.name));
		if (!object)
			continue;
		const double referenceJD = candidate.referenceJD;
		const double synodicPeriod = candidate.synodicPeriod;
		const int firstIndex = static_cast<int>(std::floor((startJD - referenceJD) / synodicPeriod)) - 1;
		const int conjunctions = static_cast<int>(std::ceil((stopJD - startJD) / synodicPeriod)) + 3;
		for (int index = 0; index < conjunctions; ++index)
		{
			if (control.isCancelled())
			{
				QJsonObject cancelled;
				cancelled["ok"] = false;
				cancelled["error"] = "cancelled";
				return cancelled;
			}
			double jd = referenceJD + (firstIndex + index) * synodicPeriod;
			if (jd < startJD - 2.0 || jd > stopJD + 2.0)
			{
				control.setProgress(++doneConjunctions, totalConjunctions);
				continue;
			}
			double deltaHours = 1.0;
			for (int iteration = 0; iteration < 20 && std::fabs(deltaHours) > 0.1 / 86400.0; ++iteration)
			{
				const astro::TransitElements current = astro::transitElementsAt(ctx, ctx.earth, ctx.sun, object, jd);
				const astro::TransitElements before = astro::transitElementsAt(ctx, ctx.earth, ctx.sun, object, jd - 5.0 / 1440.0);
				const astro::TransitElements after = astro::transitElementsAt(ctx, ctx.earth, ctx.sun, object, jd + 5.0 / 1440.0);
				const double xdot = (after.x - before.x) * 6.0;
				const double ydot = (after.y - before.y) * 6.0;
				const double rateSquared = xdot * xdot + ydot * ydot;
				if (!(rateSquared > 0.0))
					break;
				deltaHours = -(current.x * xdot + current.y * ydot) / rateSquared;
				jd += deltaHours / 24.0;
			}
			const astro::TransitElements geocentric = astro::transitElementsAt(ctx, ctx.earth, ctx.sun, object, jd);
			const bool inRange = jd >= startJD && jd <= stopJD
				&& std::sqrt(geocentric.x * geocentric.x + geocentric.y * geocentric.y) <= 0.9972 + geocentric.L1;
			if (inRange)
			{
				const QPair<double, astro::LocalTransitParams> middle =
					astro::refineLocalTransit(ctx, ctx.earth, ctx.sun, object, latDeg, lonDeg, altM, jd, 0, false);
				if (middle.second.magnitude > 0.0)
				{
					const QPair<double, astro::LocalTransitParams> first =
						astro::refineLocalTransit(ctx, ctx.earth, ctx.sun, object, latDeg, lonDeg, altM, middle.first, -1, false);
					const QPair<double, astro::LocalTransitParams> last =
						astro::refineLocalTransit(ctx, ctx.earth, ctx.sun, object, latDeg, lonDeg, altM, middle.first, 1, false);
					const double firstJD = std::min(first.first, last.first);
					const double lastJD = std::max(first.first, last.first);
					const QPair<double, astro::LocalTransitParams> second =
						astro::refineLocalTransit(ctx, ctx.earth, ctx.sun, object, latDeg, lonDeg, altM, middle.first, -1, true);
					const QPair<double, astro::LocalTransitParams> third =
						astro::refineLocalTransit(ctx, ctx.earth, ctx.sun, object, latDeg, lonDeg, altM, middle.first, 1, true);
					const bool hasInteriorContacts = second.second.ce > 0.0 && third.second.ce > 0.0;
					const double visibleMinutes = astro::localTransitVisibilityMinutes(
						ctx, ctx.earth, ctx.sun, object, latDeg, lonDeg, altM, firstJD, lastJD);

					const Vec3d subSolarSunEq = ctx.equinoxEquatorialPosition(ctx.sun, ctx.earth, middle.first);
					double subSolarRa = 0.0;
					double subSolarDec = 0.0;
					StelUtils::rectToSphe(&subSolarRa, &subSolarDec, subSolarSunEq);
					const double subSolarGast = get_apparent_sidereal_time(middle.first, ctx.jde(middle.first));
					const double subSolarLatDeg = subSolarDec * M_180_PI;
					double subSolarLonDeg = StelUtils::fmodpos(subSolarRa * M_180_PI - subSolarGast, 360.0);
					if (subSolarLonDeg > 180.0)
						subSolarLonDeg -= 360.0;

					Vec3d objectEq = ctx.equinoxEquatorialPosition(object, ctx.earth, middle.first);
					if (ctx.topocentricCoordinates)
						objectEq -= ctx.topocentricOffsetEquinox(latDeg, lonDeg, altM, middle.first);
					const double altitudeDeg = ctx.equatorialAltitudeDeg(objectEq, ctx.earth, middle.first, latDeg, lonDeg);
					const double minimumSeparation = astro::transitElongationRad(ctx, ctx.earth, object, middle.first) * M_180_PI;

					QJsonObject item;
					item["planet"] = QString::fromUtf8(candidate.nameZh);
					item["observerPlanet"] = QStringLiteral("Earth");
					item["observerPlanetZh"] = QStringLiteral("地球");
					item["jd"] = middle.first;
					item["middleJd"] = middle.first;
					item["date"] = ctx.formatLocalIso(middle.first);
					item["firstContact"] = ctx.formatLocalIso(firstJD);
					item["firstContactJd"] = firstJD;
					item["middle"] = ctx.formatLocalIso(middle.first);
					item["lastContact"] = ctx.formatLocalIso(lastJD);
					item["lastContactJd"] = lastJD;
					item["firstContactVisible"] = first.second.altitude >= -0.3;
					item["middleVisible"] = altitudeDeg >= -0.3;
					item["lastContactVisible"] = last.second.altitude >= -0.3;
					item["subSolarLatDeg"] = subSolarLatDeg;
					item["subSolarLonDeg"] = subSolarLonDeg;
					item["magnitude"] = middle.second.magnitude;
					item["minimumSeparation"] = minimumSeparation;
					item["durationMin"] = (lastJD - firstJD) * 1440.0;
					item["observableDurationMin"] = visibleMinutes;
					item["localVisible"] = visibleMinutes > 0.0;
					item["sunAltitude"] = altitudeDeg;
					bool sunOk = false;
					bool objectOk = false;
					const Vec3d earthSunDir = astro::transitDirectionVsop(ctx, ctx.earth, ctx.sun, middle.first, &sunOk);
					const Vec3d earthBodyDir = astro::transitDirectionVsop(ctx, ctx.earth, object, middle.first, &objectOk);
					if (sunOk && objectOk && earthSunDir.norm() > 1e-9 && earthBodyDir.norm() > 1e-9)
					{
						item["targetAngularDiameterArcsec"] = 2.0 * std::atan(
							ctx.sun->getEquatorialRadius() / earthSunDir.norm()) * M_180_PI * 3600.0;
						item["occulterAngularDiameterArcsec"] = 2.0 * std::atan(
							object->getEquatorialRadius() / earthBodyDir.norm()) * M_180_PI * 3600.0;
					}
					double earthOffPa = 0.0;
					double earthTrkPa = 0.0;
					if (astro::transitSkyDirection(ctx, ctx.earth, ctx.sun, object, middle.first, earthOffPa, earthTrkPa))
					{
						item["skyOffsetPositionAngleDeg"] = earthOffPa;
						item["skyTrackPositionAngleDeg"] = earthTrkPa;
					}
					if (hasInteriorContacts)
					{
						const double secondJD = std::min(second.first, third.first);
						const double thirdJD = std::max(second.first, third.first);
						item["secondContact"] = ctx.formatLocalIso(secondJD);
						item["secondContactJd"] = secondJD;
						item["thirdContact"] = ctx.formatLocalIso(thirdJD);
						item["thirdContactJd"] = thirdJD;
						item["secondContactVisible"] = second.second.altitude >= -0.3;
						item["thirdContactVisible"] = third.second.altitude >= -0.3;
					}
					transits.append(item);
				}
			}
			control.setProgress(++doneConjunctions, totalConjunctions);
		}
	}

	std::sort(transits.begin(), transits.end(), [](const QJsonObject& a, const QJsonObject& b) {
		return a.value("jd").toDouble() < b.value("jd").toDouble();
	});
	QJsonArray items;
	for (const QJsonObject& item : transits)
		items.append(item);
	QJsonObject result;
	result["ok"] = true;
	result["planetaryTransits"] = items;
	result["observerPlanet"] = QStringLiteral("Earth");
	result["observerPlanetZh"] = QStringLiteral("地球");
	return result;
}

QJsonObject ohosBuildEclipseAtLocationJob(const astro::AstroCalcContext& ctx, const QJsonObject& options)
{
	QJsonObject result;
	result["ok"] = false;
	const QString kind = options.value("kind").toString("solar").trimmed().toLower();
	const double seedJD = options.value("jd").toDouble(std::numeric_limits<double>::quiet_NaN());
	const double latDeg = options.value("lat").toDouble(std::numeric_limits<double>::quiet_NaN());
	const double lonDeg = options.value("lon").toDouble(std::numeric_limits<double>::quiet_NaN());
	const double altM = options.value("alt").toDouble(0.0);
	if (!std::isfinite(seedJD) || seedJD <= 0.0 || !std::isfinite(latDeg) || !std::isfinite(lonDeg) ||
		latDeg < -90.0 || latDeg > 90.0 || lonDeg < -180.0 || lonDeg > 180.0)
		return errorResult(QStringLiteral("invalid jd/lat/lon"));
	if (!ctx.earth || !ctx.sun || !ctx.moon)
		return errorResult(QStringLiteral("sun/earth/moon unavailable"));

	if (kind == QLatin1String("lunar"))
	{
		const astro::LunarEclipseMaximum maxData = astro::lunarEclipseMaximumAt(ctx, seedJD);
		if (!maxData.valid || !(maxData.moonSemidiameterArcsec > 0.0))
			return errorResult(QStringLiteral("lunar eclipse geometry unavailable"));
		const double maxJD = maxData.jd;
		const double umbMag = maxData.umbralMagnitude;
		const double penMag = maxData.penumbralMagnitude;
		const double p1JD = astro::lunarEclipseContactJd(ctx, maxJD, true, 0);
		const double p4JD = astro::lunarEclipseContactJd(ctx, maxJD, false, 0);
		const bool hasUmbral = umbMag > 0.0;
		const double u1JD = hasUmbral ? astro::lunarEclipseContactJd(ctx, maxJD, true, 1) : p1JD;
		const double u4JD = hasUmbral ? astro::lunarEclipseContactJd(ctx, maxJD, false, 1) : p4JD;
		const bool isTotalLunar = umbMag >= 1.0;
		const double u2JD = isTotalLunar ? astro::lunarEclipseContactJd(ctx, maxJD, true, 2) : 0.0;
		const double u3JD = isTotalLunar ? astro::lunarEclipseContactJd(ctx, maxJD, false, 2) : 0.0;
		const double mainStartJD = hasUmbral ? u1JD : p1JD;
		const double mainEndJD = hasUmbral ? u4JD : p4JD;
		auto moonAltAt = [&](double jd) -> double {
			const Vec3d eq = ctx.equinoxEquatorialPosition(ctx.moon, ctx.earth, jd);
			if (!(eq.norm() > 1e-12))
				return std::numeric_limits<double>::quiet_NaN();
			return ctx.equatorialAltitudeDeg(eq, ctx.earth, jd, latDeg, lonDeg);
		};
		const double altStart = moonAltAt(mainStartJD);
		const double altMax = moonAltAt(maxJD);
		const double altEnd = moonAltAt(mainEndJD);
		const double altC2 = isTotalLunar ? moonAltAt(u2JD) : -90.0;
		const double altC3 = isTotalLunar ? moonAltAt(u3JD) : -90.0;
		const bool visStart = std::isfinite(altStart) && altStart > -0.5;
		const bool visC2 = isTotalLunar && std::isfinite(altC2) && altC2 > -0.5;
		const bool visMax = std::isfinite(altMax) && altMax > -0.5;
		const bool visC3 = isTotalLunar && std::isfinite(altC3) && altC3 > -0.5;
		const bool visEnd = std::isfinite(altEnd) && altEnd > -0.5;
		const bool visible = visStart || visC2 || visMax || visC3 || visEnd;
		const bool fullVis = visStart && visMax && visEnd;
		QString lunarType = QStringLiteral("none");
		if (visible)
		{
			if (fullVis) lunarType = QStringLiteral("full");
			else if (!visStart && (visMax || visEnd || visC3)) lunarType = QStringLiteral("eclipse_rise");
			else if (visStart && !visEnd) lunarType = QStringLiteral("eclipse_set");
			else lunarType = QStringLiteral("partial_vis");
		}
		result["ok"] = true;
		result["kind"] = "lunar";
		result["visible"] = visible;
		result["type"] = lunarType;
		result["magnitude"] = umbMag > 0.0 ? umbMag : std::max(0.0, penMag);
		result["obscuration"] = qBound(0.0, umbMag > 0.0 ? umbMag : penMag, 1.0);
		result["durationSec"] = visible ? qMax(0.0, (mainEndJD - mainStartJD) * 86400.0) : 0.0;
		if (isTotalLunar && u3JD > u2JD)
		{
			result["totalitySec"] = (u3JD - u2JD) * 86400.0;
			result["c2At"] = epochMillis(u2JD);
			result["c3At"] = epochMillis(u3JD);
		}
		result["sunAltAtMax"] = std::isfinite(altMax) ? altMax : -90.0;
		result["visStart"] = visStart;
		result["visC2"] = visC2;
		result["visMax"] = visMax;
		result["visC3"] = visC3;
		result["visEnd"] = visEnd;
		result["maxJD"] = maxJD;
		result["maxAt"] = epochMillis(maxJD);
		result["c1At"] = epochMillis(mainStartJD);
		result["c4At"] = epochMillis(mainEndJD);
		return result;
	}

	const LocalSolarDesktop local = computeDesktopLocalSolar(ctx, seedJD, latDeg, lonDeg, altM);
	result["ok"] = true;
	result["kind"] = "solar";
	if (!local.visible || !(local.maxMagnitude > 0.005))
	{
		const astro::LocalSolarEclipseParams missParams =
			astro::localSolarEclipseAt(ctx, seedJD, 0, false, latDeg, lonDeg, altM);
		result["visible"] = false;
		result["type"] = "none";
		result["magnitude"] = 0.0;
		result["obscuration"] = 0.0;
		result["durationSec"] = 0.0;
		result["sunAltAtMax"] = missParams.altitude;
		result["maxJD"] = seedJD;
		result["maxAt"] = epochMillis(seedJD);
		return result;
	}
	const astro::LocalSolarEclipseParams peak = astro::localSolarEclipseAt(
		ctx, local.maxJd, 0, false, latDeg, lonDeg, altM);
	const bool central = local.central;
	const bool total = central && local.centralL2 < 0.0;
	const double denom = std::max(1e-6, peak.L1 + peak.L2);
	const double kRatio = std::max(0.01, (peak.L1 - peak.L2) / denom);
	const double obscuration = solarObscurationFraction(peak, central, total, kRatio);
	double durationSec = 0.0;
	if (central)
		durationSec = std::max(0.0, (local.centralEndJd - local.centralStartJd) * 86400.0);
	result["visible"] = true;
	result["type"] = central ? (total ? "total" : "annular") : "partial";
	result["magnitude"] = std::round(peak.magnitude * 1000.0) / 1000.0;
	result["obscuration"] = std::round(obscuration * 1000.0) / 1000.0;
	result["durationSec"] = std::round(durationSec);
	result["sunAltAtMax"] = std::round(peak.altitude * 10.0) / 10.0;
	result["maxJD"] = local.maxJd;
	result["maxAt"] = epochMillis(local.maxJd);
	result["c1At"] = epochMillis(local.firstJd);
	result["c4At"] = epochMillis(local.lastJd);
	if (central)
	{
		result["c2At"] = epochMillis(local.centralStartJd);
		result["c3At"] = epochMillis(local.centralEndJd);
	}
	return result;
}

QJsonObject ohosBuildEarthEclipseMapJob(const astro::AstroCalcContext& ctx, const QJsonObject& options)
{
	const QString kind = options.value("kind").toString("solar").trimmed().toLower();
	const double jd = options.value("jd").toDouble(0.0);
	if (!std::isfinite(jd) || jd <= 0.0)
		return errorResult(QStringLiteral("jd must be a positive finite Julian date"));
	const bool lunar = (kind == QLatin1String("lunar"));
	const QJsonObject mapObj = lunar ? buildLunarEclipseMap(ctx, jd) : buildSolarEclipseMap(ctx, jd);
	if (mapObj.isEmpty())
		return errorResult(lunar
			? QStringLiteral("no lunar eclipse visibility data at this instant")
			: QStringLiteral("no solar eclipse visibility data at this instant"));
	QJsonObject result;
	result["ok"] = true;
	result["jd"] = jd;
	result["eclipseMap"] = mapObj;
	return result;
}

QJsonObject ohosBuildOffEarthEclipsesJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control)
{
	QJsonObject result;
	result["ok"] = false;
	const PlanetP earth = ctx.earth;
	const PlanetP sun = ctx.sun;
	const PlanetP observerPlanet = ctx.observerPlanet;
	if (!sun || !observerPlanet)
		return errorResult(QStringLiteral("solar system ephemeris unavailable"));
	const QString obsEn = observerPlanet->getEnglishName();
	if (obsEn == QLatin1String("Earth"))
		return errorResult(QStringLiteral("off-earth eclipse worker requires non-Earth observer"));
	const auto& obsMeta = PlanetaryCalendarHelper::metaForPlanet(obsEn.toStdString());
	const QString obsZh = QString::fromUtf8(obsMeta.nameZh);
	int months = qBound(1, options.value("months").toInt(36), 60);
	QString kind = options.value("kind").toString().trimmed().toLower();
	if (kind != "solar" && kind != "lunar" && kind != "all")
		kind = "all";
	double startJD = options.value("jd").toDouble(0.0);
	if (!(std::isfinite(startJD) && startJD > 0.0))
		startJD = ctx.currentJd;
	const double limitJD = startJD + months * kDaysPerMonth;
	const double latDeg = ctx.formatting.latitude;
	const double lonDeg = ctx.formatting.longitude;
	auto formatLocal = [&](double jd) -> QString {
		if (jd <= 0.0 || !std::isfinite(jd)) return QString();
		return ctx.formatLocalIso(jd);
	};
	auto cancelledResult = []() -> QJsonObject {
		QJsonObject c;
		c["ok"] = false;
		c["error"] = "cancelled";
		return c;
	};
	result["kind"] = kind;
	result["observerPlanet"] = obsEn;
	result["observerPlanetZh"] = obsZh;
	QJsonArray items;
	QList<QJsonObject> eclipseList;
	control.setProgress(0, 1);
	constexpr double invPhi = 0.6180339887498949;
	const PlanetP parentPlanet = observerPlanet->getParent();
	const bool isMoonObserver = parentPlanet && parentPlanet->getEnglishName() != "Sun" && parentPlanet != observerPlanet;

	if (isMoonObserver)
	{
		// Natural satellite observer (e.g., Moon observing Earth eclipsing the Sun!)
		const QString parEn = parentPlanet->getEnglishName();
		const auto& parMeta = PlanetaryCalendarHelper::metaForPlanet(parEn.toStdString());
		const QString parZh = QString::fromUtf8(parMeta.nameZh);
		double orbPeriod = observerPlanet->getSiderealPeriod();
		if (!std::isfinite(orbPeriod) || orbPeriod <= 0.05)
		{
			if (obsEn == "Moon") orbPeriod = 29.530588853;
			else if (obsEn == "Phobos") orbPeriod = 0.31891;
			else if (obsEn == "Deimos") orbPeriod = 1.26244;
			else if (obsEn == "Io") orbPeriod = 1.76914;
			else if (obsEn == "Europa") orbPeriod = 3.55118;
			else if (obsEn == "Ganymede") orbPeriod = 7.15455;
			else if (obsEn == "Callisto") orbPeriod = 16.68902;
			else if (obsEn == "Titan") orbPeriod = 15.94542;
			else orbPeriod = 7.0;
		}
		// Fast planetocentric parent-Sun separation: observerPlanet->computePosition(jde) is relative to parentPlanet!
		auto fastParentSunSep = [&](double jd) -> double {
			Vec3d parPos, parVel, obsRel, obsVel;
			if (!ctx.helioState(parentPlanet, jd, parPos, parVel)) return 10.0;
			ctx.rawPosition(observerPlanet, jd, obsRel, obsVel);
			const Vec3d dPar = -obsRel;
			const Vec3d dSun = -(parPos + obsRel);
			if (!std::isfinite(dPar.norm()) || !std::isfinite(dSun.norm()) || dPar.norm() <= 0.0 || dSun.norm() <= 0.0)
				return 10.0;
			return dPar.angle(dSun);
		};
		auto evalParentSunSepExact = [&](double jd) -> double {
			const Vec3d dPar = contextDirectionFrom(ctx, observerPlanet, parentPlanet, jd);
			const Vec3d dSun = contextDirectionFrom(ctx, observerPlanet, sun, jd);
			if (!std::isfinite(dPar.norm()) || !std::isfinite(dSun.norm()) || dPar.norm() <= 0.0 || dSun.norm() <= 0.0)
				return 10.0;
			return dPar.angle(dSun);
		};
		auto recordParentEclipse = [&](double midJD) {
			const Vec3d dPar = contextDirectionFrom(ctx, observerPlanet, parentPlanet, midJD);
			const Vec3d dSun = contextDirectionFrom(ctx, observerPlanet, sun, midJD);
			const double minSep = dPar.angle(dSun);
			const double rPar = std::atan(parentPlanet->getEquatorialRadius() / std::max(1e-9, dPar.norm()));
			const double rSun = std::atan(sun->getEquatorialRadius() / std::max(1e-9, dSun.norm()));
			const double rObsParallax = std::asin(qBound(0.0, observerPlanet->getEquatorialRadius() / std::max(1e-9, dPar.norm()), 0.99));
			if (dPar.norm() >= dSun.norm() || minSep > rSun + rPar + rObsParallax) return;
			QString eclType = QStringLiteral("偏食");
			if (minSep + rSun <= rPar) eclType = QStringLiteral("全食");
			else if (minSep + rPar <= rSun) eclType = QStringLiteral("环食");
			const double mag = std::max(0.01, (rSun + rPar + rObsParallax - minSep) / std::max(1e-9, 2.0 * rSun));
			const double sunAlt = contextTopocentricAlt(ctx, observerPlanet, sun, midJD, latDeg, lonDeg);
			const bool localVis = std::isfinite(sunAlt) && sunAlt >= -0.3;
			auto findContact = [&](double sign) -> double {
				double lo = midJD;
				double hi = midJD + sign * std::min(0.35, orbPeriod * 0.12);
				for (int it = 0; it < 14; ++it)
				{
					const double m = 0.5 * (lo + hi);
					if (fastParentSunSep(m) <= rSun + rPar + rObsParallax) lo = m;
					else hi = m;
				}
				return 0.5 * (lo + hi);
			};
			const double c1 = findContact(-1.0);
			const double c4 = findContact(1.0);
			QJsonObject ev;
			ev["kind"] = "solar";
			ev["type"] = eclType;
			ev["occulter"] = parZh;
			ev["observerPlanet"] = obsEn;
			ev["observerPlanetZh"] = obsZh;
			ev["jd"] = midJD;
			ev["date"] = formatLocal(midJD);
			ev["magnitude"] = mag;
			ev["durationMin"] = std::max(1.0, (c4 - c1) * 1440.0);
			ev["localVisible"] = localVis;
			ev["localMax"] = formatLocal(midJD);
			ev["localMagnitude"] = mag;
			ev["localSunAltitude"] = std::isfinite(sunAlt) ? sunAlt : 0.0;
			ev["localFirstContact"] = formatLocal(c1);
			ev["localLastContact"] = formatLocal(c4);
			ev["note"] = QStringLiteral("在%1观测%2遮挡太阳（中心角距 %3°%4）")
				.arg(obsZh, parZh)
				.arg(minSep * M_180_PI, 0, 'f', 2)
				.arg(obsEn == "Moon" ? QStringLiteral("，对应地球月食") : QString());
			eclipseList.append(ev);
		};

		if (obsEn == "Moon")
		{
			// Direct Full-Moon lunation jumps: 24-60 months = only ~25-62 checks (~25 ms total!).
			constexpr double synMonth = 29.530588853;
			constexpr double refFullMoon = 2451550.09765 + 14.7652944;
			const int firstLun = static_cast<int>(std::floor((startJD - refFullMoon) / synMonth)) - 1;
			const int lunCount = static_cast<int>(std::ceil((limitJD - startJD) / synMonth)) + 3;
			for (int i = 0; i < lunCount && eclipseList.size() < 24; ++i)
			{
				if (control.isCancelled()) return cancelledResult();
				const double est = refFullMoon + (firstLun + i) * synMonth;
				if (est < startJD - 2.0 || est > limitJD + 2.0) continue;
				double left = est - 1.5, right = est + 1.5;
				double c = right - (right - left) * invPhi;
				double d = left + (right - left) * invPhi;
				double fc = fastParentSunSep(c), fd = fastParentSunSep(d);
				for (int it = 0; it < 16; ++it)
				{
					if (fc < fd) { right = d; d = c; fd = fc; c = right - (right - left) * invPhi; fc = fastParentSunSep(c); }
					else { left = c; c = d; fc = fd; d = left + (right - left) * invPhi; fd = fastParentSunSep(d); }
				}
				const double midJD = 0.5 * (left + right);
				if (midJD >= startJD && midJD <= limitJD && fastParentSunSep(midJD) < 0.04)
				{
					// Final exact refinement on eclipse candidates only
					double rl = midJD - 0.08, rr = midJD + 0.08;
					double rc = rr - (rr - rl) * invPhi, rd = rl + (rr - rl) * invPhi;
					double rfc = evalParentSunSepExact(rc), rfd = evalParentSunSepExact(rd);
					for (int it = 0; it < 12; ++it)
					{
						if (rfc < rfd) { rr = rd; rd = rc; rfd = rfc; rc = rr - (rr - rl) * invPhi; rfc = evalParentSunSepExact(rc); }
						else { rl = rc; rc = rd; rfc = rfd; rd = rl + (rr - rl) * invPhi; rfd = evalParentSunSepExact(rd); }
					}
					recordParentEclipse(0.5 * (rl + rr));
				}
			}
		}
		else
		{
			// Fast synodic-orbit scan for other moons (Phobos/Io/Titan...)
			const double stepDays = qBound(0.02, orbPeriod / 14.0, 0.8);
			const double effectiveLimitJD = std::min(limitJD, startJD + std::max(7.0, orbPeriod * 24.0));
			double prevJD = startJD - stepDays, currJD = startJD;
			double prevSep = fastParentSunSep(prevJD), currSep = fastParentSunSep(currJD);
			for (double nextJD = startJD + stepDays; nextJD <= effectiveLimitJD + stepDays && eclipseList.size() < 16; nextJD += stepDays)
			{
				if (control.isCancelled()) return cancelledResult();
				const double nextSep = fastParentSunSep(nextJD);
				if (currSep < prevSep && currSep <= nextSep && currSep < 0.35)
				{
					double left = prevJD, right = nextJD;
					double c = right - (right - left) * invPhi, d = left + (right - left) * invPhi;
					double fc = fastParentSunSep(c), fd = fastParentSunSep(d);
					for (int it = 0; it < 16; ++it)
					{
						if (fc < fd) { right = d; d = c; fd = fc; c = right - (right - left) * invPhi; fc = fastParentSunSep(c); }
						else { left = c; c = d; fc = fd; d = left + (right - left) * invPhi; fd = fastParentSunSep(d); }
					}
					const double midJD = 0.5 * (left + right);
					if (midJD >= startJD && midJD <= effectiveLimitJD) recordParentEclipse(midJD);
				}
				prevJD = currJD; prevSep = currSep;
				currJD = nextJD; currSep = nextSep;
			}
		}
	}
	else
	{
		// Planet observer: scan its major natural satellites using direct planetocentric sat->computePosition(jde)
		// and cached observer heliocentric position (~50x faster on mobile ARM64!).
		struct MoonSpec { const char* en; const char* zh; double fallbackPeriodDays; };
		QList<MoonSpec> moonSpecs;
		if (obsEn == "Mars") moonSpecs = {{"Phobos", "火卫一", 0.31891}, {"Deimos", "火卫二", 1.26244}};
		else if (obsEn == "Jupiter") moonSpecs = {{"Io", "木卫一", 1.76914}, {"Europa", "木卫二", 3.55118}, {"Ganymede", "木卫三", 7.15455}, {"Callisto", "木卫四", 16.68902}};
		else if (obsEn == "Saturn") moonSpecs = {{"Titan", "土卫六", 15.94542}, {"Rhea", "土卫五", 4.51821}, {"Dione", "土卫四", 2.73692}, {"Tethys", "土卫三", 1.88780}, {"Enceladus", "土卫二", 1.37022}};
		else if (obsEn == "Uranus") moonSpecs = {{"Titania", "天卫三", 8.70587}, {"Oberon", "天卫四", 13.46324}, {"Umbriel", "天卫二", 4.14418}, {"Ariel", "天卫一", 2.52038}};
		else if (obsEn == "Neptune") moonSpecs = {{"Triton", "海卫一", 5.87685}};
		else if (obsEn == "Pluto") moonSpecs = {{"Charon", "冥卫一", 6.38723}};

		if (moonSpecs.isEmpty())
		{
			result["ok"] = true;
			result["eclipses"] = QJsonArray();
			result["note"] = obsZh + QStringLiteral("没有天然卫星，不会发生卫食或卫星日食；可切换至「行星凌日」查看内行星凌日。");
			return result;
		}
		const double rObs = observerPlanet->getEquatorialRadius();
		const double rSunPhys = sun->getEquatorialRadius();
		// Cache observer heliocentric position (changes < 0.5°/day on Mars and < 0.08°/day on outer planets!)
		double cachedObsJD = -1e9;
		Vec3d cachedObsPos(0.0, 0.0, 0.0);
		auto fastObsPos = [&](double jd) -> Vec3d {
			if (std::fabs(jd - cachedObsJD) > 0.5)
			{
				Vec3d v;
				if (ctx.helioState(observerPlanet, jd, cachedObsPos, v))
					cachedObsJD = jd;
			}
			return cachedObsPos;
		};
		for (const MoonSpec& ms : moonSpecs)
		{
			const PlanetP sat = ctx.searchByEnglishName(QString::fromLatin1(ms.en));
			if (!sat || sat->getParent() != observerPlanet) continue;
			const QString satZh = QString::fromUtf8(ms.zh);
			double orbPeriod = sat->getSiderealPeriod();
			if (!std::isfinite(orbPeriod) || orbPeriod <= 0.05) orbPeriod = ms.fallbackPeriodDays;
			const double moonLimitJD = std::min(limitJD, startJD + std::max(4.0, std::min(months * 30.436875, orbPeriod * 18.0)));
			const double stepDays = qBound(0.02, orbPeriod / 14.0, 0.6);
			auto evalBothFast = [&](double jd, double& solSep, double& antiSep) {
				const Vec3d obsPos = fastObsPos(jd);
				Vec3d satRel, satVel;
				ctx.rawPosition(sat, jd, satRel, satVel);
				const Vec3d dSun = -obsPos;
				if (!std::isfinite(satRel.norm()) || !std::isfinite(dSun.norm()) || satRel.norm() <= 0.0 || dSun.norm() <= 0.0)
				{
					solSep = 10.0; antiSep = 10.0; return;
				}
				solSep = satRel.angle(dSun);
				antiSep = M_PI - solSep;
			};
			auto evalSolarFast = [&](double jd) -> double {
				double s = 10.0, a = 10.0;
				evalBothFast(jd, s, a);
				return s;
			};
			auto evalAntiFast = [&](double jd) -> double {
				double s = 10.0, a = 10.0;
				evalBothFast(jd, s, a);
				return a;
			};
			double prevJD = startJD - stepDays, currJD = startJD;
			double prevSol = 10.0, prevAnti = 10.0, currSol = 10.0, currAnti = 10.0;
			evalBothFast(prevJD, prevSol, prevAnti);
			evalBothFast(currJD, currSol, currAnti);
			int solarHits = 0;
			int lunarHits = 0;
			for (double nextJD = startJD + stepDays; nextJD <= moonLimitJD + stepDays && (solarHits < 6 || lunarHits < 6); nextJD += stepDays)
			{
				if (control.isCancelled()) return cancelledResult();
				double nextSol = 10.0, nextAnti = 10.0;
				evalBothFast(nextJD, nextSol, nextAnti);
				// 1. Satellite solar eclipse / transit
				if (solarHits < 6 && currSol < prevSol && currSol <= nextSol && currSol < 0.45)
				{
					double left = prevJD, right = nextJD;
					double c = right - (right - left) * invPhi, d = left + (right - left) * invPhi;
					double fc = evalSolarFast(c), fd = evalSolarFast(d);
					for (int it = 0; it < 14; ++it)
					{
						if (fc < fd) { right = d; d = c; fd = fc; c = right - (right - left) * invPhi; fc = evalSolarFast(c); }
						else { left = c; c = d; fc = fd; d = left + (right - left) * invPhi; fd = evalSolarFast(d); }
					}
					const double midJD = 0.5 * (left + right);
					if (midJD >= startJD && midJD <= moonLimitJD)
					{
						const Vec3d dSat = contextDirectionFrom(ctx, observerPlanet, sat, midJD);
						const Vec3d dSun = contextDirectionFrom(ctx, observerPlanet, sun, midJD);
						const double minSep = dSat.angle(dSun);
						const double rSat = std::atan(sat->getEquatorialRadius() / std::max(1e-9, dSat.norm()));
						const double rSun = std::atan(rSunPhys / std::max(1e-9, dSun.norm()));
						const double hParallax = std::asin(qBound(0.0, rObs / std::max(1e-9, dSat.norm()), 0.99));
						if (dSat.norm() < dSun.norm() && minSep <= rSun + rSat + hParallax)
						{
							QString eclType = QStringLiteral("偏食");
							if (rSat >= rSun && minSep <= rSat - rSun + hParallax) eclType = QStringLiteral("全食");
							else if (rSat < rSun && minSep <= rSun - rSat + hParallax) eclType = QStringLiteral("环食");
							const double mag = std::max(0.05, rSat / std::max(1e-9, rSun));
							const double sunAlt = contextTopocentricAlt(ctx, observerPlanet, sun, midJD, latDeg, lonDeg);
							QJsonObject ev;
							ev["kind"] = "solar";
							ev["type"] = eclType;
							ev["occulter"] = satZh;
							ev["observerPlanet"] = obsEn;
							ev["observerPlanetZh"] = obsZh;
							ev["jd"] = midJD;
							ev["date"] = formatLocal(midJD);
							ev["magnitude"] = mag;
							ev["localVisible"] = std::isfinite(sunAlt) && sunAlt >= -0.3;
							ev["localMax"] = formatLocal(midJD);
							ev["localMagnitude"] = mag;
							ev["localSunAltitude"] = std::isfinite(sunAlt) ? sunAlt : 0.0;
							ev["note"] = QStringLiteral("%1凌日/日%2（%3视角，%1视半径约 %4′，太阳约 %5′）")
								.arg(satZh, eclType, obsZh)
								.arg(rSat * M_180_PI * 60.0, 0, 'f', 1)
								.arg(rSun * M_180_PI * 60.0, 0, 'f', 1);
							eclipseList.append(ev);
							++solarHits;
						}
					}
				}
				// 2. Satellite enters planet's shadow (analogous to lunar eclipse)
				if (lunarHits < 6 && currAnti < prevAnti && currAnti <= nextAnti && currAnti < 0.45)
				{
					double left = prevJD, right = nextJD;
					double c = right - (right - left) * invPhi, d = left + (right - left) * invPhi;
					double fc = evalAntiFast(c), fd = evalAntiFast(d);
					for (int it = 0; it < 14; ++it)
					{
						if (fc < fd) { right = d; d = c; fd = fc; c = right - (right - left) * invPhi; fc = evalAntiFast(c); }
						else { left = c; c = d; fc = fd; d = left + (right - left) * invPhi; fd = evalAntiFast(d); }
					}
					const double midJD = 0.5 * (left + right);
					if (midJD >= startJD && midJD <= moonLimitJD)
					{
						const Vec3d dSat = contextDirectionFrom(ctx, observerPlanet, sat, midJD);
						const Vec3d dSun = contextDirectionFrom(ctx, observerPlanet, sun, midJD);
						const double antiSep = dSat.angle(-dSun);
						const double L = dSat.norm();
						const double D = std::max(1e-9, dSun.norm());
						const double rSatPhys = sat->getEquatorialRadius();
						const double dPerp = L * std::sin(antiSep);
						const double rUmbra = std::max(0.0, rObs - L * (rSunPhys - rObs) / D);
						const double rPenumbra = rObs + L * (rSunPhys + rObs) / D;
						if (dPerp <= rPenumbra + rSatPhys)
						{
							const double umbMag = (rUmbra + rSatPhys - dPerp) / std::max(1e-12, 2.0 * rSatPhys);
							const double penMag = (rPenumbra + rSatPhys - dPerp) / std::max(1e-12, 2.0 * rSatPhys);
							QString eclType = QStringLiteral("半影食");
							if (umbMag >= 1.0) eclType = QStringLiteral("全食");
							else if (umbMag > 0.0) eclType = QStringLiteral("偏食");
							const double satAlt = contextTopocentricAlt(ctx, observerPlanet, sat, midJD, latDeg, lonDeg);
							QString vis = QStringLiteral("地平线以下");
							if (std::isfinite(satAlt) && satAlt >= 30.0) vis = QStringLiteral("观测条件良好");
							else if (std::isfinite(satAlt) && satAlt >= 0.0) vis = QStringLiteral("高度较低");
							QJsonObject ev;
							ev["kind"] = "lunar";
							ev["type"] = eclType;
							ev["occulter"] = satZh;
							ev["observerPlanet"] = obsEn;
							ev["observerPlanetZh"] = obsZh;
							ev["jd"] = midJD;
							ev["date"] = formatLocal(midJD);
							ev["magnitude"] = umbMag > 0.0 ? umbMag : penMag;
							ev["umbralMagnitude"] = std::max(0.0, umbMag);
							ev["penumbralMagnitude"] = std::max(0.0, penMag);
							ev["localMoonAltitude"] = std::isfinite(satAlt) ? satAlt : 0.0;
							ev["visibility"] = vis;
							ev["note"] = QStringLiteral("%1进入%2阴影发生卫%3").arg(satZh, obsZh, eclType);
							eclipseList.append(ev);
							++lunarHits;
						}
					}
				}
				prevJD = currJD; prevSol = currSol; prevAnti = currAnti;
				currJD = nextJD; currSol = nextSol; currAnti = nextAnti;
			}
		}
	}
	std::sort(eclipseList.begin(), eclipseList.end(), [](const QJsonObject& x, const QJsonObject& y) {
		return x.value("jd").toDouble() < y.value("jd").toDouble();
	});
	for (const QJsonObject& ev : eclipseList)
	{
		if (kind != QStringLiteral("all") && ev.value("kind").toString() != kind)
			continue;
		items.append(ev);
	}
	control.setProgress(1, 1);
	result["ok"] = true;
	result["eclipses"] = items;
	return result;
}

QJsonObject ohosBuildOffEarthPlanetaryTransitsJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control)
{
	QJsonObject result;
	result["ok"] = false;
	const PlanetP earth = ctx.earth;
	const PlanetP sun = ctx.sun;
	const PlanetP observerPlanet = ctx.observerPlanet;
	if (!earth || !sun || !observerPlanet)
		return errorResult(QStringLiteral("ephemeris unavailable"));
	const QString obsEn = observerPlanet->getEnglishName();
	if (obsEn == QLatin1String("Earth"))
		return errorResult(QStringLiteral("off-earth transit worker requires non-Earth observer"));
	const auto& obsMeta = PlanetaryCalendarHelper::metaForPlanet(obsEn.toStdString());
	const QString obsZh = QString::fromUtf8(obsMeta.nameZh);
	result["observerPlanet"] = obsEn;
	result["observerPlanetZh"] = obsZh;
	const int years = qBound(1, options.value("years").toInt(20), 100);
	double startJD = options.value("jd").toDouble(0.0);
	if (!(std::isfinite(startJD) && startJD > 0.0))
		startJD = ctx.currentJd;
	const double stopJD = startJD + static_cast<double>(years) * 365.2425;
	const double latDeg = ctx.formatting.latitude;
	const double lonDeg = ctx.formatting.longitude;
	auto formatLocal = [&](double jd) -> QString {
		if (jd <= 0.0 || !std::isfinite(jd)) return QString();
		return ctx.formatLocalIso(jd);
	};
	auto cancelledResult = []() -> QJsonObject {
		QJsonObject c;
		c["ok"] = false;
		c["error"] = "cancelled";
		return c;
	};
	QList<QJsonObject> transits;
	int candidateIndex = 0;
	int doneConjunctions = 0;
	int totalConjunctions = 1;
	control.setProgress(0, totalConjunctions, QStringLiteral("conjunction"));
	const PlanetP parentPlanet = observerPlanet->getParent();
	const QString parentEn = (parentPlanet && parentPlanet->getEnglishName() != "Sun" && parentPlanet != observerPlanet)
		? parentPlanet->getEnglishName() : QString();
	const QList<QPair<QString, QString>> allPlanets = {
		{QStringLiteral("Mercury"), QStringLiteral("水星")},
		{QStringLiteral("Venus"), QStringLiteral("金星")},
		{QStringLiteral("Earth"), QStringLiteral("地球")},
		{QStringLiteral("Mars"), QStringLiteral("火星")},
		{QStringLiteral("Jupiter"), QStringLiteral("木星")},
		{QStringLiteral("Saturn"), QStringLiteral("土星")},
		{QStringLiteral("Uranus"), QStringLiteral("天王星")},
		{QStringLiteral("Neptune"), QStringLiteral("海王星")}
	};
	QList<QPair<PlanetP, QString>> innerCandidates;
	for (const auto& cand : allPlanets)
	{
		if (cand.first.compare(obsEn, Qt::CaseInsensitive) == 0) continue;
		if (!parentEn.isEmpty() && cand.first.compare(parentEn, Qt::CaseInsensitive) == 0) continue;
		const auto& cMeta = PlanetaryCalendarHelper::metaForPlanet(cand.first.toStdString());
		if (cMeta.semiMajorAxisAU >= obsMeta.semiMajorAxisAU - 0.05) continue;
		PlanetP body = ctx.searchByEnglishName(cand.first);
		if (body) innerCandidates.append(qMakePair(body, cand.second));
	}
	if (innerCandidates.isEmpty())
	{
		result["ok"] = true;
		result["planetaryTransits"] = QJsonArray();
		result["note"] = obsZh + QStringLiteral("内侧没有更近的行星，无内行星凌日。");
		return result;
	}
	totalConjunctions = std::max(1, static_cast<int>(innerCandidates.size()));
	control.setProgress(doneConjunctions, totalConjunctions, QStringLiteral("conjunction"));
	const double pObs = 365.25636 * std::pow(std::max(0.2, obsMeta.semiMajorAxisAU), 1.5);
	constexpr double invPhi = 0.6180339887498949;
	// Fast geometric (no light-time loop) planetocentric separation for coarse scanning (~10x faster on mobile ARM64).
	auto fastGeomSepAndNear = [&](const PlanetP& body, double jd, bool& isInferior) -> double {
		Vec3d oP, oV, bP, bV;
		if (!ctx.helioState(observerPlanet, jd, oP, oV) || !ctx.helioState(body, jd, bP, bV))
		{
			isInferior = false;
			return 10.0;
		}
		const Vec3d dBody = bP - oP;
		const Vec3d dSun = -oP;
		const double nb = dBody.norm(), ns = dSun.norm();
		if (!std::isfinite(nb) || !std::isfinite(ns) || nb <= 0.0 || ns <= 0.0)
		{
			isInferior = false;
			return 10.0;
		}
		isInferior = nb < ns;
		return dBody.angle(dSun);
	};
	auto evalSepExact = [&](const PlanetP& body, double jd) -> double {
		const Vec3d dBody = contextDirectionFrom(ctx, observerPlanet, body, jd);
		const Vec3d dSun = contextDirectionFrom(ctx, observerPlanet, sun, jd);
		if (!std::isfinite(dBody.norm()) || !std::isfinite(dSun.norm()) || dBody.norm() <= 0.0 || dSun.norm() <= 0.0)
			return 10.0;
		return dBody.angle(dSun);
	};
	while (candidateIndex < innerCandidates.size())
	{
		if (control.isCancelled()) return cancelledResult();
		const QPair<PlanetP, QString>& cand = innerCandidates.at(candidateIndex);
		const PlanetP body = cand.first;
		const auto& cMeta = PlanetaryCalendarHelper::metaForPlanet(body->getEnglishName().toStdString());
		const double pIn = 365.25636 * std::pow(std::max(0.2, cMeta.semiMajorAxisAU), 1.5);
		const double synodic = 1.0 / std::max(1e-6, std::fabs(1.0 / pIn - 1.0 / pObs));
		// Step 1: Locate the first inferior conjunction inside [startJD, startJD + synodic] in ~24 fast steps.
		const int initSteps = 28;
		const double initStep = synodic / initSteps;
		double firstConjJD = -1.0;
		double bestSep = 10.0;
		for (int k = 0; k <= initSteps; ++k)
		{
			if (control.isCancelled()) return cancelledResult();
			const double jd = startJD + k * initStep;
			bool inf = false;
			const double sep = fastGeomSepAndNear(body, jd, inf);
			if (inf && sep < bestSep)
			{
				bestSep = sep;
				firstConjJD = jd;
			}
		}
		if (firstConjJD < 0.0)
		{
			++candidateIndex;
			++doneConjunctions;
			control.setProgress(doneConjunctions, totalConjunctions);
			continue;
		}
		// Refine first conjunction coarsely to anchor synodic jumps
		auto refineFast = [&](double centerJD, double halfWin) -> double {
			double left = centerJD - halfWin;
			double right = centerJD + halfWin;
			double c = right - (right - left) * invPhi;
			double d = left + (right - left) * invPhi;
			bool dummy = false;
			double fc = fastGeomSepAndNear(body, c, dummy);
			double fd = fastGeomSepAndNear(body, d, dummy);
			for (int it = 0; it < 16; ++it)
			{
				if (fc < fd) { right = d; d = c; fd = fc; c = right - (right - left) * invPhi; fc = fastGeomSepAndNear(body, c, dummy); }
				else { left = c; c = d; fc = fd; d = left + (right - left) * invPhi; fd = fastGeomSepAndNear(body, d, dummy); }
			}
			return 0.5 * (left + right);
		};
		double conjJD = refineFast(firstConjJD, initStep * 1.1);
		// Step 2: Jump conjunction-to-conjunction across [startJD, stopJD] (only ~9-180 jumps even for 50 yrs!).
		const double halfBracket = qBound(4.0, synodic * 0.14, 28.0);
		int foundForBody = 0;
		int safetyLoops = 0;
		while (conjJD <= stopJD + halfBracket && foundForBody < 25 && safetyLoops < 220)
		{
			if (control.isCancelled()) return cancelledResult();
			++safetyLoops;
			const double fastMid = refineFast(conjJD, halfBracket);
			bool inf = false;
			const double fastSep = fastGeomSepAndNear(body, fastMid, inf);
			if (inf && fastSep < 0.04 && fastMid >= startJD - 2.0 && fastMid <= stopJD + 2.0)
			{
				// High-precision light-time refinement only on true near-transit candidates!
				double left = fastMid - 1.5;
				double right = fastMid + 1.5;
				double c = right - (right - left) * invPhi;
				double d = left + (right - left) * invPhi;
				double fc = evalSepExact(body, c);
				double fd = evalSepExact(body, d);
				for (int it = 0; it < 22; ++it)
				{
					if (fc < fd) { right = d; d = c; fd = fc; c = right - (right - left) * invPhi; fc = evalSepExact(body, c); }
					else { left = c; c = d; fc = fd; d = left + (right - left) * invPhi; fd = evalSepExact(body, d); }
				}
				const double midJD = 0.5 * (left + right);
				if (midJD >= startJD && midJD <= stopJD)
				{
					const Vec3d dBody = contextDirectionFrom(ctx, observerPlanet, body, midJD);
					const Vec3d dSun = contextDirectionFrom(ctx, observerPlanet, sun, midJD);
					const double minSep = dBody.angle(dSun);
					const double rSun = std::atan(sun->getEquatorialRadius() / std::max(1e-9, dSun.norm()));
					const double rBody = std::atan(body->getEquatorialRadius() / std::max(1e-9, dBody.norm()));
					const double rObsParallax = std::asin(qBound(0.0, observerPlanet->getEquatorialRadius() / std::max(1e-9, dBody.norm()), 0.99));
					const double outerLimit = rSun + rBody + rObsParallax;
					if (dBody.norm() < dSun.norm() && minSep <= outerLimit)
					{
						auto findContact = [&](double sign, double threshold) -> double {
							double lo = midJD;
							double hi = midJD + sign * 1.2;
							if (evalSepExact(body, hi) < threshold) return hi;
							for (int it = 0; it < 18; ++it)
							{
								const double m = 0.5 * (lo + hi);
								if (evalSepExact(body, m) <= threshold) lo = m;
								else hi = m;
							}
							return 0.5 * (lo + hi);
						};
						const double c1JD = findContact(-1.0, outerLimit);
						const double c4JD = findContact(1.0, outerLimit);
						const double sunAltMid = contextTopocentricAlt(ctx, observerPlanet, sun, midJD, latDeg, lonDeg);
						const double sunAltC1 = contextTopocentricAlt(ctx, observerPlanet, sun, c1JD, latDeg, lonDeg);
						const double sunAltC4 = contextTopocentricAlt(ctx, observerPlanet, sun, c4JD, latDeg, lonDeg);
						const bool midVis = std::isfinite(sunAltMid) && sunAltMid >= -0.3;
						const bool c1Vis = std::isfinite(sunAltC1) && sunAltC1 >= -0.3;
						const bool c4Vis = std::isfinite(sunAltC4) && sunAltC4 >= -0.3;
						const double totalMin = std::max(1.0, (c4JD - c1JD) * 1440.0);
						double obsMin = 0.0;
						constexpr int visSteps = 8;
						for (int s = 0; s < visSteps; ++s)
						{
							const double sampleJD = c1JD + (c4JD - c1JD) * (s + 0.5) / visSteps;
							const double alt = contextTopocentricAlt(ctx, observerPlanet, sun, sampleJD, latDeg, lonDeg);
							if (std::isfinite(alt) && alt >= -0.3) obsMin += totalMin / visSteps;
						}
						QJsonObject item;
						item["planet"] = cand.second;
						item["jd"] = midJD;
						item["middleJd"] = midJD;
						item["date"] = formatLocal(midJD);
						item["firstContact"] = formatLocal(c1JD);
						item["firstContactJd"] = c1JD;
						item["middle"] = formatLocal(midJD);
						item["lastContact"] = formatLocal(c4JD);
						item["lastContactJd"] = c4JD;
						item["firstContactVisible"] = c1Vis;
						item["middleVisible"] = midVis;
						item["lastContactVisible"] = c4Vis;
						item["magnitude"] = std::max(0.001, (outerLimit - minSep) / std::max(1e-9, 2.0 * rSun));
						item["minimumSeparation"] = minSep * M_180_PI;
						item["durationMin"] = totalMin;
						item["observableDurationMin"] = obsMin;
						item["localVisible"] = obsMin > 0.0 || midVis;
						item["sunAltitude"] = std::isfinite(sunAltMid) ? sunAltMid : 0.0;
						item["targetAngularDiameterArcsec"] = 2.0 * std::atan(
							sun->getEquatorialRadius() / std::max(1e-9, dSun.norm())) * M_180_PI * 3600.0;
						item["occulterAngularDiameterArcsec"] = 2.0 * std::atan(
							body->getEquatorialRadius() / std::max(1e-9, dBody.norm())) * M_180_PI * 3600.0;
						double offPa = 0.0;
						double trkPa = 0.0;
						if (astro::transitSkyDirection(ctx, observerPlanet, sun, body, midJD, offPa, trkPa))
						{
							item["skyOffsetPositionAngleDeg"] = offPa;
							item["skyTrackPositionAngleDeg"] = trkPa;
						}
						item["observerPlanet"] = obsEn;
						item["observerPlanetZh"] = obsZh;
						const double innerLimit = rSun - rBody;
						if (innerLimit > 0.0 && minSep < innerLimit)
						{
							const double c2JD = findContact(-1.0, innerLimit);
							const double c3JD = findContact(1.0, innerLimit);
							item["secondContact"] = formatLocal(c2JD);
							item["secondContactJd"] = c2JD;
							item["thirdContact"] = formatLocal(c3JD);
							item["thirdContactJd"] = c3JD;
							const double a2 = contextTopocentricAlt(ctx, observerPlanet, sun, c2JD, latDeg, lonDeg);
							const double a3 = contextTopocentricAlt(ctx, observerPlanet, sun, c3JD, latDeg, lonDeg);
							item["secondContactVisible"] = std::isfinite(a2) && a2 >= -0.3;
							item["thirdContactVisible"] = std::isfinite(a3) && a3 >= -0.3;
						}
						transits.append(item);
						++foundForBody;
					}
				}
			}
			conjJD = fastMid + synodic;
		}
		++candidateIndex;
		++doneConjunctions;
		control.setProgress(doneConjunctions, totalConjunctions);
	}
	std::sort(transits.begin(), transits.end(), [](const QJsonObject& a, const QJsonObject& b) {
		return a.value("jd").toDouble() < b.value("jd").toDouble();
	});
	QJsonArray items;
	for (const QJsonObject& item : transits)
		items.append(item);
	control.setProgress(totalConjunctions, totalConjunctions, QStringLiteral("conjunction"));
	result["ok"] = true;
	result["planetaryTransits"] = items;
	result["observerPlanet"] = obsEn;
	result["observerPlanetZh"] = obsZh;
	return result;
}
