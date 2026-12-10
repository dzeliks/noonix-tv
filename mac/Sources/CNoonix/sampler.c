// dev: samples the main thread's stack every ms (suspend, read fp/lr, walk the frame chain, resume)
#include "noonix.h"
#include <mach/mach.h>
#include <pthread.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>

#if defined(__arm64__) || defined(__aarch64__)
#define DEPTH 48
#define MAXS 40000
typedef struct { double t; int n; uintptr_t pc[DEPTH]; } nx_sample;
static nx_sample *samples;
static volatile int count, running;
static thread_t main_port;
static uintptr_t stack_hi, stack_lo;
static pthread_t sampler;
static double t0;

static double now_ms(void) {
    struct timespec ts; clock_gettime(CLOCK_UPTIME_RAW, &ts);
    return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
}
// return addresses saved by arm64e system code carry a signature in the high bits
static uintptr_t strip(uintptr_t a) { return a & 0x0000000FFFFFFFFFULL; }

static void *run(void *unused) {
    (void)unused;
    while (running && count < MAXS) {
        nx_sample *s = &samples[count];
        if (thread_suspend(main_port) == KERN_SUCCESS) {
            arm_thread_state64_t st; mach_msg_type_number_t n = ARM_THREAD_STATE64_COUNT;
            if (thread_get_state(main_port, ARM_THREAD_STATE64, (thread_state_t)&st, &n) == KERN_SUCCESS) {
                int k = 0;
                s->pc[k++] = strip((uintptr_t)arm_thread_state64_get_pc(st));
                s->pc[k++] = strip((uintptr_t)arm_thread_state64_get_lr(st));
                uintptr_t fp = (uintptr_t)arm_thread_state64_get_fp(st);
                while (k < DEPTH && fp >= stack_lo && fp + 16 <= stack_hi && (fp & 7) == 0) {
                    uintptr_t next = ((uintptr_t *)fp)[0], ret = strip(((uintptr_t *)fp)[1]);
                    if (!ret) break;
                    s->pc[k++] = ret;
                    if (next <= fp) break;
                    fp = next;
                }
                s->n = k; s->t = now_ms() - t0;
                count++;
            }
            thread_resume(main_port);
        }
        usleep(1000);
    }
    return NULL;
}

void nx_sampler_start(void) {
    if (running) return;
    if (!samples) samples = malloc(sizeof(nx_sample) * MAXS);
    if (!samples) return;
    main_port = mach_thread_self();
    pthread_t me = pthread_self();
    stack_hi = (uintptr_t)pthread_get_stackaddr_np(me);
    stack_lo = stack_hi - pthread_get_stacksize_np(me);
    count = 0; t0 = now_ms(); running = 1;
    pthread_attr_t a; pthread_attr_init(&a);
    pthread_attr_set_qos_class_np(&a, QOS_CLASS_USER_INTERACTIVE, 0);
    pthread_create(&sampler, &a, run, NULL);
}

void nx_sampler_stop(const char *path) {
    if (!running) return;
    running = 0;
    pthread_join(sampler, NULL);
    FILE *f = fopen(path, "w");
    if (!f) return;
    for (int i = 0; i < count; i++) {
        fprintf(f, "%.1f", samples[i].t);
        for (int j = 0; j < samples[i].n; j++) {
            Dl_info d;
            if (dladdr((void *)samples[i].pc[j], &d) && d.dli_fname) {
                const char *img = strrchr(d.dli_fname, '/');
                img = img ? img + 1 : d.dli_fname;
                // the app's own code (not exported): image offsets, for atos
                if (d.dli_sname && !strstr(d.dli_fname, ".app/")) fprintf(f, "|%s`%s+%lu", img, d.dli_sname, (unsigned long)(samples[i].pc[j] - (uintptr_t)d.dli_saddr));
                else fprintf(f, "|%s@%lx", img, (unsigned long)(samples[i].pc[j] - (uintptr_t)d.dli_fbase));
            } else fprintf(f, "|?%lx", (unsigned long)samples[i].pc[j]);
        }
        fputc('\n', f);
    }
    fclose(f);
}
#else
void nx_sampler_start(void) {}
void nx_sampler_stop(const char *path) { (void)path; }
#endif
