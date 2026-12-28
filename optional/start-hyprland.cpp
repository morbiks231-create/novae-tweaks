// start-hyprland: crash-resilient supervisor for Hyprland (GDM/Wayland session).
//
// Keeps the login session alive and relaunches Hyprland when it dies without a
// clean shutdown. Hyprland signals a clean logout by writing "end" to the
// --watchdog-fd pipe before exiting; only that path ends the session.
//
// Differences from the upstream 0.57.2 start-hyprland:
//  - no unsafe signal handler that could self-join its worker thread and abort;
//    SIGTERM/SIGINT just terminate the supervisor and the child gets SIGKILL
//    via PR_SET_PDEATHSIG;
//  - restarts on ANY exit without "end", including a crash before the first
//    "vax" readiness byte (upstream treated that as a clean exit);
//  - retry delay/backoff, crash logging and safe-mode after a rapid crash loop.

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <poll.h>
#include <string>
#include <string_view>
#include <sys/prctl.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {

constexpr const char* HELP_INFO =
    "start-hyprland - crash-resilient Hyprland session supervisor.\n"
    "Usage: start-hyprland [--path /path/to/Hyprland] [-- [Hyprland args...]]\n"
    "Any arguments after -- are passed to Hyprland.\n";

void logLine(const char* level, const std::string& message) {
    const std::time_t now = std::time(nullptr);
    struct tm        tm {};
    localtime_r(&now, &tm);
    char stamp[32];
    std::strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", &tm);
    std::fprintf(stderr, "%s start-hyprland[%d] %s: %s\n", stamp, static_cast<int>(getpid()), level, message.c_str());
    std::fflush(stderr);
}

void resetChildSignals() {
    std::signal(SIGTERM, SIG_DFL);
    std::signal(SIGINT, SIG_DFL);
    std::signal(SIGPIPE, SIG_DFL);
    std::signal(SIGCHLD, SIG_DFL);
    std::signal(SIGHUP, SIG_DFL);
}

void processEvents(const std::string& chunk, std::string& pending, bool& sawEnd, bool& sawReady, bool& locked) {
    pending += chunk;
    constexpr std::string_view tokens[] = {"unlock", "lock", "vax", "end"};
    while (!pending.empty()) {
        bool progressed = false;
        for (const auto token : tokens) {
            if (pending.compare(0, token.size(), token) == 0) {
                if (token == "unlock")
                    locked = false;
                else if (token == "lock")
                    locked = true;
                else if (token == "vax")
                    sawReady = true;
                else if (token == "end")
                    sawEnd = true;
                pending.erase(0, token.size());
                progressed = true;
                break;
            }
        }
        if (progressed)
            continue;
        // Wait for the rest of a partially received token.
        bool isPrefix = false;
        for (const auto token : tokens) {
            if (token.size() > pending.size() && token.compare(0, pending.size(), pending) == 0) {
                isPrefix = true;
                break;
            }
        }
        if (isPrefix)
            break;
        // Unknown byte: drop it and resynchronise.
        pending.erase(0, 1);
    }
    if (pending.size() > 32)
        pending.erase(0, pending.size() - 32);
}

int waitForChild(pid_t pid, int& status) {
    for (;;) {
        const pid_t ret = waitpid(pid, &status, 0);
        if (ret == pid)
            return 0;
        if (ret < 0 && errno == EINTR)
            continue;
        return ret < 0 ? -errno : -1;
    }
}

} // namespace

