#include "QTSerial.h"
#include <fcntl.h>
#include <unistd.h>
#include <termios.h>
#include <sys/ioctl.h>
#include <poll.h>
#include <errno.h>
int qt_serial_open(const char *path) {
 int fd=open(path,O_RDWR|O_NOCTTY|O_NONBLOCK);
 if(fd<0)return -errno;
 if(ioctl(fd,TIOCEXCL)<0){int e=errno;close(fd);return -e;}
 return fd;
}
int qt_serial_configure(int fd,int baud,int even){
 struct termios t;if(tcgetattr(fd,&t)<0)return -errno;
 cfmakeraw(&t);t.c_cflag &= ~(CSIZE|CSTOPB|PARODD|PARENB|CRTSCTS);
 t.c_cflag |= CS8|CLOCAL|CREAD|(even?PARENB:0);t.c_cc[VMIN]=0;t.c_cc[VTIME]=0;
 if(cfsetspeed(&t,(speed_t)baud)<0)return -errno;
 return tcsetattr(fd,TCSANOW,&t)<0?-errno:0;
}
int qt_serial_lines(int fd,int dtr,int rts){
 int bits;if(ioctl(fd,TIOCMGET,&bits)<0)return -errno;
 bits=dtr?(bits|TIOCM_DTR):(bits&~TIOCM_DTR);
 bits=rts?(bits|TIOCM_RTS):(bits&~TIOCM_RTS);
 return ioctl(fd,TIOCMSET,&bits)<0?-errno:0;
}
int qt_serial_read(int fd,uint8_t *b,int n,int ms){
 struct pollfd p={fd,POLLIN,0};int r=poll(&p,1,ms);
 if(r<0)return errno==EINTR?0:-errno;if(!r)return 0;
 if(p.revents&(POLLERR|POLLHUP|POLLNVAL))return -EIO;
 r=(int)read(fd,b,n);return r<0?(errno==EAGAIN?0:-errno):r;
}
int qt_serial_write(int fd,const uint8_t *b,int n){
 struct pollfd p={fd,POLLOUT,0};int r=poll(&p,1,1000);
 if(r<=0)return r==0?-ETIMEDOUT:-errno;
 r=(int)write(fd,b,n);return r<0?-errno:r;
}
void qt_serial_close(int fd){if(fd>=0)close(fd);}
