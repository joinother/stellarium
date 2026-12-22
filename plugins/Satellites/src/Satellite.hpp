/*
 * Stellarium
 * Copyright (C) 2009, 2012 Matthew Gates
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Suite 500, Boston, MA  02110-1335, USA.
 */

#ifndef SATELLITE_HPP
#define SATELLITE_HPP

#include <QDateTime>
#include <QJsonArray>
#include <QList>
#include <QSharedPointer>
#include <QString>
#include <QStringList>
#include <QVariant>

#include "StelObject.hpp"
#include "StelTextureTypes.hpp"
#include "StelSphereGeometry.hpp"
#include "StelTranslator.hpp"
#include "gSatWrapper.hpp"
#include "SolarSystem.hpp"

class StelPainter;
class StelLocation;
class StelProjector;

//! Radio communication channel properties.
//! @ingroup satellites
typedef struct
{
	double frequency;	//!< Channel frequency in MHz.
	QString modulation;	//!< Signal modulation mode.
	QString description;	//!< Callsign with channel description.
} CommLink;

//! Description of the data roles used in SatellitesListModel.
//! @ingroup satellites
enum SatelliteDataRole {
	SatIdRole = Qt::UserRole,
	SatCosparIDRole,
	SatDescriptionRole,
	SatStdMagnitudeRole,
	SatRCSRole,
	SatPerigeeRole,
	SatApogeeRole,
	SatPeriodRole,
	SatTLEEpochRole,
	SatFlagsRole,
	SatGroupsRole,
	FirstLineRole,
	SecondLineRole
};

//! Type for sets of satellite group IDs.
//! @ingroup satellites
typedef QSet<QString> GroupSet;

//! Flag type reflecting internal flags of Satellite.
//! @ingroup satellites
enum SatFlag
{
	SatNoFlags				= 0x00000000,
	SatDisplayed				= 0x00000001,
	SatNotDisplayed			= 0x00000002,
	SatUser					= 0x00000004,
	SatOrbit					= 0x00000008,
	SatNew					= 0x00000010,
	SatError					= 0x00000020,
	SatSmallSize				= 0x00000040,
	SatMediumSize			= 0x00000080,
	SatLargeSize				= 0x00000100,
	SatLEO					= 0x00000200,
	SatMEO					= 0x00000400,
	SatGSO					= 0x00000800,
	SatHEO					= 0x00001000,
	SatHGSO					= 0x00002000,
	SatPolarOrbit				= 0x00004000,
	SatEquatOrbit				= 0x00008000,
	SatPSSO					= 0x00010000,
	SatHEarthO				= 0x00020000,
	SatOutdatedTLE			= 0x00040000,
	SatCustomFilter			= 0x00080000,
	SatCommunication			= 0x00100000,
	SatReentry				= 0x00200000,
	SatActiveOS				= 0x00400000,
	SatOperationalOS			= 0x00800000,
	SatNonoperationalOS		= 0x01000000,
	SatPartiallyOperationalOS	= 0x02000000,
	SatStandbyOS				= 0x04000000,
	SatSpareOS				= 0x08000000,
	SatExtendedMissionOS		= 0x10000000,
	SatDecayedOS			= 0x20000000
};
typedef QFlags<SatFlag> SatFlags;
Q_DECLARE_OPERATORS_FOR_FLAGS(SatFlags)

// Allows the type to be used by QVariant
Q_DECLARE_METATYPE(GroupSet)
Q_DECLARE_METATYPE(SatFlags)

//! Shared satellite render/pick state. Both Satellite::draw() and
//! screen-space pickers use this so a satellite is pickable exactly when at
//! least one visible representation (point source, label, icon) was drawn.
struct SatelliteRenderState
{
	bool displayed = false;
	bool orbitValid = false;
	bool dateRangeOk = false;
	bool timeRateOk = false;
	bool afterLaunch = false;
	bool altitudeFilterPass = true;
	bool magnitudeFilterPass = true;
	bool projectable = false;
	bool landscapeVisible = true;
	bool transitSunMoon = false;
	bool pointDrawn = false;
	bool labelDrawn = false;
	bool iconDrawn = false;
	bool markerDrawn = false;
	float markerOpacity = 0.f;
	int spriteSize = 0;
	float magSat = 99.f;
	float txtMag = 99.f;
	float limitMag = 0.f;
	gSatWrapper::Visibility visibility = gSatWrapper::UNKNOWN;
	Vec3d screenWin;

