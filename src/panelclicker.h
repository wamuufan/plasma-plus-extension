#pragma once

#include <QObject>
#include <QPointF>

class QDBusPendingCallWatcher;
class QSocketNotifier;
class QTimer;

struct ei;
struct ei_device;

// Repeats a click on a real Plasma panel after our scene has closed.
//
// While a SceneEffect is open KWin hands all pointer input to it, so panels cannot be clicked. KWin
// has an input interface for remote desktops (EIS, used by xdg-desktop-portal-kde). This class
// connects to it just long enough to send one click. libei is loaded at run time: Xwayland already
// depends on it, and without it (or with a KWin built without EIS) clicks are simply not repeated.
class PanelClicker : public QObject
{
    Q_OBJECT

public:
    explicit PanelClicker(QObject *parent = nullptr);
    ~PanelClicker() override;

    // Connect early, while the closing animation is still running
    void prepare();
    // Brings an auto-hidden panel back with a touch swipe from its screen edge. Unlike the pointer,
    // this also works while our scene is open, so the panel is already there once the scene closes.
    void swipe(const QPointF &from, const QPointF &to, const QPointF &pointerPos);
    // All positions are global compositor coordinates. Queued until the connection is ready.
    void movePointer(const QPointF &pos);
    void click(const QPointF &pos, Qt::MouseButton button, const QPointF &returnPos);
    void close();

private:
    enum class Step { Idle, Press, Release, Finish };

    void setupConnection(int fd);
    void dispatch();
    void flush();
    void nextStep();
    void sendMotion(const QPointF &pos);
    void sendButton(bool pressed);
    void sendSwipe();

    QDBusPendingCallWatcher *m_connectCall = nullptr;
    QSocketNotifier *m_notifier = nullptr;
    QTimer *m_stepTimer = nullptr;
    QTimer *m_idleTimer = nullptr;
    ei *m_ei = nullptr;
    ei_device *m_device = nullptr;
    int m_cookie = -1;
    bool m_closeWhenConnected = false;
    unsigned int m_sequence = 0;

    bool m_wantTouch = false;
    bool m_hasSwipe = false;
    QPointF m_swipeFrom;
    QPointF m_swipeTo;
    bool m_hasMotion = false;
    QPointF m_motionPos;
    Step m_step = Step::Idle;
    QPointF m_clickPos;
    QPointF m_returnPos;
    unsigned int m_buttonCode = 0;
};
