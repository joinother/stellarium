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


#ifndef OBSERVATIONPLANSTORE_HPP
#define OBSERVATIONPLANSTORE_HPP

#include "ObservingPlannerTypes.hpp"

#include <QJsonObject>
#include <QString>
#include <QVector>

//! Holds multiple observation plans; exactly one is active.
class ObservationPlanStore
{
public:
	explicit ObservationPlanStore(const QString& filePath = QString());

	void setFilePath(const QString& filePath) { filePath_ = filePath; }
	QString filePath() const { return filePath_; }

	bool load(QString& error);
	bool save(QString& error);

	const QVector<ObservationPlan>& plans() const { return plans_; }
	QString activePlanId() const { return activePlanId_; }
	bool setActivePlan(const QString& id, QString& error);

	const ObservationPlan* findPlan(const QString& id) const;
	ObservationPlan* findPlan(const QString& id);
	ObservationPlan* activePlan();

	QString createPlan(const QString& name, const QString& description, QString& error);
	bool updatePlan(const QString& id, const QString& name, const QString& description,
		QString& error);
	bool deletePlan(const QString& id, QString& error);

	//! Add a target; returns false if the normalized target key already exists.
	bool addTarget(const QString& planId, const PlanTarget& target, QString& error);
	bool updateTarget(const QString& planId, const QString& targetKey, const PlanTarget& target,
		QString& error);
	bool removeTarget(const QString& planId, const QString& targetKey, QString& error);
	const PlanTarget* findTarget(const QString& planId, const QString& targetKey) const;

	QJsonObject toJson() const;
	bool fromJson(const QJsonObject& root, QString& error);

private:
	void ensureDefaultPlanExists();
	void touch(ObservationPlan& plan);

	QString filePath_;
	QString activePlanId_;
	QVector<ObservationPlan> plans_;
};

#endif // OBSERVATIONPLANSTORE_HPP
