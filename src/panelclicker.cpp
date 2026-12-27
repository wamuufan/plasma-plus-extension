#include "panelclicker.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusUnixFileDescriptor>
#include <QLibrary>
#include <QSocketNotifier>
#include <QTimer>

#include <fcntl.h>
#include <linux/input-event-codes.h>
#include <unistd.h>

struct ei_event;
struct ei_seat;
struct ei_touch;

namespace {

// Values from libei.h (stable libei 1.x ABI), so that no libei headers are needed to build
constexpr int kEventDisconnect = 2;
constexpr int kEventSeatAdded = 3;
constexpr int kEventDeviceRemoved = 6;
constexpr int kEventDevicePaused = 7;
constexpr int kEventDeviceResumed = 8;
constexpr int kCapPointerAbsolute = 1 << 1;
constexpr int kCapTouch = 1 << 3;
constexpr int kCapButton = 1 << 5;
// connectToEIS() capability flags
constexpr int kPortalPointer = 2;
constexpr int kPortalTouch = 4;

struct LibEi {
    ei *(*newSender)(void *) = nullptr;
    ei *(*unref)(ei *) = nullptr;
    void (*configureName)(ei *, const char *) = nullptr;
    int (*setupBackendFd)(ei *, int) = nullptr;
    int (*getFd)(ei *) = nullptr;
    void (*dispatch)(ei *) = nullptr;
    ei_event *(*getEvent)(ei *) = nullptr;
    uint64_t (*now)(ei *) = nullptr;
    int (*eventType)(ei_event *) = nullptr;
    ei_event *(*eventUnref)(ei_event *) = nullptr;
    ei_seat *(*eventSeat)(ei_event *) = nullptr;
    ei_device *(*eventDevice)(ei_event *) = nullptr;
    void (*bindCapabilities)(ei_seat *, ...) = nullptr;
    bool (*hasCapability)(ei_device *, int) = nullptr;
    void (*startEmulating)(ei_device *, uint32_t) = nullptr;
    void (*motionAbsolute)(ei_device *, double, double) = nullptr;
    void (*button)(ei_device *, uint32_t, bool) = nullptr;
    void (*frame)(ei_device *, uint64_t) = nullptr;
    ei_touch *(*touchNew)(ei_device *) = nullptr;
    void (*touchDown)(ei_touch *, double, double) = nullptr;
    void (*touchMotion)(ei_touch *, double, double) = nullptr;
    void (*touchUp)(ei_touch *) = nullptr;
    ei_touch *(*touchUnref)(ei_touch *) = nullptr;
    bool ok = false;
};

const LibEi &libei()
{
    static const LibEi lib = []() {
        LibEi l;
        QLibrary so(QStringLiteral("ei"), 1);
        if (!so.load()) {
            return l;
        }
        bool ok = true;
        const auto resolve = [&so, &ok](auto &fn, const char *name) {
            fn = reinterpret_cast<std::decay_t<decltype(fn)>>(so.resolve(name));
            ok = ok && fn;
        };
        resolve(l.newSender, "ei_new_sender");
        resolve(l.unref, "ei_unref");
        resolve(l.configureName, "ei_configure_name");
        resolve(l.setupBackendFd, "ei_setup_backend_fd");
        resolve(l.getFd, "ei_get_fd");
        resolve(l.dispatch, "ei_dispatch");
        resolve(l.getEvent, "ei_get_event");
        resolve(l.now, "ei_now");
        resolve(l.eventType, "ei_event_get_type");
        resolve(l.eventUnref, "ei_event_unref");
        resolve(l.eventSeat, "ei_event_get_seat");
        resolve(l.eventDevice, "ei_event_get_device");
        resolve(l.bindCapabilities, "ei_seat_bind_capabilities");
        resolve(l.hasCapability, "ei_device_has_capability");
        resolve(l.startEmulating, "ei_device_start_emulating");
        resolve(l.motionAbsolute, "ei_device_pointer_motion_absolute");
        resolve(l.button, "ei_device_button_button");
        resolve(l.frame, "ei_device_frame");
        resolve(l.touchNew, "ei_device_touch_new");
        resolve(l.touchDown, "ei_touch_down");
        resolve(l.touchMotion, "ei_touch_motion");
        resolve(l.touchUp, "ei_touch_up");
        resolve(l.touchUnref, "ei_touch_unref");
        l.ok = ok;
        return l;
    }();
    return lib;
}

QDBusMessage eisCall(const QString &method)
{
    return QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"),
                                          QStringLiteral("/org/kde/KWin/EIS/RemoteDesktop"),
                                          QStringLiteral("org.kde.KWin.EIS.RemoteDesktop"),
                                          method);
}

} // namespace

