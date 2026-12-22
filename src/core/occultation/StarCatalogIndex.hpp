#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QString>
#include <QVector>

#include <atomic>
#include <mutex>

#include <QtGlobal>

namespace occultation
{

struct StarRecord
{
	quint64 id = 0;
	quint32 raUnit = 0;
	qint32 decUnit = 0;
	qint16 pmRa = 0;
	qint16 pmDec = 0;
	quint16 magCenti = 0;
	quint16 flags = 0;
};

// Immutable runtime star index derived from the bundled stars/hip_gaia3
// catalogs. One shared record store serves both the ecliptic-band lunar view
// (mag <= 12) and the all-sky planet-star/asteroid view (mag <= 11).
class StarCatalogIndex
{
public:
	static constexpr double kEpochJd = 2457389.0;
	static constexpr int kLunarMagLimitCenti = 1200;
	static constexpr int kSkyMagLimitCenti = 1100;
	static constexpr double kLunarBandDeg = 7.5;

	bool load(const std::atomic<bool>* cancelFlag = nullptr);
	bool isLoaded() const { return loaded.load(std::memory_order_acquire); }
	QString error() const;
	const QVector<StarRecord>& records() const { return m_records; }
	const QVector<int>& lunarOrder() const { return m_lunarOrder; }
	const QVector<int>& skyOrder() const { return m_skyOrder; }
	int scannedCount() const { return m_scanned; }
	int catalogCount() const { return m_catalogCount; }
	QString sourceVersion() const { return m_version; }

	// Lightweight status for the main thread; never blocks on a cold build.
	QJsonObject statusJson(const QString& kind) const;

private:
	std::atomic<bool> loaded{false};
	std::atomic<bool> m_attempted{false};
	mutable std::mutex m_mutex;
	QString m_error;
	QVector<StarRecord> m_records;
	QVector<int> m_lunarOrder;
	QVector<int> m_skyOrder;
	int m_scanned = 0;
	int m_catalogCount = 0;
	QJsonArray m_catalogStats;
	QString m_version;
};

} // namespace occultation
