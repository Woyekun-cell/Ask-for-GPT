(() => {
'use strict';
const canvas=document.getElementById('book');
const reduce=matchMedia('(prefers-reduced-motion: reduce)');
const gl=canvas.getContext('webgl',{alpha:true,antialias:true});
const ctx=gl?null:canvas.getContext('2d');
const paper=0,edge=1,cloth=2,leaves=22,fan=9,limit=leaves-1+fan;
const base=-.15,thickness=.005,halfHeight=.73;
let phase=11.6,direction=1,playing=!reduce.matches,visible=true,dirty=true,last=0,frame=0;
const yaw=-.39,pitch=-1.08,roll=-.105;
const angles=[Math.sin(yaw),Math.cos(yaw),Math.sin(pitch),Math.cos(pitch),Math.sin(roll),Math.cos(roll)];
let pointer=null,touch=null,nudge=0,width=0,height=0,scale=1,ox=0,oy=0;
let vertices=[],quads=[],buffer,program;
if(gl){
 const compile=(type,src)=>{const shader=gl.createShader(type);gl.shaderSource(shader,src);gl.compileShader(shader);return shader;};
 program=gl.createProgram();
 gl.attachShader(program,compile(gl.VERTEX_SHADER,'attribute vec3 pos;attribute vec2 uv;attribute vec3 surface;varying vec2 vUV;varying vec3 s;void main(){gl_Position=vec4(pos,1.0);vUV=uv;s=surface;}'));
 gl.attachShader(program,compile(gl.FRAGMENT_SHADER,
  'precision mediump float;varying vec2 vUV;varying vec3 s;void main(){float u=vUV.x,v=vUV.y;vec3 col;'+
  'if(s.z<0.5){float rim=1.0-smoothstep(.001,.008,min(1.0-u,min(v,1.0-v)));'+
  'float fold=.14*exp(-u*10.);float glow=s.y*(.55+.45*sin(3.14159*v));'+
  'float softbox=exp(-pow(3.5*(u+.18*v-.15-.76*s.x),2.));float l=s.x+glow+.19*softbox-fold+.15*rim+.014*sin(u*5.+v*3.);col=vec3(l*1.018,l,l*.989);'+
  '}else if(s.z<1.5){float l=s.x+.046*sin(v*55.0)+.018*sin(v*107.0);col=vec3(l*1.02,l,l*.976);'+
  '}else{float border=1.-smoothstep(.012,.025,min(min(u,1.-u),min(v,1.-v)));float l=s.x+.07*border;col=vec3(l*1.04,l,l*.99);}'+
  'gl_FragColor=vec4(col,1.);}'));
 gl.linkProgram(program);gl.useProgram(program);buffer=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,buffer);
 for(const [name,n,offset] of [['pos',3,0],['uv',2,12],['surface',3,20]]){
  const loc=gl.getAttribLocation(program,name);gl.enableVertexAttribArray(loc);gl.vertexAttribPointer(loc,n,gl.FLOAT,false,32,offset);}
 gl.enable(gl.DEPTH_TEST);gl.depthFunc(gl.LEQUAL);gl.clearColor(0,0,0,0);
}
const unit=[[0,0],[1,0],[1,1],[0,1]];
const clamp=x=>Math.min(1,Math.max(0,x));
function project(x,y,z){
 const [sy,cy,sp,cp,sr,cr]=angles;const xx=.9713*x+.2377*y,yy=-.2377*x+.9713*y;const a=cy*xx+sy*z,d=-sy*xx+cy*z,b=cp*yy-sp*d;
 return [a*cr-b*sr,a*sr+b*cr,sp*y+cp*d];
}
function quad(pts,uv,kind,light,sheen=0){
 if(gl){for(const i of [0,1,2,0,2,3])vertices.push((pts[i][0]*scale+ox)*2/width,(pts[i][1]*scale+oy)*2/height,-pts[i][2]*.4,uv[i][0],uv[i][1],Array.isArray(light)?light[i]:light,Array.isArray(sheen)?sheen[i]:sheen,kind);}
 else quads.push({pts,kind,light:Array.isArray(light)?light[0]:light,sheen:Array.isArray(sheen)?sheen[0]:sheen,uv,z:pts.reduce((s,p)=>s+p[2],0)/4});
}
function box(x0,x1,y0,y1,z0,z1,kind){
 const face=(points,l)=>quad(points.map(p=>project(...p)),unit,kind,l);
 face([[x0,y1,z1],[x1,y1,z1],[x1,y0,z1],[x0,y0,z1]],kind===cloth?.205:.55);
 face([[x1,y1,z0],[x0,y1,z0],[x0,y0,z0],[x1,y0,z0]],kind===cloth?.235:.51);
 for(const [a,b,c,d,l] of [[x0,y0,x1,y0,.45],[x1,y0,x1,y1,.65],[x1,y1,x0,y1,.48],[x0,y1,x0,y0,.55]])
  face([[a,b,z1],[c,d,z1],[c,d,z0],[a,b,z0]],kind===cloth?l*.48:l);
}
function drawLeaf(i,t){
 const moving=t>0&&t<1, cuts=moving?32:20,angle=t*Math.PI,s=Math.sin(angle),cos=Math.cos(angle);
 const z0=base+.066+thickness*((leaves-1-i)*(1-t)+i*t);
 // Integrate the tangents from a common spine so flexing never stretches a leaf.
 const boundaries=[[],[]];
 for(let side=0;side<2;side++){let x=0,z=z0;
  for(let j=0;j<=cuts;j++){const u=j/cuts;
   boundaries[side].push(project(x,(.5-side)*halfHeight*2+s*.027*Math.sin(Math.PI*u),z));
   const mid=(j+.5)/cuts;
   const bend=angle+s*(.93-1.62*mid+.29*(side-.5)*mid)+cos*.095*(1-2*mid);
   x+=Math.cos(bend)/cuts;z+=Math.sin(bend)/cuts;
  }}
 const levels=[],gloss=[];
 for(let j=0;j<cuts;j++){
  const a=boundaries[0][j],b=boundaries[0][j+1],c=boundaries[1][j+1],d=boundaries[1][j];
  const ax=b[0]-a[0],ay=b[1]-a[1],az=b[2]-a[2],bx=d[0]-a[0],by=d[1]-a[1],bz=d[2]-a[2];
  let nx=by*az-bz*ay,ny=bz*ax-bx*az,nz=bx*ay-by*ax;const sign=nz<0?-1:1,n=Math.hypot(nx,ny,nz)||1;
  nx*=sign/n;ny*=sign/n;nz*=sign/n;
  const diffuse=Math.max(0,-.48*nx+.64*ny+.60*nz);
  const specular=.25*Math.pow(Math.max(0,-.38*nx+.40*ny+.83*nz),12);
  const u0=j/cuts,u1=(j+1)/cuts;
  const shade=(moving?.26:.32)+.43*diffuse+.035*(i/leaves)+.072*Math.pow(1-Math.abs(nz),3)-(!moving?.14*Math.exp(-u0*2.4):0);
  levels.push(shade);gloss.push(specular);
 }
 const smooth=(arr,j)=>(arr[Math.max(0,j-1)]+arr[Math.min(j,cuts-1)])/2;
 for(let j=0;j<cuts;j++){
  const a=boundaries[0][j],b=boundaries[0][j+1],c=boundaries[1][j+1],d=boundaries[1][j],u0=j/cuts,u1=(j+1)/cuts;
  const shades=[smooth(levels,j),smooth(levels,j+1),smooth(levels,j+1),smooth(levels,j)];
  const shines=[smooth(gloss,j),smooth(gloss,j+1),smooth(gloss,j+1),smooth(gloss,j)];
  quad([a,b,c,d],[[u0,0],[u1,0],[u1,1],[u0,1]],paper,shades,shines);
 }
}
function flatPaint(){
 ctx.clearRect(0,0,width,height);ctx.save();ctx.translate(width/2+ox,height/2-oy);ctx.scale(scale,-scale);
 quads.sort((a,b)=>a.z-b.z);
 for(const q of quads){const [a,b,c,d]=q.pts;
  ctx.beginPath();ctx.moveTo(a[0],a[1]);ctx.lineTo(b[0],b[1]);ctx.lineTo(c[0],c[1]);ctx.lineTo(d[0],d[1]);ctx.closePath();
  let l=q.light+q.sheen-(q.kind===paper?.14*Math.exp(-q.uv[0][0]*10):0);
  const col=x=>{const v=Math.round(clamp(x)*255);return 'rgb('+Math.min(v+2,255)+','+v+','+Math.max(0,v-2)+')';};
  ctx.fillStyle=col(l);ctx.fill();ctx.strokeStyle=col(l);ctx.lineWidth=.002;ctx.stroke();
  if(q.kind===paper){ctx.beginPath();ctx.moveTo(a[0],a[1]);ctx.lineTo(b[0],b[1]);ctx.moveTo(c[0],c[1]);ctx.lineTo(d[0],d[1]);ctx.strokeStyle=col(l+.14);ctx.stroke();}
 }ctx.restore();
}
function fitBook(){
 let minX=Infinity,maxX=-Infinity,minY=Infinity,maxY=-Infinity;
 for(let i=0;i<=20;i++){const a=i*Math.PI/20;
  for(const y of [-.78,.78])for(const z of [-.205,.06]){const p=project(1.05*Math.cos(a),y,z+1.02*Math.sin(a));
   minX=Math.min(minX,p[0]);maxX=Math.max(maxX,p[0]);minY=Math.min(minY,p[1]);maxY=Math.max(maxY,p[1]);}}
 scale=Math.min(width*.88/(maxX-minX),height*.85/(maxY-minY),height*.63);
 ox=-(minX+maxX)*scale/2;oy=-(minY+maxY)*scale/2;
}
function paint(){
 if(!width||!height)return;dirty=false;vertices=[];quads=[];
 box(-1.036,1.036,-.755,.755,-.202,base-.002,cloth);
 const turns=Array.from({length:leaves},(_,i)=>clamp((phase-i)/fan));
 const lastLeft=turns.lastIndexOf(1),firstRight=turns.indexOf(0);
 const left=base+.065+Math.max(0,lastLeft)*thickness;
 const right=base+.065+(firstRight<0?0:leaves-firstRight-1)*thickness;
 box(-1,-.001,-halfHeight,halfHeight,base,left,edge);
 box(.001,1,-halfHeight,halfHeight,base,right,edge);
 // The bound endpapers remain visible when all loose leaves are on the other side.
 if(lastLeft<0)drawLeaf(0,1);if(firstRight<0)drawLeaf(leaves-1,0);
 turns.forEach((t,i)=>{if((t>0&&t<1)||i===lastLeft||i===firstRight)drawLeaf(i,t);});
 if(gl){gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(vertices),gl.DYNAMIC_DRAW);gl.drawArrays(gl.TRIANGLES,0,vertices.length/8);}
 else if(ctx)flatPaint();
}
function animate(now){
 frame=0;if(!visible||document.hidden)return;
 const dt=last?Math.min((now-last)/1000,.08):0;last=now;
 const turn=nudge*(1-Math.exp(-dt*1.35));
 nudge-=turn;
 if(playing||Math.abs(turn)>.00005){
  phase=Math.min(limit,Math.max(0,phase+(playing?direction*dt*.40:0)+turn));
  if(phase===limit)direction=-1;
  if(phase===0)direction=1;
  dirty=true;
 }
 if(dirty)paint();
 if(playing||Math.abs(nudge)>.002)frame=requestAnimationFrame(animate);
}
function wake(){if(!frame&&visible&&!document.hidden){last=0;frame=requestAnimationFrame(animate);}}
function brush(amount){
 if(reduce.matches){phase=Math.min(limit,Math.max(0,phase+amount));dirty=true;}
 else nudge=Math.max(-.7,Math.min(.7,nudge+amount));
 wake();
}
canvas.addEventListener('pointerenter',e=>{if(e.pointerType==='mouse')pointer=e.clientX;});
canvas.addEventListener('pointerleave',()=>{if(touch===null)pointer=null;});
canvas.addEventListener('pointerdown',e=>{
 if(e.button!==0||touch!==null)return;
 touch=e.pointerId;pointer=e.clientX;canvas.setPointerCapture(e.pointerId);
});
canvas.addEventListener('pointermove',e=>{
 if(touch===null?e.pointerType!=='mouse':e.pointerId!==touch)return;
 if(pointer!==null&&width)brush((pointer-e.clientX)*1.25/width);
 pointer=e.clientX;
});
function release(e){if(touch!==e.pointerId)return;touch=null;pointer=null;if(canvas.hasPointerCapture(e.pointerId))canvas.releasePointerCapture(e.pointerId);}
for(const event of ['pointerup','pointercancel','lostpointercapture'])canvas.addEventListener(event,release);
canvas.addEventListener('keydown',e=>{
 if(e.key===' '){e.preventDefault();if(!e.repeat){playing=!playing;nudge=0;wake();}}
 if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();brush(e.key==='ArrowRight'?.65:-.65);}
});
function resize(){width=canvas.clientWidth;height=canvas.clientHeight;const dpr=Math.min(devicePixelRatio||1,2);
 canvas.width=Math.round(width*dpr);canvas.height=Math.round(height*dpr);if(gl)gl.viewport(0,0,canvas.width,canvas.height);else if(ctx)ctx.setTransform(dpr,0,0,dpr,0,0);fitBook();paint();wake();}
new IntersectionObserver(([e])=>{visible=e.isIntersecting;if(visible)wake();else{cancelAnimationFrame(frame);frame=0;}}).observe(canvas);
reduce.addEventListener('change',()=>{playing=!reduce.matches;nudge=0;wake();});
document.addEventListener('visibilitychange',()=>{if(document.hidden){cancelAnimationFrame(frame);frame=0;}else wake();});
resize();new ResizeObserver(resize).observe(canvas);
})();
