/*
 * wezterm-decstbm-fix: transparent PTY proxy working around WezTerm issue #8353
 * (https://github.com/wezterm/wezterm/issues/8353), where DECSTBM sequences
 * with an empty trailing parameter (e.g. "CSI ; r" or "CSI 1 ; r") are ignored
 * instead of resetting the bottom scroll margin.
 *
 * Bubble Tea v2 / Ultraviolet emits "CSI ; r" after every scroll-region update,
 * leaving WezTerm stuck in a narrow scroll region and corrupting the TUI.
 *
 * This proxy rewrites on the child->stdout stream only:
 *   ESC [ ; r          ->  ESC [ r
 *   ESC [ <digits> ; r ->  ESC [ <digits> ; 0 r
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pty.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

static volatile sig_atomic_t g_winch = 0;
static volatile sig_atomic_t g_term_sig = 0;
static volatile sig_atomic_t g_chld = 0;

static void on_winch(int sig) {
    (void)sig;
    g_winch = 1;
}

static void on_term(int sig) {
    g_term_sig = sig;
}

static void on_chld(int sig) {
    (void)sig;
    g_chld = 1;
}

static int write_all(int fd, const uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

enum filter_state {
    ST_NORMAL = 0,
    ST_ESC,
    ST_CSI,
};

struct decstbm_filter {
    enum filter_state st;
    uint8_t csi_buf[32];
    size_t csi_len;
};

struct out_buf {
    uint8_t data[32768];
    size_t len;
};

static int ob_flush(struct out_buf *ob, int fd) {
    if (ob->len == 0) return 0;
    int rc = write_all(fd, ob->data, ob->len);
    ob->len = 0;
    return rc;
}

static int ob_push(struct out_buf *ob, int fd, const uint8_t *src, size_t n) {
    if (ob->len + n > sizeof(ob->data)) {
        if (ob_flush(ob, fd) < 0) return -1;
        if (n > sizeof(ob->data)) {
            return write_all(fd, src, n);
        }
    }
    memcpy(ob->data + ob->len, src, n);
    ob->len += n;
    return 0;
}

static int ob_push1(struct out_buf *ob, int fd, uint8_t b) {
    return ob_push(ob, fd, &b, 1);
}

static bool is_single_trailing_semi(const uint8_t *buf, size_t len) {
    if (len == 0 || buf[len - 1] != ';') return false;
    for (size_t i = 0; i + 1 < len; i++) {
        if (buf[i] < '0' || buf[i] > '9') return false;
    }
    return true;
}

static int filter_feed(struct decstbm_filter *f, struct out_buf *ob, int out_fd,
                       const uint8_t *in, size_t len) {
    for (size_t i = 0; i < len; i++) {
        uint8_t b = in[i];
        switch (f->st) {
        case ST_NORMAL:
            if (b == 0x1b) {
                f->st = ST_ESC;
            } else {
                if (ob_push1(ob, out_fd, b) < 0) return -1;
            }
            break;

        case ST_ESC:
            if (b == '[') {
                f->st = ST_CSI;
                f->csi_len = 0;
            } else if (b == 0x1b) {
                if (ob_push1(ob, out_fd, 0x1b) < 0) return -1;
            } else {
                uint8_t pair[2] = {0x1b, b};
                if (ob_push(ob, out_fd, pair, 2) < 0) return -1;
                f->st = ST_NORMAL;
            }
            break;

        case ST_CSI:
            if ((b >= '0' && b <= '9') || b == ';') {
                if (f->csi_len < sizeof(f->csi_buf)) {
                    f->csi_buf[f->csi_len++] = b;
                } else {
                    static const uint8_t hdr[2] = {0x1b, '['};
                    if (ob_push(ob, out_fd, hdr, 2) < 0) return -1;
                    if (ob_push(ob, out_fd, f->csi_buf, f->csi_len) < 0) return -1;
                    if (ob_push1(ob, out_fd, b) < 0) return -1;
                    f->csi_len = 0;
                    f->st = ST_NORMAL;
                }
            } else if (b == 'r' && is_single_trailing_semi(f->csi_buf, f->csi_len)) {
                if (f->csi_len == 1) {
                    /* ESC [ ; r  ->  ESC [ r */
                    static const uint8_t rep[3] = {0x1b, '[', 'r'};
                    if (ob_push(ob, out_fd, rep, 3) < 0) return -1;
                } else {
                    /* ESC [ <digits> ; r  ->  ESC [ <digits> ; 0 r */
                    static const uint8_t hdr[2] = {0x1b, '['};
                    static const uint8_t tail[2] = {'0', 'r'};
                    if (ob_push(ob, out_fd, hdr, 2) < 0) return -1;
                    if (ob_push(ob, out_fd, f->csi_buf, f->csi_len) < 0) return -1;
                    if (ob_push(ob, out_fd, tail, 2) < 0) return -1;
                }
                f->csi_len = 0;
                f->st = ST_NORMAL;
            } else {
                static const uint8_t hdr[2] = {0x1b, '['};
                if (ob_push(ob, out_fd, hdr, 2) < 0) return -1;
                if (ob_push(ob, out_fd, f->csi_buf, f->csi_len) < 0) return -1;
                f->csi_len = 0;
                if (b == 0x1b) {
                    f->st = ST_ESC;
                } else {
                    if (ob_push1(ob, out_fd, b) < 0) return -1;
                    f->st = ST_NORMAL;
                }
            }
            break;
        }
    }
    return ob_flush(ob, out_fd);
}

