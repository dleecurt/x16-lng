/* mkx16prg - create a program for the Commander X16

   Joins the boot loader and the kernel to a single file, that can be
   loaded and started from BASIC. The input files start with their load
   address (2 bytes, low byte first).

   This file is part of LNG and covered by the GPL (see COPYING) */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define BASIC_START 0x0801
#define RAM_END     0x9f00

static unsigned char mem[RAM_END];
static unsigned int mem_end=BASIC_START;

static void fail(const char *name, const char *msg)
{
  fprintf(stderr,"mkx16prg: %s: %s\n",name,msg);
  exit(1);
}

/* load a file to its address, returns the address */
static unsigned int load(const char *name)
{
  FILE *inf;
  int lo, hi, c;
  unsigned int start, adr;

  inf=fopen(name,"rb");
  if (inf==NULL) fail(name,"can't open file");
  lo=fgetc(inf);
  hi=fgetc(inf);
  if (lo==EOF || hi==EOF) fail(name,"file is too short");
  start=adr=(unsigned int)lo | ((unsigned int)hi<<8);
  if (start<mem_end) fail(name,"overlaps with previous code");
  while ((c=fgetc(inf))!=EOF) {
    if (adr>=RAM_END) fail(name,"doesn't fit into RAM");
    mem[adr++]=(unsigned char)c;
  }
  if (ferror(inf)) fail(name,"read error");
  fclose(inf);
  mem_end=adr;
  return start;
}

int main(int argc, char **argv)
{
  FILE *outf;
  unsigned int start;
  size_t len;
  char line[16];

  if (argc!=4) {
    fprintf(stderr,"usage: mkx16prg <boot> <kernel> <output>\n");
    return 1;
  }

  mem_end=BASIC_START+32;              /* room for the BASIC line */
  start=load(argv[1]);
  load(argv[2]);

  /* 10 SYS <start> */
  sprintf(line,"%u",start);
  len=strlen(line);
  mem[BASIC_START+2]=10;
  mem[BASIC_START+4]=0x9e;
  memcpy(&mem[BASIC_START+5],line,len);
  mem[BASIC_START]=(unsigned char)((BASIC_START+6+len)&0xff);
  mem[BASIC_START+1]=(unsigned char)((BASIC_START+6+len)>>8);

  outf=fopen(argv[3],"wb");
  if (outf==NULL) fail(argv[3],"can't open file for writing");
  fputc(BASIC_START&0xff,outf);
  fputc(BASIC_START>>8,outf);
  len=mem_end-BASIC_START;
  if (fwrite(&mem[BASIC_START],1,len,outf)!=len || fclose(outf)!=0)
    fail(argv[3],"write error");

  printf("%s: $%04x-$%04x, start at $%04x\n",argv[3],BASIC_START,mem_end-1,start);
  return 0;
}
