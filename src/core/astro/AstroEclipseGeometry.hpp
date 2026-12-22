#pragma once

#include "core/astro/AstroCalcContext.hpp"

namespace astro
{

struct SolarBesselElements
{
	double x = 0.0;
	double y = 0.0;
	double d = 0.0;
	double mu = 0.0;
	double tf1 = 0.0;
	double tf2 = 0.0;
	double L1 = 0.0;
	double L2 = 0.0;
};

struct SolarBesselParameters
{
	double xdot = 0.0;
	double ydot = 0.0;
	double ddot = 0.0;
	double mudot = 0.0;
	double ldot = 0.0;
	double etadot = 0.0;
	double bdot = 0.0;
	double cdot = 0.0;
	SolarBesselElements elems;
};

struct SolarEclipseData
{
	double dRatio = 0.0;
	double latDeg = 0.0;
	double lngDeg = 0.0;
	double altitude = 0.0;
	double pathWidth = 0.0;
	double duration = 0.0;
	double magnitude = 0.0;
};

struct LocalSolarEclipseParams
{
	double dt = 0.0;
	double L1 = 0.0;
	double L2 = 0.0;
	double ce = 0.0;
	double magnitude = 0.0;
	double altitude = 0.0;
};

struct LunarBesselElements
{
	double x = 0.0;
	double y = 0.0;
	double L1 = 0.0;
	double L2 = 0.0;
	double L3 = 0.0;
	double latDeg = 0.0;
	double lngDeg = 0.0;
	double moonSemidiameterArcsec = 0.0;
	double moonDistanceAu = 0.0;
};

struct LunarEclipseMaximum
{
	bool valid = false;
	double jd = 0.0;
	double penumbralMagnitude = 0.0;
	double umbralMagnitude = 0.0;
	double gamma = 0.0;
	double moonSemidiameterArcsec = 0.0;
	double moonDistanceAu = 0.0;
};

// Solar eclipse geometry (desktop SolarEclipseComputer formulas, pure context).
SolarBesselElements solarBesselAt(const AstroCalcContext& ctx, double jd);
SolarBesselParameters solarBesselParametersAt(const AstroCalcContext& ctx, double jd, bool penumbra = true);
double solarJDofMinimumDistance(const AstroCalcContext& ctx, double jd);
SolarEclipseData solarEclipseDataAt(const AstroCalcContext& ctx, double jd);
LocalSolarEclipseParams localSolarEclipseAt(const AstroCalcContext& ctx, double jd, int contact, bool central,
	double latDeg, double lonDeg, double altM);

// Lunar eclipse geometry (desktop LunarEclipseBessel / generateLunarEclipses formulas).
struct LunarEclipseContact
{
	double dt = 0.0;
	double positionAngle = 0.0;
	double axisDistance = 0.0;
};

LunarBesselElements lunarBesselAt(const AstroCalcContext& ctx, double jd);
LunarEclipseMaximum lunarEclipseMaximumAt(const AstroCalcContext& ctx, double approximateFullMoonJd);
LunarEclipseContact lunarEclipseContactAt(const AstroCalcContext& ctx, double jd, bool beforeMaximum, int eclipseType);
// Desktop LunarEclipseBessel::iteration() contact-time refinement (eclipseType 0 penumbral, 1 partial, 2 total).
double lunarEclipseContactJd(const AstroCalcContext& ctx, double startJd, bool beforeMaximum, int eclipseType);

} // namespace astro