PanelClicker::PanelClicker(QObject *parent)
    : QObject(parent)
    , m_stepTimer(new QTimer(this))
    , m_idleTimer(new QTimer(this))
{
    m_stepTimer->setSingleShot(true);
    connect(m_stepTimer, &QTimer::timeout, this, &PanelClicker::nextStep);
    // Never keep an input connection open longer than one click needs
    m_idleTimer->setSingleShot(true);
    connect(m_idleTimer, &QTimer::timeout, this, &PanelClicker::close);
}

PanelClicker::~PanelClicker()
{
    close();
}

void PanelClicker::prepare()
{
    m_idleTimer->start(3000);
    m_closeWhenConnected = false;
    if (m_ei || m_connectCall || !libei().ok) {
        return;
    }
    // Asynchronous on purpose: the service is the process we are running in
    QDBusMessage msg = eisCall(QStringLiteral("connectToEIS"));
    msg << (m_wantTouch ? kPortalPointer | kPortalTouch : kPortalPointer);
    m_connectCall = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(m_connectCall, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        watcher->deleteLater();
        m_connectCall = nullptr;
        const QDBusMessage reply = watcher->reply();
        const QList<QVariant> args = reply.arguments();
        if (reply.type() != QDBusMessage::ReplyMessage || args.size() < 2) {
            close(); // KWin without EIS support
            return;
        }
        m_cookie = args.at(1).toInt();
        if (m_closeWhenConnected) {
            close();
            return;
        }
        const auto fd = args.at(0).value<QDBusUnixFileDescriptor>();
        setupConnection(fd.isValid() ? fcntl(fd.fileDescriptor(), F_DUPFD_CLOEXEC, 0) : -1);
    });
}

void PanelClicker::setupConnection(int fd)
{
    const LibEi &l = libei();
    if (fd < 0) {
        close();
        return;
    }
    m_ei = l.newSender(nullptr);
    if (!m_ei) {
        ::close(fd);
        close();
        return;
    }
    l.configureName(m_ei, "Plasma Plus");
    if (l.setupBackendFd(m_ei, fd) != 0) { // takes ownership of fd
        close();
        return;
    }
    m_notifier = new QSocketNotifier(l.getFd(m_ei), QSocketNotifier::Read, this);
    connect(m_notifier, &QSocketNotifier::activated, this, &PanelClicker::dispatch);
    dispatch();
}

void PanelClicker::dispatch()
{
    if (!m_ei) {
        return; // a notification that was already on its way when the connection was closed
    }
    const LibEi &l = libei();
    bool lost = false;
    l.dispatch(m_ei);
    while (ei_event *event = l.getEvent(m_ei)) {
        switch (l.eventType(event)) {
        case kEventSeatAdded:
            if (m_wantTouch) {
                l.bindCapabilities(l.eventSeat(event), kCapPointerAbsolute, kCapButton, kCapTouch, nullptr);
            } else {
                l.bindCapabilities(l.eventSeat(event), kCapPointerAbsolute, kCapButton, nullptr);
            }
            break;
        case kEventDeviceResumed: {
            ei_device *device = l.eventDevice(event);
            if (!m_device && l.hasCapability(device, kCapPointerAbsolute) && l.hasCapability(device, kCapButton)) {
                m_device = device;
                l.startEmulating(m_device, ++m_sequence);
            }
            break;
        }
        case kEventDevicePaused:
        case kEventDeviceRemoved:
            if (l.eventDevice(event) == m_device) {
                m_device = nullptr;
            }
            break;
        case kEventDisconnect:
            lost = true;
            break;
        default:
            break;
        }
        l.eventUnref(event);
    }
    if (lost) {
        close();
    } else {
        flush();
    }
}