	bool rendered() const { return pointDrawn || labelDrawn || iconDrawn || markerDrawn; }
	bool pickable() const
	{
		return displayed && orbitValid && dateRangeOk && timeRateOk && afterLaunch
			&& altitudeFilterPass && magnitudeFilterPass && projectable
			&& landscapeVisible && rendered();
	}
};

//! @class Satellite
//! A representation of a satellite in Earth orbit.
//! Details about the satellite are passed with a JSON-representation structure
//! that contains a <b>Satellite Catalog</b> entry.
//! 
//! Thanks to operator<() overloading, container classes (QList, QMap, etc.)
//! with Satellite or SatelliteP objects can be sorted by satellite name/ID.
//! @ingroup satellites
class Satellite : public StelObject
{
	friend class Satellites;
	friend class SatellitesDialog;
	friend class SatellitesListModel;

public:
	static const QString SATELLITE_TYPE;

	//! @enum OptStatus operational statuses
	enum OptStatus
	{
		StatusOperational			= 1,
		StatusNonoperational		= 2,
		StatusPartiallyOperational	= 3,
		StatusStandby			= 4,
		StatusSpare				= 5,
		StatusExtendedMission		= 6,
		StatusDecayed			= 7,
		StatusUnknown			= 0
	};

	//! Visual silhouette category for iconic mode sky rendering & detail badges.
	enum IconCategory
	{
		IconGeneric       = 0,
		IconStation       = 1,
		IconTelescope     = 2,
		IconConstellation = 3,
		IconGeo           = 4,
		IconRocketBody    = 5,
		IconDebris        = 6,
		IconDerelict      = 7,
		IconCategoryCount = 8
	};

	//! 10+ fine-grained spacecraft categories for badges, catalog list & detail inspector.
	enum CraftType
	{
		CraftGeneric       = 0,
		CraftStation       = 1,
		CraftTelescope     = 2,
		CraftNavigation    = 3,
		CraftWeather       = 4,
		CraftEarthObs      = 5,
		CraftConstellation = 6,
		CraftComms         = 7,
		CraftScience       = 8,
		CraftRocketBody    = 9,
		CraftDebris        = 10,
		CraftDerelict      = 11
	};

	struct SatcatEntry
	{
		QString ownerCode;
		QString launchSiteCode;
		QString objectType;   // PAY / R/B / DEB / UNK
		QString launchDate;   // YYYY-MM-DD
		QString opsStatus;    // + / - / P / B / S / X / D / ?
	};

	struct LaunchEnrichmentEntry
	{
		QString vehicleZh;
		QString vehicleEn;
		QString mission;
		QString operatorZh;
		QString operatorEn;
	};

	static QHash<int, SatcatEntry> satcatMeta;
	static QHash<QString, LaunchEnrichmentEntry> launchEnrichmentMap;
	static QJsonArray dockingEventsCache;
	static QHash<QString, StationOemTrackP> stationOemTracks;
	static QString localizedOwnerName(const QString& code, bool zh, bool shortForm = false);
	static QString localizedLaunchSiteName(const QString& code, bool zh);

