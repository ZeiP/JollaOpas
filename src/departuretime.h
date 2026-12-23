#ifndef DEPARTURETIME_H
#define DEPARTURETIME_H

#include <QObject>
#include <QTimeZone>
#include <QVariantMap>

class DepartureTime : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE double startTime(int year, int month, int day, int hour, int minute) const;
    Q_INVOKABLE QVariantMap localParts(double seconds) const;
    Q_INVOKABLE QString clock(double seconds) const;

private:
    const QTimeZone m_zone{"Europe/Helsinki"};
};

#endif
