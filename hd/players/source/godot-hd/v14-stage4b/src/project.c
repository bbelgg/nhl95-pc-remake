#include <stdint.h>
#include <math.h>
// Orthographic depth test in registered sprite space. RGB stores local U,V,part.
void project(int w,int h,const float *p,const float *attr,const int *tris,int count,uint8_t *out,float *z){
 for(int i=0;i<count;i++,tris+=3){
  const float *a=p+3*tris[0],*b=p+3*tris[1],*c=p+3*tris[2];
  float x1=b[0]-a[0],y1=b[1]-a[1],x2=c[0]-a[0],y2=c[1]-a[1],det=x1*y2-x2*y1;
  if(fabsf(det)<1e-6f)continue;
  const float *u=attr+3*tris[0],*v=attr+3*tris[1],*q=attr+3*tris[2];
  int x0=fmaxf(0,floorf(fminf(a[0],fminf(b[0],c[0])))),xmax=fminf(w,ceilf(fmaxf(a[0],fmaxf(b[0],c[0]))));
  int y0=fmaxf(0,floorf(fminf(a[1],fminf(b[1],c[1])))),ymax=fminf(h,ceilf(fmaxf(a[1],fmaxf(b[1],c[1]))));
  for(int y=y0;y<ymax;y++)for(int x=x0;x<xmax;x++){
   float dx=x+.5f-a[0],dy=y+.5f-a[1],r=(dx*y2-dy*x2)/det,s=(dy*x1-dx*y1)/det,t=1-r-s;
   if(r<0||s<0||t<0)continue;
   int k=y*w+x;
   float d=t*a[2]+r*b[2]+s*c[2];
   if(d<z[k])continue;
   z[k]=d;
   for(int j=0;j<3;j++)out[3*k+j]=(uint8_t)fminf(255,fmaxf(0,t*u[j]+r*v[j]+s*q[j]+.5f));
  }
 }
}
