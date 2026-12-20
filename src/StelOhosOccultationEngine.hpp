#pragma once

#include <QJsonObject>
#include <QString>

class StelCore;

// OHOS bridge adapters for the cross-platform occultation core:
// - Satellite solar/lunar transit corridor scan and local contact recomputation
//   (reuses the Satellites plugin CCSDS OEM high-precision ephemeris first with
//   SGP4/TEME fallback outside the OEM window; never mutates StelCore time).
// - Normalized local occultation forecast JSON import/store/query.
// - Lunar occultation (mean limb) and asteroid occultation local recomputation.
QJsonObject ohosSatelliteTransitEvents(StelCore* core, const QString& arg);
QJsonObject ohosSatelliteTransitLocal(StelCore* core, const QString& arg);
QJsonObject ohosImportOccultationData(const QString& arg);
QJsonObject ohosRemoveOccultationData(const QString& arg);
QJsonObject ohosGetOccultationForecasts(const QString& arg);
QJsonObject ohosGetOccultationDataStatus(StelCore* core, const QString& arg);
QJsonObject ohosComputeOccultationForecastLocal(StelCore* core, const QString& arg);
QJsonObject ohosGetOccultationBand(StelCore* core, const QString& arg);
QJsonObject ohosPredictLocalOccultations(StelCore* core, const QString& arg);
QJsonObject ohosGetLocalOccultationPredictions(const QString& arg);
QJsonObject ohosGetPredictorDataStatus();
