#ifndef VEHICLEPOSITIONDECODER_H
#define VEHICLEPOSITIONDECODER_H

#include <QByteArray>
#include <QObject>
#include <QVariantList>

class VehiclePositionDecoder : public QObject
{
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE QVariantList decode(const QString &topic, const QByteArray &payload) const;
};

#endif
