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


#ifndef OBSERVINGPLANNERIO_HPP
#define OBSERVINGPLANNERIO_HPP

#include <QJsonDocument>
#include <QString>

namespace ObservingPlannerIO
{
//! <user data>/observing-planner
QString storeDir();

//! Read and parse a JSON file. A missing file is reported through @p missing,
//! not as an error.
bool readJson(const QString& path, QJsonDocument& document, bool& missing, QString& error);

//! Atomically write JSON, keeping a timestamped backup of the previous file.
bool writeJson(const QString& path, const QJsonDocument& document, const QString& backupPrefix,
	QString& error);

//! Copy the current file (if any) into backups/ without writing a new file.
bool backupExisting(const QString& path, const QString& backupPrefix, QString& error);

//! Write an arbitrary legacy payload into backups/ and return its path.
bool backupData(const QString& backupPrefix, const QByteArray& data, QString& backupPath,
	QString& error);
}

#endif // OBSERVINGPLANNERIO_HPP
