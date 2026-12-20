/* First-character case folding for prediction.
   The keyboard auto-capitalises sentence starts, so the typed prefix and the
   corpus form of the same word routinely differ in exactly one place: the
   first letter. Folding is deliberately limited to what Greenlandic text uses
   (A-Z and the Danish Æ Ø Å); it never changes byte length, which lets a
   display form be built by overwriting the first character in place. */
#ifndef KALCASE_H
#define KALCASE_H
#include <string.h>

/* UTF-8 length of the first character */
static inline int kal_c1len(const char *s){
    unsigned char c = (unsigned char)s[0];
    return c>=0xF0?4 : c>=0xE0?3 : c>=0xC0?2 : 1;
}
/* write the case-variant of s's first char into v (no NUL); returns its byte
   length, or 0 when the first char has no variant in our set */
static inline int kal_variant_first(const char *s, int to_lower, char v[4]){
    unsigned char a=(unsigned char)s[0], b=(unsigned char)s[1];
    if (to_lower) {
        if (a>='A' && a<='Z'){ v[0]=(char)(a+0x20); return 1; }
        if (a==0xC3 && (b==0x86||b==0x98||b==0x85)){ v[0]=(char)a; v[1]=(char)(b+0x20); return 2; }
    } else {
        if (a>='a' && a<='z'){ v[0]=(char)(a-0x20); return 1; }
        if (a==0xC3 && (b==0xA6||b==0xB8||b==0xA5)){ v[0]=(char)a; v[1]=(char)(b-0x20); return 2; }
    }
    return 0;
}
static inline int kal_is_upper_first(const char *s){
    unsigned char a=(unsigned char)s[0], b=(unsigned char)s[1];
    return (a>='A'&&a<='Z') || (a==0xC3 && (b==0x86||b==0x98||b==0x85));
}
#endif
