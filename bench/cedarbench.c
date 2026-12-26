#define _GNU_SOURCE
#include <Limelight.h>
#include <SDL.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>

#include "sdl.h"
#include "video/video.h"
#include "util.h"

static double now_s(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double) ts.tv_sec + (double) ts.tv_nsec / 1e9;
}

static double cpu_s(void) {
  struct rusage ru;
  getrusage(RUSAGE_SELF, &ru);
  return ru.ru_utime.tv_sec + ru.ru_utime.tv_usec / 1e6 +
         ru.ru_stime.tv_sec + ru.ru_stime.tv_usec / 1e6;
}

typedef struct {
  PDECODER_RENDERER_CALLBACKS cb;
  unsigned char *buf;
  void *aus;
  int naus;
  int fps, loops;
  /* results */
  int submitted;
  double wall_feed, cpu_feed, submit_sum, submit_max;
} FEED_CTX;

typedef struct {
  size_t off;
  size_t len;
  int idr;
} AU;

static void *feed_thread(void *arg) {
  FEED_CTX *c = arg;
  AU *aus = c->aus;
  LENTRY entry;
  DECODE_UNIT du;
  memset(&du, 0, sizeof(du));
  du.bufferList = &entry;

  double t_start = now_s();
  double cpu0 = cpu_s();
  c->submitted = 0;
  for (int l = 0; l < c->loops; l++) {
    for (int i = 0; i < c->naus; i++) {
      double due = t_start + (double) c->submitted / c->fps;
      double wait = due - now_s();
      if (wait > 0.001)
        usleep((useconds_t) (wait * 1e6));
      entry.next = NULL;
      entry.data = (char *) c->buf + aus[i].off;
      entry.length = (int) aus[i].len;
      du.fullLength = (int) aus[i].len;
      du.frameType = aus[i].idr ? FRAME_TYPE_IDR : FRAME_TYPE_PFRAME;
      du.frameNumber = c->submitted;
      du.presentationTimeUs = (uint64_t) (c->submitted * 1000000.0 / c->fps);
      double s0 = now_s();
      int r = c->cb->submitDecodeUnit(&du);
      double dt = now_s() - s0;
      c->submit_sum += dt;
      if (dt > c->submit_max)
        c->submit_max = dt;
      if (r != DR_OK)
        fprintf(stderr, "cedarbench: frame %d returned %d\n", c->submitted, r);
      c->submitted++;
    }
  }
  c->wall_feed = now_s() - t_start;
  c->cpu_feed = cpu_s() - cpu0;
  usleep(200 * 1000);
  SDL_Event q;
  memset(&q, 0, sizeof(q));
  q.type = SDL_QUIT;
  SDL_PushEvent(&q);
  return NULL;
}

typedef struct {
  size_t off;
  size_t len;
} NAL;

static unsigned char *load_file(const char *path, size_t *size) {
  FILE *f = fopen(path, "rb");
  if (!f) {
    perror(path);
    return NULL;
  }
  fseek(f, 0, SEEK_END);
  long n = ftell(f);
  fseek(f, 0, SEEK_SET);
  unsigned char *buf = malloc(n > 0 ? n : 1);
  if (!buf || fread(buf, 1, n, f) != (size_t) n) {
    fprintf(stderr, "read failed: %s\n", path);
    fclose(f);
    free(buf);
    return NULL;
  }
  fclose(f);
  *size = n;
  return buf;
}

/* ue(v) first_mb_in_slice == 0 ? (skip emulation-prevention 0x03 bytes) */
static int first_mb_is_zero(const unsigned char *nal, size_t len) {
  if (len < 2)
    return 0;
  const unsigned char *p = nal + 1;
  size_t n = len - 1;
  int zeros = 0;
  for (size_t i = 0; i < n; i++) {
    unsigned char b = p[i];
    if (i >= 2 && b == 0x03 && p[i - 1] == 0 && p[i - 2] == 0)
      continue;
    if (b == 0x00) {
      zeros += 8;
      continue;
    }
    int lz = 0;
    while (lz < 8 && (b & (0x80 >> lz)) == 0)
      lz++;
    return (zeros + lz) == 0;
  }
  return 0;
}

static int split_nals(const unsigned char *buf, size_t size, NAL **out) {
  int cap = 256, n = 0;
  NAL *nals = malloc(sizeof(NAL) * cap);
  size_t i = 0;
  while (i + 3 < size) {
    if (buf[i] == 0 && buf[i + 1] == 0 && buf[i + 2] == 1) {
      size_t start = i;
      size_t hdr = i + 3;
      size_t j = hdr + 1;
      while (j + 2 < size &&
             !(buf[j] == 0 && buf[j + 1] == 0 && buf[j + 2] == 1))
        j++;
      size_t end = (j + 2 < size) ? j : size;
      if (end > hdr + 1) {
        if (n == cap) {
          cap *= 2;
          nals = realloc(nals, sizeof(NAL) * cap);
        }
        nals[n].off = start;
        nals[n].len = end - start;
        n++;
      }
      i = end;
    } else {
      i++;
    }
  }
  *out = nals;
  return n;
}

