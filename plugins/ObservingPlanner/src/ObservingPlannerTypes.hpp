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


#ifndef OBSERVINGPLANNERTYPES_HPP
#define OBSERVINGPLANNERTYPES_HPP

#include <QString>
#include <QVector>

//! One recorded observation. The fields mirror the official Stellarium
//! observing-list object schema; notes/timeMode are the only extensions.
struct ObservationEntry
{
	QString entryId;              // local UUID, never exported to .sol/.ol
	QString designation;
	QString name;
	QString nameI18n;
	QString type;                 // Stellarium object class, e.g. Star/Nebula/Planet
	QString objtype;              // localized object type description
	QString ra;                   // J2000 HMS at jd
	QString dec;                  // J2000 DMS at jd
	QString magnitude;
	QString constellation;
	double jd = 0.;               // UTC Julian Day; 0 = no recorded time
	QString locationLine;         // StelLocation::serializeToLine(), verbatim
	QString landscapeID;
	double fov = 0.;
	bool isVisibleMarker = false;
	QString notes;                // ohos extension
	QString timeMode = QStringLiteral("live"); // "live" or "simulated"; live omitted on export
	// 记录时刻的人造卫星 TLE（ohos.tle 扩展）；空表示非卫星或旧记录。
	QString tleLine1;
	QString tleLine2;
};

struct ObservationList
{
	QString id;                   // OLUD/UUID
	QString name;
	QString description;
	QString creationDate;
	QString lastEdit;
	QString sorting;
	QVector<ObservationEntry> entries;
};

struct PlanTarget
{
	QString targetKey;            // normalized identity, see observationIdentity()
	QString designation;
	QString name;
	QString nameI18n;
	QString type;
	QString objtype;
	QString catalogId;
	double magnitude = -999.;     // display-only catalog magnitude
	QString constellation;
	double raHours = 0.;          // only for custom/manual-coordinate targets
	double decDegrees = 0.;
	bool hasManualCoords = false;
	QString priority;             // high / medium / low
	QString plannedDate;          // optional YYYY-MM-DD
	QString notes;                // plan note
	qint64 addedAt = 0;           // internal ordering, never exported
};

struct ObservationPlan
{
	QString id;
	QString name;
	QString description;
	QString creationDate;
	QString lastEdit;
	QVector<PlanTarget> targets;
};

//! Derived observed state of a plan target across all observation lists.
struct PlanTargetSummary
{
	bool observed = false;
	int observationCount = 0;
	double latestJd = 0.;
	QString latestLocationLine;
	QString latestMagnitude;
	QString latestNotes;
	QString latestEntryId;
	QString latestListId;
	QString latestListName;
};

inline QString observationIdentity(const QString& type, const QString& designation)
{
	return type.trimmed().toLower() + QLatin1Char('|') + designation.trimmed().toLower();
}

inline QString observationIdentity(const ObservationEntry& entry)
{
	return observationIdentity(entry.type, entry.designation.isEmpty() ? entry.name : entry.designation);
}

inline QString observationIdentity(const PlanTarget& target)
{
	return observationIdentity(target.type, target.designation.isEmpty() ? target.name : target.designation);
}

#endif // OBSERVINGPLANNERTYPES_HPP
