/*
 * Stellarium
 * Space Station Official CCSDS OEM High-Precision Ephemeris Propagator
 *
 * Supports official NASA JSC TOPO (ISS, NORAD 25544) and CMSE/BACC (CSS Tiangong, NORAD 48274)
 * segmented EME2000/UTC state vectors via Quintic Hermite (r, v, a) interpolation with
 * two-body + J2 gravity and IAU 1976/1980 EME2000 -> TEME coordinate transformation.
 */

#ifndef STATION_OEM_EPHEMERIS_HPP
#define STATION_OEM_EPHEMERIS_HPP

#include <QHash>
#include <QSharedPointer>
#include <QString>
#include <QVector>

#include "VecMath.hpp"

struct StationOemState
{
	double jd = 0.0; // UTC Julian Date
	Vec3d posKm;     // EME2000 position [km]
	Vec3d velKmS;    // EME2000 velocity [km/s]
};

struct StationOemSegment
{
	double startJd = 0.0;
	double endJd = 0.0;
	double stepSec = 240.0;
	QVector<StationOemState> states;
};

struct StationOemTrack
{
	QString noradId;
	QString name;
	QString source;
	QString originator;
	QString creationDate;
	double validFromJd = 0.0;
	double validUntilJd = 0.0;
	bool stale = false;
	QVector<StationOemSegment> segments;

	bool isValid() const { return !noradId.isEmpty() && !segments.isEmpty() && validUntilJd > validFromJd; }
	bool coversJd(double utcJd) const;
};

typedef QSharedPointer<const StationOemTrack> StationOemTrackP;

namespace StationOemEphemeris
{
	//! Parse stations_oem.json payload into a NORAD-ID -> track map.
	QHash<QString, StationOemTrackP> parseCatalogJson(const QByteArray& jsonBytes);

	//! Evaluate EME2000 (J2000) position [km] and velocity [km/s] at utcJd using
	//! Quintic Hermite (r, v, a) interpolation within a maneuver-free segment.
	bool evaluateJ2000(const StationOemTrack& track, double utcJd, Vec3d& posJ2kKm, Vec3d& velJ2kKmS);

	//! Rotate inertial state vector from EME2000 (J2000) to TEME (True Equator, Mean Equinox of Date).
	void j2000ToTeme(double utcJd, const Vec3d& posJ2kKm, const Vec3d& velJ2kKmS,
	                 Vec3d& posTemeKm, Vec3d& velTemeKmS);

	//! Evaluate TEME position [km] and velocity [km/s] at utcJd.
	bool evaluateTeme(const StationOemTrack& track, double utcJd, Vec3d& posTemeKm, Vec3d& velTemeKmS);

	//! Compute WGS-84 geodetic subpoint (latitude deg, longitude deg, altitude km) from TEME position.
	Vec3d computeSubPoint(const Vec3d& posTemeKm, double utcJd);

	//! Format a UTC Julian Date as human-readable "YYYY-MM-DD HH:MM UTC".
	QString formatUtcTimestamp(double utcJd);
}

#endif // STATION_OEM_EPHEMERIS_HPP