static int build_aus(const unsigned char *buf, size_t size, AU **out) {
  NAL *nals;
  int nn = split_nals(buf, size, &nals);
  AU *aus = malloc(sizeof(AU) * (nn + 1));
  int na = 0;
  int cur_has_vcl = 0;
  size_t cur_off = 0, cur_len = 0;
  int cur_idr = 0;
  for (int k = 0; k < nn; k++) {
    const unsigned char *nal = buf + nals[k].off;
    size_t sc = (nal[2] == 1) ? 3 : 4;
    int type = nal[sc] & 0x1f;
    size_t body = nals[k].len - sc;
    int is_vcl = (type == 1 || type == 5);
    int new_au = 0;
    if (type == 9)  /* AUD starts a new AU */
      new_au = 1;
    else if (is_vcl && cur_has_vcl && first_mb_is_zero(nal + sc, body))
      new_au = 1;
    else if ((type == 7 || type == 8) && cur_has_vcl)
      new_au = 1;
    if (new_au && cur_len > 0) {
      aus[na].off = cur_off;
      aus[na].len = cur_len;
      aus[na].idr = cur_idr;
      na++;
      cur_len = 0;
      cur_has_vcl = 0;
      cur_idr = 0;
    }
    if (cur_len == 0)
      cur_off = nals[k].off;
    cur_len += nals[k].len;
    if (is_vcl)
      cur_has_vcl = 1;
    if (type == 5)
      cur_idr = 1;
  }
  if (cur_len > 0) {
    aus[na].off = cur_off;
    aus[na].len = cur_len;
    aus[na].idr = cur_idr;
    na++;
  }
  free(nals);
  *out = aus;
  return na;
}

int main(int argc, char **argv) {
  const char *mode = "cedar";
  const char *path = NULL;
  int w = 640, h = 480, rotate = 90, fps = 30, loops = 1;
  int opt;
  while ((opt = getopt(argc, argv, "m:f:w:h:r:n:l:")) != -1) {
    switch (opt) {
    case 'm': mode = optarg; break;
    case 'f': path = optarg; break;
    case 'w': w = atoi(optarg); break;
    case 'h': h = atoi(optarg); break;
    case 'r': rotate = atoi(optarg); break;
    case 'n': fps = atoi(optarg); break;
    case 'l': loops = atoi(optarg); break;
    default:
      fprintf(stderr, "usage: %s -m cedar|sdl -f clip.h264 [-w W] [-h H] [-r ROT] [-n FPS] [-l LOOPS]\n", argv[0]);
      return 2;
    }
  }
  if (!path) {
    fprintf(stderr, "need -f clip.h264\n");
    return 2;
  }

  size_t size = 0;
  unsigned char *buf = load_file(path, &size);
  if (!buf)
    return 1;

  AU *aus = NULL;
  int naus = build_aus(buf, size, &aus);
  if (naus <= 0) {
    fprintf(stderr, "no access units parsed\n");
    return 1;
  }
  fprintf(stderr, "cedarbench: %s mode, %dx%d @%d fps rot %d, %d AUs x %d loops\n",
          mode, w, h, fps, rotate, naus, loops);

  PDECODER_RENDERER_CALLBACKS cb = NULL;
  if (strcmp(mode, "cedar") == 0)
    cb = &decoder_callbacks_cedar;
  else if (strcmp(mode, "sdl") == 0)
    cb = &decoder_callbacks_sdl;
  else {
    fprintf(stderr, "unknown mode %s\n", mode);
    return 2;
  }

  sdl_init(w, h, true, rotate);

  if (cb->setup(VIDEO_FORMAT_H264, w, h, fps, NULL, 0) != 0) {
    fprintf(stderr, "decoder setup failed\n");
    return 1;
  }

  FEED_CTX fc;
  memset(&fc, 0, sizeof(fc));
  fc.cb = cb;
  fc.buf = buf;
  fc.aus = aus;
  fc.naus = naus;
  fc.fps = fps;
  fc.loops = loops;

  pthread_t feeder;
  pthread_create(&feeder, NULL, feed_thread, &fc);
  usleep(50 * 1000);
  sdl_loop();
  pthread_join(feeder, NULL);

  if (strcmp(mode, "cedar") == 0)
    cedar_print_stats(" bench");
  cb->cleanup();

  printf("cedarbench: mode=%s frames=%d wall=%.2fs cpu=%.3fs cpu_pct=%.1f "
         "wall_fps=%.1f submit_avg=%.2fms submit_max=%.2fms\n",
         mode, fc.submitted, fc.wall_feed, fc.cpu_feed,
         100.0 * fc.cpu_feed / fc.wall_feed, fc.submitted / fc.wall_feed,
         1000.0 * fc.submit_sum / fc.submitted, 1000.0 * fc.submit_max);

  free(aus);
  free(buf);
  return 0;
}
