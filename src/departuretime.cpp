#include "departuretime.h"

#include <QDateTime>
#include <cmath>
#include <limits>

double DepartureTime::startTime(int year, int month, int day, int hour, int minute) const
{
    const QDate date(year, month, day);
    const QTime time(hour, minute);
    const QDateTime wallTime(date, time, Qt::UTC);
    double earliest = std::numeric_limits<double>::quiet_NaN();
    if (!wallTime.isValid() || !m_zone.isValid())
        return earliest;

    // Test the offsets on either side of the selected date. Round-tripping
    // detects a skipped time and finds both copies of a repeated time.
    for (int dayOffset = -1; dayOffset <= 1; ++dayOffset) {
        const int offset = m_zone.offsetFromUtc(wallTime.addDays(dayOffset));
        const QDateTime utc = wallTime.addSecs(-offset);
        const QDateTime local = utc.toTimeZone(m_zone);
        if (local.date() == date && local.time() == time) {
            const double seconds = utc.toMSecsSinceEpoch() / 1000.0;
            if (std::isnan(earliest) || seconds < earliest)
                earliest = seconds;
        }
    }
    return earliest;
}

QVariantMap DepartureTime::localParts(double seconds) const
{
    const QDateTime local = QDateTime::fromMSecsSinceEpoch(seconds * 1000, m_zone);
    return {
        {"year", local.date().year()}, {"month", local.date().month()},
        {"day", local.date().day()}, {"hour", local.time().hour()},
        {"minute", local.time().minute()}
    };
}

QString DepartureTime::clock(double seconds) const
{
    return QDateTime::fromMSecsSinceEpoch(seconds * 1000, m_zone).toString("HH:mm");
}