	IconCategory getIconCategory() const { return iconCategory; }
	CraftType getCraftType() const { return craftType; }
	bool isDebrisOrRocketBody() const { return iconCategory == IconRocketBody || iconCategory == IconDebris; }
	bool isChineseSpacecraft() const;
	int getLaunchAgeDays(double currentJD) const;
	bool isRecentlyLaunched(double currentJD, int maxDays = 30) const;
	QString getOwnerCode() const { return ownerCode; }
	QString getOwnerLabel(bool zh) const { return localizedOwnerName(ownerCode, zh, false); }
	QString getOwnerShortLabel(bool zh) const { return localizedOwnerName(ownerCode, zh, true); }
	QString getLaunchSiteLabel(bool zh) const { return localizedLaunchSiteName(launchSiteCode, zh); }
	QString getCraftTypeLabel(bool zh) const;
	QString getCraftArchetypeKey() const;
	QString getOrbitRegimeLabel(bool zh) const;
	bool isUsingOem() const { return usingOemAtCurrentEpoch; }
	StationOemTrackP getOemTrack() const { return oemTrack; }
	void applyExternalMetadata();
	void recomputeIconCategory();
	Q_ENUM(OptStatus)

	//! \param identifier unique identifier (currently the Catalog Number)
	//! \param data a QMap which contains the details of the satellite
	//! (TLE set, description etc.)
	Satellite(const QString& identifier, const QVariantMap& data);
	~Satellite() override;

	//! Get a QVariantMap which describes the satellite.  Could be used to
	//! create a duplicate.
	QVariantMap getMap(void);

	QString getType(void) const override
	{
		return SATELLITE_TYPE;
	}

	QString getObjectType(void) const override
	{
		return N_("artificial satellite");
	}
	QString getObjectTypeI18n(void) const override;

	QString getID(void) const override
	{
		return id;
	}

	float getSelectPriority(const StelCore* core) const override;

