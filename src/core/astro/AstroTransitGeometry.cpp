#include "core/astro/AstroTransitGeometry.hpp"

#include <algorithm>
#include <cmath>
#include <limits>

#include "StelUtils.hpp"
#include "planetsephems/precession.h"
#include "planetsephems/sidereal_time.h"

namespace astro
{

namespace
{

constexpr double kSecondsPerDay = 86400.0;
constexpr double kLightDaysPerAu = AU / (SPEED_OF_LIGHT * kSecondsPerDay);

} // namespace

TransitElements transitElementsAt(const AstroCalcContext& ctx, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& object, double jd)
{
	TransitElements elements;
	if (!earth || !sun || !object)
		return elements;
	double raPlanet = 0.0;
	double decPlanet = 0.0;
	double raSun = 0.0;
	double decSun = 0.0;
	const Vec3d sunPosition = ctx.equinoxEquatorialPosition(sun, earth, jd);
	const Vec3d planetPosition = ctx.equinoxEquatorialPosition(object, earth, jd);
	StelUtils::rectToSphe(&raSun, &decSun, sunPosition);
	StelUtils::rectToSphe(&raPlanet, &decPlanet, planetPosition);
	const double sunDistanceAu = sunPosition.norm();
	const double earthRadiusAu = earth->getEquatorialRadius() * AU;
	const double planetDistanceEarthRadii = planetPosition.norm() * AU / earthRadiusAu;
	const double gast = get_apparent_sidereal_time(jd, ctx.jde(jd));
	double raDifference = StelUtils::fmodpos(raPlanet - raSun, 2.0 * M_PI);
	if (raDifference > M_PI)
		raDifference -= 2.0 * M_PI;
	constexpr double sunEarthRadiusRatio = 109.12278;
	const double solarRadiusEarthRadii = sunDistanceAu * 23454.7925;
	const double ratio = planetDistanceEarthRadii / solarRadiusEarthRadii;
	const double auxiliaryRa = raSun - ((ratio * std::cos(decPlanet) * raDifference)
		/ ((1.0 - ratio) * std::cos(decSun)));
	elements.d = decSun - (ratio * (decPlanet - decSun) / (1.0 - ratio));
	elements.x = std::cos(decPlanet) * std::sin(raPlanet - auxiliaryRa) * planetDistanceEarthRadii;
	elements.y = (std::cos(elements.d) * std::sin(decPlanet)
		- std::cos(decPlanet) * std::sin(elements.d) * std::cos(raPlanet - auxiliaryRa)) * planetDistanceEarthRadii;
	const double z = (std::sin(decPlanet) * std::sin(elements.d)
		+ std::cos(decPlanet) * std::cos(elements.d) * std::cos(raPlanet - auxiliaryRa)) * planetDistanceEarthRadii;
	const double planetEarthRadiusRatio = object->getEquatorialRadius() / earth->getEquatorialRadius();
	const double f1 = std::asin((sunEarthRadiusRatio + planetEarthRadiusRatio)
		/ (solarRadiusEarthRadii * (1.0 - ratio)));
	const double f2 = std::asin((sunEarthRadiusRatio - planetEarthRadiusRatio)
		/ (solarRadiusEarthRadii * (1.0 - ratio)));
	elements.tf1 = std::tan(f1);
	elements.tf2 = std::tan(f2);
	elements.L1 = z * elements.tf1 + planetEarthRadiusRatio / std::cos(f1);
	elements.L2 = z * elements.tf2 - planetEarthRadiusRatio / std::cos(f2);
	elements.mu = StelUtils::fmodpos(gast - auxiliaryRa * M_180_PI, 360.0);
	return elements;
}

LocalTransitParams localTransitAt(const AstroCalcContext& ctx, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& object, double latDeg, double lonDeg, double altM, double jd, int contact, bool central)
{
	LocalTransitParams result;
	if (!earth || !sun || !object)
		return result;
	const Vec4d geocentricCoordinates = ctx.earthRectangularCoordinates(lonDeg, latDeg, altM);
	const double rc = ctx.topocentricCoordinates ? geocentricCoordinates[0] / earth->getEquatorialRadius() : 0.0;
	const double rs = ctx.topocentricCoordinates ? geocentricCoordinates[1] / earth->getEquatorialRadius() : 0.0;
	const TransitElements current = transitElementsAt(ctx, earth, sun, object, jd);
	const TransitElements before = transitElementsAt(ctx, earth, sun, object, jd - 5.0 / 1440.0);
	const TransitElements after = transitElementsAt(ctx, earth, sun, object, jd + 5.0 / 1440.0);
	const double xdot = (after.x - before.x) * 6.0;
	const double ydot = (after.y - before.y) * 6.0;
	const double ddot = (after.d - before.d) * 6.0;
	double mudot = after.mu - before.mu;
	if (mudot < 0.0)
		mudot += 360.0;
	mudot *= 6.0 * M_PI_180;
	const double theta = StelUtils::fmodpos((current.mu + lonDeg) * M_PI_180, 2.0 * M_PI);
	const double xi = rc * std::sin(theta);
	const double eta = rs * std::cos(current.d) - rc * std::sin(current.d) * std::cos(theta);
	const double zeta = rs * std::sin(current.d) + rc * std::cos(current.d) * std::cos(theta);
	const double xidot = mudot * rc * std::cos(theta);
	const double etadot = mudot * xi * std::sin(current.d) - zeta * ddot;
	const double u = current.x - xi;
	const double v = current.y - eta;
	const double udot = xdot - xidot;
	const double vdot = ydot - etadot;
	const double rateSquared = udot * udot + vdot * vdot;
	const double rate = std::sqrt(rateSquared);
	const double delta = (u * vdot - udot * v) / rate;
	const double L1 = current.L1 - zeta * current.tf1;
	const double L2 = current.L2 - zeta * current.tf2;
	const double L = central ? L2 : L1;
	const double ce = 1.0 - std::pow(delta / L, 2.0);
	const double contactFactor = ce > 0.0 ? contact * std::sqrt(ce) : 0.0;
	result.dt = L * contactFactor / rate - (u * udot + v * vdot) / rateSquared;
	result.L1 = L1;
	result.L2 = L2;
	result.ce = ce;
	result.magnitude = (L1 - std::sqrt(u * u + v * v)) / (L1 + L2);
	result.altitude = std::asin(rc * std::cos(current.d) * std::cos(theta) + rs * std::sin(current.d)) * M_180_PI;
	return result;
}

QPair<double, LocalTransitParams> refineLocalTransit(const AstroCalcContext& ctx, const PlanetP& earth,
	const PlanetP& sun, const PlanetP& object, double latDeg, double lonDeg, double altM,
	double jd, int contact, bool central)
{
	LocalTransitParams params;
	for (int iteration = 0; iteration < 20; ++iteration)
	{
		params = localTransitAt(ctx, earth, sun, object, latDeg, lonDeg, altM, jd, contact, central);
		jd += params.dt / 24.0;
		if (std::fabs(params.dt) <= 0.000001)
			break;
	}
	return qMakePair(jd, localTransitAt(ctx, earth, sun, object, latDeg, lonDeg, altM, jd, contact, central));
}

double localTransitVisibilityMinutes(const AstroCalcContext& ctx, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& object, double latDeg, double lonDeg, double altM, double firstJD, double lastJD)
{
	if (!ctx.topocentricCoordinates)
		return 0.0;
	QVector<double> boundaries;
	boundaries.append(firstJD);
	constexpr int samples = 24;
	double previousJD = firstJD;
	double previousAltitude = localTransitAt(ctx, earth, sun, object, latDeg, lonDeg, altM,
		previousJD, 0, false).altitude + 0.3;
	for (int sample = 1; sample <= samples; ++sample)
	{
		const double currentJD = firstJD + (lastJD - firstJD) * sample / samples;
		const double currentAltitude = localTransitAt(ctx, earth, sun, object, latDeg, lonDeg, altM,
			currentJD, 0, false).altitude + 0.3;
		if ((previousAltitude < 0.0 && currentAltitude > 0.0) || (previousAltitude > 0.0 && currentAltitude < 0.0))
		{
			double lower = previousJD;
			double upper = currentJD;
			double lowerAltitude = previousAltitude;
			for (int iteration = 0; iteration < 18; ++iteration)
			{
				const double middle = (lower + upper) * 0.5;
				const double middleAltitude = localTransitAt(ctx, earth, sun, object, latDeg, lonDeg, altM,
					middle, 0, false).altitude + 0.3;
				if ((lowerAltitude <= 0.0 && middleAltitude <= 0.0)
					|| (lowerAltitude >= 0.0 && middleAltitude >= 0.0))
				{
					lower = middle;
					lowerAltitude = middleAltitude;
				}
				else
				{
					upper = middle;
				}
			}
			boundaries.append((lower + upper) * 0.5);
		}
		previousJD = currentJD;
		previousAltitude = currentAltitude;
	}
	boundaries.append(lastJD);
	std::sort(boundaries.begin(), boundaries.end());
	double visibleMinutes = 0.0;
	for (int index = 0; index + 1 < boundaries.size(); ++index)
	{
		const double begin = boundaries.at(index);
		const double end = boundaries.at(index + 1);
		if (localTransitAt(ctx, earth, sun, object, latDeg, lonDeg, altM,
			(begin + end) * 0.5, 0, false).altitude >= -0.3)
			visibleMinutes += (end - begin) * 1440.0;
	}
	return visibleMinutes;
}

Vec3d transitDirectionVsop(const AstroCalcContext& ctx, const PlanetP& observer, const PlanetP& target, double jd,
	bool* ok)
{
	if (ok) *ok = false;
	if (!observer || !target)
		return Vec3d(std::numeric_limits<double>::quiet_NaN());
	const double jde = ctx.jde(jd);
	Vec3d obsPos, obsVel, tgtPos, tgtVel;
	if (!ctx.helioState(observer, jde, obsPos, obsVel) || !ctx.helioState(target, jde, tgtPos, tgtVel))
		return Vec3d(std::numeric_limits<double>::quiet_NaN());
	Vec3d dir = tgtPos - obsPos;
	for (int iteration = 0; iteration < 2; ++iteration)
	{
		const double lightTime = dir.norm() * kLightDaysPerAu;
		if (!std::isfinite(lightTime))
			return Vec3d(std::numeric_limits<double>::quiet_NaN());
		if (!ctx.helioState(target, jde - lightTime, tgtPos, tgtVel))
			return Vec3d(std::numeric_limits<double>::quiet_NaN());
		dir = tgtPos - obsPos + obsVel * lightTime;
	}
	if (ok) *ok = std::isfinite(dir.norm()) && dir.norm() > 0.0;
	return dir;
}

double transitElongationRad(const AstroCalcContext& ctx, const PlanetP& observer, const PlanetP& target, double jd)
{
	if (!observer || !target)
		return std::numeric_limits<double>::quiet_NaN();
	const double jde = ctx.jde(jd);
	Vec3d obsPos, obsVel, planetPos, planetVel;
	if (!ctx.helioState(observer, jde, obsPos, obsVel) || !ctx.helioState(target, jde, planetPos, planetVel))
		return std::numeric_limits<double>::quiet_NaN();
	if (ctx.topocentricCoordinates && observer == ctx.earth)
	{
		const double latDeg = ctx.formatting.latitude;
		const double lonDeg = ctx.formatting.longitude;
		const double altM = ctx.formatting.altitudeM;
		obsPos += ctx.topocentricOffsetVsop(latDeg, lonDeg, altM, jd);
	}
	for (int pass = 0; pass < 2; ++pass)
	{
		const double lightTime = (planetPos - obsPos).norm() * kLightDaysPerAu;
		if (!ctx.helioState(target, jde - lightTime, planetPos, planetVel))
			return std::numeric_limits<double>::quiet_NaN();
	}
	const double observerRq = obsPos.normSquared();
	const double planetRq = planetPos.normSquared();
	const double observerPlanetRq = (obsPos - planetPos).normSquared();
	if (!(observerPlanetRq > 0.0) || !(observerRq > 0.0))
		return std::numeric_limits<double>::quiet_NaN();
	const double cosVal = (observerPlanetRq + observerRq - planetRq)
		/ (2.0 * std::sqrt(observerPlanetRq * observerRq));
	return std::acos(std::max(-1.0, std::min(1.0, cosVal)));
}

bool transitSkyDirection(const AstroCalcContext& ctx, const PlanetP& observer, const PlanetP& sun,
	const PlanetP& body, double jd, double& offsetPaDeg, double& trackPaDeg)
{
	if (!observer || !sun || !body)
		return false;
	const double jde = ctx.jde(jd);
	Mat4d toEq = Mat4d::identity();
	if (observer == ctx.earth)
	{
		double eps = 0.0, chi = 0.0, omega = 0.0, psi = 0.0;
		getPrecessionAnglesVondrak(jde, &eps, &chi, &omega, &psi);
		toEq = Mat4d::zrotation(-chi) * Mat4d::xrotation(omega) * Mat4d::zrotation(psi);
	}
	else
	{
		toEq = ctx.observerRotEquatorialToVsop87.transpose();
	}
	auto eqUnit = [&](double t, const PlanetP& target, Vec3d& out) -> bool {
		bool ok = false;
		const Vec3d raw = transitDirectionVsop(ctx, observer, target, t, &ok);
		if (!ok)
			return false;
		Vec3d converted = toEq * raw;
		converted.normalize();
		out = converted;
		return true;
	};
	Vec3d uS, uT;
	if (!eqUnit(jd, body, uS) || !eqUnit(jd, sun, uT))
		return false;
	const double ra = std::atan2(uT[1], uT[0]);
	const double dec = std::asin(std::max(-1.0, std::min(1.0, uT[2])));
	const Vec3d eastBasis(-std::sin(ra), std::cos(ra), 0.0);
	const Vec3d northBasis(-std::sin(dec) * std::cos(ra), -std::sin(dec) * std::sin(ra), std::cos(dec));
	const Vec3d delta = uS - uT * uS.dot(uT);
	const double de = delta.dot(eastBasis);
	const double dn = delta.dot(northBasis);
	const double h = 0.5 / 86400.0;
	Vec3d uSp, uSm, uTp, uTm;
	if (!eqUnit(jd + h, body, uSp) || !eqUnit(jd - h, body, uSm)
		|| !eqUnit(jd + h, sun, uTp) || !eqUnit(jd - h, sun, uTm))
		return false;
	const Vec3d relVel = ((uSp - uSm) - (uTp - uTm)) / (2.0 * h);
	const double ve = relVel.dot(eastBasis);
	const double vn = relVel.dot(northBasis);
	auto normPa = [](double deg) -> double {
		double d = std::fmod(deg, 360.0);
		if (d < 0.0)
			d += 360.0;
		return d;
	};
	const double trackPa = (std::abs(ve) + std::abs(vn) > 1e-16)
		? std::atan2(ve, vn) * M_180_PI : 0.0;
	trackPaDeg = normPa(trackPa);
	offsetPaDeg = (std::hypot(de, dn) > 1e-12)
		? normPa(std::atan2(de, dn) * M_180_PI)
		: normPa(trackPaDeg + 90.0);
	return std::isfinite(offsetPaDeg) && std::isfinite(trackPaDeg);
}

} // namespace astro
