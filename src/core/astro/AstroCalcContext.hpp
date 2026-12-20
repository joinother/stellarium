#pragma once

#include <QHash>
#include <QPair>
#include <QString>
#include <QTimeZone>
#include <QVector>

#include "VecMath.hpp"
#include "Planet.hpp"
#include "core/astro/AstroDeltaT.hpp"

class StelCore;

namespace astro
{

struct AstroFormattingSnapshot
{
	QString planetName;
	QString locationName;
	double latitude = 0.0;
	double longitude = 0.0;
	double altitudeM = 0.0;
	QString timeZoneName;
	bool useDST = true;
	bool useCustomTimeZone = false;
	QTimeZone timeZone;
	bool tzSpecial = false;
	bool tzValid = false;
	bool isEarth = true;
	bool atmosphereRefraction = false;
	float refractionPressure = 1013.0f;
	float refractionTemperature = 10.0f;
};

// Pure, read-only astronomical calculation context for OHOS worker jobs.
// Built on the Qt main thread from StelCore; once built it never touches
// StelCore, StelApp, module singletons, Qt GUI/GL, or shared mutable caches.
class AstroCalcContext
{
public:
	double currentJd = 0.0;
	AstroDeltaTSnapshot deltaT;
	bool useNutation = true;
	bool useAberration = true;
	double aberrationFactor = 1.0;
	bool lightTravelTime = true;
	bool earthShadowEnlargementDanjon = false;
	bool topocentricCoordinates = true;

	PlanetP sun;
	PlanetP moon;
	PlanetP earth;
	PlanetP observerPlanet;
	QHash<QString, PlanetP> bodies;
	// Snapshot for non-Earth observers (current orientation; used by the
	// non-Earth eclipse/transit workers without touching the shared Planet).
	Mat4d observerRotEquatorialToVsop87 = Mat4d::identity();
	RotationElements observerRotation;
	bool hasObserverRotation = false;
	AstroFormattingSnapshot formatting;

	double computeDeltaT(double jd) const;
	double getJD() const { return currentJd; }
	double jde(double jd) const;
	// Earth rotation angle (degrees) matching core nutation setting.
	double siderealTimeDeg(double jd) const;
	PlanetP getSun() const { return sun; }
	PlanetP getMoon() const { return moon; }
	PlanetP getEarth() const { return earth; }
	PlanetP searchByEnglishName(const QString& name) const;

	// Side-effect-free raw parent-relative position (VSOP87/J2000 ecliptic, AU).
	bool rawPosition(const PlanetP& body, double jde, Vec3d& pos, Vec3d& vel) const;
	// Alias used by the occultation engine.
	bool bodyPosition(const PlanetP& body, double jde, Vec3d& pos, Vec3d& vel) const { return rawPosition(body, jde, pos, vel); }
	// Heliocentric position/velocity at JDE (sum of parent chain, Sun excluded).
	bool helioState(const PlanetP& body, double jde, Vec3d& pos, Vec3d& vel) const;

	// Observer-centered apparent position in the mean equator/equinox of date,
	// matching StelObject::getEquinoxEquatorialPos() for the calculation path.
	Vec3d equinoxEquatorialPosition(const PlanetP& target, const PlanetP& observer, double jd) const;
	QVector<Vec3d> equinoxEquatorialPositions(const QVector<PlanetP>& targets, const PlanetP& observer, double jd,
		QVector<Vec3d>* outRawParentPositions = nullptr,
		QVector<Vec3d>* outHelioPositions = nullptr) const;

	// Pure formatting/timezone helpers backed by the main-thread snapshot.
	double utcOffset(double jd) const;
	QString formatLocalIso(double jd) const;

	// Rotation angle (degrees) of the current observer planet (Earth uses siderealTimeDeg).
	double observerSiderealTimeDeg(double jd) const;

	// Geometric topocentric/geocentric altitude (degrees) of an equinox-equatorial
	// vector for an Earth site, matching Planet::getRotAltAzToEquatorial's frame.
	double geometricAltitudeDeg(const Vec3d& equinoxEq, const PlanetP& observer, double jd,
		double latDeg, double lonDeg) const;
	double equatorialAltitudeDeg(const Vec3d& equinoxEq, const PlanetP& observer, double jd,
		double latDeg, double lonDeg) const;
	double solarAltAzAltitudeDeg(const Vec3d& equinoxEq, const PlanetP& observer, double jd,
		double latDeg, double lonDeg) const;
	// Observer displacement from Earth's center (AU) in equinox-equatorial and
	// VSOP87 frames, matching StelCore's topocentric transform translation.
	Vec3d topocentricOffsetEquinox(double latDeg, double lonDeg, double altM, double jd) const;
	Vec3d topocentricOffsetVsop(double latDeg, double lonDeg, double altM, double jd) const;

	// Earth surface coordinates [rhoCosPhiPrime*a, rhoSinPhiPrime*a, phiPrime, rho*a]
	// and Earth shadow radii, matching Planet/SolarSystem helpers.
	Vec4d earthRectangularCoordinates(double lonDeg, double latDeg, double altM) const;
	QPair<Vec3d, Vec3d> earthShadowRadiiAtLunarDistance(double lunarDistanceAu, const Vec3d& earthHelioPosAu) const;

private:
	Mat4d equinoxMatrix(const PlanetP& observer, double jde) const;
};

// Must be called on the Qt main thread. Captures all mutable core configuration
// and planet handles; the returned context is safe to copy to a worker thread.
AstroCalcContext createAstroCalcContext(StelCore* core, const PlanetP& observerPlanet);

} // namespace astro
