/* How early the keyboard suggests everyday word forms.
     evalpred kal.dfa kal.frq kal.bg forms.tsv [W]
   forms.tsv: "label<TAB>form". For each form: the first number of letters
   after which it is among the three suggestions (kal_predict, the keyboard's
   own logic). Prints, per label and overall: share suggested before being
   typed in full, and average share of letters saved. W: ranking weight
   (kal_rank_w; 0 = today's cost-then-length order). */
#include "kalpredict.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
static const uint8_t* map(const char*p,size_t*sz){ int fd=open(p,O_RDONLY); struct stat st; fstat(fd,&st); *sz=st.st_size;
    return mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0); }
typedef struct { char label[32]; long n, hit; double saved; } Stat;
int main(int argc,char**argv){
    size_t s1,s2,s3; Kal k; Freq f; Bg bg;
    kal_open(&k,map(argv[1],&s1),s1); freq_open(&f,map(argv[2],&s2),s2); bg_open(&bg,map(argv[3],&s3),s3);
    if(argc>5) kal_rank_w=atoi(argv[5]);
    if(argc>6) kal_rank_l=atoi(argv[6]); else if(argc>5) kal_rank_l=1;
    if(argc>7) kal_rank_p=atoi(argv[7]);
    FILE*in=fopen(argv[4],"r"); char line[512]; Stat st[64]; int ns=0; long N=0,H=0; double S=0;
    FILE*miss=getenv("MISSES")?fopen(getenv("MISSES"),"w"):NULL;
    while(fgets(line,sizeof line,in)){
        line[strcspn(line,"\n")]=0; char*tab=strchr(line,'\t'); if(!tab) continue; *tab=0; const char*w=tab+1;
        int L=(int)strlen(w), chars=0, found=0, typed=0;
        for(const char*p=w;*p;p++) if(((unsigned char)*p&0xC0)!=0x80) chars++;
        char pre[256]; Cand out[8];
        for(const char*p=w; *p && !found; ){
            int cl=1; unsigned char c=*p; if(c>=0xF0)cl=4; else if(c>=0xE0)cl=3; else if(c>=0xC0)cl=2;
            p+=cl; typed++;
            if(p-w>=L) break;
            memcpy(pre,w,p-w); pre[p-w]=0;
            int n=kal_predict(&k,&f,pre,out,3);
            for(int i=0;i<n;i++) if(!strcmp(out[i].w,w)){ found=1; break; }
        }
        int si; for(si=0;si<ns;si++) if(!strcmp(st[si].label,line)) break;
        if(si==ns){ snprintf(st[ns].label,32,"%s",line); st[ns].n=st[ns].hit=0; st[ns].saved=0; ns++; }
        double sv = found ? (double)(chars-typed)/chars : 0;
        st[si].n++; N++; if(found){ st[si].hit++; H++; } st[si].saved+=sv; S+=sv;
        if(miss && !found) fprintf(miss,"%s\t%s\n",line,w);
    }
    for(int i=0;i<ns;i++) printf("%-12s %5ld forms  suggested early %5.1f%%  letters saved %5.1f%%\n",
        st[i].label,st[i].n,100.0*st[i].hit/st[i].n,100.0*st[i].saved/st[i].n);
    printf("ALL(W=%d/%d)  %5ld forms  suggested early %5.1f%%  letters saved %5.1f%%\n",kal_rank_w,kal_rank_l,N,100.0*H/N,100.0*S/N);
    if(miss) fclose(miss);
    return 0;
}
