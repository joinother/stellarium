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

#include "ObservationLogStore.hpp"

#include "ObservingPlannerCodec.hpp"
#include "ObservingPlannerIO.hpp"

#include <QJsonArray>
#include <QJsonObject>
#include <QSet>
#include <QUuid>

namespace
{
const QString kDefaultListName = QStringLiteral("我的观测记录");
constexpr int kStoreVersion = 1;

QString newId()
{
	return QUuid::createUuid().toString();
}
}

ObservationLogStore::ObservationLogStore(const QString& filePath)
	: filePath_(filePath)
{
}

void ObservationLogStore::ensureDefaultListExists()
{
	if (!lists_.isEmpty())
		return;
	ObservationList list;
	list.id = newId();
	list.name = kDefaultListName;
	list.description.clear();
	list.creationDate = ObservingPlannerCodec::nowListTimestamp();
	list.lastEdit = list.creationDate;
	lists_.append(list);
	defaultListId_ = list.id;
}

const ObservationList& ObservationLogStore::defaultList() const
{
	return lists_.first();
}

ObservationList* ObservationLogStore::ensureDefaultList()
{
	ensureDefaultListExists();
	ObservationList* list = findList(defaultListId_);
	if (!list)
	{
		defaultListId_ = lists_.first().id;
		list = &lists_.first();
	}
	return list;
}

bool ObservationLogStore::load(QString& error)
{
	error.clear();
	if (filePath_.isEmpty())
	{
		error = QStringLiteral("observation log store has no file path");
		return false;
	}
	QJsonDocument document;
	bool missing = false;
	if (!ObservingPlannerIO::readJson(filePath_, document, missing, error))
		return false;
	if (missing)
	{
		lists_.clear();
		defaultListId_.clear();
		ensureDefaultListExists();
		return true;
	}
	return fromJson(document.object(), error);
}

bool ObservationLogStore::save(QString& error)
{
	ensureDefaultListExists();
	return ObservingPlannerIO::writeJson(filePath_, QJsonDocument(toJson()),
		QStringLiteral("observation-lists"), error);
}

QJsonObject ObservationLogStore::toJson() const
{
	QJsonArray lists;
	for (const ObservationList& list : lists_)
	{
		QJsonObject object = ObservingPlannerCodec::listToJson(list, true);
		object.insert(QStringLiteral("id"), list.id);
		lists.append(object);
	}
	QJsonObject root;
	root.insert(QStringLiteral("version"), kStoreVersion);
	root.insert(QStringLiteral("defaultListId"), defaultListId_);
	root.insert(QStringLiteral("lists"), lists);
	return root;
}

bool ObservationLogStore::fromJson(const QJsonObject& root, QString& error)
{
	error.clear();
	lists_.clear();
	defaultListId_ = root.value(QStringLiteral("defaultListId")).toString();

	const QJsonValue listsValue = root.value(QStringLiteral("lists"));
	if (listsValue.isUndefined() || listsValue.isNull())
	{
		ensureDefaultListExists();
		return true;
	}
	if (!listsValue.isArray())
	{
		error = QStringLiteral("observation-lists.json: 'lists' is not an array");
		return false;
	}
	const QJsonArray array = listsValue.toArray();
	for (const QJsonValue& value : array)
	{
		if (!value.isObject())
			continue;
		const QJsonObject object = value.toObject();
		const QString id = object.value(QStringLiteral("id")).toString();
		ObservationList list;
		QString listError;
		if (!ObservingPlannerCodec::listFromJson(object, id, list, listError))
		{
			error = listError;
			return false;
		}
		if (findList(list.id))
		{
			qWarning() << "[ObservingPlanner] duplicate observation list id" << list.id;
			continue;
		}
		QSet<QString> entryIds;
		for (ObservationEntry& entry : list.entries)
		{
			if (entry.entryId.isEmpty() || entryIds.contains(entry.entryId))
				entry.entryId = newId();
			entryIds.insert(entry.entryId);
		}
		lists_.append(list);
	}
	ensureDefaultListExists();
	if (!findList(defaultListId_))
		defaultListId_ = lists_.first().id;
	return true;
}

const ObservationList* ObservationLogStore::findList(const QString& id) const
{
	for (const ObservationList& list : lists_)
	{
		if (list.id == id)
			return &list;
	}
	return nullptr;
}

ObservationList* ObservationLogStore::findList(const QString& id)
{
	for (ObservationList& list : lists_)
	{
		if (list.id == id)
			return &list;
	}
	return nullptr;
}

const ObservationList* ObservationLogStore::findListByName(const QString& name) const
{
	for (const ObservationList& list : lists_)
	{
		if (list.name == name)
			return &list;
	}
	return nullptr;
}

ObservationList* ObservationLogStore::findListByName(const QString& name)
{
	for (ObservationList& list : lists_)
	{
		if (list.name == name)
			return &list;
	}
	return nullptr;
}

bool ObservationLogStore::setDefaultListId(const QString& id, QString& error)
{
	if (!findList(id))
	{
		error = QStringLiteral("unknown observation list id: %1").arg(id);
		return false;
	}
	defaultListId_ = id;
	return true;
}

QString ObservationLogStore::createList(const QString& name, const QString& description,
	QString& error)
{
	const QString trimmed = name.trimmed();
	if (trimmed.isEmpty())
	{
		error = QStringLiteral("list name must not be empty");
		return QString();
	}
	ObservationList list;
	list.id = newId();
	list.name = trimmed;
	list.description = description.trimmed();
	list.creationDate = ObservingPlannerCodec::nowListTimestamp();
	list.lastEdit = list.creationDate;
	lists_.append(list);
	return list.id;
}

