// stream power + thermal erosion, A* roads. build: gcc -O3 -march=native -ffast-math -shared -fPIC -o sp.so sp.c -lm
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdint.h>
typedef struct{float k;int i;}HN;
static void hpush(HN*h,int*n,float k,int i){int c=(*n)++;while(c){int p=(c-1)>>1;if(h[p].k<=k)break;h[c]=h[p];c=p;}h[c].k=k;h[c].i=i;}
static HN hpop(HN*h,int*n){HN r=h[0],l=h[--(*n)];int c=0;for(;;){int a=2*c+1;if(a>=*n)break;if(a+1<*n&&h[a+1].k<h[a].k)a++;if(h[a].k>=l.k)break;h[c]=h[a];c=a;}h[c]=l;return r;}
static const int DX[8]={1,-1,0,0,1,1,-1,-1},DY[8]={0,0,1,-1,1,-1,1,-1};
// h: heights. U: slope scale UK per step units. fixedm: 1 = base level. talus: max slope
void sp(float*h,const float*U,const uint8_t*fx,const float*tal,int N,float dx,float m,float K,float dt,int iters,uint32_t seed){
 int M=N*N;int*rcv=malloc(M*4),*ord=malloc(M*4);float*fl=malloc(M*4),*A=malloc(M*4),*len=malloc(M*4);uint8_t*done=malloc(M);HN*hp=malloc(sizeof(HN)*(M+8)*2);
 for(int it=0;it<iters;it++){
  // priority flood gives order and receivers (depressions drain over their pass)
  memset(done,0,M);int n=0,no=0;
  for(int i=0;i<M;i++){int x=i%N,y=i/N;if(fx[i]||!x||!y||x==N-1||y==N-1){done[i]=1;rcv[i]=i;len[i]=dx;fl[i]=h[i];hpush(hp,&n,h[i],i);}}
  while(n){HN t=hpop(hp,&n);int i=t.i;ord[no++]=i;int x=i%N,y=i/N;
   for(int d=0;d<8;d++){int X=x+DX[d],Y=y+DY[d];if(X<0||Y<0||X>=N||Y>=N)continue;int j=Y*N+X;if(done[j])continue;done[j]=1;rcv[j]=i;len[j]=d<4?dx:dx*1.41421356f;
    fl[j]=h[j]>t.k+1e-2f?h[j]:t.k+1e-2f;hpush(hp,&n,fl[j],j);}}
  // steepest receiver where one exists
  for(int i=0;i<M;i++){if(rcv[i]==i)continue;int x=i%N,y=i/N;float b=0;int bj=-1;float bl=0;for(int d=0;d<8;d++){int X=x+DX[d],Y=y+DY[d];if(X<0||Y<0||X>=N||Y>=N)continue;int j=Y*N+X;float l=d<4?dx:dx*1.41421356f;float s=(fl[i]-fl[j])/l;
     seed=seed*1664525u+1013904223u; s*=0.92f+0.16f*(seed>>8)/16777216.f; if(s>b){b=s;bj=j;bl=l;}}
   if(bj>=0){rcv[i]=bj;len[i]=bl;}}
  // topological order from receivers
  {int*nd=calloc(M+1,4),*st=ord;for(int i=0;i<M;i++)if(rcv[i]!=i)nd[rcv[i]+1]++;for(int i=0;i<M;i++)nd[i+1]+=nd[i];int*ch=malloc(M*4),*c=malloc(M*4);memcpy(c,nd,M*4);for(int i=0;i<M;i++)if(rcv[i]!=i)ch[c[rcv[i]]++]=i;
   int a=0,b=0;for(int i=0;i<M;i++)if(rcv[i]==i)st[b++]=i;while(a<b){int i=st[a++];for(int k=nd[i];k<nd[i+1];k++)st[b++]=ch[k];}no=b;free(nd);free(ch);free(c);}
  for(int i=0;i<M;i++)A[i]=(dx/64.f)*(dx/64.f);for(int k=no-1;k>=0;k--){int i=ord[k];if(rcv[i]!=i)A[rcv[i]]+=A[i];}
  for(int k=0;k<no;k++){int i=ord[k],r=rcv[i];if(r==i||fx[i])continue;
   float f=K*dt*powf(A[i],m)*dx/len[i];float v=(h[i]+dt*U[i]+f*h[r])/(1+f);
   float mx=h[r]+tal[i]*len[i];if(v>mx)v=mx;h[i]=v;}
 }
 free(fl);free(rcv);free(ord);free(A);free(len);free(done);free(hp);}
void thermal(float*h,const uint8_t*fx,const float*tal,int N,float dx,int it){float*d=malloc(N*N*4);
 while(it--){memset(d,0,N*N*4);for(int y=1;y<N-1;y++)for(int x=1;x<N-1;x++){int i=y*N+x;for(int k=0;k<8;k++){int j=i+DY[k]*N+DX[k];float l=k<4?dx:dx*1.41421356f;float e=h[i]-h[j]-.5f*(tal[i]+tal[j])*l;if(e>0){e*=.12f;d[i]-=e;d[j]+=e;}}}
  for(int i=0;i<N*N;i++)if(!fx[i])h[i]+=d[i];}free(d);}
