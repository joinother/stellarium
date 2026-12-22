#include "core/astro/AstroCalcContext.hpp"

#include <QDate>
#include <QDateTime>
#include <QTime>
#include <QTimeZone>

#include <algorithm>
#include <cmath>
#include <limits>

#include "Planet.hpp"
#include "Orbit.hpp"
#include "SolarSystem.hpp"
#include "StelApp.hpp"
#include "StelCore.hpp"
#include "StelLocation.hpp"
#include "StelSkyDrawer.hpp"
#include "StelModuleMgr.hpp"
#include "StelUtils.hpp"
#include "planetsephems/EphemWrapper.hpp"
#include "planetsephems/sidereal_time.h"
#include "planetsephems/precession.h"

namespace astro
{

namespace
{

constexpr double kSecondsPerDay = 86400.0;
constexpr double kTzEraBeginning = 2395996.5; // StelCore::TZ_ERA_BEGINNING

bool isSunBody(const PlanetP& p)
{
	return !p || p->getParent().isNull();
}

double solutionEquationOfTime(double jde)
{
	const double T = (jde - 2451545.0) / 36525.0;
	const double tau = T * 0.1;
	const double epsRad = getPrecessionAngleVondrakEpsilon(jde);
	const double e = (-0.0000001267 * T - 0.000042037) * T + 0.016708634;
	const double M = ((-0.0001537 * T + 35999.05029) * T + 357.52911) * M_PI_180;
	double Lo = StelUtils::fmodpos(280.4664567 + tau * (360007.6982779 + tau * (0.03032028 + tau * (1. / 49931. + tau * (-1. / 15300. - tau / 2000000.)))), 360.);
	Lo *= M_PI_180;
	double y = std::tan(epsRad * 0.5);
	y *= y;
	const double E = y * std::sin(2. * Lo) + 2. * e * std::sin(M) * (2. * y * std::cos(2. * Lo) - 1.) - 0.5 * y * y * std::sin(4. * Lo) - 1.25 * e * e * std::sin(2. * M);
	return E * M_180_PI * 4.;
}

} // namespace

} // namespace astro

double AstroDeltaTSnapshot::compute(double jd) const
{
	double deltaT = 0.0;
	if (isCustom)
	{
		int year = 0, month = 0, day = 0;
		StelUtils::getDateFromJulianDay(jd, &year, &month, &day);
		const double u = (StelUtils::yearFraction(year, month, day) - customYear) / 100.0;
		deltaT = customCoeff[0] + u * (customCoeff[1] + u * customCoeff[2]);
	}
	else if (func)
	{
		deltaT = func(jd);
	}

	if (!dontUseMoon)
	{
		const double nDot = isCustom ? customNDot : deltaTnDot;
		deltaT += StelUtils::getMoonSecularAcceleration(jd, nDot,
			(de440Active && EphemWrapper::jd_fits_de440(jd)) ||
			(de441Active && EphemWrapper::jd_fits_de441(jd)) ||
			(de430Active && EphemWrapper::jd_fits_de430(jd)) ||
			(de431Active && EphemWrapper::jd_fits_de431(jd)));
	}
	return deltaT;
}

