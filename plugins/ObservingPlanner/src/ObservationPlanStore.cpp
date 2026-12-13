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


#include "ObservationPlanStore.hpp"

#include "ObservingPlannerCodec.hpp"
#include "ObservingPlannerIO.hpp"

#include <QDateTime>
#include <QDebug>
#include <QJsonArray>
#include <QUuid>

namespace
{
const QString kDefaultPlanName = QStringLiteral("我的观测计划");
constexpr int kStoreVersion = 1;

QString newId()
{
	return QUuid::createUuid().toString();
}

double jsonNumber(const QJsonValue& value, double fallback)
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

QJsonObject targetToJson(const PlanTarget& target)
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

PlanTarget targetFromJson(const QJsonObject& object)
{
	PlanTarget target;
	target.targetKey = object.value(QStringLiteral("targetKey")).toString();
	target.designation = object.value(QStringLiteral("designation")).toString();
	target.name = object.value(QStringLiteral("name")).toString();
	target.nameI18n = object.value(QStringLiteral("nameI18n")).toString();
	target.type = object.value(QStringLiteral("type")).toString();
	target.objtype = object.value(QStringLiteral("objtype")).toString();
	target.catalogId = object.value(QStringLiteral("catalogId")).toString();
	target.magnitude = jsonNumber(object.value(QStringLiteral("magnitude")), -999.);
	target.constellation = object.value(QStringLiteral("constellation")).toString();
	target.raHours = jsonNumber(object.value(QStringLiteral("raHours")), 0.);
	target.decDegrees = jsonNumber(object.value(QStringLiteral("decDegrees")), 0.);
	target.hasManualCoords = object.value(QStringLiteral("hasManualCoords")).toBool();
	target.priority = object.value(QStringLiteral("priority")).toString();
	target.plannedDate = object.value(QStringLiteral("plannedDate")).toString();
	target.notes = object.value(QStringLiteral("notes")).toString();
	target.addedAt = static_cast<qint64>(jsonNumber(object.value(QStringLiteral("addedAt")), 0.));
	if (target.targetKey.isEmpty())
		target.targetKey = observationIdentity(target);
	return target;
}

QJsonObject planToJson(const ObservationPlan& plan)
{
	QJsonArray targets;
	for (const PlanTarget& target : plan.targets)
		targets.append(targetToJson(target));
	QJsonObject object;
	object.insert(QStringLiteral("id"), plan.id);
	object.insert(QStringLiteral("name"), plan.name);
	object.insert(QStringLiteral("description"), plan.description);
	object.insert(QStringLiteral("creationDate"), plan.creationDate);
	object.insert(QStringLiteral("lastEdit"), plan.lastEdit);
	object.insert(QStringLiteral("targets"), targets);
	return object;
}

bool planFromJson(const QJsonObject& object, ObservationPlan& plan, QString& error)
{
	plan = ObservationPlan();
	plan.id = object.value(QStringLiteral("id")).toString();
	plan.name = object.value(QStringLiteral("name")).toString().trimmed();
	plan.description = object.value(QStringLiteral("description")).toString();
	plan.creationDate = object.value(QStringLiteral("creationDate")).toString();
	plan.lastEdit = object.value(QStringLiteral("lastEdit")).toString();
	if (plan.id.isEmpty())
		plan.id = newId();
	if (plan.name.isEmpty())
	{
		error = QStringLiteral("plan has no name");
		return false;
	}
	if (plan.creationDate.isEmpty())
		plan.creationDate = ObservingPlannerCodec::nowListTimestamp();
	if (plan.lastEdit.isEmpty())
		plan.lastEdit = plan.creationDate;

	const QJsonValue targetsValue = object.value(QStringLiteral("targets"));
	if (targetsValue.isUndefined() || targetsValue.isNull())
		return true;
	if (!targetsValue.isArray())
	{
		error = QStringLiteral("plan '%1' has non-array targets").arg(plan.name);
		return false;
	}
	const QJsonArray targets = targetsValue.toArray();
	for (const QJsonValue& value : targets)
	{
		if (!value.isObject())
			continue;
		const PlanTarget target = targetFromJson(value.toObject());
		bool duplicate = false;
		for (const PlanTarget& existing : plan.targets)
		{
			if (existing.targetKey == target.targetKey)
			{
				duplicate = true;
				break;
			}
		}
		if (!duplicate)
			plan.targets.append(target);
	}
	return true;
}
}

