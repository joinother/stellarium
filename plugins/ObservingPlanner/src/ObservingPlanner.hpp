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


#ifndef OBSERVINGPLANNER_HPP
#define OBSERVINGPLANNER_HPP

#include "ObservationLogStore.hpp"
#include "ObservationPlanStore.hpp"

#include <QJsonObject>
#include <QObject>
#include <QString>

#include "StelModule.hpp"
#include "StelPluginInterface.hpp"

class ObservingPlanner : public StelModule
{
	Q_OBJECT
public:
	ObservingPlanner();
	~ObservingPlanner() override;

	void init() override;
	double getCallOrder(StelModuleActionName actionName) const override;

	//! JSON command entry point used by the OHOS bridge and the CLI diagnostic.
	QJsonObject handleCommand(const QString& command, const QString& payload);

	ObservationPlanStore& planStore() { return planStore_; }
	ObservationLogStore& logStore() { return logStore_; }

private:
	bool ensureLoaded(QString& error);
	QJsonObject fail(const QString& error) const;
	QJsonObject planToClient(const ObservationPlan& plan) const;
	QJsonObject targetSummaryToJson(const PlanTarget& target) const;
	QJsonObject listSummaryToJson(const ObservationList& list) const;
	QJsonObject listToClient(const ObservationList& list) const;
	QJsonObject entryToClient(const ObservationEntry& entry) const;
	QJsonObject summaryToJson(const PlanTargetSummary& summary) const;

	ObservationPlanStore planStore_;
	ObservationLogStore logStore_;
	bool loaded_ = false;
	bool loadFailed_ = false;
	QString loadError_;
};

//! Qt plugin interface for the headless planner.
class ObservingPlannerStelPluginInterface : public QObject, public StelPluginInterface
{
	Q_OBJECT
	Q_PLUGIN_METADATA(IID StelPluginInterface_iid)
	Q_INTERFACES(StelPluginInterface)
public:
	StelModule* getStelModule() const override;
	StelPluginInfo getPluginInfo() const override;
	QObjectList getExtensionList() const override { return QObjectList(); }
};

#endif // OBSERVINGPLANNER_HPP
