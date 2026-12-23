#include "qmlmqttsubscription.h"

#include <QStringList>

bool QmlQmqttSubscription::matches(const QString &filter, const QString &topic)
{
    const QStringList levels = filter.split('/');
    const QStringList values = topic.split('/');
    if (topic.startsWith('$') && (levels.first() == "+" || levels.first() == "#"))
        return false;

    for (int index = 0; index < levels.size(); ++index) {
        const QString &level = levels[index];
        if (level == "#")
            return index == levels.size() - 1;
        if (index >= values.size() || (level != "+" && level != values[index]))
            return false;
    }
    return levels.size() == values.size();
}