ObservationPlanStore::ObservationPlanStore(const QString& filePath)
	: filePath_(filePath)
{
}

void ObservationPlanStore::ensureDefaultPlanExists()
{
	if (!plans_.isEmpty())
		return;
	ObservationPlan plan;
	plan.id = newId();
	plan.name = kDefaultPlanName;
	plan.creationDate = ObservingPlannerCodec::nowListTimestamp();
	plan.lastEdit = plan.creationDate;
	plans_.append(plan);
	activePlanId_ = plan.id;
}

bool ObservationPlanStore::load(QString& error)
{
	error.clear();
	if (filePath_.isEmpty())
	{
		error = QStringLiteral("observation plan store has no file path");
		return false;
	}
	QJsonDocument document;
	bool missing = false;
	if (!ObservingPlannerIO::readJson(filePath_, document, missing, error))
		return false;
	if (missing)
	{
		plans_.clear();
		activePlanId_.clear();
		ensureDefaultPlanExists();
		return true;
	}
	return fromJson(document.object(), error);
}

bool ObservationPlanStore::save(QString& error)
{
	ensureDefaultPlanExists();
	return ObservingPlannerIO::writeJson(filePath_, QJsonDocument(toJson()),
		QStringLiteral("observation-plans"), error);
}

QJsonObject ObservationPlanStore::toJson() const
{
	QJsonArray plans;
	for (const ObservationPlan& plan : plans_)
		plans.append(planToJson(plan));
	QJsonObject root;
	root.insert(QStringLiteral("version"), kStoreVersion);
	root.insert(QStringLiteral("activePlanId"), activePlanId_);
	root.insert(QStringLiteral("plans"), plans);
	return root;
}

bool ObservationPlanStore::fromJson(const QJsonObject& root, QString& error)
{
	error.clear();
	plans_.clear();
	activePlanId_ = root.value(QStringLiteral("activePlanId")).toString();

	const QJsonValue plansValue = root.value(QStringLiteral("plans"));
	if (plansValue.isUndefined() || plansValue.isNull())
	{
		ensureDefaultPlanExists();
		return true;
	}
	if (!plansValue.isArray())
	{
		error = QStringLiteral("observation-plans.json: 'plans' is not an array");
		return false;
	}
	const QJsonArray array = plansValue.toArray();
	for (const QJsonValue& value : array)
	{
		if (!value.isObject())
			continue;
		ObservationPlan plan;
		if (!planFromJson(value.toObject(), plan, error))
			return false;
		if (findPlan(plan.id))
		{
			qWarning() << "[ObservingPlanner] duplicate observation plan id" << plan.id;
			continue;
		}
		plans_.append(plan);
	}
	ensureDefaultPlanExists();
	if (!findPlan(activePlanId_))
		activePlanId_ = plans_.first().id;
	return true;
}

const ObservationPlan* ObservationPlanStore::findPlan(const QString& id) const
{
	for (const ObservationPlan& plan : plans_)
	{
		if (plan.id == id)
			return &plan;
	}
	return nullptr;
}

ObservationPlan* ObservationPlanStore::findPlan(const QString& id)
{
	for (ObservationPlan& plan : plans_)
	{
		if (plan.id == id)
			return &plan;
	}
	return nullptr;
}

ObservationPlan* ObservationPlanStore::activePlan()
{
	ensureDefaultPlanExists();
	ObservationPlan* plan = findPlan(activePlanId_);
	if (!plan)
	{
		activePlanId_ = plans_.first().id;
		plan = &plans_.first();
	}
	return plan;
}

bool ObservationPlanStore::setActivePlan(const QString& id, QString& error)
{
	if (!findPlan(id))
	{
		error = QStringLiteral("unknown observation plan id: %1").arg(id);
		return false;
	}
	activePlanId_ = id;
	return true;
}

