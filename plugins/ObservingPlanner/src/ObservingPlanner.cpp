/*
 * Stellarium ObservingPlanner Plug-in
 *
 * Copyright (C) 2012 Ivan Marti-Vidal (based on code by Alexander Wolf)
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


#include "ObservingPlanner.hpp"

#include "ObservingPlannerCodec.hpp"
#include "ObservingPlannerIO.hpp"

#include "LandscapeMgr.hpp"
#include "Nebula.hpp"
#include "NebulaMgr.hpp"
#include "StelApp.hpp"
#include "StelCore.hpp"
#include "StelLocation.hpp"
#include "StelModuleMgr.hpp"
#include "StelMovementMgr.hpp"
#include "StelObject.hpp"
#include "StelObjectMgr.hpp"
#include "StelUtils.hpp"

#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QRegularExpression>
#include <QSettings>
#include <QStringList>
#include <QTimeZone>
#include <QUuid>
#include <algorithm>
#include <cmath>

namespace
{
constexpr double kJdEpoch = 2440587.5;
constexpr double kPi = 3.14159265358979323846;
const QString kHistoryListName = QStringLiteral("历史观测记录");

QString newId()
{
	return QUuid::createUuid().toString();
}

QString valueToString(const QJsonValue& value)
{
	if (value.isString())
		return value.toString();
	if (value.isDouble())
		return QString::number(value.toDouble(), 'g', 15);
	if (value.isBool())
		return value.toBool() ? QStringLiteral("true") : QStringLiteral("false");
	return QString();
}

double valueToDouble(const QJsonValue& value, double fallback = 0.)
{
	if (value.isDouble())
		return value.toDouble();
	if (value.isString())
	{
		bool ok = false;
		const double parsed = value.toString().toDouble(&ok);
		return ok ? parsed : fallback;
	}
	return fallback;
}

QString firstString(const QJsonObject& object, std::initializer_list<const char*> keys)
{
	for (const char* key : keys)
	{
		const QJsonValue value = object.value(QLatin1String(key));
		if (!value.isUndefined() && !value.isNull())
		{
			const QString text = valueToString(value);
			if (!text.isEmpty())
				return text;
		}
	}
	return QString();
}

QString magnitudeText(const QJsonValue& value)
{
	if (value.isUndefined() || value.isNull())
		return QString();
	if (value.isDouble())
	{
		const double number = value.toDouble();
		if (!std::isfinite(number) || number <= -999.)
			return QString();
		return QString::number(number, 'f', 2);
	}
	const QString text = value.toString().trimmed();
	if (text.isEmpty() || text == QLatin1String("-999"))
		return QString();
	return text;
}

QString formatMagnitude(double magnitude)
{
	if (!std::isfinite(magnitude) || magnitude <= -999. || magnitude > 98.)
		return QString();
	return QString::number(magnitude, 'f', 2);
}

double parseMagnitude(const QString& text, double fallback = -999.)
{
	if (text.trimmed().isEmpty())
		return fallback;
	bool ok = false;
	const double value = text.toDouble(&ok);
	return ok ? value : fallback;
}

double epochMsFromJd(double jd)
{
	return jd > 0. ? (jd - kJdEpoch) * 86400000. : -1.;
}

QString entryLocalTime(const ObservationEntry& entry)
{
	if (entry.jd <= 0. || entry.locationLine.isEmpty())
		return QString();
	const StelLocation location = StelLocation::createFromLine(entry.locationLine);
	const QString zoneId = location.ianaTimeZone;
	if (zoneId.isEmpty() || zoneId == QLatin1String("system_default")
		|| zoneId == QLatin1String("LMST") || zoneId == QLatin1String("LTST"))
		return QString();
	const QTimeZone zone(zoneId.toUtf8());
	if (!zone.isValid())
		return QString();
	const QDateTime dateTime = QDateTime::fromMSecsSinceEpoch(
		static_cast<qint64>(epochMsFromJd(entry.jd)), zone);
	return dateTime.toString(QStringLiteral("yyyy-MM-dd HH:mm"));
}

QString raFromHours(double hours)
{
	return StelUtils::radToHmsStr(hours * kPi / 12., false).trimmed();
}

QString decFromDegrees(double degrees)
{
	return StelUtils::radToDmsStr(degrees * kPi / 180., false).trimmed();
}

QString safeFileName(const QString& name)
{
	QString result = name.trimmed();
	if (result.isEmpty())
		result = QStringLiteral("observing-list");
	result.replace(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|]")), QStringLiteral("_"));
	return result;
}

struct SelectionSnapshot
{
	QString designation;
	QString name;
	QString nameI18n;
	QString type;
	QString objtype;
	QString ra;
	QString dec;
	QString magnitude;
	QString constellation;
};

bool captureSelection(SelectionSnapshot& snapshot)
{
	StelCore* core = StelApp::getInstance().getCore();
	StelObjectMgr* objectMgr = GETSTELMODULE(StelObjectMgr);
	if (!core || !objectMgr)
		return false;
	const QList<StelObjectP> selected = objectMgr->getSelectedObject();
	if (selected.isEmpty() || !selected.first())
		return false;
	const StelObjectP object = selected.first();

	snapshot.type = object->getType();
	if (snapshot.type == QLatin1String("Nebula"))
	{
		NebulaMgr* nebulaMgr = GETSTELMODULE(NebulaMgr);
		if (nebulaMgr)
			snapshot.designation = nebulaMgr->getLatestSelectedDSODesignationWIC();
	}
	if (snapshot.designation.isEmpty())
		snapshot.designation = object->getEnglishName();
	snapshot.name = object->getEnglishName();
	snapshot.nameI18n = object->getNameI18n();
	snapshot.objtype = object->getObjectTypeI18n();

	if (snapshot.designation.isEmpty())
		snapshot.designation = QStringLiteral("Unnamed object");
	if (snapshot.name.isEmpty())
		snapshot.name = snapshot.designation;
	if (snapshot.nameI18n.isEmpty())
		snapshot.nameI18n = snapshot.name;

	double ra = 0.;
	double dec = 0.;
	StelUtils::rectToSphe(&ra, &dec, object->getJ2000EquatorialPos(core));
	snapshot.ra = StelUtils::radToHmsStr(ra, false).trimmed();
	snapshot.dec = StelUtils::radToDmsStr(dec, false).trimmed();

	float magnitude = object->getVMagnitude(core);
	if (magnitude > 98.f && snapshot.type == QLatin1String("Nebula"))
	{
		Nebula* nebula = dynamic_cast<Nebula*>(object.data());
		if (nebula)
			magnitude = nebula->getBMagnitude(core);
	}
	snapshot.magnitude = formatMagnitude(magnitude);

	const Vec3d posNow = object->getEquinoxEquatorialPos(core);
	snapshot.constellation = core->getIAUConstellation(posNow);
	return true;
}

bool parsePayloadObject(const QString& payload, QJsonObject& object)
{
	const QString trimmed = payload.trimmed();
	if (trimmed.isEmpty())
	{
		object = QJsonObject();
		return true;
	}
	QJsonParseError error;
	const QJsonDocument document = QJsonDocument::fromJson(trimmed.toUtf8(), &error);
	if (error.error != QJsonParseError::NoError || !document.isObject())
		return false;
	object = document.object();
	return true;
}

QJsonObject payloadObjectOrValue(const QString& payload)
{
	QJsonObject object;
	if (parsePayloadObject(payload, object))
		return object;
	object.insert(QStringLiteral("value"), payload.trimmed());
	return object;
}

QString planTargetKey(const ObservationEntry& entry)
{
	return observationIdentity(entry);
}

void fillPlanTargetFromEntry(PlanTarget& target, const ObservationEntry& entry)
{
	target.designation = entry.designation;
	target.name = entry.name;
	target.nameI18n = entry.nameI18n;
	target.type = entry.type;
	target.objtype = entry.objtype;
	target.catalogId = entry.designation;
	target.magnitude = parseMagnitude(entry.magnitude);
	target.constellation = entry.constellation;
	target.raHours = 0.;
	target.decDegrees = 0.;
	target.hasManualCoords = false;
	target.targetKey = planTargetKey(entry);
	target.addedAt = QDateTime::currentMSecsSinceEpoch();
}

QJsonObject planTargetBaseJson(const PlanTarget& target)
{
	QJsonObject object;
	object.insert(QStringLiteral("targetKey"), target.targetKey);
	object.insert(QStringLiteral("designation"), target.designation);
	object.insert(QStringLiteral("name"), target.name);
	object.insert(QStringLiteral("nameI18n"), target.nameI18n);
	object.insert(QStringLiteral("type"), target.type);
	object.insert(QStringLiteral("objtype"), target.objtype);
	object.insert(QStringLiteral("catalogId"), target.catalogId);
	object.insert(QStringLiteral("magnitude"), target.magnitude);
	object.insert(QStringLiteral("constellation"), target.constellation);
	object.insert(QStringLiteral("raHours"), target.raHours);
	object.insert(QStringLiteral("decDegrees"), target.decDegrees);
	object.insert(QStringLiteral("hasManualCoords"), target.hasManualCoords);
	object.insert(QStringLiteral("priority"), target.priority);
	object.insert(QStringLiteral("plannedDate"), target.plannedDate);
	object.insert(QStringLiteral("notes"), target.notes);
	object.insert(QStringLiteral("addedAt"), static_cast<double>(target.addedAt));
	return object;
}
}

ObservingPlanner::ObservingPlanner()
	: planStore_(ObservingPlannerIO::storeDir() + QStringLiteral("/observation-plans.json"))
	, logStore_(ObservingPlannerIO::storeDir() + QStringLiteral("/observation-lists.json"))
{
	setObjectName(QStringLiteral("ObservingPlanner"));
}

ObservingPlanner::~ObservingPlanner() = default;

StelModule* ObservingPlannerStelPluginInterface::getStelModule() const
{
	return new ObservingPlanner();
}

StelPluginInfo ObservingPlannerStelPluginInterface::getPluginInfo() const
{
	StelPluginInfo info;
	info.id = QStringLiteral("ObservingPlanner");
	info.displayedName = QStringLiteral("Observing Planner");
	info.authors = QStringLiteral("Stellarium team");
	info.contact = QStringLiteral("www.stellarium.org");
	info.description = QStringLiteral("Headless observation plans and desktop-compatible observation logs.");
	info.version = OBSERVINGPLANNER_PLUGIN_VERSION;
	info.license = OBSERVINGPLANNER_PLUGIN_LICENSE;
	return info;
}

double ObservingPlanner::getCallOrder(StelModuleActionName actionName) const
{
	Q_UNUSED(actionName)
	return 0.;
}

void ObservingPlanner::init()
{
	QString error;
	if (!ensureLoaded(error))
	{
		qCritical() << "[ObservingPlanner] cannot load stores:" << error;
		return;
	}

	const bool plansMissing = !QFile::exists(planStore_.filePath());
	const bool logsMissing = !QFile::exists(logStore_.filePath());
	if (plansMissing && !planStore_.save(error))
		qWarning() << "[ObservingPlanner] cannot create plan store:" << error;
	if (logsMissing && !logStore_.save(error))
		qWarning() << "[ObservingPlanner] cannot create log store:" << error;
}

bool ObservingPlanner::ensureLoaded(QString& error)
{
	if (loaded_)
		return true;
	if (loadFailed_)
	{
		error = loadError_;
		return false;
	}
	if (!planStore_.load(error))
	{
		loadFailed_ = true;
		loadError_ = error;
		return false;
	}
	if (!logStore_.load(error))
	{
		loadFailed_ = true;
		loadError_ = error;
		return false;
	}
	loaded_ = true;
	return true;
}

QJsonObject ObservingPlanner::fail(const QString& error) const
{
	QJsonObject result;
	result.insert(QStringLiteral("ok"), false);
	result.insert(QStringLiteral("error"), error);
	return result;
}

QJsonObject ObservingPlanner::summaryToJson(const PlanTargetSummary& summary) const
{
	QJsonObject object;
	object.insert(QStringLiteral("observed"), summary.observed);
	object.insert(QStringLiteral("observationCount"), summary.observationCount);
	object.insert(QStringLiteral("latestJd"), summary.latestJd);
	object.insert(QStringLiteral("latestLocationLine"), summary.latestLocationLine);
	object.insert(QStringLiteral("latestMagnitude"), summary.latestMagnitude);
	object.insert(QStringLiteral("latestNotes"), summary.latestNotes);
	object.insert(QStringLiteral("latestEntryId"), summary.latestEntryId);
	object.insert(QStringLiteral("latestListId"), summary.latestListId);
	object.insert(QStringLiteral("latestListName"), summary.latestListName);
	return object;
}

QJsonObject ObservingPlanner::targetSummaryToJson(const PlanTarget& target) const
{
	QJsonObject object = planTargetBaseJson(target);
	object.insert(QStringLiteral("summary"), summaryToJson(logStore_.summarizeTarget(target.targetKey)));
	return object;
}

QJsonObject ObservingPlanner::planToClient(const ObservationPlan& plan) const
{
	QJsonArray targets;
	for (const PlanTarget& target : plan.targets)
		targets.append(targetSummaryToJson(target));
	QJsonObject object;
	object.insert(QStringLiteral("id"), plan.id);
	object.insert(QStringLiteral("name"), plan.name);
	object.insert(QStringLiteral("description"), plan.description);
	object.insert(QStringLiteral("creationDate"), plan.creationDate);
	object.insert(QStringLiteral("lastEdit"), plan.lastEdit);
	object.insert(QStringLiteral("targets"), targets);
	return object;
}

QJsonObject ObservingPlanner::listSummaryToJson(const ObservationList& list) const
{
	QJsonObject object;
	object.insert(QStringLiteral("id"), list.id);
	object.insert(QStringLiteral("name"), list.name);
	object.insert(QStringLiteral("description"), list.description);
	object.insert(QStringLiteral("creationDate"), list.creationDate);
	object.insert(QStringLiteral("lastEdit"), list.lastEdit);
	object.insert(QStringLiteral("sorting"), list.sorting);
	object.insert(QStringLiteral("entryCount"), list.entries.size());
	return object;
}

QJsonObject ObservingPlanner::listToClient(const ObservationList& list) const
{
	QJsonObject object = listSummaryToJson(list);
	QJsonArray entries;
	for (const ObservationEntry& entry : list.entries)
		entries.append(entryToClient(entry));
	object.insert(QStringLiteral("entries"), entries);
	return object;
}

QJsonObject ObservingPlanner::entryToClient(const ObservationEntry& entry) const
{
	QJsonObject object = ObservingPlannerCodec::entryToJson(entry);
	object.insert(QStringLiteral("entryId"), entry.entryId);
	object.insert(QStringLiteral("observedJd"), entry.jd);
	object.insert(QStringLiteral("observedAt"), epochMsFromJd(entry.jd));
	// Client-only convenience copies; .sol/.ol export still uses "ohos".
	object.insert(QStringLiteral("notes"), entry.notes);
	object.insert(QStringLiteral("timeMode"), entry.timeMode);
	if (!entry.tleLine1.isEmpty() && !entry.tleLine2.isEmpty())
	{
		object.insert(QStringLiteral("tleLine1"), entry.tleLine1);
		object.insert(QStringLiteral("tleLine2"), entry.tleLine2);
	}
	if (!entry.locationLine.isEmpty())
	{
		const StelLocation location = StelLocation::createFromLine(entry.locationLine);
		object.insert(QStringLiteral("locationName"), location.name);
		object.insert(QStringLiteral("planet"), location.planetName);
		object.insert(QStringLiteral("timeZone"), location.ianaTimeZone);
	}
	object.insert(QStringLiteral("localTime"), entryLocalTime(entry));
	return object;
}

QJsonObject ObservingPlanner::handleCommand(const QString& command, const QString& payload)
{
	QString error;
	if (!ensureLoaded(error))
		return fail(error);

	if (command == QLatin1String("observingPlannerSelftest"))
	{
		QJsonObject payloadObject;
		const bool payloadIsObject = parsePayloadObject(payload, payloadObject);
		const QString content = payloadIsObject && payloadObject.value(QStringLiteral("content")).isString()
			? payloadObject.value(QStringLiteral("content")).toString() : payload;

		QVector<ObservationList> lists;
		QString defaultListId;
		QString codecError;
		if (!ObservingPlannerCodec::readDocument(content.toUtf8(), lists, defaultListId, codecError))
			return fail(codecError);

		QStringList errors;
		QHash<QString, int> counts;
		int entryCount = 0;
		for (const ObservationList& list : lists)
		{
			for (const ObservationEntry& entry : list.entries)
			{
				++entryCount;
				counts[observationIdentity(entry)] += 1;
			}
		}
		QJsonArray duplicates;
		for (auto it = counts.constBegin(); it != counts.constEnd(); ++it)
		{
			if (it.value() < 2)
				continue;
			QJsonObject duplicate;
			duplicate.insert(QStringLiteral("targetKey"), it.key());
			duplicate.insert(QStringLiteral("count"), it.value());
			duplicates.append(duplicate);
		}

		bool solDefaultEmpty = true;
		bool solRoundTrip = true;
		for (const ObservationList& list : lists)
		{
			QString writeError;
			const QByteArray sol = ObservingPlannerCodec::writeSol(list, writeError);
			if (sol.isEmpty())
			{
				errors.append(writeError);
				solRoundTrip = false;
				continue;
			}
			QJsonObject solRoot;
			QString parseError;
			if (!parsePayloadObject(QString::fromUtf8(sol), solRoot))
			{
				errors.append(QStringLiteral(".sol export is not a JSON object"));
				solRoundTrip = false;
				continue;
			}
			if (!solRoot.value(QStringLiteral("defaultListOlud")).toString().isEmpty())
			{
				solDefaultEmpty = false;
				errors.append(QStringLiteral(".sol defaultListOlud is not empty"));
			}
			QVector<ObservationList> readBack;
			QString readDefault;
			if (!ObservingPlannerCodec::readDocument(sol, readBack, readDefault, parseError)
				|| readBack.size() != 1 || readBack.first().entries.size() != list.entries.size())
			{
				errors.append(QStringLiteral(".sol round-trip failed: %1").arg(parseError));
				solRoundTrip = false;
				continue;
			}
			for (int i = 0; i < list.entries.size(); ++i)
			{
				if (ObservingPlannerCodec::entryToJson(list.entries.at(i))
					!= ObservingPlannerCodec::entryToJson(readBack.first().entries.at(i)))
				{
					errors.append(QStringLiteral(".sol entry %1 changed during round-trip").arg(i));
					solRoundTrip = false;
				}
			}
		}

		bool olRoundTrip = true;
		QString writeError;
		const QByteArray ol = ObservingPlannerCodec::writeOl(lists, defaultListId, writeError);
		QVector<ObservationList> olReadBack;
		QString olDefault;
		if (ol.isEmpty() || !ObservingPlannerCodec::readDocument(ol, olReadBack, olDefault, writeError)
			|| olReadBack.size() != lists.size())
		{
			errors.append(QStringLiteral(".ol round-trip failed: %1").arg(writeError));
			olRoundTrip = false;
		}
		else
		{
			for (int i = 0; i < lists.size(); ++i)
			{
				if (olReadBack.at(i).entries.size() != lists.at(i).entries.size())
				{
					errors.append(QStringLiteral(".ol list %1 entry count changed").arg(i));
					olRoundTrip = false;
				}
			}
		}

		QJsonObject result;
		result.insert(QStringLiteral("ok"), errors.isEmpty() && !lists.isEmpty());
		result.insert(QStringLiteral("listCount"), lists.size());
		result.insert(QStringLiteral("entryCount"), entryCount);
		result.insert(QStringLiteral("duplicateTargets"), duplicates);
		result.insert(QStringLiteral("solDefaultListOludEmpty"), solDefaultEmpty);
		result.insert(QStringLiteral("solRoundTrip"), solRoundTrip);
		result.insert(QStringLiteral("olRoundTrip"), olRoundTrip);
		if (!errors.isEmpty())
			result.insert(QStringLiteral("errors"), QJsonArray::fromStringList(errors));
		return result;
	}

	if (command == QLatin1String("getObservingPlannerState"))
	{
		ObservationPlan* active = planStore_.activePlan();
		QJsonArray plans;
		for (const ObservationPlan& plan : planStore_.plans())
			plans.append(planToClient(plan));

		QJsonArray lists;
		for (const ObservationList& list : logStore_.lists())
			lists.append(listSummaryToJson(list));

		ObservationList* activeList = logStore_.findList(logStore_.defaultListId());
		if (!activeList)
			activeList = logStore_.ensureDefaultList();

		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("activePlanId"), active ? active->id : planStore_.activePlanId());
		result.insert(QStringLiteral("plans"), plans);
		result.insert(QStringLiteral("defaultListId"), logStore_.defaultListId());
		result.insert(QStringLiteral("lists"), lists);
		result.insert(QStringLiteral("activeList"), activeList ? listToClient(*activeList) : QJsonObject());
		result.insert(QStringLiteral("entryCount"), logStore_.entryCount());
		return result;
	}

	if (command == QLatin1String("getObservationPlans"))
	{
		QJsonArray plans;
		for (const ObservationPlan& plan : planStore_.plans())
			plans.append(planToClient(plan));
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("activePlanId"), planStore_.activePlanId());
		result.insert(QStringLiteral("plans"), plans);
		return result;
	}

	if (command == QLatin1String("createObservationPlan"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString name = object.value(QStringLiteral("name")).toString().isEmpty()
			? object.value(QStringLiteral("value")).toString() : object.value(QStringLiteral("name")).toString();
		const QString id = planStore_.createPlan(name, object.value(QStringLiteral("description")).toString(), error);
		if (id.isEmpty())
			return fail(error);
		if (!planStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("plan"), planToClient(*planStore_.findPlan(id)));
		return result;
	}

	if (command == QLatin1String("updateObservationPlan"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString id = object.value(QStringLiteral("id")).toString().isEmpty()
			? planStore_.activePlanId() : object.value(QStringLiteral("id")).toString();
		const ObservationPlan* existing = planStore_.findPlan(id);
		if (!existing)
			return fail(QStringLiteral("unknown observation plan id: %1").arg(id));
		const QString name = object.contains(QStringLiteral("name"))
			? object.value(QStringLiteral("name")).toString() : existing->name;
		const QString description = object.contains(QStringLiteral("description"))
			? object.value(QStringLiteral("description")).toString() : existing->description;
		if (!planStore_.updatePlan(id, name, description, error))
			return fail(error);
		if (!planStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("plan"), planToClient(*planStore_.findPlan(id)));
		return result;
	}

	if (command == QLatin1String("deleteObservationPlan"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString id = object.value(QStringLiteral("id")).toString().isEmpty()
			? object.value(QStringLiteral("value")).toString() : object.value(QStringLiteral("id")).toString();
		if (!planStore_.deletePlan(id, error))
			return fail(error);
		if (!planStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("activePlanId"), planStore_.activePlanId());
		return result;
	}

	if (command == QLatin1String("setActiveObservationPlan"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString id = object.value(QStringLiteral("id")).toString().isEmpty()
			? object.value(QStringLiteral("value")).toString() : object.value(QStringLiteral("id")).toString();
		if (!planStore_.setActivePlan(id, error))
			return fail(error);
		if (!planStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("activePlanId"), planStore_.activePlanId());
		return result;
	}

	if (command == QLatin1String("addPlanTarget")
		|| command == QLatin1String("updatePlanTarget")
		|| command == QLatin1String("removePlanTarget"))
	{
		const QJsonObject payloadObject = payloadObjectOrValue(payload);
		QJsonObject targetObject = payloadObject.value(QStringLiteral("target")).isObject()
			? payloadObject.value(QStringLiteral("target")).toObject() : payloadObject;
		const QString planId = payloadObject.value(QStringLiteral("planId")).toString().isEmpty()
			? planStore_.activePlanId() : payloadObject.value(QStringLiteral("planId")).toString();
		ObservationPlan* plan = planStore_.findPlan(planId);
		if (!plan)
			return fail(QStringLiteral("unknown observation plan id: %1").arg(planId));

		QString targetKey = targetObject.value(QStringLiteral("targetKey")).toString();
		if (targetKey.isEmpty())
			targetKey = payloadObject.value(QStringLiteral("targetKey")).toString();
		if (targetKey.isEmpty())
			targetKey = payloadObject.value(QStringLiteral("value")).toString();

		if (command == QLatin1String("removePlanTarget"))
		{
			if (targetKey.isEmpty())
				return fail(QStringLiteral("targetKey is required"));
			if (!planStore_.removeTarget(planId, targetKey, error))
				return fail(error);
			if (!planStore_.save(error))
				return fail(error);
			QJsonObject result;
			result.insert(QStringLiteral("ok"), true);
			result.insert(QStringLiteral("planId"), planId);
			result.insert(QStringLiteral("targetKey"), targetKey);
			return result;
		}

		PlanTarget target;
		const PlanTarget* existing = nullptr;
		if (command == QLatin1String("updatePlanTarget"))
		{
			if (targetKey.isEmpty() && targetObject.contains(QStringLiteral("targetKey")))
				targetKey = targetObject.value(QStringLiteral("targetKey")).toString();
			existing = planStore_.findTarget(planId, targetKey);
			if (!existing)
				return fail(QStringLiteral("target is not in the plan"));
			target = *existing;
		}

		const bool allowSelection = command == QLatin1String("addPlanTarget");
		SelectionSnapshot snapshot;
		const bool hasSelection = allowSelection && captureSelection(snapshot);

		if (command == QLatin1String("addPlanTarget"))
		{
			if (hasSelection)
			{
				target.designation = snapshot.designation;
				target.name = snapshot.name;
				target.nameI18n = snapshot.nameI18n;
				target.type = snapshot.type;
				target.objtype = snapshot.objtype;
				target.catalogId = snapshot.designation;
				target.magnitude = parseMagnitude(snapshot.magnitude);
				target.constellation = snapshot.constellation;
			}
		}

		const QString designation = firstString(targetObject,
			{"designation", "catalogId", "englishName", "name", "displayName", "value"});
		if (!designation.isEmpty())
			target.designation = designation;
		const QString name = firstString(targetObject, {"name", "englishName", "displayName"});
		if (!name.isEmpty())
			target.name = name;
		const QString nameI18n = firstString(targetObject, {"nameI18n", "displayName"});
		if (!nameI18n.isEmpty())
			target.nameI18n = nameI18n;
		const QString type = firstString(targetObject, {"type", "objectType"});
		if (!type.isEmpty())
			target.type = type;
		const QString objtype = firstString(targetObject, {"objtype", "objectTypeI18n"});
		if (!objtype.isEmpty())
			target.objtype = objtype;
		const QString catalogId = firstString(targetObject, {"catalogId"});
		if (!catalogId.isEmpty())
			target.catalogId = catalogId;
		const QString constellation = firstString(targetObject, {"constellation"});
		if (!constellation.isEmpty())
			target.constellation = constellation;

		if (targetObject.contains(QStringLiteral("magnitude")))
			target.magnitude = valueToDouble(targetObject.value(QStringLiteral("magnitude")), -999.);
		if (targetObject.contains(QStringLiteral("raHours")))
			target.raHours = valueToDouble(targetObject.value(QStringLiteral("raHours")));
		if (targetObject.contains(QStringLiteral("decDegrees")))
			target.decDegrees = valueToDouble(targetObject.value(QStringLiteral("decDegrees")));
		if (targetObject.contains(QStringLiteral("hasManualCoords")))
			target.hasManualCoords = targetObject.value(QStringLiteral("hasManualCoords")).toBool();
		if (targetObject.contains(QStringLiteral("priority")))
			target.priority = targetObject.value(QStringLiteral("priority")).toString();
		if (targetObject.contains(QStringLiteral("plannedDate")))
			target.plannedDate = targetObject.value(QStringLiteral("plannedDate")).toString();
		if (targetObject.contains(QStringLiteral("notes")))
			target.notes = targetObject.value(QStringLiteral("notes")).toString();

		if (target.designation.isEmpty() && target.name.isEmpty())
			return fail(QStringLiteral("target designation or name is required"));
		if (target.designation.isEmpty())
			target.designation = target.name;
		if (target.name.isEmpty())
			target.name = target.designation;
		if (target.nameI18n.isEmpty())
			target.nameI18n = target.name;
		if (target.catalogId.isEmpty())
			target.catalogId = target.designation;
		if (command == QLatin1String("updatePlanTarget") && !targetKey.isEmpty())
			target.targetKey = targetKey;
		else
			target.targetKey = observationIdentity(target);

		if (command == QLatin1String("addPlanTarget"))
		{
			if (planStore_.findTarget(planId, target.targetKey))
			{
				QJsonObject result;
				result.insert(QStringLiteral("ok"), true);
				result.insert(QStringLiteral("added"), false);
				result.insert(QStringLiteral("planId"), planId);
				result.insert(QStringLiteral("targetKey"), target.targetKey);
				result.insert(QStringLiteral("target"), targetSummaryToJson(*planStore_.findTarget(planId, target.targetKey)));
				return result;
			}
			if (!planStore_.addTarget(planId, target, error))
				return fail(error);
		}
		else
		{
			if (!planStore_.updateTarget(planId, targetKey, target, error))
				return fail(error);
		}
		if (!planStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("planId"), planId);
		result.insert(QStringLiteral("targetKey"), target.targetKey);
		const PlanTarget* stored = planStore_.findTarget(planId, target.targetKey);
		result.insert(QStringLiteral("target"), stored ? targetSummaryToJson(*stored) : QJsonObject());
		return result;
	}

	if (command == QLatin1String("getObservationLists"))
	{
		QJsonArray lists;
		for (const ObservationList& list : logStore_.lists())
			lists.append(listSummaryToJson(list));
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("defaultListId"), logStore_.defaultListId());
		result.insert(QStringLiteral("lists"), lists);
		return result;
	}

	if (command == QLatin1String("createObservationList"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString name = object.value(QStringLiteral("name")).toString().isEmpty()
			? object.value(QStringLiteral("value")).toString() : object.value(QStringLiteral("name")).toString();
		const QString id = logStore_.createList(name, object.value(QStringLiteral("description")).toString(), error);
		if (id.isEmpty())
			return fail(error);
		if (!logStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("list"), listToClient(*logStore_.findList(id)));
		return result;
	}

	if (command == QLatin1String("renameObservationList"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		QString id = object.value(QStringLiteral("id")).toString();
		if (id.isEmpty())
			id = object.value(QStringLiteral("value")).toString();
		const ObservationList* existing = logStore_.findList(id);
		if (!existing)
			return fail(QStringLiteral("unknown observation list id: %1").arg(id));
		const QString name = object.contains(QStringLiteral("name"))
			? object.value(QStringLiteral("name")).toString() : existing->name;
		const QString description = object.contains(QStringLiteral("description"))
			? object.value(QStringLiteral("description")).toString() : existing->description;
		if (!logStore_.updateList(id, name, description, error))
			return fail(error);
		if (!logStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("list"), listToClient(*logStore_.findList(id)));
		return result;
	}

	if (command == QLatin1String("deleteObservationList"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString id = object.value(QStringLiteral("id")).toString().isEmpty()
			? object.value(QStringLiteral("value")).toString() : object.value(QStringLiteral("id")).toString();
		if (!logStore_.deleteList(id, error))
			return fail(error);
		if (!logStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("defaultListId"), logStore_.defaultListId());
		return result;
	}

	if (command == QLatin1String("getObservationEntries"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		QString listId = object.value(QStringLiteral("listId")).toString();
		if (listId.isEmpty())
			listId = object.value(QStringLiteral("value")).toString();
		if (listId.isEmpty())
			listId = logStore_.defaultListId();
		const ObservationList* list = logStore_.findList(listId);
		if (!list)
			return fail(QStringLiteral("unknown observation list id: %1").arg(listId));
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("list"), listToClient(*list));
		return result;
	}

	if (command == QLatin1String("appendObservationEntry"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QJsonObject targetObject = object.value(QStringLiteral("target")).isObject()
			? object.value(QStringLiteral("target")).toObject() : object;
		QString listId = object.value(QStringLiteral("listId")).toString();
		if (listId.isEmpty())
			listId = logStore_.defaultListId();
		const ObservationList* list = logStore_.findList(listId);
		if (!list)
			return fail(QStringLiteral("unknown observation list id: %1").arg(listId));

		StelCore* core = StelApp::getInstance().getCore();
		if (!core)
			return fail(QStringLiteral("Stellarium core is not ready"));

		SelectionSnapshot snapshot;
		const bool hasSelection = captureSelection(snapshot);

		ObservationEntry entry;
		if (hasSelection)
		{
			entry.designation = snapshot.designation;
			entry.name = snapshot.name;
			entry.nameI18n = snapshot.nameI18n;
			entry.type = snapshot.type;
			entry.objtype = snapshot.objtype;
			entry.ra = snapshot.ra;
			entry.dec = snapshot.dec;
			entry.magnitude = snapshot.magnitude;
			entry.constellation = snapshot.constellation;
		}

		const QString designation = firstString(targetObject,
			{"designation", "catalogId", "englishName", "name", "displayName", "value"});
		if (!designation.isEmpty())
			entry.designation = designation;
		const QString name = firstString(targetObject, {"name", "englishName", "displayName"});
		if (!name.isEmpty())
			entry.name = name;
		const QString nameI18n = firstString(targetObject, {"nameI18n", "displayName"});
		if (!nameI18n.isEmpty())
			entry.nameI18n = nameI18n;
		const QString type = firstString(targetObject, {"type", "objectType"});
		if (!type.isEmpty())
			entry.type = type;
		const QString objtype = firstString(targetObject, {"objtype", "objectTypeI18n"});
		if (!objtype.isEmpty())
			entry.objtype = objtype;
		const QString ra = firstString(targetObject, {"ra"});
		if (!ra.isEmpty())
			entry.ra = ra;
		const QString dec = firstString(targetObject, {"dec"});
		if (!dec.isEmpty())
			entry.dec = dec;
		const QString constellation = firstString(targetObject, {"constellation"});
		if (!constellation.isEmpty())
			entry.constellation = constellation;

		const bool manualCoords = targetObject.value(QStringLiteral("hasManualCoords")).toBool()
			|| targetObject.value(QStringLiteral("custom")).toBool();
		if (manualCoords && targetObject.contains(QStringLiteral("raHours")))
			entry.ra = raFromHours(valueToDouble(targetObject.value(QStringLiteral("raHours"))));
		if (manualCoords && targetObject.contains(QStringLiteral("decDegrees")))
			entry.dec = decFromDegrees(valueToDouble(targetObject.value(QStringLiteral("decDegrees"))));

		if (object.contains(QStringLiteral("magnitude")))
			entry.magnitude = magnitudeText(object.value(QStringLiteral("magnitude")));
		else if (targetObject != object && targetObject.contains(QStringLiteral("magnitude")))
		{
			// A plan target's -999 sentinel means "unknown": keep the catalog
			// magnitude captured from the current selection.
			const QString magnitude = magnitudeText(targetObject.value(QStringLiteral("magnitude")));
			if (!magnitude.isEmpty())
				entry.magnitude = magnitude;
		}

		if (entry.designation.isEmpty() && entry.name.isEmpty())
			return fail(QStringLiteral("target designation or name is required"));
		if (entry.designation.isEmpty())
			entry.designation = entry.name;
		if (entry.name.isEmpty())
			entry.name = entry.designation;
		if (entry.nameI18n.isEmpty())
			entry.nameI18n = entry.name;

		entry.jd = object.contains(QStringLiteral("jd"))
			? valueToDouble(object.value(QStringLiteral("jd")))
			: core->getJD();
		entry.locationLine = object.contains(QStringLiteral("locationLine"))
			? object.value(QStringLiteral("locationLine")).toString()
			: (object.contains(QStringLiteral("location"))
				? object.value(QStringLiteral("location")).toString()
				: core->getCurrentLocation().serializeToLine());
		LandscapeMgr* landscapeMgr = GETSTELMODULE(LandscapeMgr);
		entry.landscapeID = object.contains(QStringLiteral("landscapeID"))
			? object.value(QStringLiteral("landscapeID")).toString()
			: (landscapeMgr ? landscapeMgr->getCurrentLandscapeID() : QString());
		StelMovementMgr* movementMgr = GETSTELMODULE(StelMovementMgr);
		entry.fov = object.contains(QStringLiteral("fov"))
			? valueToDouble(object.value(QStringLiteral("fov")))
			: (movementMgr ? movementMgr->getCurrentFov() : 0.);
		entry.notes = object.value(QStringLiteral("notes")).toString();
		entry.tleLine1 = object.value(QStringLiteral("tleLine1")).toString().trimmed();
		entry.tleLine2 = object.value(QStringLiteral("tleLine2")).toString().trimmed();
		if (entry.tleLine1.isEmpty() || entry.tleLine2.isEmpty())
		{
			entry.tleLine1.clear();
			entry.tleLine2.clear();
		}
		if (object.contains(QStringLiteral("timeMode")))
			entry.timeMode = object.value(QStringLiteral("timeMode")).toString();
		else
		{
			// getIsTimeNow() 只有 1 秒容差，OHOS 渲染循环启动时可能固定偏差约 1 秒，
			// 会把 1× 实时时钟长期误判为模拟；与 ArkUI getTimeInfo.isRealtime 使用同一判据。
			const double systemJd = StelUtils::getJDFromSystem();
			const bool live = qAbs(core->getJD() - systemJd) < 60.0 / 86400.0 && core->getRealTimeSpeed();
			entry.timeMode = live ? QStringLiteral("live") : QStringLiteral("simulated");
		}
		if (entry.timeMode.compare(QLatin1String("simulated"), Qt::CaseInsensitive) != 0)
			entry.timeMode = QStringLiteral("live");
		entry.isVisibleMarker = object.contains(QStringLiteral("isVisibleMarker"))
			? object.value(QStringLiteral("isVisibleMarker")).toBool()
			: !entry.designation.contains(QLatin1String("marker"), Qt::CaseInsensitive);
		entry.entryId = newId();

		if (!logStore_.appendEntry(listId, entry, error))
			return fail(error);
		if (!logStore_.save(error))
			return fail(error);

		bool planTargetAdded = false;
		QString planWarning;
		if (object.value(QStringLiteral("addToPlan")).toBool(true))
		{
			ObservationPlan* plan = planStore_.activePlan();
			if (plan)
			{
				PlanTarget target;
				fillPlanTargetFromEntry(target, entry);
				if (!planStore_.findTarget(plan->id, target.targetKey))
				{
					QString planError;
					if (planStore_.addTarget(plan->id, target, planError))
					{
						planTargetAdded = true;
						if (!planStore_.save(planError))
							planWarning = planError;
					}
					else
					{
						planWarning = planError;
					}
				}
			}
		}

		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("listId"), listId);
		result.insert(QStringLiteral("entry"), entryToClient(entry));
		result.insert(QStringLiteral("summary"), summaryToJson(logStore_.summarizeTarget(planTargetKey(entry))));
		result.insert(QStringLiteral("planTargetAdded"), planTargetAdded);
		if (!planWarning.isEmpty())
			result.insert(QStringLiteral("warning"), planWarning);
		return result;
	}

	if (command == QLatin1String("updateObservationEntry"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString listId = object.value(QStringLiteral("listId")).toString().isEmpty()
			? logStore_.defaultListId() : object.value(QStringLiteral("listId")).toString();
		const QString entryId = object.value(QStringLiteral("entryId")).toString();
		const ObservationList* list = logStore_.findList(listId);
		if (!list)
			return fail(QStringLiteral("unknown observation list id: %1").arg(listId));
		const ObservationEntry* existing = nullptr;
		for (const ObservationEntry& candidate : list->entries)
		{
			if (candidate.entryId == entryId)
			{
				existing = &candidate;
				break;
			}
		}
		if (!existing)
			return fail(QStringLiteral("unknown observation entry id: %1").arg(entryId));

		ObservationEntry entry = *existing;
		if (object.contains(QStringLiteral("notes")))
			entry.notes = object.value(QStringLiteral("notes")).toString();
		if (object.contains(QStringLiteral("magnitude")))
			entry.magnitude = magnitudeText(object.value(QStringLiteral("magnitude")));
		if (object.contains(QStringLiteral("timeMode")))
		{
			entry.timeMode = object.value(QStringLiteral("timeMode")).toString();
			if (entry.timeMode.compare(QLatin1String("simulated"), Qt::CaseInsensitive) != 0)
				entry.timeMode = QStringLiteral("live");
		}
		if (object.contains(QStringLiteral("jd")))
			entry.jd = valueToDouble(object.value(QStringLiteral("jd")));
		if (object.contains(QStringLiteral("locationLine")))
			entry.locationLine = object.value(QStringLiteral("locationLine")).toString();
		if (object.contains(QStringLiteral("fov")))
			entry.fov = valueToDouble(object.value(QStringLiteral("fov")));
		if (object.contains(QStringLiteral("landscapeID")))
			entry.landscapeID = object.value(QStringLiteral("landscapeID")).toString();
		if (object.contains(QStringLiteral("tleLine1")) && object.contains(QStringLiteral("tleLine2")))
		{
			entry.tleLine1 = object.value(QStringLiteral("tleLine1")).toString().trimmed();
			entry.tleLine2 = object.value(QStringLiteral("tleLine2")).toString().trimmed();
			if (entry.tleLine1.isEmpty() || entry.tleLine2.isEmpty())
			{
				entry.tleLine1.clear();
				entry.tleLine2.clear();
			}
		}

		if (!logStore_.updateEntry(listId, entryId, entry, error))
			return fail(error);
		if (!logStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("entry"), entryToClient(entry));
		result.insert(QStringLiteral("summary"), summaryToJson(logStore_.summarizeTarget(planTargetKey(entry))));
		return result;
	}

	if (command == QLatin1String("deleteObservationEntry"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const QString listId = object.value(QStringLiteral("listId")).toString().isEmpty()
			? logStore_.defaultListId() : object.value(QStringLiteral("listId")).toString();
		const QString entryId = object.value(QStringLiteral("entryId")).toString().isEmpty()
			? object.value(QStringLiteral("value")).toString() : object.value(QStringLiteral("entryId")).toString();
		const ObservationList* list = logStore_.findList(listId);
		if (!list)
			return fail(QStringLiteral("unknown observation list id: %1").arg(listId));
		QString targetKey;
		for (const ObservationEntry& entry : list->entries)
		{
			if (entry.entryId == entryId)
			{
				targetKey = planTargetKey(entry);
				break;
			}
		}
		if (!logStore_.deleteEntry(listId, entryId, error))
			return fail(error);
		if (!logStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("listId"), listId);
		result.insert(QStringLiteral("entryId"), entryId);
		result.insert(QStringLiteral("targetKey"), targetKey);
		result.insert(QStringLiteral("summary"), summaryToJson(logStore_.summarizeTarget(targetKey)));
		return result;
	}

	if (command == QLatin1String("getTargetObservationHistory"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		QString targetKey = object.value(QStringLiteral("targetKey")).toString();
		if (targetKey.isEmpty())
			targetKey = object.value(QStringLiteral("value")).toString();
		if (targetKey.isEmpty())
			targetKey = observationIdentity(object.value(QStringLiteral("type")).toString(),
				firstString(object, {"designation", "name", "englishName"}));
		if (targetKey.isEmpty())
			return fail(QStringLiteral("targetKey or target identity is required"));

		struct HistoryItem
		{
			QString listId;
			QString listName;
			ObservationEntry entry;
		};
		QVector<HistoryItem> history;
		for (const ObservationList& list : logStore_.lists())
		{
			for (const ObservationEntry& entry : list.entries)
			{
				if (observationIdentity(entry) != targetKey)
					continue;
				history.append({list.id, list.name, entry});
			}
		}
		std::stable_sort(history.begin(), history.end(), [](const HistoryItem& a, const HistoryItem& b) {
			return a.entry.jd > b.entry.jd;
		});
		QJsonArray rows;
		for (const HistoryItem& item : history)
		{
			QJsonObject row = entryToClient(item.entry);
			row.insert(QStringLiteral("listId"), item.listId);
			row.insert(QStringLiteral("listName"), item.listName);
			rows.append(row);
		}
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("targetKey"), targetKey);
		result.insert(QStringLiteral("count"), rows.size());
		result.insert(QStringLiteral("history"), rows);
		result.insert(QStringLiteral("summary"), summaryToJson(logStore_.summarizeTarget(targetKey)));
		return result;
	}

	if (command == QLatin1String("importObservations"))
	{
		QJsonObject object;
		if (!parsePayloadObject(payload, object))
			return fail(QStringLiteral("importObservations expects a JSON payload"));
		QString content = object.value(QStringLiteral("content")).toString();
		if (content.isEmpty() && (object.contains(QStringLiteral("observingLists"))
			|| object.contains(QStringLiteral("bookmarks")) || object.contains(QStringLiteral("stellariumCompatible"))))
			content = payload;

		QVector<ObservationList> imported;
		QString importedDefault;
		if (!ObservingPlannerCodec::readDocument(content.toUtf8(), imported, importedDefault, error))
			return fail(error);

		const QString mode = object.value(QStringLiteral("mode")).toString(QStringLiteral("logs"));
		if (mode == QLatin1String("plan"))
		{
			const QString planId = object.value(QStringLiteral("planId")).toString().isEmpty()
				? planStore_.activePlanId() : object.value(QStringLiteral("planId")).toString();
			ObservationPlan* plan = planStore_.findPlan(planId);
			if (!plan)
				return fail(QStringLiteral("unknown observation plan id: %1").arg(planId));
			int added = 0;
			int skipped = 0;
			for (const ObservationList& list : imported)
			{
				for (const ObservationEntry& entry : list.entries)
				{
					PlanTarget target;
					fillPlanTargetFromEntry(target, entry);
					if (planStore_.findTarget(planId, target.targetKey))
					{
						++skipped;
						continue;
					}
					if (planStore_.addTarget(planId, target, error))
						++added;
				}
			}
			if (!planStore_.save(error))
				return fail(error);
			QJsonObject result;
			result.insert(QStringLiteral("ok"), true);
			result.insert(QStringLiteral("mode"), QStringLiteral("plan"));
			result.insert(QStringLiteral("planId"), planId);
			result.insert(QStringLiteral("planTargetsAdded"), added);
			result.insert(QStringLiteral("planTargetsSkipped"), skipped);
			return result;
		}

		const QString strategy = object.value(QStringLiteral("strategy")).toString(QStringLiteral("append"))
			.toLower();
		int importedEntries = 0;
		int replacedLists = 0;
		int appendedLists = 0;
		int copiedLists = 0;
		QJsonArray conflicts;
		for (ObservationList list : imported)
		{
			const ObservationList* existingList = logStore_.findList(list.id);
			if (!existingList)
			{
				list.name = logStore_.uniqueListName(list.name);
				if (!logStore_.addList(list, error))
					return fail(error);
				importedEntries += list.entries.size();
				continue;
			}

			QJsonObject conflict;
			conflict.insert(QStringLiteral("id"), list.id);
			conflict.insert(QStringLiteral("name"), existingList->name);
			conflict.insert(QStringLiteral("strategy"), strategy);
			conflicts.append(conflict);

			if (strategy == QLatin1String("replace"))
			{
				if (!logStore_.replaceList(list, error))
					return fail(error);
				importedEntries += list.entries.size();
				++replacedLists;
			}
			else if (strategy == QLatin1String("copy"))
			{
				ObservationList copy = list;
				copy.id = newId();
				copy.name = logStore_.uniqueListName(copy.name + QStringLiteral(" 副本"));
				if (!logStore_.addList(copy, error))
					return fail(error);
				importedEntries += copy.entries.size();
				++copiedLists;
			}
			else
			{
				const QString listId = list.id;
				for (const ObservationEntry& entry : list.entries)
				{
					if (!logStore_.appendEntry(listId, entry, error))
						return fail(error);
				}
				importedEntries += list.entries.size();
				++appendedLists;
			}
		}
		if (!logStore_.save(error))
			return fail(error);
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("mode"), QStringLiteral("logs"));
		result.insert(QStringLiteral("strategy"), strategy);
		result.insert(QStringLiteral("importedLists"), imported.size());
		result.insert(QStringLiteral("importedEntries"), importedEntries);
		result.insert(QStringLiteral("appendedLists"), appendedLists);
		result.insert(QStringLiteral("replacedLists"), replacedLists);
		result.insert(QStringLiteral("copiedLists"), copiedLists);
		result.insert(QStringLiteral("conflicts"), conflicts);
		return result;
	}

	if (command == QLatin1String("exportObservationList"))
	{
		const QJsonObject object = payloadObjectOrValue(payload);
		const bool exportAll = object.value(QStringLiteral("all")).toBool(false)
			|| object.value(QStringLiteral("format")).toString().compare(QLatin1String("ol"), Qt::CaseInsensitive) == 0;
		QString content;
		QString fileName;
		if (exportAll)
		{
			const QByteArray ol = ObservingPlannerCodec::writeOl(logStore_.lists(), logStore_.defaultListId(), error);
			if (ol.isEmpty())
				return fail(error);
			content = QString::fromUtf8(ol);
			fileName = QStringLiteral("observing-lists.ol");
		}
		else
		{
			QString listId = object.value(QStringLiteral("listId")).toString();
			if (listId.isEmpty())
				listId = object.value(QStringLiteral("value")).toString();
			if (listId.isEmpty())
				listId = logStore_.defaultListId();
			const ObservationList* list = logStore_.findList(listId);
			if (!list)
				return fail(QStringLiteral("unknown observation list id: %1").arg(listId));
			const QByteArray sol = ObservingPlannerCodec::writeSol(*list, error);
			if (sol.isEmpty())
				return fail(error);
			content = QString::fromUtf8(sol);
			fileName = safeFileName(list->name) + QStringLiteral(".sol");
		}
		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("format"), exportAll ? QStringLiteral("ol") : QStringLiteral("sol"));
		result.insert(QStringLiteral("fileName"), fileName);
		result.insert(QStringLiteral("content"), content);
		return result;
	}

	if (command == QLatin1String("migrateLegacyObservingRecords"))
	{
		QJsonObject object;
		if (!parsePayloadObject(payload, object))
			return fail(QStringLiteral("migrateLegacyObservingRecords expects a JSON payload"));

		QSettings* settings = StelApp::getInstance().getSettings();
		if (settings && settings->value(QStringLiteral("ObservingPlanner/legacyMigrationVersion"), 0).toInt() >= 1)
		{
			QJsonObject result;
			result.insert(QStringLiteral("ok"), true);
			result.insert(QStringLiteral("migrated"), false);
			result.insert(QStringLiteral("reason"), QStringLiteral("already migrated"));
			return result;
		}

		QByteArray legacyData;
		QJsonObject legacyRoot;
		const QJsonValue legacyValue = object.value(QStringLiteral("legacy"));
		if (legacyValue.isObject())
		{
			legacyRoot = legacyValue.toObject();
			legacyData = QJsonDocument(legacyRoot).toJson(QJsonDocument::Indented);
		}
		else if (legacyValue.isString())
		{
			legacyData = legacyValue.toString().toUtf8();
			QJsonParseError parseError;
			const QJsonDocument document = QJsonDocument::fromJson(legacyData, &parseError);
			if (parseError.error == QJsonParseError::NoError && document.isObject())
				legacyRoot = document.object();
		}
		else if (object.contains(QStringLiteral("records")))
		{
			legacyRoot = object;
			legacyData = QJsonDocument(legacyRoot).toJson(QJsonDocument::Indented);
		}
		else
		{
			return fail(QStringLiteral("legacy payload is required"));
		}

		QJsonArray records;
		if (legacyRoot.value(QStringLiteral("records")).isArray())
			records = legacyRoot.value(QStringLiteral("records")).toArray();
		else if (legacyRoot.value(QStringLiteral("legacy")).isObject())
			records = legacyRoot.value(QStringLiteral("legacy")).toObject()
				.value(QStringLiteral("records")).toArray();

		if (records.isEmpty())
			return fail(QStringLiteral("legacy payload contains no records"));

		QString backupPath;
		if (!ObservingPlannerIO::backupData(QStringLiteral("legacy-observing"), legacyData, backupPath, error))
			return fail(error);

		ObservationPlan* plan = planStore_.activePlan();
		if (!plan)
			return fail(QStringLiteral("no active observation plan"));

		const ObservationList* historyList = logStore_.findListByName(kHistoryListName);
		QString historyListId;
		if (historyList)
			historyListId = historyList->id;
		else
			historyListId = logStore_.createList(kHistoryListName,
				QStringLiteral("Migrated from the legacy OHOS observing list."), error);
		if (historyListId.isEmpty())
			return fail(error);

		int planTargetsAdded = 0;
		int entriesAdded = 0;
		for (const QJsonValue& value : records)
		{
			if (!value.isObject())
				continue;
			const QJsonObject record = value.toObject();

			PlanTarget target;
			target.designation = firstString(record,
				{"designation", "catalogId", "englishName", "displayName", "key"});
			target.name = firstString(record, {"englishName", "name", "displayName"});
			target.nameI18n = firstString(record, {"displayName", "nameI18n"});
			target.type = firstString(record, {"objectType", "type"});
			target.objtype = firstString(record, {"objectTypeI18n", "objtype"});
			target.catalogId = firstString(record, {"catalogId", "designation"});
			target.magnitude = valueToDouble(record.value(QStringLiteral("magnitude")), -999.);
			target.constellation = firstString(record, {"constellation"});
			target.raHours = valueToDouble(record.value(QStringLiteral("raHours")));
			target.decDegrees = valueToDouble(record.value(QStringLiteral("decDegrees")));
			target.hasManualCoords = record.value(QStringLiteral("hasManualCoords")).toBool()
				|| record.value(QStringLiteral("custom")).toBool();
			if (target.designation.isEmpty())
				target.designation = target.name;
			if (target.name.isEmpty())
				target.name = target.designation;
			if (target.nameI18n.isEmpty())
				target.nameI18n = target.name;
			if (target.type.isEmpty())
				target.type = target.hasManualCoords ? QStringLiteral("CustomObject") : QString();
			if (target.catalogId.isEmpty())
				target.catalogId = target.designation;
			target.targetKey = observationIdentity(target);
			if (target.targetKey.endsWith(QLatin1Char('|')))
				continue;

			if (!planStore_.findTarget(plan->id, target.targetKey)
				&& planStore_.addTarget(plan->id, target, error))
				++planTargetsAdded;

			const double observedAt = valueToDouble(record.value(QStringLiteral("observedAt")), -1.);
			double jd = valueToDouble(record.value(QStringLiteral("observedJd")), 0.);
			if (jd <= 0. && observedAt >= 0.)
				jd = observedAt / 86400000. + kJdEpoch;
			if (observedAt < 0. && jd <= 0.)
				continue;

			ObservationEntry entry;
			entry.entryId = newId();
			entry.designation = target.designation;
			entry.name = target.name;
			entry.nameI18n = target.nameI18n;
			entry.type = target.type;
			entry.objtype = target.objtype;
			entry.constellation = target.constellation;
			entry.jd = jd;
			entry.magnitude = target.magnitude > -999. ? formatMagnitude(target.magnitude) : QString();
			entry.notes = record.value(QStringLiteral("notes")).toString();
			entry.timeMode = record.value(QStringLiteral("observedTimeMode")).toString();
			if (entry.timeMode.compare(QLatin1String("simulated"), Qt::CaseInsensitive) != 0)
				entry.timeMode = QStringLiteral("live");
			entry.isVisibleMarker = false;
			entry.ra = firstString(record, {"ra"});
			entry.dec = firstString(record, {"dec"});
			if (entry.ra.isEmpty() && record.contains(QStringLiteral("raHours")))
				entry.ra = raFromHours(target.raHours);
			if (entry.dec.isEmpty() && record.contains(QStringLiteral("decDegrees")))
				entry.dec = decFromDegrees(target.decDegrees);

			const QString locationLine = record.value(QStringLiteral("locationLine")).toString();
			if (!locationLine.isEmpty())
			{
				entry.locationLine = locationLine;
			}
			else
			{
				const bool hasLocation = record.value(QStringLiteral("hasObservedLocation")).toBool()
					|| record.contains(QStringLiteral("observedLatitude"))
					|| !record.value(QStringLiteral("observedLocationName")).toString().isEmpty();
				if (hasLocation)
				{
					StelLocation location;
					location.name = record.value(QStringLiteral("observedLocationName")).toString();
					location.planetName = record.value(QStringLiteral("observedPlanet")).toString();
					if (location.planetName.isEmpty())
						location.planetName = QStringLiteral("Earth");
					location.setLatitude(static_cast<float>(valueToDouble(record.value(QStringLiteral("observedLatitude")))));
					location.setLongitude(static_cast<float>(valueToDouble(record.value(QStringLiteral("observedLongitude")))));
					location.altitude = qRound(valueToDouble(record.value(QStringLiteral("observedAltitude"))));
					location.ianaTimeZone = record.value(QStringLiteral("observedTimeZone")).toString();
					location.role = QLatin1Char('X');
					entry.locationLine = location.serializeToLine();
				}
			}

			if (!logStore_.appendEntry(historyListId, entry, error))
				return fail(error);
			++entriesAdded;
		}

		if (!logStore_.save(error) || !planStore_.save(error))
			return fail(error);
		if (settings)
		{
			settings->setValue(QStringLiteral("ObservingPlanner/legacyMigrationVersion"), 1);
			settings->sync();
		}

		QJsonObject result;
		result.insert(QStringLiteral("ok"), true);
		result.insert(QStringLiteral("migrated"), true);
		result.insert(QStringLiteral("planTargetsAdded"), planTargetsAdded);
		result.insert(QStringLiteral("entriesAdded"), entriesAdded);
		result.insert(QStringLiteral("historyListId"), historyListId);
		result.insert(QStringLiteral("backupPath"), backupPath);
		return result;
	}

	return fail(QStringLiteral("unknown ObservingPlanner command: %1").arg(command));
}
