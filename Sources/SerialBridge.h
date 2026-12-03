#ifndef XCOM_SERIAL_BRIDGE_H
#define XCOM_SERIAL_BRIDGE_H

#include <errno.h>
#include <fcntl.h>
#include <IOKit/serial/ioss.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

static inline int xcom_ioctl_set_baud(int fd, unsigned long baud) {
    speed_t speed = (speed_t)baud;
    return ioctl(fd, IOSSIOSPEED, &speed);
}

static inline int xcom_ioctl_set_exclusive(int fd) {
    return ioctl(fd, TIOCEXCL);
}

static inline int xcom_ioctl_set_modem_lines(int fd, int dtr, int rts) {
    int status = 0;
    if (ioctl(fd, TIOCMGET, &status) == -1) {
        return -1;
    }
    if (dtr) {
        status |= TIOCM_DTR;
    } else {
        status &= ~TIOCM_DTR;
    }
    if (rts) {
        status |= TIOCM_RTS;
    } else {
        status &= ~TIOCM_RTS;
    }
    return ioctl(fd, TIOCMSET, &status);
}

static inline int xcom_open_serial(const char *path) {
    return open(path, O_RDWR | O_NOCTTY | O_NONBLOCK);
}

static inline void xcom_termios_set_vmin_vtime(struct termios *t, cc_t vmin, cc_t vtime) {
    t->c_cc[VMIN] = vmin;
    t->c_cc[VTIME] = vtime;
}

#endif /* XCOM_SERIAL_BRIDGE_H */