namespace astro
{

double AstroCalcContext::computeDeltaT(double jd) const
{
	return deltaT.compute(jd);
}

double AstroCalcContext::jde(double jd) const
{
	return jd + computeDeltaT(jd) / kSecondsPerDay;
}

double AstroCalcContext::siderealTimeDeg(double jd) const
{
	const double jdeDate = jde(jd);
	return useNutation ? get_apparent_sidereal_time(jd, jdeDate) : get_mean_sidereal_time(jd, jdeDate);
}

double AstroCalcContext::observerSiderealTimeDeg(double jd) const
{
	if (!observerPlanet || observerPlanet == earth || !hasObserverRotation)
		return siderealTimeDeg(jd);
	const double jdeDate = jde(jd);
	if (observerRotation.method == RotationElements::WGCCRE)
	{
		// RotationElements::corrW reads the per-thread correction snapshot.
		RotationElements::updatePlanetCorrections(jdeDate, RotationElements::EarthMoon);
		RotationElements::updatePlanetCorrections(jdeDate, RotationElements::Mars);
		RotationElements::updatePlanetCorrections(jdeDate, RotationElements::Jupiter);
		RotationElements::updatePlanetCorrections(jdeDate, RotationElements::Saturn);
		RotationElements::updatePlanetCorrections(jdeDate, RotationElements::Uranus);
		RotationElements::updatePlanetCorrections(jdeDate, RotationElements::Neptune);
		const RotationElements& re = observerRotation;
		const double t = jdeDate - RotationElements::J2000;
		const double T = t / 36525.0;
		double w = re.W0 + std::remainder(t * re.W1, 360.0);
		if (re.corrW)
			w += re.corrW(t, T);
		return w;
	}
	const RotationElements& re = observerRotation;
	const double t = jdeDate - re.epoch;
	double rotations = (re.period == 0.0 ? 1.0 : t / re.period);
	rotations = std::remainder(rotations, 1.0);
	return rotations * 360.0 + re.offset;
}

PlanetP AstroCalcContext::searchByEnglishName(const QString& name) const
{
	const auto it = bodies.constFind(name);
	if (it != bodies.constEnd())
		return it.value();
	if (name == QLatin1String("Sun")) return sun;
	if (name == QLatin1String("Moon")) return moon;
	if (name == QLatin1String("Earth")) return earth;
	return PlanetP();
}

bool AstroCalcContext::rawPosition(const PlanetP& body, double jdeDate, Vec3d& pos, Vec3d& vel) const
{
	pos.set(0.0, 0.0, 0.0);
	vel.set(0.0, 0.0, 0.0);
	if (!body)
		return false;
	if (isSunBody(body))
		return true;

	// Kepler orbits cache rdot/updateTails inside positionAtTimev...; use the
	// side-effect-free state query for worker safety.
	if (const KeplerOrbit* kepler = dynamic_cast<const KeplerOrbit*>(body->getOrbit()))
	{
		kepler->stateAtTimeInVSOP87Coordinates(jdeDate, pos, vel);
		return std::isfinite(pos[0]) && std::isfinite(pos[1]) && std::isfinite(pos[2]) &&
		       std::isfinite(vel[0]) && std::isfinite(vel[1]) && std::isfinite(vel[2]);
	}

	// Special ephemeris coordinate functions (VSOP87/ELP82/TASS17/GUST86/etc.)
	// and GimbalOrbit are read-only with respect to the shared ephemeris tables.
	body->computePosition(jdeDate, pos, vel);
	return std::isfinite(pos[0]) && std::isfinite(pos[1]) && std::isfinite(pos[2]);
}

bool AstroCalcContext::helioState(const PlanetP& body, double jdeDate, Vec3d& pos, Vec3d& vel) const
{
	pos.set(0.0, 0.0, 0.0);
	vel.set(0.0, 0.0, 0.0);
	PlanetP cursor = body;
	int depth = 0;
	while (cursor && depth < 12)
	{
		if (isSunBody(cursor))
			break;
		Vec3d p, v;
		if (!rawPosition(cursor, jdeDate, p, v))
			return false;
		pos += p;
		vel += v;
		cursor = cursor->getParent();
		++depth;
	}
	return true;
}

Mat4d AstroCalcContext::equinoxMatrix(const PlanetP& observer, double jdeDate) const
{
	if (observer && earth && observer == earth)
	{
		double epsA = 0.0, chiA = 0.0, omegaA = 0.0, psiA = 0.0;
		getPrecessionAnglesVondrak(jdeDate, &epsA, &chiA, &omegaA, &psiA);
		Mat4d rot = Mat4d::zrotation(-psiA) * Mat4d::xrotation(-omegaA) * Mat4d::zrotation(chiA);
		if (useNutation)
		{
			double deltaEps = 0.0, deltaPsi = 0.0;
			getNutationAngles(jdeDate, &deltaPsi, &deltaEps);
			const Mat4d nut = Mat4d::xrotation(epsA) * Mat4d::zrotation(-deltaPsi) * Mat4d::xrotation(-epsA - deltaEps);
			rot = rot * nut;
		}
		const Mat4d equinoxDateToJ2000 = StelCore::matVsop87ToJ2000 * rot;
		return equinoxDateToJ2000.transpose();
	}
	// Non-Earth observer: snapshotted orientation at submission time (legacy
	// non-Earth branches preserve their previous behavior).
	return observerRotEquatorialToVsop87.transpose();
}

Vec3d AstroCalcContext::topocentricOffsetEquinox(double latDeg, double lonDeg, double altM, double jd) const
{
	if (!earth)
		return Vec3d(0.0, 0.0, 0.0);
	const double jdeDate = jde(jd);
	const double siderealDeg = useNutation ? get_apparent_sidereal_time(jd, jdeDate) : get_mean_sidereal_time(jd, jdeDate);
	const double lat = std::max(-90.0, std::min(90.0, latDeg));
	const Vec4d site = earthRectangularCoordinates(lonDeg, latDeg, altM);
	const double sigma = lat * M_PI_180 - site[2];
	const Vec3d offsetAltAz(site[3] * std::sin(sigma), 0.0, site[3] * std::cos(sigma));
	const Mat4d altAzToEq = Mat4d::zrotation((siderealDeg + lonDeg) * M_PI_180)
		* Mat4d::yrotation((90.0 - lat) * M_PI_180);
	return altAzToEq * offsetAltAz;
}

Vec3d AstroCalcContext::topocentricOffsetVsop(double latDeg, double lonDeg, double altM, double jd) const
{
	const Vec3d offsetEq = topocentricOffsetEquinox(latDeg, lonDeg, altM, jd);
	const double jdeDate = jde(jd);
	double epsA = 0.0, chiA = 0.0, omegaA = 0.0, psiA = 0.0;
	getPrecessionAnglesVondrak(jdeDate, &epsA, &chiA, &omegaA, &psiA);
	Mat4d rot = Mat4d::zrotation(-psiA) * Mat4d::xrotation(-omegaA) * Mat4d::zrotation(chiA);
	if (useNutation)
	{
		double deltaEps = 0.0, deltaPsi = 0.0;
		getNutationAngles(jdeDate, &deltaPsi, &deltaEps);
		rot = rot * (Mat4d::xrotation(epsA) * Mat4d::zrotation(-deltaPsi) * Mat4d::xrotation(-epsA - deltaEps));
	}
	return rot * offsetEq;
}

QVector<Vec3d> AstroCalcContext::equinoxEquatorialPositions(const QVector<PlanetP>& targets, const PlanetP& observer, double jd,
	QVector<Vec3d>* outRawParentPositions, QVector<Vec3d>* outHelioPositions) const
{
	QVector<Vec3d> result;
	result.resize(targets.size());
	if (outRawParentPositions) outRawParentPositions->resize(targets.size());
	if (outHelioPositions) outHelioPositions->resize(targets.size());
	if (!observer)
		return result;

	// Collect all needed bodies plus ancestors, preserving a deterministic
	// parent-before-child (depth) order matching SolarSystem::computePositions().
	QVector<PlanetP> all;
	QHash<const Planet*, int> indexByBody;
	auto addChain = [&](const PlanetP& start) {
		PlanetP cursor = start;
		int guard = 0;
		while (cursor && guard++ < 12)
		{
			if (!indexByBody.contains(cursor.data()))
			{
				const int idx = all.size();
				all.append(cursor);
				indexByBody.insert(cursor.data(), idx);
			}
			cursor = cursor->getParent();
		}
	};
	addChain(observer);
	for (const PlanetP& t : targets)
		addChain(t);

	QVector<int> depth(all.size(), 0);
	for (int i = 0; i < all.size(); ++i)
	{
		int d = 0;
		PlanetP cursor = all.at(i)->getParent();
		while (cursor && d < 12)
		{
			++d;
			cursor = cursor->getParent();
		}
		depth[i] = d;
	}
	QVector<int> order(all.size());
	for (int i = 0; i < order.size(); ++i) order[i] = i;
	std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return depth[a] < depth[b]; });

	QVector<Vec3d> rawPos(all.size());
	QVector<Vec3d> rawVel(all.size());
	QVector<Vec3d> aberration(all.size());
	auto parentIndex = [&](int idx) -> int {
		const PlanetP parent = all.at(idx)->getParent();
		if (!parent) return -1;
		return indexByBody.value(parent.data(), -1);
	};
	auto helioAt = [&](int idx) -> Vec3d {
		Vec3d sum;
		int cursor = idx;
		int guard = 0;
		while (cursor >= 0 && guard++ < 12)
		{
			if (!isSunBody(all.at(cursor)))
				sum += rawPos[cursor];
			cursor = parentIndex(cursor);
		}
		return sum;
	};
	auto helioVelAt = [&](int idx) -> Vec3d {
		Vec3d sum;
		int cursor = idx;
		int guard = 0;
		while (cursor >= 0 && guard++ < 12)
		{
			if (!isSunBody(all.at(cursor)))
				sum += rawVel[cursor];
			cursor = parentIndex(cursor);
		}
		return sum;
	};

	const double jdeDate = jde(jd);
	for (int idx : order)
	{
		rawPosition(all.at(idx), jdeDate, rawPos[idx], rawVel[idx]);
		aberration[idx].set(0.0, 0.0, 0.0);
	}

	const int observerIdx = indexByBody.value(observer.data(), -1);
	if (observerIdx < 0)
		return result;
	const Vec3d observerPosJde = helioAt(observerIdx);
	const Vec3d observerVelJde = helioVelAt(observerIdx);
	const Vec3d aberrationPushSpeed = observerVelJde * aberrationFactor;
	const bool observerIsEarth = earth && observer == earth;

	if (lightTravelTime)
	{
		for (int pass = 0; pass < 2; ++pass)
		{
			for (int idx : order)
			{
				const PlanetP& body = all.at(idx);
				const Vec3d planetPos = helioAt(idx);
				const double lightTimeDays = (planetPos - observerPosJde).norm() * (AU / (SPEED_OF_LIGHT * kSecondsPerDay));
				const bool applyAberration = useAberration && (!observerIsEarth || body != moon);
				aberration[idx] = applyAberration ? aberrationPushSpeed * lightTimeDays : Vec3d(0.0, 0.0, 0.0);
				if (!rawPosition(body, jdeDate - lightTimeDays, rawPos[idx], rawVel[idx]))
					return result;
			}
		}
	}

	const Mat4d eqMat = equinoxMatrix(observer, jdeDate);
	for (int t = 0; t < targets.size(); ++t)
	{
		const int idx = indexByBody.value(targets.at(t).data(), -1);
		if (idx < 0)
		{
			result[t] = Vec3d(0.0, 0.0, 0.0);
			continue;
		}
		const Vec3d v = helioAt(idx) - observerPosJde + aberration[idx];
		result[t] = eqMat * (StelCore::matVsop87ToJ2000 * v);
		if (outRawParentPositions) (*outRawParentPositions)[t] = rawPos[idx];
		if (outHelioPositions) (*outHelioPositions)[t] = helioAt(idx);
	}
	return result;
}