	//! Get an HTML string to describe the object
	//! @param core A pointer to the core
	//! @param flags a set of flags with information types to include.
	//! Supported types for Satellite objects:
	//! - Name: designation in large type with the description underneath
	//! - RaDecJ2000, RaDecOfDate, HourAngle, AltAzi
	//! - Extra: range, range rate and altitude of satellite above the Earth, comms frequencies, modulation types and so on.
	QString getInfoString(const StelCore *core, const InfoStringGroup& flags) const override;
	//! Return a map like StelObject::getInfoMap(), but with a few extra tags also available in getInfoString().
	//! - description
	//! - catalog
	//! - international-designator
	//! - type
	//! - range (distance in km)
	//! - rangerate (distance change in km/s)
	//! - height (height in km)
	//! - subpoint-lat (latitude of subpoint, decimal degrees)
	//! - subpoint-long (longitude of subpoint, decimal degrees)
	//! - inclination (decimal degrees)
	//! - period (minutes)
	//! - perigee-altitude (height in km)
	//! - apogee-altitude (height in km)
	//! - TEME-km-X
	//! - TEME-km-Y
	//! - TEME-km-Z
	//! - TEME-speed-X
	//! - TEME-speed-Y
	//! - TEME-speed-Z
	//! - sun-reflection-angle (if available)
	//! - operational-status
	//! - visibility (descriptive string)
	//! - comm (Radio information, optional, if available. There may be several comm entries!)
	QVariantMap getInfoMap(const StelCore *core) const override;
	Vec3f getInfoColor(void) const override;
	Vec3d getJ2000EquatorialPos(const StelCore*) const override;
	float getVMagnitude(const StelCore* core) const override;
	//! Get angular half-size, degrees
	double getAngularRadius(const StelCore*) const override;
	QString getNameI18n(void) const override;
	QString getEnglishName(void) const override
	{
		return name;
	}
	//! Returns the (NORAD) catalog number. (For now, the ID string.)
	QString getCatalogNumberString() const {return id;}
	bool isOrbitValid() const { return initialized && orbitValid; }
	bool isAfterLaunch(double JD) const { return JD >= jdLaunchYearJan1; }
	double getLaunchJD() const { return jdLaunchYearJan1; }
	bool shouldDisplayOrbit() const { return orbitDisplayed || orbitPreview; }
	float getOrbitExpandProgress() const { return orbitExpandProgress; }
	//! Share-card capture only: draw the orbit with the visible-satellite alpha
	//! even when the satellite is below the horizon or hide-invisible is on.
	void setForceVisibleOrbit(bool b) { forceVisibleOrbit = b; }
	//! Share-card capture only: multiply the orbit ribbon thickness so the
	//! trajectory stays legible on the exported card.
	void setOrbitLineThicknessMultiplier(float mul);
	float getOrbitLineThicknessMultiplier() const { return orbitLineThicknessMultiplier; }
	bool isStationComplexMember() const { return !stationComplexParentId.isEmpty(); }
	bool isStationComplexPrimary() const { return !stationComplexId.isEmpty() && stationComplexParentId.isEmpty(); }
	QString getStationComplexId() const { return stationComplexId; }
	QString getStationComplexName() const { return stationComplexName; }
	QString getStationComplexParentId() const { return stationComplexParentId; }
	QString getStationComplexRole() const { return stationComplexRole; }
	//! Returns the parent spacecraft/station if this object was deployed on-orbit (derived from metadata or COSPAR prefix).
	QString getDeployedFromI18n() const;
	//! Returns verified on-orbit deployment date (YYYY-MM-DD) when known; empty when TLE-only.
	QString getDeploymentDate() const;
	QVariantMap getOrbitLineStatus() const;
	void updateOrbitLines();
	//! Returns the (COSPAR) International Designator.
	QString getInternationalDesignator() const {return internationalDesignator;}
	//! Returns when this satellite record was last refreshed in the bundled catalogue.
	QDateTime getLastUpdated() const {return lastUpdated;}
	//! Returns the parsed TLE epoch shown in object information.
	QString getTleEpoch() const {return tleEpoch;}
	//! Returns the parsed TLE epoch as Julian Day (UTC).
	double getTleEpochJD() const {return tleEpochJD;}
	//! Returns TLE line 1 directly (observing-record capture).
	const QString& getTleLine1() const {return tleElements.first;}
	//! Returns TLE line 2 directly (zero-copy for fast orbital-element clustering).
	const QString& getTleLine2() const {return tleElements.second;}
	//! Returns the maximum TLE epoch age in days before marking stale.
	static int getTleEpochAge() {return tleEpochAge;}
	//! Public sizing/flag accessors for OHOS occultation transit geometry.
	double getRcs() const {return RCS;}
	bool isIssPlatform() const {return isISS;}
	//! Returns locally propagated passes above the requested elevation.
	//! The result contains local and UTC timestamps, azimuth/elevation at the
	//! three pass milestones, visibility state and the TLE provenance. It never
	//! performs a network request.
	QVariantList getPassPredictions(StelCore* core, double hours = 48.0,
		int limit = 8, double minimumElevation = 10.0) const;
	//! Non-mutating pass predictor anchored at an explicit UTC Julian Day.
	//! Uses a local SGP4 propagator and stateless Earth/Sun ephemeris so
	//! StelCore, SolarSystem and Satellite runtime state remain untouched.
	QVariantList getPassPredictionsAtEpoch(StelCore* core, double startJD, double hours = 48.0,
		int limit = 8, double minimumElevation = 10.0,
		bool* epochOrbitValidOut = nullptr, QString* propagationStatusOut = nullptr) const;

	//! Set new tleElements.  This assumes the designation is already set, populates
	//! the tleElements values and configures internal orbit parameters.
	void setNewTleElements(const QString& tle1, const QString& tle2);

	//! calculate faders, new position
	//! @param core current StelCore
	//! @param JD Julian day, UTC. (Satellites don't use JDE!)
	void update(const StelCore *core, const double JD, bool updateOrbit = true);

	//! Replace the cached Sun/Moon pointers after SolarSystem::reloadPlanets().
	//! @param sunNow the current Sun object.
	//! @param moonNow the current Moon object.
	void refreshSolarSystemPointers(const PlanetP& sunNow, const PlanetP& moonNow);

	double getDoppler(double freq) const;
	static bool showLabels;
	static bool markerLayerEnabled;
	static bool stationComplexesEnabled;
	static double roundToDp(float n, int dp);

