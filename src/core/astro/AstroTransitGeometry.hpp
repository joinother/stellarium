#pragma once

#include <QPair>

#include "core/astro/AstroCalcContext.hpp"

namespace astro
{

struct TransitElements
{
	double x = 0.0;
	double y = 0.0;
	double d = 0.0;
	double tf1 = 0.0;
	double tf2 = 0.0;
	double L1 = 0.0;
	double L2 = 0.0;
	double mu = 0.0;
};

struct LocalTransitParams
{
	double dt = 0.0;
	double L1 = 0.0;
	double L2 = 0.0;
	double ce = 0.0;
	double magnitude = 0.0;
	double altitude = 0.0;
};

TransitElements transitElementsAt(const AstroCalcContext& ctx, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& object, double jd);

LocalTransitParams localTransitAt(const AstroCalcContext& ctx, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& object, double latDeg, double lonDeg, double altM, double jd, int contact, bool central);

QPair<double, LocalTransitParams> refineLocalTransit(const AstroCalcContext& ctx, const PlanetP& earth,
	const PlanetP& sun, const PlanetP& object, double latDeg, double lonDeg, double altM,
	double jd, int contact, bool central);

double localTransitVisibilityMinutes(const AstroCalcContext& ctx, const PlanetP& earth, const PlanetP& sun,
	const PlanetP& object, double latDeg, double lonDeg, double altM, double firstJD, double lastJD);

// Heliocentric-frame apparent direction (light-time + annual aberration) in VSOP
// ecliptic coordinates, matching the legacy calendar helpers.
Vec3d transitDirectionVsop(const AstroCalcContext& ctx, const PlanetP& observer, const PlanetP& target, double jd,
	bool* ok = nullptr);

// Angle at the observer between the Sun and target, matching Planet::getElongation().
double transitElongationRad(const AstroCalcContext& ctx, const PlanetP& observer, const PlanetP& target, double jd);

bool transitSkyDirection(const AstroCalcContext& ctx, const PlanetP& observer, const PlanetP& sun,
	const PlanetP& body, double jd, double& offsetPaDeg, double& trackPaDeg);

} // namespace astro