Vec3d AstroCalcContext::equinoxEquatorialPosition(const PlanetP& target, const PlanetP& observer, double jd) const
{
	QVector<PlanetP> targets;
	targets.append(target);
	const QVector<Vec3d> result = equinoxEquatorialPositions(targets, observer, jd);
	return result.isEmpty() ? Vec3d(0.0, 0.0, 0.0) : result.first();
}

double AstroCalcContext::utcOffset(double jd) const
{
	int year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0;
	StelUtils::getDateTimeFromJulianDay(jd, &year, &month, &day, &hour, &minute, &second);
	if (year <= 0)
		year = year - 1;
	QDateTime universal(QDate(year, month, day), QTime(hour, minute, second), QTimeZone(0));
	if (!universal.isValid())
		universal = QDateTime(QDate(-4710, month, day), QTime(hour, minute, second), QTimeZone(0));

	const AstroFormattingSnapshot& f = formatting;
	qint64 shiftInSeconds = 0;
	if (f.timeZoneName == QLatin1String("system_default") ||
	    (f.isEarth && !f.tzValid && f.timeZoneName != QLatin1String("LMST") && f.timeZoneName != QLatin1String("LTST")))
	{
		const QTimeZone sysTz = QTimeZone::systemTimeZone();
		shiftInSeconds = sysTz.isValid() ? sysTz.offsetFromUtc(universal) : 0;
		if (shiftInSeconds == INT_MIN)
			shiftInSeconds = 0;
	}
	else
	{
		const bool tzValid = f.tzValid && f.timeZone.isValid();
		if (tzValid && f.isEarth && (jd >= kTzEraBeginning || f.useCustomTimeZone))
		{
			shiftInSeconds = f.useDST ? f.timeZone.offsetFromUtc(universal) : f.timeZone.standardTimeOffset(universal);
			if (shiftInSeconds == INT_MIN)
				shiftInSeconds = 0;
		}
		else
		{
			shiftInSeconds = std::llround((f.longitude / 15.0) * 3600.0);
		}
		if (f.timeZoneName == QLatin1String("LTST"))
			shiftInSeconds += std::llround(solutionEquationOfTime(jde(jd)) * 60.0);
	}

	if (!f.isEarth)
	{
		const bool tzValid = f.tzValid && f.timeZone.isValid();
		if (tzValid && (jd >= kTzEraBeginning || f.useCustomTimeZone))
		{
			shiftInSeconds = f.useDST ? f.timeZone.offsetFromUtc(universal) : f.timeZone.standardTimeOffset(universal);
			if (shiftInSeconds == INT_MIN)
				shiftInSeconds = 0;
		}
		else
		{
			shiftInSeconds = 0;
		}
	}
	return static_cast<double>(shiftInSeconds) / 3600.0;
}