	// when the observer location changes we need to
	void recalculateOrbitLines(void);
	//! Clear transient motion trail history (on location/TLE/discontinuity invalidation).
	void clearMotionTrail() { motionTrail.clear(); motionTrailLastJD = 0.; motionTrailDir = 0; }
	
	void setNew() {newlyAdded = true;}
	bool isNew() const {return newlyAdded;}

	void setCommData(QList<CommLink> comm) { comms = comm; }
	
	//! Get internal flags as a single value.
	SatFlags getFlags() const;
	//! Sets the internal flags in one operation (only display flags)!
	void setFlags(const SatFlags& flags);
	
	//! Needed for sorting lists (if this ever happens...).
	//! Compares #name fields. If equal, #id fields, which can't be.
	bool operator<(const Satellite& another) const;

	//! Calculation of illuminated fraction of the satellite.
	float calculateIlluminatedFraction() const;

	//! Get radii and geocentric antisolar distances of shadow circles in km from the geocenter.
	//! @return Vec4d(umbraDistance, umbraRadius, penumbraDistance, penumbraRadius);
	//! umbraDistance    : geocentric distance (km) of the umbra circle centre in the antisolar direction
	//! umbraRadius      : radius (km) of the umbra circle
	//! penumbraDistance : geocentric distance (km) of the penumbra circle in the antisolar direction
	//! penumbraRadius   : radius (km) of the penumbra circle
	Vec4d getUmbraData();

	//! Get radii and geocentric antisolar distances of shadow circles in km for a hypothetical object in distance rhoE [km] from the geocenter.
	//! @param rhoE distance [km] from the geocenter.
	//! @return Vec4d(umbraDistance, umbraRadius, penumbraDistance, penumbraRadius);
	//! umbraDistance    : geocentric distance (km) of the umbra circle centre in the antisolar direction
	//! umbraRadius      : radius (km) of the umbra circle
	//! penumbraDistance : geocentric distance (km) of the penumbra circle in the antisolar direction
	//! penumbraRadius   : radius (km) of the penumbra circle
	//! @note To gain data for an object in dist_km above (spherical) earth, use
	//!    rhoE=earth->getEquatorialRadius()*AU+dist_km;
	static Vec4d getUmbraData(const double rhoE);

	//! Get operational status of satellite
	QString getOperationalStatus() const;

	//! Frame-precomputed fast path used by Satellites::draw() to avoid
	//! recomputing Sun/Moon positions and extinction for off-screen satellites.
	struct FrameDrawContext
	{
		Vec3d sunPos;
		double sunAngRad = 0.0;
		bool hasSun = false;
		Vec3d moonPos;
		double moonAngRad = 0.0;
		bool hasMoon = false;
		float limitMag = 0.f;
		double currentJD = 0.0;
		double fovDeg = 60.0;
		QString selectedId;
		bool timeRateOk = true;
		bool checkLandscape = false;
		bool markerLayer = false;
		bool stationComplexes = false;
	};

	//! Compute the current draw/pick state. draw() and the touch picker both
	//! use this so "visible but not selectable" cannot drift.
	SatelliteRenderState getRenderState(const StelCore* core, const StelProjector* prj, bool dateRangeOk,
		const FrameDrawContext* ctx = nullptr) const;

	StelObjectPickState getPickState(const StelCore* core) const override;

	//! Time-rate gate used by draw() and the picker.
	static double getTimeRateLimit() { return timeRateLimit; }

	void recomputeSatData();

private:
	//draw orbits methods
	void computeOrbitPoints();
	void drawOrbit(StelCore* core, StelPainter& painter);
	//! returns 0 - 1.0 for the DRAWORBIT_FADE_NUMBER segments at
	//! each end of an orbit, with 1 in the middle.
	float calculateOrbitSegmentIntensity(int segNum);
	void calculateSatDataFromLine2(const QString &tle);
	//! Parse TLE line to extract International Designator and launch year.
	//! Sets #internationalDesignator and #jdLaunchYearJan1.
	void parseInternationalDesignator(const QString& tle1);
	void calculateEpochFromLine1(const QString &tle);