bool ObservationLogStore::updateList(const QString& id, const QString& name,
	const QString& description, QString& error)
{
	ObservationList* list = findList(id);
	if (!list)
	{
		error = QStringLiteral("unknown observation list id: %1").arg(id);
		return false;
	}
	const QString trimmed = name.trimmed();
	if (trimmed.isEmpty())
	{
		error = QStringLiteral("list name must not be empty");
		return false;
	}
	list->name = trimmed;
	list->description = description.trimmed();
	touch(*list);
	return true;
}

bool ObservationLogStore::deleteList(const QString& id, QString& error)
{
	if (lists_.size() <= 1)
	{
		error = QStringLiteral("cannot delete the last observation list");
		return false;
	}
	for (int i = 0; i < lists_.size(); ++i)
	{
		if (lists_.at(i).id != id)
			continue;
		lists_.removeAt(i);
		if (defaultListId_ == id)
			defaultListId_ = lists_.first().id;
		return true;
	}
	error = QStringLiteral("unknown observation list id: %1").arg(id);
	return false;
}

bool ObservationLogStore::replaceList(const ObservationList& list, QString& error)
{
	if (list.id.isEmpty())
	{
		error = QStringLiteral("cannot replace a list without an id");
		return false;
	}
	for (int i = 0; i < lists_.size(); ++i)
	{
		if (lists_.at(i).id != list.id)
			continue;
		lists_[i] = list;
		if (defaultListId_.isEmpty())
			defaultListId_ = list.id;
		return true;
	}
	lists_.append(list);
	if (defaultListId_.isEmpty())
		defaultListId_ = list.id;
	return true;
}

bool ObservationLogStore::addList(const ObservationList& list, QString& error)
{
	if (list.id.isEmpty())
	{
		error = QStringLiteral("cannot add a list without an id");
		return false;
	}
	if (findList(list.id))
	{
		error = QStringLiteral("observation list id already exists: %1").arg(list.id);
		return false;
	}
	lists_.append(list);
	if (defaultListId_.isEmpty())
		defaultListId_ = list.id;
	return true;
}

QString ObservationLogStore::uniqueListName(const QString& base) const
{
	const QString trimmed = base.trimmed().isEmpty() ? QStringLiteral("Observing list") : base.trimmed();
	QString candidate = trimmed;
	int suffix = 2;
	while (true)
	{
		bool taken = false;
		for (const ObservationList& list : lists_)
		{
			if (list.name.compare(candidate, Qt::CaseInsensitive) == 0)
			{
				taken = true;
				break;
			}
		}
		if (!taken)
			return candidate;
		candidate = QStringLiteral("%1 (%2)").arg(trimmed).arg(suffix++);
	}
}

bool ObservationLogStore::appendEntry(const QString& listId, const ObservationEntry& entry,
	QString& error)
{
	ObservationList* list = findList(listId);
	if (!list)
	{
		error = QStringLiteral("unknown observation list id: %1").arg(listId);
		return false;
	}
	ObservationEntry copy = entry;
	bool duplicateId = copy.entryId.isEmpty();
	for (const ObservationEntry& existing : list->entries)
	{
		if (existing.entryId == copy.entryId)
		{
			duplicateId = true;
			break;
		}
	}
	if (duplicateId)
		copy.entryId = newId();
	list->entries.append(copy);
	touch(*list);
	return true;
}

bool ObservationLogStore::updateEntry(const QString& listId, const QString& entryId,
	const ObservationEntry& entry, QString& error)
{
	ObservationList* list = findList(listId);
	if (!list)
	{
		error = QStringLiteral("unknown observation list id: %1").arg(listId);
		return false;
	}
	for (int i = 0; i < list->entries.size(); ++i)
	{
		if (list->entries.at(i).entryId != entryId)
			continue;
		ObservationEntry copy = entry;
		copy.entryId = entryId;
		list->entries[i] = copy;
		touch(*list);
		return true;
	}
	error = QStringLiteral("unknown observation entry id: %1").arg(entryId);
	return false;
}

bool ObservationLogStore::deleteEntry(const QString& listId, const QString& entryId,
	QString& error)
{
	ObservationList* list = findList(listId);
	if (!list)
	{
		error = QStringLiteral("unknown observation list id: %1").arg(listId);
		return false;
	}
	for (int i = 0; i < list->entries.size(); ++i)
	{
		if (list->entries.at(i).entryId != entryId)
			continue;
		list->entries.removeAt(i);
		touch(*list);
		return true;
	}
	error = QStringLiteral("unknown observation entry id: %1").arg(entryId);
	return false;
}

PlanTargetSummary ObservationLogStore::summarizeTarget(const QString& targetKey) const
{
	PlanTargetSummary summary;
	if (targetKey.isEmpty())
		return summary;

	bool hasLatest = false;
	double bestJd = 0.;
	for (const ObservationList& list : lists_)
	{
		for (const ObservationEntry& entry : list.entries)
		{
			if (observationIdentity(entry) != targetKey)
				continue;
			++summary.observationCount;
			summary.observed = true;
			const bool newer = !hasLatest || entry.jd > bestJd;
			if (!newer)
				continue;
			hasLatest = true;
			bestJd = entry.jd;
			summary.latestJd = entry.jd;
			summary.latestLocationLine = entry.locationLine;
			summary.latestMagnitude = entry.magnitude;
			summary.latestNotes = entry.notes;
			summary.latestEntryId = entry.entryId;
			summary.latestListId = list.id;
			summary.latestListName = list.name;
		}
	}
	return summary;
}

int ObservationLogStore::entryCount() const
{
	int count = 0;
	for (const ObservationList& list : lists_)
		count += list.entries.size();
	return count;
}

void ObservationLogStore::touch(ObservationList& list)
{
	list.lastEdit = ObservingPlannerCodec::nowListTimestamp();
}
