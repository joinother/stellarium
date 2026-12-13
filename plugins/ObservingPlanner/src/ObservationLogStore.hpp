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


#ifndef OBSERVATIONLOGSTORE_HPP
#define OBSERVATIONLOGSTORE_HPP

#include "ObservingPlannerTypes.hpp"

#include <QJsonDocument>
#include <QString>
#include <QVector>

//! Holds observation lists and their repeated observation entries.
//! Entries are never deduplicated: the same target may be observed many times.
class ObservationLogStore
{
public:
	explicit ObservationLogStore(const QString& filePath = QString());

	void setFilePath(const QString& filePath) { filePath_ = filePath; }
	QString filePath() const { return filePath_; }

	bool load(QString& error);
	bool save(QString& error);

	const QVector<ObservationList>& lists() const { return lists_; }
	QString defaultListId() const { return defaultListId_; }
	bool setDefaultListId(const QString& id, QString& error);

	const ObservationList* findList(const QString& id) const;
	ObservationList* findList(const QString& id);
	const ObservationList* findListByName(const QString& name) const;
	ObservationList* findListByName(const QString& name);
	ObservationList* ensureDefaultList();
	const ObservationList& defaultList() const;

	//! Create a list and return its generated id, or an empty string on error.
	QString createList(const QString& name, const QString& description, QString& error);
	bool updateList(const QString& id, const QString& name, const QString& description,
		QString& error);
	bool deleteList(const QString& id, QString& error);
	bool replaceList(const ObservationList& list, QString& error);
	bool addList(const ObservationList& list, QString& error);
	QString uniqueListName(const QString& base) const;

	bool appendEntry(const QString& listId, const ObservationEntry& entry, QString& error);
	bool updateEntry(const QString& listId, const QString& entryId, const ObservationEntry& entry,
		QString& error);
	bool deleteEntry(const QString& listId, const QString& entryId, QString& error);

	//! Derived "observed" state used by plan targets across every list.
	PlanTargetSummary summarizeTarget(const QString& targetKey) const;

	int entryCount() const;

	QJsonObject toJson() const;
	bool fromJson(const QJsonObject& root, QString& error);

private:
	void ensureDefaultListExists();
	void touch(ObservationList& list);

	QString filePath_;
	QString defaultListId_;
	QVector<ObservationList> lists_;
};

#endif // OBSERVATIONLOGSTORE_HPP
