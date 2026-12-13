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


#include "ObservingPlannerCodec.hpp"

#include <QDateTime>
#include <QDebug>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QUuid>

namespace
{
constexpr int kSchemaVersion = 2;
const QString kShortName = QStringLiteral("Observing list for Stellarium");
const QString kVersion = QStringLiteral("2.1");

QString newId()
{
	return QUuid::createUuid().toString();
}

QString jsonToString(const QJsonValue& value)
{
	if (value.isString())
		return value.toString();
	if (value.isDouble())
		return QString::number(value.toDouble(), 'g', 15);
	if (value.isBool())
		return value.toBool() ? QStringLiteral("true") : QStringLiteral("false");
	return QString();
}

double jsonToDouble(const QJsonValue& value, double fallback = 0.)
{
	if (value.isDouble())
		return value.toDouble();
	if (value.isString())
	{
		bool ok = false;
		const double parsed = value.toString().toDouble(&ok);
		return ok ? parsed : fallback;
	}
	if (value.isBool())
		return value.toBool() ? 1. : 0.;
	return fallback;
}

bool jsonToBool(const QJsonValue& value, bool fallback = false)
{
	if (value.isBool())
		return value.toBool();
	if (value.isDouble())
		return value.toDouble() != 0.;
	if (value.isString())
	{
		const QString text = value.toString().trimmed().toLower();
		if (text == QLatin1String("true") || text == QLatin1String("1") || text == QLatin1String("yes"))
			return true;
		if (text == QLatin1String("false") || text == QLatin1String("0") || text == QLatin1String("no"))
			return false;
	}
	return fallback;
}

QString normalizedTimeMode(const QString& value)
{
	return value.trimmed().compare(QLatin1String("simulated"), Qt::CaseInsensitive) == 0
		? QStringLiteral("simulated") : QStringLiteral("live");
}

QString listNameFrom(const QJsonObject& object)
{
	const QString name = object.value(QStringLiteral("name")).toString().trimmed();
	return name.isEmpty() ? QStringLiteral("Observing list") : name;
}

bool parseObjectEntry(const QJsonObject& object, ObservationEntry& entry, QString& error)
{
	entry = ObservationEntry();
	entry.entryId = object.value(QStringLiteral("entryId")).toString();
	if (entry.entryId.isEmpty())
		entry.entryId = newId();
	entry.designation = jsonToString(object.value(QStringLiteral("designation")));
	entry.name = jsonToString(object.value(QStringLiteral("name")));
	entry.nameI18n = jsonToString(object.value(QStringLiteral("nameI18n")));
	entry.type = jsonToString(object.value(QStringLiteral("type")));
	entry.objtype = jsonToString(object.value(QStringLiteral("objtype")));
	entry.ra = jsonToString(object.value(QStringLiteral("ra")));
	entry.dec = jsonToString(object.value(QStringLiteral("dec")));
	entry.magnitude = jsonToString(object.value(QStringLiteral("magnitude")));
	entry.constellation = jsonToString(object.value(QStringLiteral("constellation")));
	entry.jd = jsonToDouble(object.value(QStringLiteral("jd")));
	entry.locationLine = jsonToString(object.value(QStringLiteral("location")));
	entry.landscapeID = jsonToString(object.value(QStringLiteral("landscapeID")));
	entry.fov = jsonToDouble(object.value(QStringLiteral("fov")));
	entry.isVisibleMarker = jsonToBool(object.value(QStringLiteral("isVisibleMarker")));

	const QJsonValue ohosValue = object.value(QStringLiteral("ohos"));
	if (ohosValue.isObject())
	{
		const QJsonObject ohos = ohosValue.toObject();
		entry.notes = jsonToString(ohos.value(QStringLiteral("notes")));
		entry.timeMode = normalizedTimeMode(jsonToString(ohos.value(QStringLiteral("timeMode"))));
		const QJsonValue tleValue = ohos.value(QStringLiteral("tle"));
		if (tleValue.isObject())
		{
			const QJsonObject tle = tleValue.toObject();
			entry.tleLine1 = jsonToString(tle.value(QStringLiteral("line1"))).trimmed();
			entry.tleLine2 = jsonToString(tle.value(QStringLiteral("line2"))).trimmed();
			if (entry.tleLine1.isEmpty() || entry.tleLine2.isEmpty())
			{
				entry.tleLine1.clear();
				entry.tleLine2.clear();
			}
		}
	}
	else
	{
		// Older OHOS payloads wrote these as top-level fields; accept them on import
		// but only ever export the documented "ohos" object.
		entry.notes = jsonToString(object.value(QStringLiteral("notes")));
		entry.timeMode = normalizedTimeMode(jsonToString(object.value(QStringLiteral("timeMode"))));
	}

	if (entry.designation.isEmpty() && entry.name.isEmpty())
	{
		error = QStringLiteral("observing-list entry has neither designation nor name");
		return false;
	}
	if (entry.designation.isEmpty())
		entry.designation = entry.name;
	if (entry.name.isEmpty())
		entry.name = entry.designation;
	return true;
}

QJsonObject ohosExtension(const ObservationEntry& entry)
{
	QJsonObject ohos;
	if (!entry.notes.isEmpty())
		ohos.insert(QStringLiteral("notes"), entry.notes);
	if (normalizedTimeMode(entry.timeMode) == QLatin1String("simulated"))
		ohos.insert(QStringLiteral("timeMode"), QStringLiteral("simulated"));
	if (!entry.tleLine1.isEmpty() && !entry.tleLine2.isEmpty())
	{
		QJsonObject tle;
		tle.insert(QStringLiteral("line1"), entry.tleLine1);
		tle.insert(QStringLiteral("line2"), entry.tleLine2);
		ohos.insert(QStringLiteral("tle"), tle);
	}
	return ohos;
}

bool readObservingLists(const QJsonObject& root, QVector<ObservationList>& lists,
	QString& defaultListId, QString& error)
{
	const QJsonValue listsValue = root.value(QStringLiteral("observingLists"));
	if (!listsValue.isObject())
	{
		error = QStringLiteral("observingLists is missing or not an object");
		return false;
	}
	const QJsonObject listsObject = listsValue.toObject();
	if (listsObject.isEmpty())
	{
		error = QStringLiteral("observingLists is empty");
		return false;
	}

	const QStringList ids = listsObject.keys();
	for (const QString& id : ids)
	{
		const QJsonValue listValue = listsObject.value(id);
		if (!listValue.isObject())
		{
			qWarning() << "[ObservingPlanner] skipping non-object list" << id;
			continue;
		}
		ObservationList list;
		if (!ObservingPlannerCodec::listFromJson(listValue.toObject(), id, list, error))
			return false;
		lists.append(list);
	}
	if (lists.isEmpty())
	{
		error = QStringLiteral("observingLists contains no valid lists");
		return false;
	}

	defaultListId = root.value(QStringLiteral("defaultListOlud")).toString();
	return true;
}

bool readLegacyBookmarks(const QJsonObject& root, QVector<ObservationList>& lists,
	QString& error)
{
	const QJsonValue bookmarksValue = root.value(QStringLiteral("bookmarks"));
	if (!bookmarksValue.isObject())
	{
		error = QStringLiteral("file does not contain observingLists or legacy bookmarks");
		return false;
	}
	const QJsonObject bookmarks = bookmarksValue.toObject();
	if (bookmarks.isEmpty())
	{
		error = QStringLiteral("legacy bookmarks object is empty");
		return false;
	}

	ObservationList list;
	list.id = newId();
	list.name = QStringLiteral("bookmarks list");
	list.description = QStringLiteral("Bookmarks of previous Stellarium version.");
	list.creationDate = ObservingPlannerCodec::nowListTimestamp();
	list.lastEdit = list.creationDate;
	list.sorting = QStringLiteral("name");

	for (auto it = bookmarks.constBegin(); it != bookmarks.constEnd(); ++it)
	{
		if (!it.value().isObject())
			continue;
		const QJsonObject bookmark = it.value().toObject();
		ObservationEntry entry;
		entry.entryId = newId();
		entry.name = jsonToString(bookmark.value(QStringLiteral("name")));
		entry.designation = entry.name;
		entry.nameI18n = jsonToString(bookmark.value(QStringLiteral("nameI18n")));
		entry.type = jsonToString(bookmark.value(QStringLiteral("type")));
		entry.objtype = jsonToString(bookmark.value(QStringLiteral("objtype")));
		entry.ra = jsonToString(bookmark.value(QStringLiteral("ra")));
		entry.dec = jsonToString(bookmark.value(QStringLiteral("dec")));
		entry.magnitude = jsonToString(bookmark.value(QStringLiteral("magnitude")));
		entry.constellation = jsonToString(bookmark.value(QStringLiteral("constellation")));
		entry.jd = jsonToDouble(bookmark.value(QStringLiteral("jd")));
		entry.locationLine = jsonToString(bookmark.value(QStringLiteral("location")));
		entry.landscapeID = jsonToString(bookmark.value(QStringLiteral("landscapeID")));
		entry.fov = jsonToDouble(bookmark.value(QStringLiteral("fov")));
		entry.isVisibleMarker = jsonToBool(bookmark.value(QStringLiteral("isVisibleMarker")));
		if (entry.designation.isEmpty())
			continue;
		list.entries.append(entry);
	}
	if (list.entries.isEmpty())
	{
		error = QStringLiteral("legacy bookmarks contains no valid entries");
		return false;
	}
	lists.append(list);
	return true;
}
}

