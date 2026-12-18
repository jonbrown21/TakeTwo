#pragma once
#include <stdint.h>
int qt_serial_open(const char *path);
int qt_serial_configure(int fd, int baud, int even);
int qt_serial_lines(int fd, int dtr, int rts);
int qt_serial_read(int fd, uint8_t *buffer, int length, int milliseconds);
int qt_serial_write(int fd, const uint8_t *buffer, int length);
void qt_serial_close(int fd);
