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


#include "ObservingPlannerIO.hpp"

#include "StelFileMgr.hpp"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonParseError>
#include <QSaveFile>

namespace
{
constexpr int kMaxBackups = 20;

bool ensureParentDir(const QString& path, QString& error)
{
	const QFileInfo info(path);
	QDir dir = info.dir();
	if (dir.exists())
		return true;
	if (!QDir().mkpath(dir.absolutePath()))
	{
		error = QStringLiteral("cannot create directory %1").arg(dir.absolutePath());
		return false;
	}
	return true;
}

QString backupName(const QString& backupPrefix)
{
	return backupPrefix + QLatin1Char('-') +
		QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")) +
		QStringLiteral(".json");
}

void pruneBackups(const QDir& dir, const QString& backupPrefix)
{
	QStringList filters;
	filters << backupPrefix + QStringLiteral("-*.json");
	const QStringList names = dir.entryList(filters, QDir::Files, QDir::Name);
	for (int i = 0; i < names.size() - kMaxBackups; ++i)
		QFile::remove(dir.filePath(names.at(i)));
}
}

namespace ObservingPlannerIO
{
QString storeDir()
{
	return StelFileMgr::getUserDir() + QStringLiteral("/observing-planner");
}

bool readJson(const QString& path, QJsonDocument& document, bool& missing, QString& error)
{
	document = QJsonDocument();
	missing = false;
	QFile file(path);
	if (!file.exists())
	{
		missing = true;
		return true;
	}
	if (!file.open(QIODevice::ReadOnly))
	{
		error = QStringLiteral("cannot open %1").arg(QDir::toNativeSeparators(path));
		return false;
	}
	QJsonParseError parseError;
	document = QJsonDocument::fromJson(file.readAll(), &parseError);
	if (parseError.error != QJsonParseError::NoError)
	{
		error = QStringLiteral("invalid JSON in %1 at offset %2: %3")
			.arg(QDir::toNativeSeparators(path))
			.arg(parseError.offset)
			.arg(parseError.errorString());
		return false;
	}
	if (!document.isObject())
	{
		error = QStringLiteral("%1 does not contain a JSON object").arg(QDir::toNativeSeparators(path));
		return false;
	}
	return true;
}

bool backupExisting(const QString& path, const QString& backupPrefix, QString& error)
{
	if (!QFile::exists(path))
		return true;
	const QFileInfo info(path);
	QDir backupDir(info.dir().filePath(QStringLiteral("backups")));
	if (!backupDir.exists() && !QDir().mkpath(backupDir.absolutePath()))
	{
		error = QStringLiteral("cannot create backup directory %1").arg(backupDir.absolutePath());
		return false;
	}
	const QString target = backupDir.filePath(backupName(backupPrefix));
	QFile source(path);
	if (!source.open(QIODevice::ReadOnly))
	{
		error = QStringLiteral("cannot read %1 for backup").arg(QDir::toNativeSeparators(path));
		return false;
	}
	const QByteArray data = source.readAll();
	source.close();
	QFile backup(target);
	if (!backup.open(QIODevice::WriteOnly) || backup.write(data) != data.size())
	{
		error = QStringLiteral("cannot write backup %1").arg(QDir::toNativeSeparators(target));
		return false;
	}
	backup.close();
	pruneBackups(backupDir, backupPrefix);
	return true;
}

bool backupData(const QString& backupPrefix, const QByteArray& data, QString& backupPath,
	QString& error)
{
	backupPath.clear();
	const QString root = storeDir();
	QDir backupDir(root + QStringLiteral("/backups"));
	if (!backupDir.exists() && !QDir().mkpath(backupDir.absolutePath()))
	{
		error = QStringLiteral("cannot create backup directory %1").arg(backupDir.absolutePath());
		return false;
	}
	backupPath = backupDir.filePath(backupName(backupPrefix));
	QFile file(backupPath);
	if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size())
	{
		error = QStringLiteral("cannot write backup %1").arg(QDir::toNativeSeparators(backupPath));
		return false;
	}
	file.close();
	pruneBackups(backupDir, backupPrefix);
	return true;
}

bool writeJson(const QString& path, const QJsonDocument& document, const QString& backupPrefix,
	QString& error)
{
	if (!ensureParentDir(path, error))
		return false;
	if (!backupExisting(path, backupPrefix, error))
		return false;

	QSaveFile file(path);
	if (!file.open(QIODevice::WriteOnly))
	{
		error = QStringLiteral("cannot open %1 for writing").arg(QDir::toNativeSeparators(path));
		return false;
	}
	const QByteArray data = document.toJson(QJsonDocument::Indented);
	if (file.write(data) != data.size())
	{
		error = QStringLiteral("short write to %1").arg(QDir::toNativeSeparators(path));
		file.cancelWriting();
		return false;
	}
	if (!file.commit())
	{
		error = QStringLiteral("cannot commit %1").arg(QDir::toNativeSeparators(path));
		return false;
	}
	return true;
}
}
