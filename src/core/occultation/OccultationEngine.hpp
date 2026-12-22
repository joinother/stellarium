#pragma once

#include <QDateTime>
#include <QJsonObject>
#include <QString>
#include <QVector>

#include <functional>
#include <atomic>

#include "VecMath.hpp"

class StelCore;

namespace astro
{
class AstroCalcContext;
}

namespace occultation
{

// Worker-thread binding: when set, core parameters passed to public entry
// points may be null/opaque and all ephemeris/deltaT/time reads come from the
// immutable context snapshot instead of StelCore/StelApp.
void setWorkerCalculationContext(const astro::AstroCalcContext* ctx, const std::atomic<bool>* cancelFlag);

// Neutral CCSDS OEM metadata supplied by the host platform adapter.
// The core never includes satellite plugin headers; propagation callbacks and
// coverage checks stay in the adapter so user-imported / official OEM tracks can
// be preferred over SGP4/TLE without leaking plugin types into the core.
struct SatelliteOemInfo
{
	bool available = false;
	QString source;
	QString originator;
	QString frame;
	QString timeSystem;
	QString importedAt;
	QString validFromUtc;
	QString validUntilUtc;
	double validFromJd = 0.0;
	double validUntilJd = 0.0;
	int points = 0;
	int segments = 0;
	bool userImported = false;
	quint64 catalogEpoch = 0;
};

// Neutral satellite input supplied by the host platform adapter.
// TLE/OEM propagation stays outside the core: callers provide TEME position/velocity
// (km, km/s) through propagateTeme (OEM-first with SGP4/TLE fallback) and report OEM
// coverage through oemCoversJd; the core converts TEME -> mean equator/equinox of date
// before comparing with Stellarium ephemerides.
struct SatelliteInput
{
	QString id;
	QString name;
	QString tleEpoch;
	double tleEpochJD = 0.0;
	QString tleLine1;
	QString tleLine2;
	double diameterM = 0.0;
	bool sizeKnown = false;
	QDateTime lastUpdated;
	SatelliteOemInfo oem;
	std::function<bool(double jd)> oemCoversJd;
	std::function<bool(double jd, Vec3d& posTeme, Vec3d& velTeme)> propagateTeme;
};

using SatelliteResolver = std::function<bool(const QString& id, SatelliteInput& out)>;

// Satellite transit corridor scan and local contact recomputation.
QJsonObject computeSatelliteTransitEvents(StelCore* core, const QString& arg, const QVector<SatelliteInput>& satellites);
QJsonObject computeSatelliteTransitLocal(StelCore* core, const QString& arg, const SatelliteResolver& resolve);

// Normalized occultation forecast JSON store (import/query/local recomputation).
QJsonObject importForecastData(const QString& arg);
QJsonObject removeForecastData(const QString& arg);
QJsonObject getForecasts(const QString& arg);
QJsonObject getForecastDataStatus();
QJsonObject computeForecastLocal(StelCore* core, const QString& arg);
QJsonObject getBand(StelCore* core, const QString& arg, const SatelliteResolver& resolve);

// Local end-side occultation prediction (lunar V1 mean limb; asteroid V1 later).
// predictLocalOccultations accepts a LocalOccultationPredictionRequest JSON and
// runs a resumable job: intermediate calls return pending/progress/total, the
// final call returns events. Pass {"cancel":true} to discard the active job.
QJsonObject predictLocalOccultations(StelCore* core, const QString& arg);
QJsonObject getLocalOccultationPredictions(const QString& arg);
QJsonObject getPredictorDataStatus();

constexpr const char* kForecastSchema = "occultation-forecast-v1";
constexpr const char* kLegacyForecastSchema = "ohos-occultation-forecast-v1";

} // namespace occultation
