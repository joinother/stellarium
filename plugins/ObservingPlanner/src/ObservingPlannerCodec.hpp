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


#ifndef OBSERVINGPLANNERCODEC_HPP
#define OBSERVINGPLANNERCODEC_HPP

#include "ObservingPlannerTypes.hpp"

#include <QByteArray>
#include <QJsonObject>
#include <QString>
#include <QVector>

namespace ObservingPlannerCodec
{
//! Parse a .sol, .ol or legacy observing-list JSON document.
//! Preserves list metadata, entry order and duplicate designations.
bool readDocument(const QByteArray& data, QVector<ObservationList>& lists,
	QString& defaultListId, QString& error);

//! Serialize one list as the single-list .sol payload.
QByteArray writeSol(const ObservationList& list, QString& error);

//! Serialize all lists as the complete .ol payload.
QByteArray writeOl(const QVector<ObservationList>& lists, const QString& defaultListId,
	QString& error);

//! Build/read the official observing-list object. entryId is intentionally not exported.
QJsonObject entryToJson(const ObservationEntry& entry);
bool entryFromJson(const QJsonObject& object, ObservationEntry& entry, QString& error);

//! JSON persistence helpers shared by the stores.
QJsonObject listToJson(const ObservationList& list, bool includeEntryIds);
bool listFromJson(const QJsonObject& object, const QString& id, ObservationList& list,
	QString& error);

QString nowListTimestamp();
}

#endif // OBSERVINGPLANNERCODEC_HPP
