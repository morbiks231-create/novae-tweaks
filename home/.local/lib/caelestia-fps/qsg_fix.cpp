// Workaround for Qt Quick multi-window animation timing on mixed-refresh Wayland.
//
// Qt's QSGThreadedRenderLoop uses one global animation timer when more than one
// QQuickWindow is exposed. Its interval is int(1000 / primaryScreen()->refreshRate())
// milliseconds, and QSGDefaultAnimationDriver assumes primaryScreen()'s refresh
// rate. On a 2-monitor setup where the 60 Hz HDMI output registers before the
// 144 Hz DP output, every window therefore animates at 62.5 Hz. With DP as
// primary, 1000/144 = 6.944 is truncated to 6 ms, causing 166.7 ticks/s.
//
// Only active for the qs process; all child processes pass straight through.

#include <QtCore/QObject>
#include <QtGui/QGuiApplication>
#include <QtGui/QScreen>

#include <dlfcn.h>
#include <fcntl.h>
#include <unistd.h>

#include <cstdlib>
#include <cstring>
#include <limits>
#include <string>

namespace {

// Drop our own entry from LD_PRELOAD so processes spawned by qs (launcher
// apps, Steam games, terminals) never try to preload the shim.
__attribute__((constructor)) void stripOwnPreload() {
    const char* raw = std::getenv("LD_PRELOAD");
    if (!raw || !*raw)
        return;

    std::string kept;
    const char* p = raw;
    while (*p) {
        const char* end = p;
        while (*end && *end != ':' && *end != ' ')
            ++end;
        const std::string item(p, end - p);
        if (!item.empty() && item.find("libqsg_fix.so") == std::string::npos) {
            if (!kept.empty())
                kept += ':';
            kept += item;
        }
        p = end;
        while (*p == ':' || *p == ' ')
            ++p;
    }

    if (kept.empty())
        ::unsetenv("LD_PRELOAD");
    else
        ::setenv("LD_PRELOAD", kept.c_str(), 1);
}

using PrimaryFn = QScreen* (*)();
using StartTimerFn = int (*)(QObject*, int, Qt::TimerType);

bool isQsProcess() {
    static int cached = -1;
    if (cached < 0) {
        char buf[64] = {};
        int fd = ::open("/proc/self/comm", O_RDONLY | O_CLOEXEC);
        if (fd >= 0) {
            const ssize_t n = ::read(fd, buf, sizeof(buf) - 1);
            ::close(fd);
            if (n > 0) {
                ssize_t len = n;
                while (len > 0 && (buf[len - 1] == '\n' || buf[len - 1] == '\r'))
                    --len;
                buf[len] = '\0';
            }
        }
        cached = (std::strcmp(buf, "qs") == 0 || std::strcmp(buf, "quickshell") == 0) ? 1 : 0;
    }
    return cached == 1;
}

PrimaryFn realPrimaryScreen() {
    static PrimaryFn fn = reinterpret_cast<PrimaryFn>(
        dlsym(RTLD_NEXT, "_ZN15QGuiApplication13primaryScreenEv"));
    return fn;
}

StartTimerFn realStartTimer() {
    static StartTimerFn fn = reinterpret_cast<StartTimerFn>(
        dlsym(RTLD_NEXT, "_ZN7QObject10startTimerEiN2Qt9TimerTypeE"));
    return fn;
}

} // namespace

extern "C" QScreen* qsgFixPrimaryScreen() asm("_ZN15QGuiApplication13primaryScreenEv");
extern "C" QScreen* qsgFixPrimaryScreen() {
    if (!isQsProcess()) {
        const auto fn = realPrimaryScreen();
        return fn ? fn() : nullptr;
    }

    QScreen* best = nullptr;
    qreal bestRate = -1.0;
    const auto screens = QGuiApplication::screens();
    for (QScreen* screen : screens) {
        if (!screen)
            continue;
        const qreal rate = screen->refreshRate();
        if (rate > bestRate) {
            bestRate = rate;
            best = screen;
        }
    }
    if (best)
        return best;

    const auto fn = realPrimaryScreen();
    return fn ? fn() : nullptr;
}

extern "C" int qsgFixStartTimer(QObject* self, int interval, Qt::TimerType type)
    asm("_ZN7QObject10startTimerEiN2Qt9TimerTypeE");
extern "C" int qsgFixStartTimer(QObject* self, int interval, Qt::TimerType type) {
    if (isQsProcess() && interval == 6) {
        // 1000 / 144 = 6.944 ms. Qt truncates to 6 ms -> 166.67 Hz. Rounding to
        // 7 ms gives 142.86 Hz with the correct 6.944 ms animation step (~143 fps).
        interval = 7;
    }
    const auto fn = realStartTimer();
    return fn ? fn(self, interval, type) : 0;
}

// Quickshell links jemalloc. Release idle pages off the render threads.
// A process-local symbol keeps allocator policy out of launched apps.
extern "C" {
const char *malloc_conf = "background_thread:true,max_background_threads:2,narenas:6,dirty_decay_ms:3000,muzzy_decay_ms:0,thp:never";
}
