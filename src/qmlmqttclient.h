#ifndef QML_QMQTT_CLIENT_H
#define QML_QMQTT_CLIENT_H

#include <QByteArray>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>

class QThread;
namespace QMQTT { class Client; }

class QmlQmqttClient : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString hostname READ hostname WRITE setHostname NOTIFY hostnameChanged)
    Q_PROPERTY(QStringList filters READ filters WRITE setFilters NOTIFY filtersChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)

public:
    explicit QmlQmqttClient(QObject *parent = nullptr);
    ~QmlQmqttClient() override;

    QString hostname() const { return m_hostname; }
    void setHostname(const QString &hostname);
    QStringList filters() const { return m_filters; }
    void setFilters(const QStringList &filters);
    bool active() const { return m_active; }
    void setActive(bool active);
    bool connected() const { return m_connected; }

signals:
    void hostnameChanged();
    void filtersChanged();
    void activeChanged();
    void connectedChanged();
    void messageReceived(const QString &topic, const QByteArray &payload);

private:
    Q_SIGNAL void connectionRequested(const QString &hostname, const QStringList &filters, quint64 session);
    void updateConnection();
    void setConnected(bool connected);

    QString m_hostname;
    QStringList m_filters;
    QThread *m_thread = nullptr;
    quint64 m_session = 0;
    bool m_active = false;
    bool m_connected = false;
};

class MqttConnection : public QObject
{
    Q_OBJECT

public:
    MqttConnection();
    ~MqttConnection() override;
    void configure(const QString &hostname, const QStringList &filters, quint64 session);

signals:
    void connectedChanged(bool connected, quint64 session);
    void messageReceived(const QString &topic, const QByteArray &payload, quint64 session);

private:
    void updateConnection();
    void startConnection();
    void stopConnection();
    void connectionFailed();
    void setConnected(bool connected);

    QString m_hostname;
    QStringList m_filters;
    QSet<QString> m_reportedFilters;
    QMQTT::Client *m_client = nullptr;
    QTimer m_retry;
    QTimer m_timeout;
    bool m_connected = false;
    quint64 m_session = 0;
};

#endif