QString AstroCalcContext::formatLocalIso(double jd) const
{
	return StelUtils::julianDayToISO8601String(jd + utcOffset(jd) / 24.0);
}

double AstroCalcContext::geometricAltitudeDeg(const Vec3d& equinoxEq, const PlanetP& observer, double jd,
	double latDeg, double lonDeg) const
{
	if (!observer)
		return -90.0;
	const double siderealDeg = (observer == earth) ? siderealTimeDeg(jd) : observerSiderealTimeDeg(jd);
	const double lat = std::max(-90.0, std::min(90.0, latDeg));
	const Mat4d altAzToEq = Mat4d::zrotation((siderealDeg + lonDeg) * M_PI_180) * Mat4d::yrotation((90.0 - lat) * M_PI_180);
	const Vec3d altAz = altAzToEq.transpose() * equinoxEq;
	const double norm = altAz.norm();
	if (!(norm > 1e-15) || !std::isfinite(norm))
		return -90.0;
	return std::asin(std::max(-1.0, std::min(1.0, altAz[2] / norm))) * M_180_PI;
}

double AstroCalcContext::equatorialAltitudeDeg(const Vec3d& equinoxEq, const PlanetP& observer, double jd,
	double latDeg, double lonDeg) const
{
	const double geometricDeg = geometricAltitudeDeg(equinoxEq, observer, jd, latDeg, lonDeg);
	if (!(geometricDeg > -90.0))
		return -90.0;
	double altitudeDeg = geometricDeg;
	if (formatting.atmosphereRefraction)
	{
		static const double minGeoAltitudeDeg = -3.54;
		static const double transitionWidthGeoDeg = 1.46;
		const float pressTempCorr = formatting.refractionPressure / 1010.0f
			* 283.0f / (273.0f + formatting.refractionTemperature) / 60.0f;
		if (altitudeDeg > minGeoAltitudeDeg)
		{
			const double r = pressTempCorr
				* (1.02 / std::tan((altitudeDeg + 10.3 / (altitudeDeg + 5.11)) * M_PI_180) + 0.0019279);
			altitudeDeg += r;
			if (altitudeDeg > 90.0)
				altitudeDeg = 90.0;
		}
		else if (altitudeDeg > minGeoAltitudeDeg - transitionWidthGeoDeg)
		{
			const double rMin = pressTempCorr
				* (1.02 / std::tan((minGeoAltitudeDeg + 10.3 / (minGeoAltitudeDeg + 5.11)) * M_PI_180) + 0.0019279);
			altitudeDeg += rMin * (altitudeDeg - (minGeoAltitudeDeg - transitionWidthGeoDeg)) / transitionWidthGeoDeg;
		}
	}
	return altitudeDeg;
}

