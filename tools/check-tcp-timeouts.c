// Link the isolated Linux and Darwin IR functions separately. Every clock
// read, delay and I/O result is scripted, so there is no scheduler tolerance.
#include <assert.h>
#include <stdint.h>
#include <stdio.h>

int lml_tcp_send_timeout(int64_t fd, const void *buf, int len, int timeout_ms);
int lml_tcp_recv(int64_t fd, void *buf, int cap, int timeout_ms);

static int64_t now, delay;
static int first, calls, error;
static char bytes[2];

int64_t lml_time_monotonic_ns(void) { return now; }
void lml_time_sleep_ns(int64_t ns) { delay += ns; now += ns; }

// Return a short count, EINTR or EAGAIN on the first operation. A retry
// always succeeds, so issuing one after the deadline changes the result.
static int64_t transfer(const void *buf, int64_t n) {
    if (++calls == 1) {
        assert(buf == bytes && n == 2);
        now += first == -11 ? 750000 : 1000000;
        return first;
    }
    int offset = first > 0 ? first : 0;
    assert(buf == bytes + offset && n == 2 - offset);
    return n;
}

// Linux reports negative errno directly.
int64_t lml_linux_syscall6_by_id(int id, int64_t, int64_t buf, int64_t n,
                                 int64_t, int64_t, int64_t) {
    assert(id == 34);
    return transfer((void *)buf, n);
}
int64_t lml_linux_sys_recvfrom(int64_t, int64_t buf, int64_t n, int64_t, int64_t, int64_t) {
    return transfer((void *)buf, n);
}
struct mock_pollfd {
    int32_t fd;
    int16_t events;
    int16_t revents;
};

struct mock_timespec {
    int64_t tv_sec;
    int64_t tv_nsec;
};

int64_t lml_linux_sys_ppoll(int64_t pfd_i, int64_t nfds, int64_t ts_i, int64_t, int64_t) {
    struct mock_pollfd *pfd = (struct mock_pollfd *)(uintptr_t)pfd_i;
    const struct mock_timespec *ts = (const struct mock_timespec *)(uintptr_t)ts_i;
    assert(nfds == 1 && pfd != NULL && ts != NULL);
    int64_t wait_ns = ts->tv_sec * 1000000000LL + ts->tv_nsec;
    if ((pfd->events & 4) && wait_ns <= 250000) {
        delay += wait_ns;
        now += wait_ns;
        return 0;
    }
    pfd->revents = pfd->events;
    return 1;
}

// Darwin reports -1 and sets errno. Mock poll verifies POLLOUT readiness/timeout.
int *__error(void) { return &error; }
int poll(void *pfd_v, int nfds, int timeout_ms) {
    struct mock_pollfd *pfd = (struct mock_pollfd *)pfd_v;
    assert(nfds == 1 && pfd != NULL);
    if ((pfd->events & 4) && timeout_ms <= 1) {
        delay += 250000;
        now += 250000;
        return 0;
    }
    pfd->revents = pfd->events;
    return 1;
}
int64_t send(int, const void *buf, int64_t n, int) {
    int64_t result = transfer(buf, n);
    if (result >= 0) return result;
    error = result == -11 ? 35 : 4;
    return -1;
}
int64_t recv(int fd, void *buf, int64_t n, int flags) { return send(fd, buf, n, flags); }

static int check(int receive, int initial, int timeout_ms, int expected, int attempts) {
    first = initial;
    now = 123000000;
    calls = delay = 0;
    int result = receive ? lml_tcp_recv(7, bytes, 2, timeout_ms)
                         : lml_tcp_send_timeout(7, bytes, 2, timeout_ms);
    if (result == expected && calls == attempts &&
        (initial != -11 || timeout_ms != 1 || delay <= 250000)) return 0;
    fprintf(stderr, "%s first=%d timeout=%dms result=%d calls=%d sleep=%lldns\n",
            receive ? "recv" : "send", initial, timeout_ms, result, calls, (long long)delay);
    return 1;
}

int main(void) {
    int failures = 0;
    const int short_or_retry[] = {1, -4, -11};
    for (int i = 0; i < 3; ++i) {
        failures += check(0, short_or_retry[i], 1, 0, 1);
        failures += check(0, short_or_retry[i], 5, 1, 2);
    }
    failures += check(1,  -4, 1, -1, 1);
    failures += check(1,  -4, 5,  2, 2);
    failures += check(0, -11, 0,  1, 2); // default 50 ms
    failures += check(0,   2, 1,  1, 1); // full send consumes its whole budget
    // Validate fd bounds and null buffers without invoking syscalls.
    calls = 0;
    if (lml_tcp_send_timeout(-1, bytes, 0, 10) != 0 || calls != 0) failures++;
    if (lml_tcp_send_timeout(4294967297LL, bytes, 0, 10) != 0 || calls != 0) failures++;
    if (lml_tcp_send_timeout(7, bytes, 0, 10) != 1 || calls != 0) failures++;
    if (lml_tcp_send_timeout(7, NULL, 0, 10) != 1 || calls != 0) failures++;
    if (lml_tcp_send_timeout(7, NULL, 2, 10) != 0 || calls != 0) failures++;
    if (lml_tcp_recv(7, NULL, 2, 10) != -2 || calls != 0) failures++;
    return failures != 0;
}
