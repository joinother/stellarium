#include "StelOhosOccultationEngine.hpp"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <QStringList>
#include <QVector>

#include <cmath>
#include <functional>
#include <memory>

#include "StelApp.hpp"
#include "StelCore.hpp"
#include "StelModuleMgr.hpp"

#include "core/occultation/OccultationEngine.hpp"

#include "../plugins/Satellites/src/Satellite.hpp"
#include "../plugins/Satellites/src/Satellites.hpp"
#include "../plugins/Satellites/src/gsatellite/gSatTEME.hpp"

namespace
{

struct TemeHolder
{
	QByteArray idBytes;
	QByteArray line1;
	QByteArray line2;
	std::unique_ptr<gSatTEME> teme;
};

double satelliteDiameterMeters(const SatelliteP& sat)
{
	if (sat.isNull()) return 0.0;
	const QString id = sat->getCatalogNumberString();
	if (id == QLatin1String("25544")) return 109.0; // ISS max span (solar arrays)
	if (id == QLatin1String("48274")) return 50.0;  // CSS Tianhe + docked configuration (conservative)
	if (id == QLatin1String("20580")) return 13.2;  // Hubble Space Telescope length
	if (id == QLatin1String("53807")) return 8.0;   // BlueWalker 3 phased array (~64 m^2, ~8 m span)
	const double rcs = sat->getRcs();
	if (std::isfinite(rcs) && rcs > 0.0) return 2.0 * std::sqrt(rcs / M_PI);
	return 0.0;
}

bool buildSatelliteInput(const SatelliteP& sat, occultation::SatelliteInput& out)
{
	if (sat.isNull()) return false;
	const QString line1 = sat->getTleLine1();
	const QString line2 = sat->getTleLine2();
	if (line1.trimmed().isEmpty() || line2.trimmed().isEmpty()) return false;
	if (!std::isfinite(sat->getTleEpochJD()) || sat->getTleEpochJD() <= 0.0) return false;
	out.id = sat->getCatalogNumberString();
	out.name = sat->getEnglishName();
	out.tleEpoch = sat->getTleEpoch();
	out.tleEpochJD = sat->getTleEpochJD();
	out.tleLine1 = line1;
	out.tleLine2 = line2;
	out.lastUpdated = sat->getLastUpdated();
	out.diameterM = satelliteDiameterMeters(sat);
	out.sizeKnown = out.diameterM > 0.0 && std::isfinite(out.diameterM);

	auto holder = std::make_shared<TemeHolder>();
	holder->idBytes = out.id.toLatin1();
	holder->line1 = line1.toLatin1();
	holder->line2 = line2.toLatin1();
	holder->line1.truncate(130);
	holder->line2.truncate(130);
	holder->teme.reset(new gSatTEME(holder->idBytes.data(), holder->line1.data(), holder->line2.data()));
	auto shared = holder;
	out.propagateTeme = [shared](double jd, Vec3d& pos, Vec3d& vel) -> bool {
		if (!shared || !shared->teme) return false;
		shared->teme->setEpoch(jd);
		if (QString::fromLatin1(shared->teme->getPropagationStatus()) != QLatin1String("valid")) return false;
		pos = shared->teme->getPos();
		vel = shared->teme->getVel();
		return true;
	};
	return true;
}

SatelliteP pluginSatelliteById(const QString& id)
{
	Satellites* sats = static_cast<Satellites*>(StelApp::getInstance().getModuleMgr().getModule(QStringLiteral("Satellites"), true));
	if (!sats) return SatelliteP();
	return sats->getById(id.trimmed());
}

bool resolveSatellite(const QString& id, occultation::SatelliteInput& out)
{
	return buildSatelliteInput(pluginSatelliteById(id), out);
}

QStringList requestedSatelliteIds(const QString& arg)
{
	QStringList ids;
	QJsonParseError parseError;
	const QJsonDocument doc = QJsonDocument::fromJson(arg.toUtf8(), &parseError);
	const QJsonObject req = (parseError.error == QJsonParseError::NoError && doc.isObject()) ? doc.object() : QJsonObject();
	if (req.value("satellites").isArray())
	{
		for (const QJsonValue& v : req.value("satellites").toArray())
		{
			const QString id = v.toString().trimmed();
			if (!id.isEmpty() && !ids.contains(id)) ids.append(id);
		}
	}
	if (ids.isEmpty() && !req.value("satelliteId").toString().trimmed().isEmpty())
		ids.append(req.value("satelliteId").toString().trimmed());
	if (ids.isEmpty()) ids << QStringLiteral("25544") << QStringLiteral("48274") << QStringLiteral("20580");
	return ids;
}

QString confidenceForAge(double ageDays)
{
	const double age = std::abs(ageDays);
	if (!std::isfinite(age)) return QStringLiteral("stale");
	if (age <= 2.0) return QStringLiteral("high");
	if (age <= 7.0) return QStringLiteral("medium");
	if (age <= 14.0) return QStringLiteral("low");
	return QStringLiteral("stale");
}

QJsonObject satelliteSourceJson(const occultation::SatelliteInput& sat)
{
	QJsonObject source;
	source["provider"] = QStringLiteral("local-tle-sgp4");
	source["product"] = QStringLiteral("Stellarium satellite transit");
	source["version"] = QStringLiteral("sgp4");
	source["license"] = QStringLiteral("TLE catalog terms");
	source["attribution"] = QStringLiteral("Satellite TLE catalog (configured sources / local import)");
	source["tleEpoch"] = sat.tleEpoch;
	source["dataFetchedAt"] = sat.lastUpdated.isValid() ? sat.lastUpdated.toUTC().toString(Qt::ISODate) : QString();
	return source;
}

QJsonObject satelliteMetaJson(const occultation::SatelliteInput& sat)
{
	QJsonObject meta;
	meta["satelliteId"] = sat.id;
	meta["satelliteName"] = sat.name;
	meta["satelliteEnglishName"] = sat.name;
	meta["tleEpoch"] = sat.tleEpoch;
	meta["tleEpochJD"] = sat.tleEpochJD;
	meta["tleLine1"] = sat.tleLine1;
	meta["tleLine2"] = sat.tleLine2;
	meta["diameterM"] = sat.diameterM;
	meta["sizeKnown"] = sat.sizeKnown;
	meta["dataSource"] = satelliteSourceJson(sat);
	return meta;
}

} // namespace

