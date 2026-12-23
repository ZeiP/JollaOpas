#include "vehiclepositiondecoder.h"

#include "gtfs-realtime.pb.h"
#include "pb_decode.h"

#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStringList>
#include <QVariantMap>

namespace {

QVariantList decodeHfp(const QStringList &topic, const QByteArray &payload)
{
    if (topic.size() < 10 || topic[3] != "journey" || topic[4] != "ongoing" || topic[5] != "vp"
            || topic[7].isEmpty() || topic[8].isEmpty() || topic[9].isEmpty())
        return {};

    const QJsonObject vp = QJsonDocument::fromJson(payload).object().value("VP").toObject();
    const QJsonValue latitude = vp.value("lat");
    const QJsonValue longitude = vp.value("long");
    if (!latitude.isDouble() || !longitude.isDouble())
        return {};

    QVariantMap position {
        {"source", "hfp"}, {"feed", "HSL"}, {"route", topic[9]}, {"mode", topic[6]},
        {"id", topic[7] + '/' + topic[8]}, {"code", vp.value("desi").toString()},
        {"latitude", latitude.toDouble()}, {"longitude", longitude.toDouble()},
        {"journey", QStringList{topic[9], topic.value(10), vp.value("oday").toString(), topic.value(12)}},
        {"stopped", vp.value("stop").isString() && !vp.value("stop").toString().isEmpty()}
    };
    const QDateTime timestamp = QDateTime::fromString(vp.value("tst").toString(), Qt::ISODate);
    if (timestamp.isValid())
        position.insert("time", timestamp.toMSecsSinceEpoch() / 1000.0);
    else if (vp.value("tsi").isDouble())
        position.insert("time", vp.value("tsi").toDouble());

    if (vp.value("spd").isDouble())
        position.insert("speed", vp.value("spd").toDouble());
    if (vp.value("hdg").isDouble())
        position.insert("bearing", vp.value("hdg").toDouble());
    return {position};
}

struct RegionalFeed {
    const QStringList &topic;
    QVariantList positions;
};

bool decodeEntity(pb_istream_t *stream, const pb_field_t *, void **arg)
{
    auto &feed = *static_cast<RegionalFeed *>(*arg);
    transit_realtime_FeedEntity entity = transit_realtime_FeedEntity_init_default;
    if (!pb_decode(stream, transit_realtime_FeedEntity_fields, &entity))
        return false;
    if (entity.is_deleted || !entity.has_vehicle || !entity.vehicle.has_position)
        return true;

    const auto &vehicle = entity.vehicle;
    const auto &topic = feed.topic;
    // The broker resolves some provider-specific route IDs when publishing.
    // Use its route ID for matching the subscribed route.
    const QString route = topic[7];
    QString id = QString::fromUtf8(vehicle.vehicle.id);
    if (id.isEmpty())
        id = topic.value(13);
    if (id.isEmpty())
        id = QString::fromUtf8(entity.id);
    if (id.isEmpty())
        return true;

    QString trip = topic.value(10);
    if (trip.isEmpty())
        trip = QString::fromUtf8(vehicle.trip.trip_id);
    QString start = QString::fromUtf8(vehicle.trip.start_time);
    if (start.isEmpty())
        start = topic.value(12);

    QVariantMap position {
        {"source", "gtfsrt"}, {"feed", topic[3]}, {"route", route}, {"mode", topic[6]},
        {"id", id}, {"code", topic.value(18)},
        {"latitude", vehicle.position.latitude}, {"longitude", vehicle.position.longitude},
        {"journey", QStringList{route, trip, QString::fromUtf8(vehicle.trip.start_date), start, topic.value(8)}},
        {"stopped", vehicle.has_current_status &&
                    vehicle.current_status == transit_realtime_VehiclePosition_VehicleStopStatus_STOPPED_AT}
    };
    if (vehicle.has_timestamp)
        position.insert("time", static_cast<double>(vehicle.timestamp));
    if (vehicle.position.has_speed)
        position.insert("speed", vehicle.position.speed);
    if (vehicle.position.has_bearing)
        position.insert("bearing", vehicle.position.bearing);

    feed.positions.append(position);
    return true;
}

}

QVariantList VehiclePositionDecoder::decode(const QString &topic, const QByteArray &payload) const
{
    const QStringList levels = topic.split('/');
    if (levels.size() < 3 || !levels[0].isEmpty())
        return {};
    if (levels[1] == "hfp" && levels[2] == "v2")
        return decodeHfp(levels, payload);
    if (levels[1] != "gtfsrt" || levels[2] != "vp" || levels.size() < 8
            || levels[3].isEmpty() || levels[7].isEmpty())
        return {};

    RegionalFeed feed{levels, {}};
    transit_realtime_FeedMessage message = transit_realtime_FeedMessage_init_default;
    message.entity.funcs.decode = decodeEntity;
    message.entity.arg = &feed;
    auto stream = pb_istream_from_buffer(reinterpret_cast<const pb_byte_t *>(payload.constData()), payload.size());
    if (!pb_decode(&stream, transit_realtime_FeedMessage_fields, &message))
        return {};
    return feed.positions;
}
