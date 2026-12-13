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
 * Host-side persistence/plan/log semantics check. Uses a temporary directory.
 */

#include "../src/ObservationLogStore.hpp"
#include "../src/ObservationPlanStore.hpp"

#include <QCoreApplication>
#include <QDir>
#include <QStringList>
#include <QTextStream>
#include <QUuid>

static int fail(const QString& message)
{
	QTextStream(stderr) << "FAIL: " << message << Qt::endl;
	return 1;
}

int main(int argc, char** argv)
{
	QCoreApplication app(argc, argv);
	const QString root = QDir::tempPath() + QStringLiteral("/stellarium-observing-planner-test-")
		+ QUuid::createUuid().toString(QUuid::WithoutBraces);
	QDir().mkpath(root);
	QString error;

	ObservationPlanStore plans(root + QStringLiteral("/observation-plans.json"));
	if (!plans.load(error))
		return fail(QStringLiteral("plan load: %1").arg(error));
	if (plans.plans().size() != 1)
		return fail(QStringLiteral("expected default plan"));
	const QString planId = plans.createPlan(QStringLiteral("Test plan"), QStringLiteral("desc"), error);
	if (planId.isEmpty())
		return fail(QStringLiteral("create plan: %1").arg(error));
	if (!plans.setActivePlan(planId, error))
		return fail(error);

	PlanTarget target;
	target.designation = QStringLiteral("M 42");
	target.name = QStringLiteral("Great Orion Nebula");
	target.nameI18n = QStringLiteral("猎户座大星云");
	target.type = QStringLiteral("Nebula");
	target.targetKey = observationIdentity(target);
	if (!plans.addTarget(planId, target, error))
		return fail(QStringLiteral("add target: %1").arg(error));
	target.notes = QStringLiteral("second copy");
	if (plans.addTarget(planId, target, error))
		return fail(QStringLiteral("duplicate plan target was accepted"));
	if (!plans.save(error))
		return fail(QStringLiteral("plan save: %1").arg(error));

	ObservationPlanStore reloadedPlans(root + QStringLiteral("/observation-plans.json"));
	if (!reloadedPlans.load(error))
		return fail(QStringLiteral("plan reload: %1").arg(error));
	if (reloadedPlans.activePlanId() != planId)
		return fail(QStringLiteral("active plan lost"));
	if (reloadedPlans.findTarget(planId, target.targetKey) == nullptr)
		return fail(QStringLiteral("plan target lost"));

	ObservationLogStore logs(root + QStringLiteral("/observation-lists.json"));
	if (!logs.load(error))
		return fail(QStringLiteral("log load: %1").arg(error));
	if (logs.lists().size() != 1)
		return fail(QStringLiteral("expected default observation list"));
	const QString listId = logs.createList(QStringLiteral("Session"), QString(), error);
	if (listId.isEmpty())
		return fail(QStringLiteral("create list: %1").arg(error));

	ObservationEntry first;
	first.designation = QStringLiteral("HIP 32349");
	first.name = QStringLiteral("Sirius");
	first.type = QStringLiteral("Star");
	first.jd = 2461383.155495706;
	first.locationLine = QStringLiteral("A\t\t\tX\t0\t22.9N\t113.2E\t0\t0.00005\tUTC\tEarth\t");
	first.magnitude = QStringLiteral("-1.46");
	first.notes = QStringLiteral("first");
	if (!logs.appendEntry(listId, first, error))
		return fail(QStringLiteral("append first: %1").arg(error));

	ObservationEntry second = first;
	second.jd = 2461384.0;
	second.locationLine = QStringLiteral("B\t\t\tX\t0\t23.0N\t113.3E\t0\t0.00005\t\tEarth\t");
	second.notes = QStringLiteral("second");
	if (!logs.appendEntry(listId, second, error))
		return fail(QStringLiteral("append second: %1").arg(error));
	if (!logs.save(error))
		return fail(QStringLiteral("log save: %1").arg(error));

	ObservationLogStore reloadedLogs(root + QStringLiteral("/observation-lists.json"));
	if (!reloadedLogs.load(error))
		return fail(QStringLiteral("log reload: %1").arg(error));
	const ObservationList* reloaded = reloadedLogs.findList(listId);
	if (!reloaded || reloaded->entries.size() != 2)
		return fail(QStringLiteral("repeated observations were merged"));
	const PlanTargetSummary summary = reloadedLogs.summarizeTarget(
		observationIdentity(first.type, first.designation));
	if (!summary.observed || summary.observationCount != 2)
		return fail(QStringLiteral("summary counts wrong"));
	if (summary.latestNotes != QStringLiteral("second"))
		return fail(QStringLiteral("latest observation not selected"));
	if (!summary.latestLocationLine.startsWith(QLatin1Char('B')))
		return fail(QStringLiteral("latest location not selected"));

	const QString firstEntryId = reloaded->entries.first().entryId;
	if (!reloadedLogs.deleteEntry(listId, firstEntryId, error))
		return fail(QStringLiteral("delete entry: %1").arg(error));
	const PlanTargetSummary afterDelete = reloadedLogs.summarizeTarget(
		observationIdentity(first.type, first.designation));
	if (!afterDelete.observed || afterDelete.observationCount != 1)
		return fail(QStringLiteral("summary did not re-derive after delete"));

	if (!reloadedPlans.save(error) || !reloadedLogs.save(error))
		return fail(QStringLiteral("second save for backup: %1").arg(error));
	if (!QDir(root + QStringLiteral("/backups")).exists())
		return fail(QStringLiteral("no backup directory"));
	if (QDir(root + QStringLiteral("/backups")).entryList(QStringList() << QStringLiteral("*.json"),
		QDir::Files).isEmpty())
		return fail(QStringLiteral("no backup files"));

	QDir(root).removeRecursively();
	QTextStream(stdout) << "OK: plans=" << reloadedPlans.plans().size()
		<< " lists=" << reloadedLogs.lists().size()
		<< " entries=" << reloadedLogs.entryCount() << Qt::endl;
	return 0;
}
