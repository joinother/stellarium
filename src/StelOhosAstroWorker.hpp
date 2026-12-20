#pragma once

#include <QJsonObject>
#include <QString>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>

namespace ohosastro
{

// Control block shared between the main-thread command handler and the
// single long-lived astronomy worker thread.
class JobControl
{
public:
	std::atomic<bool> cancel{false};

	bool isCancelled() const { return cancel.load(std::memory_order_relaxed); }
	void setProgress(int value, int totalValue, const QString& unitValue = QString());
	int progressValue() const { return progress.load(std::memory_order_relaxed); }
	int totalValue() const { return total.load(std::memory_order_relaxed); }
	QString unitValue() const;
	void setExposeTotalLunations(bool value) { exposeTotalLunations.store(value, std::memory_order_relaxed); }
	bool exposeTotalLunationsValue() const { return exposeTotalLunations.load(std::memory_order_relaxed); }

private:
	friend class AstroCalcWorker;
	std::atomic<int> progress{0};
	std::atomic<int> total{0};
	std::atomic<bool> exposeTotalLunations{false};
	mutable std::mutex metaMutex;
	QString unit;
};

// Single long-lived calculation worker with latest-wins job semantics.
// All public methods must be called from the Qt main thread (the command
// bridge's drain queue). The work callback runs on the worker thread and must
// only capture immutable value snapshots (never StelCore/StelApp/QObject/GL).
class AstroCalcWorker
{
public:
	static AstroCalcWorker& instance();

	// Submit a request, poll its progress, or deliver its final result exactly once.
	// cancelRequest cancels the active job whose channel matches cancelChannel
	// (or any active job when cancelChannel is empty), without blocking on join.
	QJsonObject submitOrPoll(const QString& key,
		const QString& channel,
		bool cancelRequest,
		const std::function<QJsonObject(JobControl&)>& work);

	// Signals stop, cancels the active job, and detaches the worker handle.
	// Never blocks the caller. Safe to call more than once.
	void shutdown();

private:
	AstroCalcWorker();
	~AstroCalcWorker();
	struct Impl;
	std::unique_ptr<Impl> impl;
};

} // namespace ohosastro
