/* For each prefix on stdin, prints the cheapest-built completions (what the
   keyboard would offer), for checking with flookup which stem they belong to.
     prefixcheck kal.dfa N < prefixes  ->  "prefix<TAB>word" lines */
#include "../kaldfa.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
int main(int argc, char **argv){
    int fd = open(argv[1], O_RDONLY); struct stat st; fstat(fd, &st);
    const uint8_t *buf = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    Kal k; if (kal_open(&k, buf, st.st_size)) return 1;
    int n = atoi(argv[2]); static KalWN heap[KAL_WCAP + 64]; static char out[64][96]; int costs[64];
    char line[256];
    while (fgets(line, sizeof line, stdin)) {
        line[strcspn(line, "\n")] = 0; if (!*line) continue;
        uint32_t u, c; int pc;
        if (kal_wwalk(&k, line, &u, &c, &pc)) { printf("%s\t-\n", line); continue; }
        KalState s; kal_state(&k, u, &s); KalCopy cp; kal_copy(&k, &s, c, &cp);
        if (s.final) printf("%s\t%s\n", line, line);
        int m = kal_wcomplete(&k, u, c, line, out, costs, n > 64 ? 64 : n, 12, heap);
        for (int i = 0; i < m; i++) printf("%s\t%s\n", line, out[i]);
    }
    return 0;
}