double AstroCalcContext::solarAltAzAltitudeDeg(const Vec3d& equinoxEq, const PlanetP& observer, double jd,
	double latDeg, double lonDeg) const
{
	return equatorialAltitudeDeg(equinoxEq, observer, jd, latDeg, lonDeg);
}

Vec4d AstroCalcContext::earthRectangularCoordinates(double lonDeg, double latDeg, double altM) const
{
	Q_UNUSED(lonDeg)
	if (!earth)
		return Vec4d(0.0, 0.0, 0.0, 0.0);
	const double a = earth->getEquatorialRadius();
	const double bByA = std::min(1.0, earth->getOneMinusOblateness());
	const double latRad = std::isnan(latDeg) ? 0.0 : latDeg * M_PI_180;
	const double u = (M_PI_2 - std::abs(latRad) < 1e-10) ? latRad : std::atan(bByA * std::tan(latRad));
	const double altFix = altM / (1000.0 * AU * a);
	const double rhoSinPhiPrime = bByA * std::sin(u) + altFix * std::sin(latRad);
	const double rhoCosPhiPrime = std::cos(u) + altFix * std::cos(latRad);
	const double rho = std::sqrt(rhoSinPhiPrime * rhoSinPhiPrime + rhoCosPhiPrime * rhoCosPhiPrime);
	const double phiPrime = std::asin(rhoSinPhiPrime / rho);
	return Vec4d(rhoCosPhiPrime * a, rhoSinPhiPrime * a, phiPrime, rho * a);
}

