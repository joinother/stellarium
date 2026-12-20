#include "core/astro/AstroEclipseGeometry.hpp"

#include <QtMath>

#include <cmath>

#include "Planet.hpp"
#include "StelUtils.hpp"
#include "planetsephems/sidereal_time.h"

namespace astro
{

namespace
{

constexpr double kSecondsPerDay = 86400.0;

} // namespace

SolarBesselElements solarBesselAt(const AstroCalcContext& ctx, double jd)
{
	SolarBesselElements out;
	if (!ctx.sun || !ctx.moon || !ctx.earth)
		return out;

	QVector<PlanetP> targets;
	targets.append(ctx.sun);
	targets.append(ctx.moon);
	const QVector<Vec3d> positions = ctx.equinoxEquatorialPositions(targets, ctx.earth, jd);
	if (positions.size() < 2)
		return out;
	const Vec3d& sunEq = positions.at(0);
	const Vec3d& moonEq = positions.at(1);

	double raMoon = 0.0, deMoon = 0.0, raSun = 0.0, deSun = 0.0;
	StelUtils::rectToSphe(&raSun, &deSun, sunEq);
	StelUtils::rectToSphe(&raMoon, &deMoon, moonEq);

	const double sdistanceAu = sunEq.norm();
	const double earthRadius = ctx.earth->getEquatorialRadius() * AU;
	const double mdistanceER = moonEq.norm() * AU / earthRadius;
	const double jdeDate = ctx.jde(jd);
	const double gast = get_apparent_sidereal_time(jd, jdeDate);

	double raDiff = StelUtils::fmodpos(raMoon - raSun, 2.0 * M_PI);
	if (raDiff > M_PI)
		raDiff -= 2.0 * M_PI;

	constexpr double SunEarth = 109.12278;
	const double rss = sdistanceAu * 23454.7925;
	const double b = mdistanceER / rss;
	const double a = raSun - ((b * std::cos(deMoon) * raDiff) / ((1.0 - b) * std::cos(deSun)));
	out.d = deSun - (b * (deMoon - deSun) / (1.0 - b));
	out.x = std::cos(deMoon) * std::sin(raMoon - a) * mdistanceER;
	out.y = (std::cos(out.d) * std::sin(deMoon) -
		std::cos(deMoon) * std::sin(out.d) * std::cos(raMoon - a)) * mdistanceER;
	double z = (std::sin(deMoon) * std::sin(out.d) +
		std::cos(deMoon) * std::cos(out.d) * std::cos(raMoon - a)) * mdistanceER;
	constexpr double k = 0.2725076;
	constexpr double s = 0.272281;
	const double f1 = std::asin((SunEarth + k) / (rss * (1.0 - b)));
	out.tf1 = std::tan(f1);
	const double f2 = std::asin((SunEarth - s) / (rss * (1.0 - b)));
	out.tf2 = std::tan(f2);
	out.L1 = z * out.tf1 + (k / std::cos(f1));
	out.L2 = z * out.tf2 - (s / std::cos(f2));
	out.mu = StelUtils::fmodpos(gast - a * M_180_PI, 360.0);
	return out;
}

SolarBesselParameters solarBesselParametersAt(const AstroCalcContext& ctx, double jd, bool penumbra)
{
	SolarBesselParameters out;
	const SolarBesselElements ep1 = solarBesselAt(ctx, jd - 5.0 / 1440.0);
	const SolarBesselElements ep2 = solarBesselAt(ctx, jd + 5.0 / 1440.0);
	out.xdot = (ep2.x - ep1.x) * 6.0;
	out.ydot = (ep2.y - ep1.y) * 6.0;
	out.ddot = (ep2.d - ep1.d) * 6.0 * M_PI_180;
	out.mudot = ep2.mu - ep1.mu;
	if (out.mudot < 0.0)
		out.mudot += 360.0;
	out.mudot *= 6.0 * M_PI_180;
	out.elems = solarBesselAt(ctx, jd);
	const SolarBesselElements& ep = out.elems;
	double tf = 0.0;
	double L = 0.0;
	if (penumbra)
	{
		L = ep.L1;
		tf = ep.tf1;
		out.ldot = (ep2.L1 - ep1.L1) * 6.0;
	}
	else
	{
		L = ep.L2;
		tf = ep.tf2;
		out.ldot = (ep2.L2 - ep1.L2) * 6.0;
	}
	out.etadot = out.mudot * ep.x * std::sin(ep.d);
	out.bdot = -(out.ydot - out.etadot);
	out.cdot = out.xdot + out.mudot * ep.y * std::sin(ep.d) + out.mudot * L * tf * std::cos(ep.d);
	return out;
}

double solarJDofMinimumDistance(const AstroCalcContext& ctx, double jd)
{
	double dt = 1.0;
	int iterations = 0;
	while (std::abs(dt) > (0.1 / 86400.0) && iterations < 20)
	{
		const SolarBesselParameters bp = solarBesselParametersAt(ctx, jd, true);
		const double xdot = bp.xdot;
		const double ydot = bp.ydot;
		const double x = bp.elems.x;
		const double y = bp.elems.y;
		const double n2 = xdot * xdot + ydot * ydot;
		if (!(n2 > 0.0))
			break;
		dt = -(x * xdot + y * ydot) / n2;
		jd += dt / 24.0;
		++iterations;
	}
	return jd;
}

SolarEclipseData solarEclipseDataAt(const AstroCalcContext& ctx, double jd)
{
	SolarEclipseData out;
	if (!ctx.earth)
		return out;
	const double earthRadius = ctx.earth->getEquatorialRadius() * AU;
	const double f = 1.0 - ctx.earth->getOneMinusOblateness();
	const double e2 = f * (2.0 - f);
	const double ff = 1.0 / (1.0 - f);

	const SolarBesselElements ep = solarBesselAt(ctx, jd);
	const double rho1 = std::sqrt(1.0 - e2 * std::cos(ep.d) * std::cos(ep.d));
	const double eta1 = ep.y / rho1;
	const double sd1 = std::sin(ep.d) / rho1;
	const double cd1 = std::sqrt(1.0 - e2) * std::cos(ep.d) / rho1;
	const double rho2 = std::sqrt(1.0 - e2 * std::sin(ep.d) * std::sin(ep.d));
	const double sd1d2 = e2 * std::sin(ep.d) * std::cos(ep.d) / (rho1 * rho2);
	const double cd1d2 = std::sqrt(1.0 - sd1d2 * sd1d2);
	const double p = 1.0 - ep.x * ep.x - eta1 * eta1;

	if (p > 0.0)
	{
		const double zeta1 = std::sqrt(p);
		const double zeta = rho2 * (zeta1 * cd1d2 - eta1 * sd1d2);
		const double L2a = ep.L2 - zeta * ep.tf2;
		const double b = -ep.y * std::sin(ep.d) + zeta * std::cos(ep.d);
		const double theta = std::atan2(ep.x, b) * M_180_PI;
		out.lngDeg = StelUtils::fmodpos(theta - ep.mu, 360.0);
		if (out.lngDeg > 180.0)
			out.lngDeg -= 360.0;
		const double sfn1 = eta1 * cd1 + zeta1 * sd1;
		const double cfn1 = std::sqrt(1.0 - sfn1 * sfn1);
		out.latDeg = std::atan(ff * sfn1 / cfn1) / M_PI_180;
		const double L1a = ep.L1 - zeta * ep.tf1;
		out.magnitude = L1a / (L1a + L2a);
		out.dRatio = 1.0 + (out.magnitude - 1.0) * 2.0;

		const SolarBesselElements ep1 = solarBesselAt(ctx, jd - 5.0 / 1440.0);
		const SolarBesselElements ep2 = solarBesselAt(ctx, jd + 5.0 / 1440.0);
		const double xdot = (ep2.x - ep1.x) * 6.0;
		const double ydot = (ep2.y - ep1.y) * 6.0;
		const double ddot = (ep2.d - ep1.d) * 6.0;
		double mudot = ep2.mu - ep1.mu;
		if (mudot < 0.0)
			mudot += 360.0;
		mudot = mudot * 6.0 * M_PI_180;

		const double etadot = mudot * ep.x * std::sin(ep.d) - ddot * zeta;
		const double xidot = mudot * (-ep.y * std::sin(ep.d) + zeta * std::cos(ep.d));
		const double n = std::sqrt((xdot - xidot) * (xdot - xidot) + (ydot - etadot) * (ydot - etadot));
		out.duration = L2a * 120.0 / n;
		out.altitude = std::asin(cfn1 * std::cos(ep.d) * std::cos(theta * M_PI_180) + sfn1 * std::sin(ep.d)) / M_PI_180;
		const double p1 = zeta * zeta;
		const double p2 = ep.x * (xdot - xidot) / n;
		const double p3 = eta1 * (ydot - etadot) / n;
		const double p4 = (p2 + p3) * (p2 + p3);
		out.pathWidth = std::abs(earthRadius * 2.0 * L2a / std::sqrt(p1 + p4));
	}
	else
	{
		const double yy1 = ep.y / rho1;
		double xi = ep.x / std::sqrt(ep.x * ep.x + yy1 * yy1);
		const double eta1p = yy1 / std::sqrt(ep.x * ep.x + yy1 * yy1);
		const double sd1p = std::sin(ep.d) / rho1;
		const double cd1p = std::sqrt(1.0 - e2) * std::cos(ep.d) / rho1;
		const double rho2p = std::sqrt(1.0 - e2 * std::sin(ep.d) * std::sin(ep.d));
		const double sd1d2p = e2 * std::sin(ep.d) * std::cos(ep.d) / (rho1 * rho2p);
		const double zeta = rho2p * (-eta1p * sd1d2p);
		const double b = -eta1p * sd1p;
		double theta = std::atan2(xi, b);
		const double sfn1 = eta1p * cd1p;
		const double cfn1 = std::sqrt(1.0 - sfn1 * sfn1);
		double lat = std::atan(ff * sfn1 / cfn1);
		const double L1 = ep.L1 - zeta * ep.tf1;
		const double L2 = ep.L2 - zeta * ep.tf2;
		const double c = 1.0 / std::sqrt(1.0 - e2 * std::sin(lat) * std::sin(lat));
		const double s = (1.0 - e2) * c;
		const double rs = s * std::sin(lat);
		const double rc = c * std::cos(lat);
		xi = rc * std::sin(theta);
		const double eta = rs * std::cos(ep.d) - rc * std::sin(ep.d) * std::cos(theta);
		const double u = ep.x - xi;
		const double v = ep.y - eta;
		out.magnitude = (L1 - std::sqrt(u * u + v * v)) / (L1 + L2);
		out.dRatio = 1.0 + (out.magnitude - 1.0) * 2.0;
		theta = theta / M_PI_180;
		out.lngDeg = StelUtils::fmodpos(theta - ep.mu, 360.0);
		if (out.lngDeg > 180.0)
			out.lngDeg -= 360.0;
		out.latDeg = lat / M_PI_180;
		out.duration = 0.0;
		out.pathWidth = 0.0;
	}
	return out;
}

LocalSolarEclipseParams localSolarEclipseAt(const AstroCalcContext& ctx, double jd, int contact, bool central,
	double latDeg, double lonDeg, double altM)
{
	LocalSolarEclipseParams result;
	if (!ctx.earth)
		return result;
	const Vec4d geocentric = ctx.earthRectangularCoordinates(lonDeg, latDeg, altM);
	const double earthRadius = ctx.earth->getEquatorialRadius();
	if (earthRadius <= 0.0)
		return result;
	const double rc = geocentric[0] / earthRadius;
	const double rs = geocentric[1] / earthRadius;

	const SolarBesselParameters bp = solarBesselParametersAt(ctx, jd, true);
	const double xdot = bp.xdot, ydot = bp.ydot, ddot = bp.ddot, mudot = bp.mudot;
	const double x = bp.elems.x, y = bp.elems.y, d = bp.elems.d;
	const double tf1 = bp.elems.tf1, tf2 = bp.elems.tf2, mu = bp.elems.mu;
	double L1 = bp.elems.L1, L2 = bp.elems.L2;
	const double theta = StelUtils::fmodpos((mu + lonDeg) * M_PI_180, 2.0 * M_PI);
	const double xi = rc * std::sin(theta);
	const double eta = rs * std::cos(d) - rc * std::sin(d) * std::cos(theta);
	const double zeta = rs * std::sin(d) + rc * std::cos(d) * std::cos(theta);
	const double xidot = mudot * rc * std::cos(theta);
	const double etadot = mudot * xi * std::sin(d) - zeta * ddot;
	const double u = x - xi;
	const double v = y - eta;
	const double udot = xdot - xidot;
	const double vdot = ydot - etadot;
	const double n2 = udot * udot + vdot * vdot;
	if (!(n2 > 0.0))
		return result;
	const double delta = (u * vdot - udot * v) / std::sqrt(n2);
	L1 -= zeta * tf1;
	L2 -= zeta * tf2;
	const double L = central ? L2 : L1;
	const double sfi = delta / L;
	const double ce = 1.0 - sfi * sfi;
	const double cfi = ce > 0.0 ? contact * std::sqrt(ce) : 0.0;
	const double m = std::sqrt(u * u + v * v);
	result.magnitude = (L1 - m) / (L1 + L2);
	result.altitude = std::asin(rc * std::cos(d) * std::cos(theta) + rs * std::sin(d)) * M_180_PI;
	result.dt = (L * cfi / std::sqrt(n2)) - (u * udot + v * vdot) / n2;
	result.L1 = L1;
	result.L2 = L2;
	result.ce = ce;
	return result;
}

LunarBesselElements lunarBesselAt(const AstroCalcContext& ctx, double jd)
{
	LunarBesselElements out;
	if (!ctx.sun || !ctx.moon || !ctx.earth)
		return out;
	QVector<PlanetP> targets;
	targets.append(ctx.sun);
	targets.append(ctx.moon);
	QVector<Vec3d> raw;
	const QVector<Vec3d> positions = ctx.equinoxEquatorialPositions(targets, ctx.earth, jd, &raw);
	if (positions.size() < 2 || raw.size() < 2)
		return out;
	const Vec3d& sunEq = positions.at(0);
	const Vec3d& moonEq = positions.at(1);
	double raMoon = 0.0, deMoon = 0.0, raSun = 0.0, deSun = 0.0;
	StelUtils::rectToSphe(&raSun, &deSun, sunEq);
	StelUtils::rectToSphe(&raMoon, &deMoon, moonEq);

	const double raShadow = StelUtils::fmodpos(raSun + M_PI, 2.0 * M_PI);
	const double deShadow = -deSun;
	const double raDiff = StelUtils::fmodpos(raMoon - raShadow, 2.0 * M_PI);
	out.x = std::cos(deMoon) * std::sin(raDiff) * 3600.0 * M_180_PI;
	out.y = (std::cos(deShadow) * std::sin(deMoon) -
		std::sin(deShadow) * std::cos(deMoon) * std::cos(raDiff)) * 3600.0 * M_180_PI;

	out.moonDistanceAu = raw.at(1).norm();
	if (!(out.moonDistanceAu > 0.0))
		return out;
	out.moonSemidiameterArcsec = std::atan(ctx.moon->getEquatorialRadius() / out.moonDistanceAu) * M_180_PI * 3600.0;

	const double jdeDate = ctx.jde(jd);
	Vec3d earthHelio, earthVel;
	if (!ctx.helioState(ctx.earth, jdeDate, earthHelio, earthVel))
		return out;
	const QPair<Vec3d, Vec3d> shadowRadii = ctx.earthShadowRadiiAtLunarDistance(out.moonDistanceAu, earthHelio);
	const double f1 = shadowRadii.second[0];
	const double f2 = shadowRadii.first[0];
	out.L1 = f1 + out.moonSemidiameterArcsec;
	out.L2 = f2 + out.moonSemidiameterArcsec;
	out.L3 = f2 - out.moonSemidiameterArcsec;

	const double gast = get_apparent_sidereal_time(jd, jdeDate);
	out.latDeg = deMoon * M_180_PI;
	out.lngDeg = StelUtils::fmodpos(raMoon * M_180_PI - gast, 360.0);
	if (out.lngDeg > 180.0)
		out.lngDeg -= 360.0;
	return out;
}

LunarEclipseMaximum lunarEclipseMaximumAt(const AstroCalcContext& ctx, double approximateFullMoonJd)
{
	LunarEclipseMaximum out;
	double jd = approximateFullMoonJd;
	double dt = 1.0;
	int iteration = 0;
	while (std::abs(dt) > (0.1 / 86400.0) && iteration < 20)
	{
		const LunarBesselElements current = lunarBesselAt(ctx, jd);
		const LunarBesselElements before = lunarBesselAt(ctx, jd - 5.0 / 1440.0);
		const LunarBesselElements after = lunarBesselAt(ctx, jd + 5.0 / 1440.0);
		const double xdot = (after.x - before.x) * 6.0;
		const double ydot = (after.y - before.y) * 6.0;
		const double n2 = xdot * xdot + ydot * ydot;
		if (!(n2 > 0.0))
			break;
		dt = -(current.x * xdot + current.y * ydot) / n2;
		jd += dt / 24.0;
		++iteration;
	}
	const LunarBesselElements b = lunarBesselAt(ctx, jd);
	if (!(b.moonSemidiameterArcsec > 0.0))
		return out;
	const double m = std::sqrt(b.x * b.x + b.y * b.y);
	out.jd = jd;
	out.moonSemidiameterArcsec = b.moonSemidiameterArcsec;
	out.moonDistanceAu = b.moonDistanceAu;
	out.penumbralMagnitude = (b.L1 - m) / (2.0 * b.moonSemidiameterArcsec);
	out.umbralMagnitude = (b.L2 - m) / (2.0 * b.moonSemidiameterArcsec);
	out.gamma = m * 0.2725076 / b.moonSemidiameterArcsec;
	if (b.y < 0.0)
		out.gamma *= -1.0;
	out.valid = true;
	return out;
}

LunarEclipseContact lunarEclipseContactAt(const AstroCalcContext& ctx, double jd, bool beforeMaximum, int eclipseType)
{
	LunarEclipseContact result;
	const LunarBesselElements current = lunarBesselAt(ctx, jd);
	const LunarBesselElements before = lunarBesselAt(ctx, jd - 5.0 / 1440.0);
	const LunarBesselElements after = lunarBesselAt(ctx, jd + 5.0 / 1440.0);
	double L = current.L1;
	if (eclipseType == 1)
		L = current.L2;
	else if (eclipseType == 2)
		L = current.L3;
	const double xdot = (after.x - before.x) * 6.0;
	const double ydot = (after.y - before.y) * 6.0;
	const double n2 = xdot * xdot + ydot * ydot;
	if (!(n2 > 0.0))
		return result;
	const double delta = (current.x * ydot - current.y * xdot) / std::sqrt(n2);
	const double projected = L * L - delta * delta;
	const double semiDuration = projected > 0.0 ? std::sqrt(projected / n2) : 0.0;
	result.dt = -(current.x * xdot + current.y * ydot) / n2;
	result.dt += beforeMaximum ? -semiDuration : semiDuration;
	result.positionAngle = StelUtils::fmodpos(std::atan2(current.x, current.y), 2.0 * M_PI);
	result.axisDistance = std::sqrt(current.x * current.x + current.y * current.y) * M_PI_180 / 3600.0;
	return result;
}

double lunarEclipseContactJd(const AstroCalcContext& ctx, double startJd, bool beforeMaximum, int eclipseType)
{
	double jd = startJd;
	double dt = 1.0;
	int iterations = 0;
	while (std::abs(dt) > 0.00002 && iterations < 10)
	{
		const LunarEclipseContact contact = lunarEclipseContactAt(ctx, jd, beforeMaximum, eclipseType);
		dt = contact.dt;
		jd += dt / 24.0;
		++iterations;
	}
	return jd;
}

} // namespace astro
