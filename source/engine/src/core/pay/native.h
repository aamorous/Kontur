#ifndef KP_PAY_NATIVE_H
#define KP_PAY_NATIVE_H
int kp_start(int store);
int kp_call(int op, const unsigned char *arg, int length, int consume);
int kp_next(unsigned char *out, int capacity);
#endif