QString ObservationPlanStore::createPlan(const QString& name, const QString& description,
	QString& error)
{
	const QString trimmed = name.trimmed();
	if (trimmed.isEmpty())
	{
		error = QStringLiteral("plan name must not be empty");
		return QString();
	}
	ObservationPlan plan;
	plan.id = newId();
	plan.name = trimmed;
	plan.description = description.trimmed();
	plan.creationDate = ObservingPlannerCodec::nowListTimestamp();
	plan.lastEdit = plan.creationDate;
	plans_.append(plan);
	if (activePlanId_.isEmpty())
		activePlanId_ = plan.id;
	return plan.id;
}

bool ObservationPlanStore::updatePlan(const QString& id, const QString& name,
	const QString& description, QString& error)
{
	ObservationPlan* plan = findPlan(id);
	if (!plan)
	{
		error = QStringLiteral("unknown observation plan id: %1").arg(id);
		return false;
	}
	const QString trimmed = name.trimmed();
	if (trimmed.isEmpty())
	{
		error = QStringLiteral("plan name must not be empty");
		return false;
	}
	plan->name = trimmed;
	plan->description = description.trimmed();
	touch(*plan);
	return true;
}

bool ObservationPlanStore::deletePlan(const QString& id, QString& error)
{
	if (plans_.size() <= 1)
	{
		error = QStringLiteral("cannot delete the last observation plan");
		return false;
	}
	for (int i = 0; i < plans_.size(); ++i)
	{
		if (plans_.at(i).id != id)
			continue;
		plans_.removeAt(i);
		if (activePlanId_ == id)
			activePlanId_ = plans_.first().id;
		return true;
	}
	error = QStringLiteral("unknown observation plan id: %1").arg(id);
	return false;
}

bool ObservationPlanStore::addTarget(const QString& planId, const PlanTarget& target,
	QString& error)
{
	ObservationPlan* plan = findPlan(planId);
	if (!plan)
	{
		error = QStringLiteral("unknown observation plan id: %1").arg(planId);
		return false;
	}
	PlanTarget copy = target;
	if (copy.targetKey.isEmpty())
		copy.targetKey = observationIdentity(copy);
	if (copy.targetKey.endsWith(QLatin1Char('|')))
	{
		error = QStringLiteral("target has no designation or name");
		return false;
	}
	if (findTarget(planId, copy.targetKey))
	{
		error = QStringLiteral("target is already in the plan");
		return false;
	}
	if (copy.addedAt == 0)
		copy.addedAt = QDateTime::currentMSecsSinceEpoch();
	plan->targets.append(copy);
	touch(*plan);
	return true;
}

bool ObservationPlanStore::updateTarget(const QString& planId, const QString& targetKey,
	const PlanTarget& target, QString& error)
{
	ObservationPlan* plan = findPlan(planId);
	if (!plan)
	{
		error = QStringLiteral("unknown observation plan id: %1").arg(planId);
		return false;
	}
	for (int i = 0; i < plan->targets.size(); ++i)
	{
		if (plan->targets.at(i).targetKey != targetKey)
			continue;
		PlanTarget copy = target;
		copy.targetKey = targetKey;
		if (copy.addedAt == 0)
			copy.addedAt = plan->targets.at(i).addedAt;
		plan->targets[i] = copy;
		touch(*plan);
		return true;
	}
	error = QStringLiteral("target is not in the plan");
	return false;
}

bool ObservationPlanStore::removeTarget(const QString& planId, const QString& targetKey,
	QString& error)
{
	ObservationPlan* plan = findPlan(planId);
	if (!plan)
	{
		error = QStringLiteral("unknown observation plan id: %1").arg(planId);
		return false;
	}
	for (int i = 0; i < plan->targets.size(); ++i)
	{
		if (plan->targets.at(i).targetKey != targetKey)
			continue;
		plan->targets.removeAt(i);
		touch(*plan);
		return true;
	}
	error = QStringLiteral("target is not in the plan");
	return false;
}

const PlanTarget* ObservationPlanStore::findTarget(const QString& planId,
	const QString& targetKey) const
{
	const ObservationPlan* plan = findPlan(planId);
	if (!plan)
		return nullptr;
	for (const PlanTarget& target : plan->targets)
	{
		if (target.targetKey == targetKey)
			return &target;
	}
	return nullptr;
}

void ObservationPlanStore::touch(ObservationPlan& plan)
{
	plan.lastEdit = ObservingPlannerCodec::nowListTimestamp();
}