QPair<Vec3d, Vec3d> AstroCalcContext::earthShadowRadiiAtLunarDistance(double lunarDistanceAu, const Vec3d& earthHelioPosAu) const
{
	if (!sun || !earth || !std::isfinite(lunarDistanceAu) || lunarDistanceAu <= 0.0)
		return QPair<Vec3d, Vec3d>(Vec3d(0.0, 0.0, 0.0), Vec3d(0.0, 0.0, 0.0));
	const double sun2earth = sun->getEquatorialRadius() / earth->getEquatorialRadius();
	const double earthDistance = earthHelioPosAu.norm();
	if (!std::isfinite(earthDistance) || earthDistance <= 0.0)
		return QPair<Vec3d, Vec3d>(Vec3d(0.0, 0.0, 0.0), Vec3d(0.0, 0.0, 0.0));
	const double sunHP = std::asin(earth->getEquatorialRadius() / earthDistance) * M_180_PI * 3600.0;
	const double moonHP = std::asin(earth->getEquatorialRadius() / lunarDistanceAu) * M_180_PI * 3600.0;
	const double sunSD = std::atan(sun->getEquatorialRadius() / earthDistance) * M_180_PI * 3600.0;
	const double lUmbra = earthDistance / (sun2earth - 1.0);
	const double rUmbraAU = earth->getEquatorialRadius() * (lUmbra - lunarDistanceAu) / lUmbra;
	const double lPenumbra = earthDistance / (sun2earth + 1.0);
	const double rPenumbraAU = earth->getEquatorialRadius() * (lPenumbra + lunarDistanceAu) / lPenumbra;

	double f1 = 0.0, f2 = 0.0;
	if (earthShadowEnlargementDanjon)
	{
		static const double danjonScale = 1.0 + 1.0 / 85.0 - 1.0 / 594.0;
		f1 = danjonScale * moonHP + sunHP + sunSD;
		f2 = danjonScale * moonHP + sunHP - sunSD;
	}
	else
	{
		const double mHP1 = 0.998340 * moonHP;
		f1 = 1.02 * (mHP1 + sunHP + sunSD);
		f2 = 1.02 * (mHP1 + sunHP - sunSD);
	}
	const double f1AU = std::tan(f1 / 3600.0 * M_PI_180) * lunarDistanceAu;
	const double f2AU = std::tan(f2 / 3600.0 * M_PI_180) * lunarDistanceAu;
	return QPair<Vec3d, Vec3d>(Vec3d(f2, f2AU, rUmbraAU), Vec3d(f1, f1AU, rPenumbraAU));
}

