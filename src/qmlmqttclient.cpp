#include "qmlmqttclient.h"
#include "qmlmqttsubscription.h"
#include "../libmqtt/qmqtt.h"

#include <QDebug>
#include <QSslConfiguration>
#include <QThread>
#include <QUuid>

MqttConnection::MqttConnection() : m_retry(this), m_timeout(this)
{
    m_retry.setInterval(30000);
    m_retry.setSingleShot(true);
    connect(&m_retry, &QTimer::timeout, this, &MqttConnection::updateConnection);

    m_timeout.setSingleShot(true);
    connect(&m_timeout, &QTimer::timeout, this, [this]() {
        qDebug().noquote() << "Live MQTT" << m_hostname
                           << (m_connected ? "keepalive timed out" : "timed out waiting for broker connection");
        connectionFailed();
    });
}

MqttConnection::~MqttConnection()
{
    stopConnection();
}

QmlQmqttClient::QmlQmqttClient(QObject *parent) : QObject(parent)
{
}

QmlQmqttClient::~QmlQmqttClient()
{
    // Let a pending socket operation unwind without blocking map teardown.
    if (m_thread)
        m_thread->quit();
}

void QmlQmqttClient::setHostname(const QString &hostname)
{
    if (m_hostname == hostname)
        return;

    m_hostname = hostname;
    ++m_session;
    setConnected(false);
    updateConnection();
    emit hostnameChanged();
}

void QmlQmqttClient::setActive(bool active)
{
    if (m_active == active)
        return;

    m_active = active;
    ++m_session;
    setConnected(false);
    updateConnection();
    emit activeChanged();
}

void QmlQmqttClient::setFilters(const QStringList &filters)
{
    QStringList unique = filters;
    unique.removeDuplicates();
    if (m_filters == unique)
        return;

    const bool changedAvailability = m_filters.isEmpty() != unique.isEmpty();
    m_filters = unique;
    if (changedAvailability) {
        ++m_session;
        setConnected(false);
    }
    updateConnection();
    emit filtersChanged();
}

void QmlQmqttClient::updateConnection()
{
    const bool enabled = m_active && !m_hostname.isEmpty() && !m_filters.isEmpty();
    if (!m_thread && enabled) {
        m_thread = new QThread;
        m_thread->setObjectName(QStringLiteral("Live MQTT"));
        auto connection = new MqttConnection;
        connection->moveToThread(m_thread);
        connect(m_thread, &QThread::finished, connection, &QObject::deleteLater);
        connect(m_thread, &QThread::finished, m_thread, &QObject::deleteLater);
        connect(this, &QmlQmqttClient::connectionRequested,
                connection, &MqttConnection::configure, Qt::QueuedConnection);
        connect(connection, &MqttConnection::connectedChanged, this, [this](bool connected, quint64 session) {
            if (session == m_session)
                setConnected(connected);
        });
        connect(connection, &MqttConnection::messageReceived, this,
                [this](const QString &topic, const QByteArray &payload, quint64 session) {
            if (session == m_session)
                emit messageReceived(topic, payload);
        });
        m_thread->start();
    }
    if (m_thread)
        emit connectionRequested(m_hostname, enabled ? m_filters : QStringList(), m_session);
}

void MqttConnection::configure(const QString &hostname, const QStringList &filters, quint64 session)
{
    if (m_session != session) {
        m_retry.stop();
        stopConnection();
        m_session = session;
    }
    m_hostname = hostname;
    const QStringList previous = m_filters;
    m_filters = filters;
    if (m_connected) {
        for (const QString &filter : previous) {
            if (m_client && !m_filters.contains(filter)) {
                m_reportedFilters.remove(filter);
                m_client->unsubscribe(filter);
            }
        }
        for (const QString &filter : m_filters) {
            if (m_client && !previous.contains(filter))
                m_client->subscribe(filter);
        }
    }
    updateConnection();
}

void MqttConnection::updateConnection()
{
    if (m_filters.isEmpty()) {
        m_retry.stop();
        stopConnection();
    } else if (!m_client && !m_retry.isActive()) {
        startConnection();
    }
}

void MqttConnection::startConnection()
{
    qDebug().noquote() << "Live MQTT connecting to" << m_hostname << "on port 8883, filters:" << m_filters.join(", ");
    m_client = new QMQTT::Client(m_hostname, 8883, QSslConfiguration::defaultConfiguration(), false, this);
    m_client->setVersion(QMQTT::V3_1_1);
    const QByteArray suffix = QUuid::createUuid().toRfc4122().toHex().left(12);
    m_client->setClientId(QStringLiteral("JollaOpas") + QString::fromLatin1(suffix));
    m_client->setCleanSession(true);
    m_client->setKeepAlive(30);
    m_client->setAutoReconnect(false);

    connect(m_client, &QMQTT::Client::connected, this, [this]() {
        qDebug().noquote() << "Live MQTT connected to" << m_hostname;
        m_timeout.start(60000);
        for (const QString &filter : m_filters) {
            if (!m_client)
                return;
            m_client->subscribe(filter);
        }
        if (m_client)
            setConnected(true);
    });
    connect(m_client, &QMQTT::Client::disconnected, this, [this]() {
        qDebug().noquote() << "Live MQTT disconnected from" << m_hostname;
        connectionFailed();
    });
    connect(m_client, &QMQTT::Client::error, this, [this](QMQTT::ClientError error) {
        qDebug().noquote() << "Live MQTT" << m_hostname << "connection error" << static_cast<int>(error);
        connectionFailed();
    });
    connect(m_client, &QMQTT::Client::pingresp, this, [this]() {
        if (m_connected)
            m_timeout.start(60000);
    });
    connect(m_client, &QMQTT::Client::subscribed, this, [this](const QString &filter, quint8 qos) {
        if (qos == 0x80) {
            qDebug().noquote() << "Live MQTT" << m_hostname << "rejected subscription" << filter;
            connectionFailed();
        } else {
            qDebug().noquote() << "Live MQTT" << m_hostname << "subscribed to" << filter;
        }
    });
    connect(m_client, &QMQTT::Client::received, this, [this](const QMQTT::Message &message) {
        const QString topic = message.topic();
        for (const QString &filter : m_filters) {
            if (QmlQmqttSubscription::matches(filter, topic)) {
                if (!m_reportedFilters.contains(filter)) {
                    m_reportedFilters.insert(filter);
                    qDebug().noquote() << "Live MQTT" << m_hostname << "received a packet for" << filter
                                       << "(" << message.payload().size() << "bytes)";
                }
                emit messageReceived(topic, message.payload(), m_session);
                return;
            }
        }
    });

    m_timeout.start(15000);
    m_client->connectToHost();
    qDebug().noquote() << "Live MQTT connection attempt started for" << m_hostname;
}

void MqttConnection::stopConnection()
{
    m_timeout.stop();
    m_reportedFilters.clear();
    if (m_client) {
        QMQTT::Client *client = m_client;
        m_client = nullptr;
        qDebug().noquote() << "Live MQTT closing connection to" << client->hostName();
        client->disconnect(this);
        client->disconnectFromHost();
        client->deleteLater();
    }
    setConnected(false);
}

void MqttConnection::connectionFailed()
{
    stopConnection();
    if (!m_filters.isEmpty())
        m_retry.start();
}

void MqttConnection::setConnected(bool connected)
{
    if (m_connected != connected) {
        m_connected = connected;
        emit connectedChanged(connected, m_session);
    }
}

void QmlQmqttClient::setConnected(bool connected)
{
    if (m_connected != connected) {
        m_connected = connected;
        emit connectedChanged();
    }
}