	bool getCustomFiltersFlag() const;
	QString getCommLinkInfo(const CommLink &comm) const;

	bool initialized;
	//! Flag indicating whether the satellite should be displayed.
	//! Should not be confused with the pedicted visibility of the 
	//! actual satellite to the observer.
	bool displayed;
	//! Flag indicating whether an orbit section should be displayed.
	bool orbitDisplayed;  // draw orbit enabled/disabled
	bool forceVisibleOrbit = false; // capture-only: ignore horizon/hide-invisible dimming
	float orbitLineThicknessMultiplier = 1.0f; // capture-only orbit ribbon emphasis
	bool orbitPreview = false;
	//! Runtime hints for staggered SGP4 propagation in Satellites::update().
	mutable bool lastFrameOnScreen = false;
	//! Smooth fade-in factor (0..1) for iconic mode to avoid abrupt pop-in during zoom/decluttering.
	mutable float iconicFade = 0.f;
	bool hasUpdatedOnce = false;
	int orbitDrawCount = 0;
	double orbitLastDrawJD = 0.;
	//! Flag indicating that the satellite is user-defined.
	//! This means that its TLE set shouldn't be updated and the satellite
	//! itself shouldn't be removed if auto-remove is enabled.
	bool userDefined;
	//! Flag indicating that the satellite was added during the current session.
	bool newlyAdded;
	bool orbitValid;
	QString propagationStatus = QStringLiteral("uninitialized");

	//! Identifier of the satellite, must be unique within the list.
	//! Currently, the Satellite Catalog Number/NORAD Number is used,
	//! as it is unique and it is contained in both lines of TLE sets.
	QString id;
	//! Human-readable name of the satellite.
	//! Usually the string in the "Title line" of TLE sets.
	QString name;
	//! Longer description of the satellite.
	QString description;
	//! International Designator / COSPAR designation / NSSDC ID.
	QString internationalDesignator;
	//! Optional exact launch date supplied by an enriched local catalog.
	//! TLE/COSPAR data normally only provide the launch year.
	QString launchDate;
	QString deployedFrom;
	QString deploymentDate;
	QString launchOperator;
	QString launchVehicle;
	QString mission;
	QString payloadType;
	int launchYear;
	//! Epoch of the TLE
	QString tleEpoch;
	//! Epoch of the TLE (JD)
	double tleEpochJD;
	//! Julian date of Jan 1st of the launch year.
	//! Used to hide satellites before their launch date.
	//! Extracted from TLE set with parseInternationalDesignator().
	//! It defaults to 1 Jan 1957 if extraction fails.
	double jdLaunchYearJan1;
	//! Standard visual magnitude of the satellite.
	double stdMag;
	//! Radar cross-section value of the satellite (in meters squared).
	double RCS;
	double perigee;
	double apogee;
	double inclination;
	double eccentricity;
	//! Operational status code
	int status;
	//! Contains the J2000 position.
	Vec3d XYZ;
	QPair< QString, QString> tleElements;
	double height, range, rangeRate;
	QList<CommLink> comms;
	Vec3f hintColor;	
	//! Identifiers of the groups to which the satellite belongs.
	//! See @ref groups.
	GroupSet groups;
	QDateTime lastUpdated;

	bool isISS;
	bool isStarlink;
	IconCategory iconCategory = IconGeneric;
	CraftType craftType = CraftGeneric;
	QString ownerCode;
	QString launchSiteCode;
	QString satcatObjectType;
	QString enrichedVehicleZh;
	QString enrichedVehicleEn;
	QString enrichedOperatorZh;
	QString enrichedOperatorEn;
	QString enrichedMission;
	QString stationComplexId;
	QString stationComplexName;
	QString stationComplexParentId;
	QString stationComplexRole;
	PlanetP moon;
	PlanetP sun;