QJsonObject ohosSatelliteTransitEvents(StelCore* core, const QString& arg)
{
	QVector<occultation::SatelliteInput> satellites;
	for (const QString& id : requestedSatelliteIds(arg))
	{
		occultation::SatelliteInput input;
		if (buildSatelliteInput(pluginSatelliteById(id), input)) satellites.append(input);
	}
	return occultation::computeSatelliteTransitEvents(core, arg, satellites);
}

QJsonObject ohosSatelliteTransitLocal(StelCore* core, const QString& arg)
{
	return occultation::computeSatelliteTransitLocal(core, arg, resolveSatellite);
}

QJsonObject ohosImportOccultationData(const QString& arg)
{
	return occultation::importForecastData(arg);
}

QJsonObject ohosRemoveOccultationData(const QString& arg)
{
	return occultation::removeForecastData(arg);
}

QJsonObject ohosGetOccultationForecasts(const QString& arg)
{
	return occultation::getForecasts(arg);
}

QJsonObject ohosGetOccultationDataStatus(StelCore* core, const QString& arg)
{
	Q_UNUSED(arg);
	QJsonObject result = occultation::getForecastDataStatus();
	QJsonObject satellites;
	Satellites* sats = static_cast<Satellites*>(StelApp::getInstance().getModuleMgr().getModule(QStringLiteral("Satellites"), true));
	if (sats)
	{
		satellites["available"] = true;
		satellites["count"] = sats->listAllIds().size();
		satellites["catalogSource"] = sats->getCatalogPath();
		satellites["tleSourceCount"] = sats->getTleSources().size();
		satellites["tleEpochAgeDaysLimit"] = Satellite::getTleEpochAge();
		QJsonArray tracked;
		const QStringList ids = {QStringLiteral("25544"), QStringLiteral("48274"), QStringLiteral("20580")};
		for (const QString& id : ids)
		{
			occultation::SatelliteInput input;
			if (!buildSatelliteInput(sats->getById(id), input)) continue;
			QJsonObject item = satelliteMetaJson(input);
			item["ageDaysAtNow"] = core ? (core->getJD() - input.tleEpochJD) : 0.0;
			item["confidenceAtNow"] = confidenceForAge(core ? (core->getJD() - input.tleEpochJD) : 0.0);
			tracked.append(item);
		}
		satellites["tracked"] = tracked;
	}
	else
	{
		satellites["available"] = false;
	}
#ifdef STELLARIUM_OHOS_OFFLINE
	result["offline"] = true;
#else
	result["offline"] = false;
#endif
	QJsonObject sources;
	sources["satellite"] = QJsonObject{{"provider", "local-tle-sgp4"}, {"product", "Satellites plugin bundled/imported TLE catalog"},
		{"license", "TLE catalog terms"}, {"attribution", "CelesTrak mirror / configured sources"}};
	const QJsonObject forecast = result.value("forecast").toObject();
	sources["forecast"] = QJsonObject{{"provider", forecast.value("provider")}, {"product", forecast.value("product")},
		{"license", forecast.value("license")}, {"attribution", forecast.value("attribution")}};
	result["satellites"] = satellites;
	result["sources"] = sources;
	return result;
}

QJsonObject ohosComputeOccultationForecastLocal(StelCore* core, const QString& arg)
{
	return occultation::computeForecastLocal(core, arg);
}

QJsonObject ohosGetOccultationBand(StelCore* core, const QString& arg)
{
	return occultation::getBand(core, arg, resolveSatellite);
}

QJsonObject ohosPredictLocalOccultations(StelCore* core, const QString& arg)
{
	return occultation::predictLocalOccultations(core, arg);
}

QJsonObject ohosGetLocalOccultationPredictions(const QString& arg)
{
	return occultation::getLocalOccultationPredictions(arg);
}

QJsonObject ohosGetPredictorDataStatus()
{
	return occultation::getPredictorDataStatus();
}