static int filter_flush(struct decstbm_filter *f, struct out_buf *ob, int out_fd) {
    if (f->st == ST_ESC) {
        if (ob_push1(ob, out_fd, 0x1b) < 0) return -1;
    } else if (f->st == ST_CSI) {
        static const uint8_t hdr[2] = {0x1b, '['};
        if (ob_push(ob, out_fd, hdr, 2) < 0) return -1;
        if (ob_push(ob, out_fd, f->csi_buf, f->csi_len) < 0) return -1;
    }
    f->st = ST_NORMAL;
    f->csi_len = 0;
    return ob_flush(ob, out_fd);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s <command> [args...]\n", argv[0]);
        return 2;
    }

    if (!isatty(STDIN_FILENO) || !isatty(STDOUT_FILENO)) {
        execvp(argv[1], &argv[1]);
        perror(argv[1]);
        return 127;
    }

    struct termios orig_tio;
    if (tcgetattr(STDIN_FILENO, &orig_tio) < 0) {
        execvp(argv[1], &argv[1]);
        perror(argv[1]);
        return 127;
    }

    struct winsize ws;
    memset(&ws, 0, sizeof(ws));
    if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) < 0) {
        ws.ws_row = 24;
        ws.ws_col = 80;
    }

    int master_fd = -1;
    pid_t pid = forkpty(&master_fd, NULL, &orig_tio, &ws);
    if (pid < 0) {
        perror("forkpty");
        return 1;
    }

    if (pid == 0) {
        execvp(argv[1], &argv[1]);
        perror(argv[1]);
        _exit(127);
    }

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_winch;
    sigaction(SIGWINCH, &sa, NULL);

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_term;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGHUP, &sa, NULL);

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_chld;
    sigaction(SIGCHLD, &sa, NULL);

    struct termios raw_tio = orig_tio;
    cfmakeraw(&raw_tio);
    tcsetattr(STDIN_FILENO, TCSANOW, &raw_tio);

    struct decstbm_filter filt;
    memset(&filt, 0, sizeof(filt));
    struct out_buf ob;
    ob.len = 0;

    bool stdin_open = true;
    bool child_exited = false;
    int status = 0;
    uint8_t buf[16384];

    for (;;) {
        if (g_winch) {
            g_winch = 0;
            struct winsize nws;
            if (ioctl(STDIN_FILENO, TIOCGWINSZ, &nws) == 0) {
                ioctl(master_fd, TIOCSWINSZ, &nws);
            }
        }
        if (g_term_sig) {
            int s = g_term_sig;
            g_term_sig = 0;
            kill(pid, s);
        }
        if (g_chld && !child_exited) {
            g_chld = 0;
            pid_t w = waitpid(pid, &status, WNOHANG);
            if (w == pid) {
                child_exited = true;
            }
        }

        struct pollfd fds[2];
        nfds_t nfds = 0;
        fds[nfds].fd = master_fd;
        fds[nfds].events = POLLIN;
        nfds++;
        if (stdin_open && !child_exited) {
            fds[nfds].fd = STDIN_FILENO;
            fds[nfds].events = POLLIN;
            nfds++;
        }

        int timeout_ms = child_exited ? 20 : -1;
        int rc = poll(fds, nfds, timeout_ms);
        if (rc < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (rc == 0 && child_exited) {
            break;
        }

        if (fds[0].revents & (POLLIN | POLLHUP | POLLERR)) {
            ssize_t n = read(master_fd, buf, sizeof(buf));
            if (n > 0) {
                if (filter_feed(&filt, &ob, STDOUT_FILENO, buf, (size_t)n) < 0) {
                    break;
                }
            } else if (n == 0 || (n < 0 && errno != EINTR && errno != EAGAIN)) {
                break;
            }
        }

        if (stdin_open && !child_exited && nfds > 1 &&
            (fds[1].revents & (POLLIN | POLLHUP | POLLERR))) {
            ssize_t n = read(STDIN_FILENO, buf, sizeof(buf));
            if (n > 0) {
                if (write_all(master_fd, buf, (size_t)n) < 0) {
                    break;
                }
            } else if (n == 0 || (n < 0 && errno != EINTR && errno != EAGAIN)) {
                stdin_open = false;
            }
        }
    }

    filter_flush(&filt, &ob, STDOUT_FILENO);
    close(master_fd);

    if (!child_exited) {
        while (waitpid(pid, &status, 0) < 0) {
            if (errno != EINTR) break;
        }
    }

    tcsetattr(STDIN_FILENO, TCSANOW, &orig_tio);

    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 0;
}