namespace ObservingPlannerCodec
{
QString nowListTimestamp()
{
	return QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
}

QJsonObject entryToJson(const ObservationEntry& entry)
{
	QJsonObject object;
	object.insert(QStringLiteral("designation"), entry.designation);
	object.insert(QStringLiteral("name"), entry.name);
	object.insert(QStringLiteral("nameI18n"), entry.nameI18n);
	object.insert(QStringLiteral("type"), entry.type);
	object.insert(QStringLiteral("objtype"), entry.objtype);
	object.insert(QStringLiteral("ra"), entry.ra);
	object.insert(QStringLiteral("dec"), entry.dec);
	object.insert(QStringLiteral("magnitude"), entry.magnitude);
	object.insert(QStringLiteral("constellation"), entry.constellation);
	object.insert(QStringLiteral("jd"), entry.jd);
	object.insert(QStringLiteral("location"), entry.locationLine);
	object.insert(QStringLiteral("landscapeID"), entry.landscapeID);
	object.insert(QStringLiteral("fov"), entry.fov > 1.e-6 ? entry.fov : 0.);
	object.insert(QStringLiteral("isVisibleMarker"), entry.isVisibleMarker);

	const QJsonObject ohos = ohosExtension(entry);
	if (!ohos.isEmpty())
		object.insert(QStringLiteral("ohos"), ohos);
	return object;
}

bool entryFromJson(const QJsonObject& object, ObservationEntry& entry, QString& error)
{
	return parseObjectEntry(object, entry, error);
}

QJsonObject listToJson(const ObservationList& list, bool includeEntryIds)
{
	QJsonObject object;
	object.insert(QStringLiteral("creation date"), list.creationDate);
	object.insert(QStringLiteral("description"), list.description);
	object.insert(QStringLiteral("last edit"), list.lastEdit);
	object.insert(QStringLiteral("name"), list.name);
	object.insert(QStringLiteral("sorting"), list.sorting);

	QJsonArray objects;
	for (const ObservationEntry& entry : list.entries)
	{
		QJsonObject entryObject = entryToJson(entry);
		if (includeEntryIds && !entry.entryId.isEmpty())
			entryObject.insert(QStringLiteral("entryId"), entry.entryId);
		objects.append(entryObject);
	}
	object.insert(QStringLiteral("objects"), objects);
	return object;
}

bool listFromJson(const QJsonObject& object, const QString& id, ObservationList& list,
	QString& error)
{
	list = ObservationList();
	list.id = id.isEmpty() ? newId() : id;
	list.name = listNameFrom(object);
	list.description = object.value(QStringLiteral("description")).toString();
	list.creationDate = object.value(QStringLiteral("creation date")).toString();
	list.lastEdit = object.value(QStringLiteral("last edit")).toString();
	if (list.lastEdit.isEmpty())
		list.lastEdit = list.creationDate;
	list.sorting = object.value(QStringLiteral("sorting")).toString();

	const QJsonValue objectsValue = object.value(QStringLiteral("objects"));
	if (objectsValue.isUndefined() || objectsValue.isNull())
		return true;
	if (!objectsValue.isArray())
	{
		error = QStringLiteral("list '%1' has non-array objects").arg(list.name);
		return false;
	}
	const QJsonArray objects = objectsValue.toArray();
	for (const QJsonValue& objectValue : objects)
	{
		if (!objectValue.isObject())
		{
			qWarning() << "[ObservingPlanner] skipping non-object entry in list" << list.name;
			continue;
		}
		ObservationEntry entry;
		QString entryError;
		if (!parseObjectEntry(objectValue.toObject(), entry, entryError))
		{
			qWarning() << "[ObservingPlanner] skipping invalid entry in list" << list.name << ":" << entryError;
			continue;
		}
		list.entries.append(entry);
	}
	return true;
}

QByteArray writeSol(const ObservationList& list, QString& error)
{
	ObservationList copy = list;
	if (copy.id.isEmpty())
		copy.id = newId();
	if (copy.creationDate.isEmpty())
		copy.creationDate = nowListTimestamp();
	if (copy.lastEdit.isEmpty())
		copy.lastEdit = copy.creationDate;

	QJsonObject lists;
	lists.insert(copy.id, listToJson(copy, false));

	QJsonObject root;
	root.insert(QStringLiteral("defaultListOlud"), QString());
	root.insert(QStringLiteral("observingLists"), lists);
	root.insert(QStringLiteral("shortName"), kShortName);
	root.insert(QStringLiteral("version"), kVersion);

	const QJsonDocument document(root);
	if (document.isEmpty())
	{
		error = QStringLiteral("failed to serialize observing list");
		return QByteArray();
	}
	return document.toJson(QJsonDocument::Indented);
}

QByteArray writeOl(const QVector<ObservationList>& lists, const QString& defaultListId,
	QString& error)
{
	if (lists.isEmpty())
	{
		error = QStringLiteral("no observing lists to export");
		return QByteArray();
	}

	QJsonObject listsObject;
	QString firstId;
	QString effectiveDefault = defaultListId;
	bool defaultFound = false;
	for (const ObservationList& value : lists)
	{
		ObservationList copy = value;
		if (copy.id.isEmpty())
			copy.id = newId();
		if (copy.creationDate.isEmpty())
			copy.creationDate = nowListTimestamp();
		if (copy.lastEdit.isEmpty())
			copy.lastEdit = copy.creationDate;
		if (firstId.isEmpty())
			firstId = copy.id;
		if (copy.id == effectiveDefault)
			defaultFound = true;
		listsObject.insert(copy.id, listToJson(copy, false));
	}
	if (!defaultFound)
		effectiveDefault = firstId;

	QJsonObject root;
	root.insert(QStringLiteral("defaultListOlud"), effectiveDefault);
	root.insert(QStringLiteral("observingLists"), listsObject);
	root.insert(QStringLiteral("shortName"), kShortName);
	root.insert(QStringLiteral("version"), kVersion);

	const QJsonDocument document(root);
	if (document.isEmpty())
	{
		error = QStringLiteral("failed to serialize observing lists");
		return QByteArray();
	}
	return document.toJson(QJsonDocument::Indented);
}

bool readDocument(const QByteArray& data, QVector<ObservationList>& lists,
	QString& defaultListId, QString& error)
{
	lists.clear();
	defaultListId.clear();
	error.clear();

	QJsonParseError parseError;
	const QJsonDocument document = QJsonDocument::fromJson(data, &parseError);
	if (document.isNull() || !document.isObject())
	{
		error = QStringLiteral("invalid JSON: %1").arg(parseError.errorString());
		return false;
	}

	QJsonObject root = document.object();
	// Existing OHOS export files wrap the desktop payload in "stellariumCompatible".
	const QJsonValue compatible = root.value(QStringLiteral("stellariumCompatible"));
	if (compatible.isObject())
		root = compatible.toObject();

	QVector<ObservationList> parsed;
	if (root.contains(QStringLiteral("observingLists")))
	{
		if (!readObservingLists(root, parsed, defaultListId, error))
			return false;
	}
	else if (!readLegacyBookmarks(root, parsed, error))
	{
		return false;
	}

	lists = parsed;
	return true;
}
}
