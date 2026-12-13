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

/*
 * Host-side round-trip check for the ObservingPlanner .sol/.ol codec.
 * Build with the host Qt (see CodecRoundTrip.pro) and pass the sample .sol path.
 */

#include "../src/ObservingPlannerCodec.hpp"

#include <QCoreApplication>
#include <QDebug>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTextStream>

static int fail(const QString& message)
{
	QTextStream(stderr) << "FAIL: " << message << Qt::endl;
	return 1;
}

int main(int argc, char** argv)
{
	QCoreApplication app(argc, argv);
	if (argc < 2)
		return fail(QStringLiteral("usage: CodecRoundTrip <observingList.sol>"));

	QFile file(QString::fromLocal8Bit(argv[1]));
	if (!file.open(QIODevice::ReadOnly))
		return fail(QStringLiteral("cannot open %1").arg(file.fileName()));

	QVector<ObservationList> lists;
	QString defaultListId;
	QString error;
	if (!ObservingPlannerCodec::readDocument(file.readAll(), lists, defaultListId, error))
		return fail(error);
	if (lists.size() != 1)
		return fail(QStringLiteral("expected one list, got %1").arg(lists.size()));

	const ObservationList& list = lists.first();
	if (list.entries.size() != 4)
		return fail(QStringLiteral("expected four entries, got %1").arg(list.entries.size()));

	int siriusCount = 0;
	for (const ObservationEntry& entry : list.entries)
	{
		if (entry.designation == QLatin1String("HIP 32349"))
			++siriusCount;
	}
	if (siriusCount != 2)
		return fail(QStringLiteral("expected two HIP 32349 observations, got %1").arg(siriusCount));
	if (list.entries.at(1).jd == list.entries.at(2).jd)
		return fail(QStringLiteral("duplicate observations lost distinct jd"));
	if (list.entries.at(1).locationLine == list.entries.at(2).locationLine)
		return fail(QStringLiteral("duplicate observations lost distinct location lines"));

	QString writeError;
	const QByteArray sol = ObservingPlannerCodec::writeSol(list, writeError);
	if (sol.isEmpty())
		return fail(writeError);
	const QJsonObject solRoot = QJsonDocument::fromJson(sol).object();
	if (!solRoot.value(QStringLiteral("defaultListOlud")).toString().isEmpty())
		return fail(QStringLiteral(".sol must export an empty defaultListOlud"));

	QVector<ObservationList> solReadBack;
	QString solDefault;
	if (!ObservingPlannerCodec::readDocument(sol, solReadBack, solDefault, error))
		return fail(QStringLiteral(".sol re-read: %1").arg(error));
	if (solReadBack.size() != 1 || solReadBack.first().entries.size() != list.entries.size())
		return fail(QStringLiteral(".sol round-trip lost entries"));
	for (int i = 0; i < list.entries.size(); ++i)
	{
		if (ObservingPlannerCodec::entryToJson(list.entries.at(i))
			!= ObservingPlannerCodec::entryToJson(solReadBack.first().entries.at(i)))
			return fail(QStringLiteral(".sol entry %1 changed during round-trip").arg(i));
	}

	const QByteArray ol = ObservingPlannerCodec::writeOl(lists, list.id, writeError);
	if (ol.isEmpty())
		return fail(writeError);
	QVector<ObservationList> olReadBack;
	QString olDefault;
	if (!ObservingPlannerCodec::readDocument(ol, olReadBack, olDefault, error))
		return fail(QStringLiteral(".ol re-read: %1").arg(error));
	if (olReadBack.size() != lists.size() || olReadBack.first().entries.size() != list.entries.size())
		return fail(QStringLiteral(".ol round-trip lost lists or entries"));
	if (olDefault != list.id)
		return fail(QStringLiteral(".ol defaultListOlud changed"));

	QTextStream(stdout) << "OK: lists=" << lists.size() << " entries=" << list.entries.size()
		<< " duplicateHIP32349=" << siriusCount << Qt::endl;
	return 0;
}
