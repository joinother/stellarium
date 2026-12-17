/*
 * Stellarium
 * Space Station & Custom CCSDS OEM High-Precision Ephemeris Propagator & Importer
 *
 * Supports:
 * - Official server-mirrored OEM catalog (ISS 25544, CSS Tiangong 48274)
 * - Arbitrary user-imported CCSDS OEM 1.0/2.0/3.0 files in KVN or XML format,
 *   including .zip (Stored/Deflate + Data Descriptor) and .gz containers
 * - Reference frames: EME2000/J2000/ICRF/GCRF, MOD, TOD, TEME, ITRF/ECEF/PEF/TDR
 * - Time systems: UTC, UT1, TAI, TT/TDT, GPS, TDB (with IERS leap-second table)
 * - Auto unit detection (km & km/s vs m & m/s), COVARIANCE skipping, maneuver splitting,
 *   Quintic Hermite (r, v, a) interpolation with two-body + J2 gravity, and
 *   IAU 1976/1980 EME2000 <-> TEME coordinate transformation.
 */

#ifndef STATION_OEM_EPHEMERIS_HPP
#define STATION_OEM_EPHEMERIS_HPP

#include <QHash>
#include <QSharedPointer>
#include <QString>
#include <QStringList>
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
	QString objectId;
	QString source;
	QString originator;
	QString creationDate;
	QString originalFrame;
	QString originalTimeSystem;
	QString importedAt;
	QStringList warnings;
	double validFromJd = 0.0;
	double validUntilJd = 0.0;
	bool stale = false;
	bool userImported = false;
	QVector<StationOemSegment> segments;

	bool isValid() const { return !noradId.isEmpty() && !segments.isEmpty() && validUntilJd > validFromJd; }
	int totalPoints() const
	{
		int n = 0;
		for (const StationOemSegment& seg : segments)
			n += seg.states.size();
		return n;
	}
	bool coversJd(double utcJd) const;
};

typedef QSharedPointer<const StationOemTrack> StationOemTrackP;

struct StationOemParseResult
{
	bool ok = false;
	QString error;
	QStringList warnings;
	QSharedPointer<StationOemTrack> track; // noradId may be empty until bound to catalog
};

namespace StationOemEphemeris
{
	//! Parse stations_oem.json / user_oem.json catalog payload into a NORAD-ID -> track map.
	QHash<QString, StationOemTrackP> parseCatalogJson(const QByteArray& jsonBytes);

	//! Serialize a NORAD-ID -> track map into compact schemaVersion=1 JSON for persistence.
	QByteArray serializeCatalogJson(const QHash<QString, StationOemTrackP>& tracks);

	//! Parse an arbitrary raw CCSDS OEM file (KVN, XML, .zip, .gz; UTF-8/UTF-16 BOM;
	//! EME2000/GCRF/ICRF/MOD/TOD/TEME/ITRF/ECEF; UTC/UT1/TAI/TT/GPS/TDB; km or m).
	//! All state vectors are normalized to canonical EME2000 / UTC / km & km/s.
	StationOemParseResult parseRawOemBytes(const QByteArray& rawBytes, const QString& fileNameHint = QString());

	//! Normalize COSPAR international designator (e.g., "1998-067-A" -> "1998-067A").
	QString normalizeCosparId(const QString& raw);

	//! Parse CCSDS calendar ("YYYY-MM-DDThh:mm:ss[.fff][Z]") or DOY ("YYYY-DDDThh:mm:ss[.fff][Z]") timestamp to JD.
	bool parseCcsdsTimestampToJd(const QString& text, double& outJd);

	//! Convert a JD from timeSystem ("UTC","UT1","TAI","TT","TDT","GPS","TDB") to UTC JD.
	bool convertTimeSystemToUtcJd(double rawJd, const QString& timeSystem, double& outUtcJd);

	//! Evaluate EME2000 (J2000) position [km] and velocity [km/s] at utcJd using
	//! Quintic Hermite (r, v, a) interpolation within a maneuver-free segment.
	bool evaluateJ2000(const StationOemTrack& track, double utcJd, Vec3d& posJ2kKm, Vec3d& velJ2kKmS);

	//! Rotate inertial state vector from EME2000 (J2000) to TEME (True Equator, Mean Equinox of Date).
	void j2000ToTeme(double utcJd, const Vec3d& posJ2kKm, const Vec3d& velJ2kKmS,
	                 Vec3d& posTemeKm, Vec3d& velTemeKmS);

	//! Inverse rotation: TEME -> EME2000 (J2000).
	void temeToJ2000(double utcJd, const Vec3d& posTemeKm, const Vec3d& velTemeKmS,
	                 Vec3d& posJ2kKm, Vec3d& velJ2kKmS);

	//! Convert state vector from supported CCSDS frame (EME2000/GCRF/ICRF/MOD/TOD/TEME/ITRF/ECEF) to EME2000.
	bool convertFrameToJ2000(const QString& frameName, double utcJd,
	                         const Vec3d& posInKm, const Vec3d& velInKmS,
	                         Vec3d& posJ2kKm, Vec3d& velJ2kKmS);

	//! Evaluate TEME position [km] and velocity [km/s] at utcJd.
	bool evaluateTeme(const StationOemTrack& track, double utcJd, Vec3d& posTemeKm, Vec3d& velTemeKmS);

	//! Compute WGS-84 geodetic subpoint (latitude deg, longitude deg, altitude km) from TEME position.
	Vec3d computeSubPoint(const Vec3d& posTemeKm, double utcJd);

	//! Format a UTC Julian Date as human-readable "YYYY-MM-DD HH:MM UTC".
	QString formatUtcTimestamp(double utcJd);
}

#endif // STATION_OEM_EPHEMERIS_HPP