AstroCalcContext createAstroCalcContext(StelCore* core, const PlanetP& observerPlanetIn)
{
	AstroCalcContext ctx;
	if (!core)
		return ctx;
	ctx.currentJd = core->getJD();
	ctx.deltaT = core->snapshotAstroDeltaT();
	ctx.useNutation = core->getUseNutation();
	ctx.useAberration = core->getUseAberration();
	ctx.aberrationFactor = core->getAberrationFactor();
	ctx.topocentricCoordinates = core->getUseTopocentricCoordinates();

	SolarSystem* ssys = GETSTELMODULE(SolarSystem);
	if (ssys)
	{
		ctx.sun = ssys->getSun();
		ctx.moon = ssys->getMoon();
		ctx.earth = ssys->getEarth();
		ctx.lightTravelTime = ssys->getFlagLightTravelTime();
		ctx.earthShadowEnlargementDanjon = ssys->getFlagEarthShadowEnlargementDanjon();
		const QList<PlanetP>& planets = ssys->getAllPlanets();
		for (const PlanetP& p : planets)
		{
			if (!p)
				continue;
			const QString name = p->getEnglishName();
			if (!ctx.bodies.contains(name))
				ctx.bodies.insert(name, p);
		}
		if (ctx.sun) ctx.bodies.insert(QStringLiteral("Sun"), ctx.sun);
		if (ctx.moon) ctx.bodies.insert(QStringLiteral("Moon"), ctx.moon);
		if (ctx.earth) ctx.bodies.insert(QStringLiteral("Earth"), ctx.earth);
	}
	ctx.observerPlanet = observerPlanetIn ? observerPlanetIn : (core->getCurrentPlanet() ? core->getCurrentPlanet() : ctx.earth);
	if (ctx.observerPlanet)
	{
		ctx.observerRotEquatorialToVsop87 = ctx.observerPlanet->getRotEquatorialToVsop87();
		ctx.observerRotation = ctx.observerPlanet->getRotationElements();
		ctx.hasObserverRotation = true;
	}

	const StelLocation& loc = core->getCurrentLocation();
	AstroFormattingSnapshot& f = ctx.formatting;
	f.planetName = ctx.observerPlanet ? ctx.observerPlanet->getEnglishName() : loc.planetName;
	f.locationName = loc.name;
	f.latitude = static_cast<double>(loc.getLatitude());
	f.longitude = static_cast<double>(loc.getLongitude());
	f.altitudeM = static_cast<double>(loc.altitude);
	f.timeZoneName = core->getCurrentTimeZone();
	f.useDST = core->getUseDST();
	f.useCustomTimeZone = core->getUseCustomTimeZone();
	f.tzSpecial = QStringLiteral("LMST LTST system_default").contains(f.timeZoneName);
	f.timeZone = QTimeZone(f.timeZoneName.toUtf8());
	f.tzValid = !f.tzSpecial && f.timeZone.isValid();
	f.isEarth = (f.planetName == QLatin1String("Earth"));
	if (StelSkyDrawer* drawer = core->getSkyDrawer())
	{
		f.atmosphereRefraction = drawer->getFlagHasAtmosphere();
		f.refractionPressure = drawer->getRefraction().getPressure();
		f.refractionTemperature = drawer->getRefraction().getTemperature();
	}
	if (f.timeZoneName == QLatin1String("system_default"))
		f.timeZone = QTimeZone::systemTimeZone();

	return ctx;
}

} // namespace astro
