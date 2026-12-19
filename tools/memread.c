/* memread.c — dump a physical memory region through /dev/mem, 32-bit word reads.
 *
 * For on-box discovery of the stock RGB LED registers: colorLightDaemon maps /dev/mem and drives
 * the LED by writing peripheral registers, so reading the exact regions it maps (from
 * /proc/<pid>/maps) snapshots those registers. Word-sized reads only — byte access to some
 * peripheral registers faults.
 *
 * Usage: memread <hex_phys_offset> <hex_len>   # raw little-endian words to stdout
 * Build:  zig cc -target arm-linux-musleabihf -static -Os -s -o memread.armv7 memread.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <stdint.h>

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: memread <hexoff> <hexlen>\n"); return 2; }
    unsigned long off = strtoul(argv[1], 0, 16);
    unsigned long len = strtoul(argv[2], 0, 16);
    if (len == 0) return 0;
    len = (len + 3) & ~3UL;                      /* round up to a word */
    unsigned long pagesz = sysconf(_SC_PAGESIZE);
    unsigned long base = off & ~(pagesz - 1);
    unsigned long delta = off - base;
    unsigned long span = len + delta;
    int fd = open("/dev/mem", O_RDONLY | O_SYNC);
    if (fd < 0) { perror("open /dev/mem"); return 1; }
    void *m = mmap(0, span, PROT_READ, MAP_SHARED, fd, base);
    if (m == MAP_FAILED) { perror("mmap"); return 1; }
    volatile uint32_t *p = (volatile uint32_t *)((char *)m + delta);
    uint32_t *buf = (uint32_t *)malloc(len);
    if (!buf) return 1;
    for (unsigned long i = 0; i < len / 4; i++) buf[i] = p[i];   /* each reg read exactly once */
    fwrite(buf, 1, len, stdout);
    return 0;
}
