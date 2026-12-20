#include "StelOhosAstroWorker.hpp"

#include <QJsonValue>

#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <thread>
#include <utility>

namespace ohosastro
{

namespace
{

struct JobState
{
	QString key;
	QString channel;
	uint64_t generation = 0;
	std::shared_ptr<JobControl> control = std::make_shared<JobControl>();
	std::function<QJsonObject(JobControl&)> work;
	bool completed = false;
	bool active = true;
	QJsonObject result;
};

QJsonObject pendingResponse(const std::shared_ptr<JobControl>& control)
{
	QJsonObject r;
	r["ok"] = false;
	r["error"] = "pending";
	r["pending"] = true;
	r["progress"] = control->progressValue();
	r["total"] = control->totalValue();
	if (control->exposeTotalLunationsValue())
		r["totalLunations"] = control->totalValue();
	const QString unit = control->unitValue();
	if (!unit.isEmpty())
		r["unit"] = unit;
	return r;
}

} // namespace

void JobControl::setProgress(int value, int totalValue, const QString& unitValue)
{
	progress.store(value, std::memory_order_relaxed);
	total.store(totalValue, std::memory_order_relaxed);
	if (!unitValue.isEmpty())
	{
		std::lock_guard<std::mutex> lock(metaMutex);
		unit = unitValue;
	}
}

QString JobControl::unitValue() const
{
	std::lock_guard<std::mutex> lock(metaMutex);
	return unit;
}

struct AstroCalcWorker::Impl
{
	std::mutex mutex;
	std::condition_variable cv;
	std::thread thread;
	bool stopping = false;
	bool started = false;
	bool detached = false;
	uint64_t nextGeneration = 0;
	std::shared_ptr<JobState> active;
	std::shared_ptr<JobState> pending;

	Impl()
	{
		thread = std::thread([this]() { run(); });
		started = true;
	}

	~Impl()
	{
		shutdownLocked();
		if (thread.joinable())
			thread.detach();
	}

	void shutdownLocked()
	{
		{
			std::lock_guard<std::mutex> lock(mutex);
			stopping = true;
			if (active)
			{
				active->active = false;
				active->control->cancel.store(true, std::memory_order_relaxed);
				active.reset();
			}
			if (pending)
			{
				pending->active = false;
				pending->control->cancel.store(true, std::memory_order_relaxed);
				pending.reset();
			}
		}
		cv.notify_all();
	}

	void run()
	{
		for (;;)
		{
			std::shared_ptr<JobState> job;
			{
				std::unique_lock<std::mutex> lock(mutex);
				cv.wait(lock, [this]() { return stopping || pending != nullptr; });
				if (stopping)
					return;
				job = std::move(pending);
				pending.reset();
			}
			if (!job || job->control->isCancelled())
				continue;

			QJsonObject result;
			try
			{
				result = job->work ? job->work(*job->control) : QJsonObject();
			}
			catch (const std::exception& e)
			{
				result = QJsonObject();
				result["ok"] = false;
				result["error"] = QStringLiteral("astronomy worker exception: ") + QString::fromUtf8(e.what());
			}
			catch (...)
			{
				result = QJsonObject();
				result["ok"] = false;
				result["error"] = QStringLiteral("astronomy worker exception");
			}

			{
				std::lock_guard<std::mutex> lock(mutex);
				if (job->active && !job->control->isCancelled())
				{
					job->result = std::move(result);
					job->completed = true;
				}
			}
			cv.notify_all();
		}
	}
};

AstroCalcWorker::AstroCalcWorker()
	: impl(new Impl())
{
}

AstroCalcWorker::~AstroCalcWorker()
{
	shutdown();
}

AstroCalcWorker& AstroCalcWorker::instance()
{
	// Intentionally leaked: worker shutdown may detach the thread at process
	// exit and must not race with static destructors.
	static AstroCalcWorker* singleton = new AstroCalcWorker();
	return *singleton;
}

QJsonObject AstroCalcWorker::submitOrPoll(const QString& key,
	const QString& channel,
	bool cancelRequest,
	const std::function<QJsonObject(JobControl&)>& work)
{
	Impl& d = *impl;

	if (cancelRequest)
	{
		{
			std::lock_guard<std::mutex> lock(d.mutex);
			if (!channel.isEmpty() && d.active && d.active->channel != channel)
			{
				QJsonObject r;
				r["ok"] = true;
				r["cancelled"] = true;
				return r;
			}
			if (d.active)
			{
				d.active->active = false;
				d.active->control->cancel.store(true, std::memory_order_relaxed);
				d.active.reset();
			}
			if (d.pending)
			{
				d.pending->active = false;
				d.pending->control->cancel.store(true, std::memory_order_relaxed);
				d.pending.reset();
			}
		}
		d.cv.notify_all();
		QJsonObject r;
		r["ok"] = true;
		r["cancelled"] = true;
		return r;
	}

	std::lock_guard<std::mutex> lock(d.mutex);
	if (d.stopping)
	{
		QJsonObject r;
		r["ok"] = false;
		r["error"] = QStringLiteral("astronomy worker stopped");
		return r;
	}

	if (d.active && d.active->key == key)
	{
		if (d.active->completed)
		{
			QJsonObject result = std::move(d.active->result);
			d.active->active = false;
			d.active.reset();
			d.cv.notify_all();
			return result;
		}
		return pendingResponse(d.active->control);
	}

	// Latest-wins: cancel whatever is active (running or queued) and replace it.
	if (d.active)
	{
		d.active->active = false;
		d.active->control->cancel.store(true, std::memory_order_relaxed);
	}
	if (d.pending)
	{
		d.pending->active = false;
		d.pending->control->cancel.store(true, std::memory_order_relaxed);
	}

	auto state = std::make_shared<JobState>();
	state->key = key;
	state->channel = channel;
	state->generation = ++d.nextGeneration;
	state->work = work;
	d.active = state;
	d.pending = state;
	d.cv.notify_all();
	return pendingResponse(state->control);
}

void AstroCalcWorker::shutdown()
{
	if (!impl)
		return;
	Impl& d = *impl;
	{
		std::lock_guard<std::mutex> lock(d.mutex);
		if (d.stopping && d.detached)
			return;
		d.stopping = true;
		if (d.active)
		{
			d.active->active = false;
			d.active->control->cancel.store(true, std::memory_order_relaxed);
			d.active.reset();
		}
		if (d.pending)
		{
			d.pending->active = false;
			d.pending->control->cancel.store(true, std::memory_order_relaxed);
			d.pending.reset();
		}
		if (d.thread.joinable() && !d.detached)
		{
			d.thread.detach();
			d.detached = true;
		}
	}
	d.cv.notify_all();
}

} // namespace ohosastro