int main(int argc, char** argv) {
    std::string              hyprlandPath = "/usr/bin/Hyprland";
    std::vector<std::string> extraArgs;

    for (int i = 1; i < argc; ++i) {
        const std::string_view arg = argv[i];
        if (arg == "--") {
            for (int j = i + 1; j < argc; ++j)
                extraArgs.emplace_back(argv[j]);
            break;
        }
        if (arg == "-h" || arg == "--help") {
            std::fputs(HELP_INFO, stdout);
            return 0;
        }
        if (arg == "--path" || arg == "-p") {
            if (i + 1 >= argc) {
                std::fprintf(stderr, "%s requires a path\n", argv[i]);
                return 1;
            }
            hyprlandPath = argv[++i];
            continue;
        }
        if (arg == "--no-nixgl" || arg == "--force-nixgl")
            continue;
        // Compatibility: ignore unknown supervisor args, but never swallow
        // arguments meant for Hyprland after "--".
        logLine("WARN", "ignoring unknown supervisor argument: " + std::string(arg));
    }

    logLine("INFO", "session supervisor started (Hyprland=" + hyprlandPath + ")");

    unsigned    consecutiveRapidCrashes = 0;
    unsigned    totalCrashes            = 0;
    bool        locked                  = false;

    for (;;) {
        int pipefd[2] = {-1, -1};
        if (pipe(pipefd) != 0) {
            logLine("ERR", std::string("pipe() failed: ") + std::strerror(errno));
            return 1;
        }

        // Read end is private to the supervisor and non-blocking.
        fcntl(pipefd[0], F_SETFD, FD_CLOEXEC);
        const int readFlags = fcntl(pipefd[0], F_GETFL, 0);
        if (readFlags >= 0)
            fcntl(pipefd[0], F_SETFL, readFlags | O_NONBLOCK);
        // Write end must be inherited by Hyprland; its number is passed in argv.
        fcntl(pipefd[1], F_SETFD, 0);

        const bool safeMode = consecutiveRapidCrashes >= 3;
        const bool startLocked = locked;

        const pid_t pid = fork();
        if (pid < 0) {
            logLine("ERR", std::string("fork() failed: ") + std::strerror(errno));
            close(pipefd[0]);
            close(pipefd[1]);
            std::this_thread::sleep_for(std::chrono::seconds(2));
            continue;
        }

        if (pid == 0) {
            // Child: become Hyprland.
            close(pipefd[0]);
            resetChildSignals();

            if (prctl(PR_SET_PDEATHSIG, SIGKILL) != 0)
                _exit(126);
            if (getppid() == 1)
                _exit(126);

            const std::string fdArg = std::to_string(pipefd[1]);
            std::vector<std::string> args;
            args.reserve(3 + extraArgs.size());
            args.push_back(hyprlandPath);
            args.push_back("--watchdog-fd");
            args.push_back(fdArg);
            if (startLocked)
                args.push_back("--locked");
            if (safeMode)
                args.push_back("--safe-mode");
            for (const auto& arg : extraArgs)
                args.push_back(arg);

            std::vector<char*> cargs;
            cargs.reserve(args.size() + 1);
            for (auto& arg : args)
                cargs.push_back(arg.data());
            cargs.push_back(nullptr);

            execvp(hyprlandPath.c_str(), cargs.data());
            std::fprintf(stderr, "%s start-hyprland[%d] ERR: execvp(%s) failed: %s\n", "start", static_cast<int>(getpid()),
                         hyprlandPath.c_str(), std::strerror(errno));
            _exit(127);
        }

        // Parent: supervise Hyprland.
        close(pipefd[1]);

        const auto launchTime = std::chrono::steady_clock::now();
        bool        sawEnd     = false;
        bool        sawReady   = false;
        bool        exited     = false;
        int         status     = 0;
        std::string eventTail;

        while (!exited) {
            struct pollfd pfd {
                .fd      = pipefd[0],
                .events  = POLLIN,
                .revents = 0,
            };
            const int pollRet = poll(&pfd, 1, 250);

            if (pollRet > 0) {
                if (pfd.revents & POLLIN) {
                    char buf[4096];
                    for (;;) {
                        const ssize_t n = read(pipefd[0], buf, sizeof(buf));
                        if (n > 0)
                            processEvents(std::string(buf, static_cast<size_t>(n)), eventTail, sawEnd, sawReady, locked);
                        else
                            break;
                    }
                }
                if (pfd.revents & POLLNVAL) {
                    logLine("ERR", "watchdog pipe became invalid");
                    break;
                }
                if (pfd.revents & (POLLHUP | POLLERR)) {
                    // Child closed its end (or died). wait for exit status.
                    if (waitForChild(pid, status) != 0)
                        logLine("ERR", "waitpid() failed");
                    exited = true;
                    break;
                }
            }

            int wstatus = 0;
            const pid_t wret = waitpid(pid, &wstatus, WNOHANG);
            if (wret == pid) {
                status = wstatus;
                // Drain any last bytes ("end") written just before exit.
                char buf[4096];
                for (;;) {
                    const ssize_t n = read(pipefd[0], buf, sizeof(buf));
                    if (n > 0)
                        processEvents(std::string(buf, static_cast<size_t>(n)), eventTail, sawEnd, sawReady, locked);
                    else
                        break;
                }
                exited = true;
            } else if (wret < 0 && errno != EINTR) {
                logLine("ERR", std::string("waitpid() failed: ") + std::strerror(errno));
                exited = true;
            }
        }

        close(pipefd[0]);

        const auto runtime = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - launchTime).count();

        std::string reason;
        if (WIFEXITED(status))
            reason = "exit code " + std::to_string(WEXITSTATUS(status));
        else if (WIFSIGNALED(status)) {
            const int sig = WTERMSIG(status);
            reason = "signal " + std::to_string(sig) + " (" + strsignal(sig) + ")";
        } else
            reason = "unknown status " + std::to_string(status);

        if (sawEnd) {
            logLine("INFO", "Hyprland exited cleanly (" + reason + ", uptime " + std::to_string(runtime) + " ms); ending session");
            return 0;
        }

        ++totalCrashes;
        if (runtime < 5000)
            ++consecutiveRapidCrashes;
        else
            consecutiveRapidCrashes = 0;

        const unsigned delaySec = std::min(5u, std::max(1u, consecutiveRapidCrashes));
        logLine("ERR", "Hyprland died WITHOUT clean shutdown (" + reason + ", ready=" + (sawReady ? "yes" : "no") +
                           ", uptime " + std::to_string(runtime) + " ms); crash #" + std::to_string(totalCrashes) +
                           ", restarting in " + std::to_string(delaySec) + "s" +
                           (consecutiveRapidCrashes >= 3 ? " with --safe-mode" : ""));

        std::this_thread::sleep_for(std::chrono::seconds(delaySec));
    }
}