// A* with 16 moves + heading-free grade cost. cost = extra per-cell multiplier (>=1), 1e9 = blocked
static const int MX[24]={1,-1,0,0,1,1,-1,-1,2,2,-2,-2,1,1,-1,-1,3,3,-3,-3,1,1,-1,-1},MY[24]={0,0,1,-1,1,-1,1,-1,1,-1,1,-1,2,-2,2,-2,1,-1,1,-1,3,-3,3,-3};
int astar(const float*h,const float*cost,int N,float dx,int s,int g,float maxg,float gpen,int*out,int cap){
 int M=N*N;float*G=malloc(M*4);int*P=malloc(M*4);uint8_t*cl=calloc(M,1);for(int i=0;i<M;i++)G[i]=1e30f;HN*hp=malloc(sizeof(HN)*12000000);int n=0;G[s]=0;P[s]=-1;hpush(hp,&n,0,s);int gx=g%N,gy=g/N,ok=0;
 while(n&&n<11999900){HN t=hpop(hp,&n);int i=t.i;if(cl[i])continue;cl[i]=1;if(i==g){ok=1;break;}int x=i%N,y=i/N;
  for(int k=0;k<24;k++){int X=x+MX[k],Y=y+MY[k];if(X<2||Y<2||X>=N-2||Y>=N-2)continue;int j=Y*N+X;if(cl[j]||cost[j]>1e8f)continue;float l=dx*sqrtf(MX[k]*MX[k]+MY[k]*MY[k]);float gr=fabsf(h[j]-h[i])/l;
   float c=l*.5f*(cost[i]+cost[j]);float r=gr/maxg;c*=1+gpen*r*r;if(r>1)c*=1+12*(r-1);
   if(G[i]+c<G[j]){G[j]=G[i]+c;P[j]=i;float hx=X-gx,hy=Y-gy;hpush(hp,&n,G[j]+dx*sqrtf(hx*hx+hy*hy),j);}}}
 int c=0;if(ok)for(int i=g;i>=0&&c<cap;i=P[i])out[c++]=i;free(G);free(P);free(cl);free(hp);return c;}
// A* over (cell, heading): 16 headings, 3-cell steps, at most two heading steps a move -> switchbacks with a real turning circle
static const int H16X[16]={3,3,2,1,0,-1,-2,-3,-3,-3,-2,-1,0,1,2,3},H16Y[16]={0,1,2,3,3,3,2,1,0,-1,-2,-3,-3,-3,-2,-1};
int astar2(const float*h,const float*cost,int N,float dx,int s,int g,float maxg,float gpen,float turn,int*out,int cap){
 size_t M=(size_t)N*N*16;float*G=malloc(M*4);int*P=malloc(M*4);uint8_t*cl=calloc(M,1);for(size_t i=0;i<M;i++)G[i]=1e30f;int HC=60000000;HN*hp=malloc(sizeof(HN)*(size_t)HC);int n=0;int gx=g%N,gy=g/N,e=-1;
 for(int d=0;d<16;d++){G[(size_t)s*16+d]=0;P[(size_t)s*16+d]=-1;hpush(hp,&n,0,s*16+d);}
 while(n&&n<HC-32){HN t=hpop(hp,&n);int u=t.i;if(cl[u])continue;cl[u]=1;int i=u>>4,d=u&15,x=i%N,y=i/N;if(abs(x-gx)<=2&&abs(y-gy)<=2){e=u;break;}
  for(int k=-2;k<=2;k++){int nd=(d+k)&15,X=x+H16X[nd],Y=y+H16Y[nd];if(X<4||Y<4||X>=N-4||Y>=N-4)continue;int j=Y*N+X,v=j*16+nd;if(cl[v])continue;
   float cs=0;int bad=0;for(int q=1;q<=6;q++){int a=(int)floorf(x+H16X[nd]*q/6.f+.5f),b=(int)floorf(y+H16Y[nd]*q/6.f+.5f);float c=cost[b*N+a];if(c>1e8f){bad=1;break;}cs+=c/6;}if(bad)continue;
   float l=dx*sqrtf(H16X[nd]*H16X[nd]+H16Y[nd]*H16Y[nd]);float r=fabsf(h[j]-h[i])/l/maxg;float c=l*cs*(1+gpen*r*r+(r>1?14*(r-1):0))+turn*k*k*dx;
   if(G[u]+c<G[v]){G[v]=G[u]+c;P[v]=u;float hx=X-gx,hy=Y-gy;hpush(hp,&n,G[v]+dx*sqrtf(hx*hx+hy*hy),v);}}}
 int c=0;for(int u=e;u>=0&&c<cap;u=P[u])out[c++]=u>>4;free(G);free(P);free(cl);free(hp);return c;}
