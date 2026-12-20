/* Total morphological cost of words under a KALDFA03 model. */
#include "kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
int main(int argc, char **argv){
    int fd = open(argv[1], O_RDONLY); struct stat st; fstat(fd, &st);
    const uint8_t *buf = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    Kal k; if (kal_open(&k, buf, st.st_size)) return 1;
    for (int i = 2; i < argc; i++) {
        uint32_t u, c; int cost;
        if (kal_wwalk(&k, argv[i], &u, &c, &cost)) { printf("%-20s not a prefix\n", argv[i]); continue; }
        KalState s; kal_state(&k, u, &s); KalCopy cp; kal_copy(&k, &s, c, &cp);
        if (s.final) printf("%-20s cost %d\n", argv[i], cost + (int)cp.fw); else printf("%-20s prefix cost %d (not a word)\n", argv[i], cost);
    }
    return 0;
}