void PanelClicker::swipe(const QPointF &from, const QPointF &to, const QPointF &pointerPos)
{
    if (m_ei && !m_wantTouch) {
        close(); // still open from the last click, but without touch
    }
    if (!m_ei && !m_connectCall) {
        m_wantTouch = true; // only asked for when a panel has to be brought back
    }
    m_hasSwipe = true;
    m_swipeFrom = from;
    m_swipeTo = to;
    movePointer(pointerPos); // touching hides the pointer, moving it shows it again
}

void PanelClicker::movePointer(const QPointF &pos)
{
    prepare();
    m_motionPos = pos;
    m_hasMotion = true;
    flush();
}

void PanelClicker::click(const QPointF &pos, Qt::MouseButton button, const QPointF &returnPos)
{
    switch (button) {
    case Qt::LeftButton:
        m_buttonCode = BTN_LEFT;
        break;
    case Qt::RightButton:
        m_buttonCode = BTN_RIGHT;
        break;
    case Qt::MiddleButton:
        m_buttonCode = BTN_MIDDLE;
        break;
    default:
        return;
    }
    prepare();
    m_hasMotion = false;
    m_clickPos = pos;
    m_returnPos = returnPos;
    m_step = Step::Press;
    flush();
}

void PanelClicker::flush()
{
    if (!m_device) {
        return;
    }
    if (m_hasSwipe) {
        m_hasSwipe = false;
        sendSwipe();
    }
    if (m_hasMotion) {
        m_hasMotion = false;
        sendMotion(m_motionPos);
    }
    if (m_step == Step::Press && !m_stepTimer->isActive()) {
        // Give the panel a moment to see the pointer before the button goes down
        sendMotion(m_clickPos);
        m_stepTimer->start(20);
    }
}

void PanelClicker::nextStep()
{
    if (!m_device) {
        m_step = Step::Idle;
        return;
    }
    switch (m_step) {
    case Step::Press:
        sendButton(true);
        m_step = Step::Release;
        m_stepTimer->start(40);
        break;
    case Step::Release:
        sendButton(false);
        m_step = Step::Finish;
        m_stepTimer->start(60);
        break;
    case Step::Finish:
        // Put the pointer back if the user moved on during the closing animation
        if ((m_returnPos - m_clickPos).manhattanLength() > 4) {
            sendMotion(m_returnPos);
        }
        m_step = Step::Idle;
        m_idleTimer->start(200);
        break;
    case Step::Idle:
        break;
    }
}

void PanelClicker::sendMotion(const QPointF &pos)
{
    const LibEi &l = libei();
    l.motionAbsolute(m_device, pos.x(), pos.y());
    l.frame(m_device, l.now(m_ei));
}

void PanelClicker::sendSwipe()
{
    const LibEi &l = libei();
    if (!l.hasCapability(m_device, kCapTouch)) {
        return;
    }
    ei_touch *touch = l.touchNew(m_device);
    l.touchDown(touch, m_swipeFrom.x(), m_swipeFrom.y());
    l.frame(m_device, l.now(m_ei));
    l.touchMotion(touch, m_swipeTo.x(), m_swipeTo.y());
    l.frame(m_device, l.now(m_ei));
    l.touchUp(touch);
    l.frame(m_device, l.now(m_ei));
    l.touchUnref(touch);
}

void PanelClicker::sendButton(bool pressed)
{
    const LibEi &l = libei();
    l.button(m_device, m_buttonCode, pressed);
    l.frame(m_device, l.now(m_ei));
}

void PanelClicker::close()
{
    m_stepTimer->stop();
    m_idleTimer->stop();
    if (m_step == Step::Release && m_device) {
        sendButton(false); // never leave a button pressed
    }
    m_step = Step::Idle;
    m_hasMotion = false;
    m_hasSwipe = false;
    m_wantTouch = false;
    m_device = nullptr;
    m_closeWhenConnected = m_connectCall != nullptr; // the reply carries the cookie needed to disconnect
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier = nullptr;
    }
    if (m_ei) {
        libei().unref(m_ei);
        m_ei = nullptr;
    }
    if (m_cookie >= 0) {
        // KWin keeps the context until told otherwise because our bus name never goes away
        QDBusMessage msg = eisCall(QStringLiteral("disconnect"));
        msg << m_cookie;
        QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
        m_cookie = -1;
    }
}