	static StelTextureSP hintTexture;
	static StelTextureSP hintTextures[IconCategoryCount];
	static SphericalCap  viewportHalfspace;
	static Vec3d frameSunUnitJ2000;
	static bool  frameSunUnitValid;
	static float hintBrightness;
	static float hintScale;
	static int   orbitLineSegments;
	static int   orbitLineFadeSegments;
	static int   orbitLineSegmentDuration; //measured in seconds
	static int   orbitLineThickness;
	static bool  orbitLinesFlag;
	static bool  iconicModeFlag;
	static bool  hideInvisibleSatellitesFlag;
	static bool  showDebrisFlag;
	static bool  coloredInvisibleSatellitesFlag;
	//! Mask controlling which info display flags should be honoured.
	static StelObject::InfoStringGroupFlags flagsMask;
	static Vec3f invisibleSatelliteColor;
	static Vec3f transitSatelliteColor;

	static double timeRateLimit;
	static int tleEpochAge;

	static bool flagCFKnownStdMagnitude;
	static bool flagCFApogee;
	static double minCFApogee;
	static double maxCFApogee;
	static bool flagCFPerigee;
	static double minCFPerigee;
	static double maxCFPerigee;
	static bool flagCFEccentricity;
	static double minCFEccentricity;
	static double maxCFEccentricity;
	static bool flagCFPeriod;
	static double minCFPeriod;
	static double maxCFPeriod;
	static bool flagCFInclination;
	static double minCFInclination;
	static double maxCFInclination;
	static bool flagCFRCS;
	static double minCFRCS;
	static double maxCFRCS;
	static bool flagVFAltitude;
	static double minVFAltitude;
	static double maxVFAltitude;
	static bool flagVFMagnitude;
	static double minVFMagnitude;
	static double maxVFMagnitude;

	void draw(StelCore *core, StelPainter& painter);

	//Satellite Orbit Position calculation
	gSatWrapper *pSatWrapper;
	StationOemTrackP oemTrack;
	bool usingOemAtCurrentEpoch = false;
	Vec3d	position; //< holds TEME coordinates [km]
	Vec3d	velocity; //< holds TEME velocity [km/s]
	Vec3d	latLongSubPointPosition; //< holds WGS84 satellite coordinates: long[degrees]/lat[degrees]/altitude[km]_over_wgs84
	Vec3d	elAzPosition;

	gSatWrapper::Visibility	visibility;
	double	phaseAngle; // phase angle for the satellite
#if(SATELLITES_PLUGIN_IRIDIUM == 1)
	static double sunReflAngle; // for Iridium satellites
	//static double timeShift; // for Iridium satellites UNUSED
#endif
	Vec3f    infoColor;
	//Satellite Orbit Draw
	Vec3f    orbitColor;
	double    lastEpochCompForOrbit; //measured in Julian Days
	double    epochTime;  //measured in Julian Days
	double    orbitStepSeconds = 5.0; // actual sample step (seconds) for current orbitPoints
	double    lastOrbitStepSeconds = 0.0;
	bool      lastOrbitArcOem = false;
	bool      lastOrbitArcClipped = false;
	float     orbitExpandProgress = 0.f; // 0..1 outward expansion/fade for selected orbit arc
	QList<Vec4d> orbitPoints; //orbit points represented by ElAzPos vectors and altitudes
	QList<gSatWrapper::Visibility> visibilityPoints; //orbit visibility points
	QVector<Vec3d> orbitRibbonVerts;
	QVector<Vec4f> orbitRibbonColors;
	QMap<gSatWrapper::Visibility, QString> visibilityDescription;

	// Bounded recent AltAz motion trail for razor-sharp fast-time satellite streaks
	struct SatMotionSample
	{
		Vec3d altAzUnit;
		double jd;
		gSatWrapper::Visibility visibility;
	};
	QVector<SatMotionSample> motionTrail;
	double motionTrailLastJD = 0.;
	int motionTrailDir = 0;
};

typedef QSharedPointer<Satellite> SatelliteP;
bool operator<(const SatelliteP& left, const SatelliteP& right);

#endif // SATELLITE_HPP
