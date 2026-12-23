#ifndef QML_QMQTT_SUBSCRIPTION_H
#define QML_QMQTT_SUBSCRIPTION_H

#include <QString>

namespace QmlQmqttSubscription {
bool matches(const QString &filter, const QString &topic);
}

#endif
