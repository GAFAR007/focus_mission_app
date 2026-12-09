/**
 * WHAT: Articulated permanent 3D robot and bounded seasonal miniature world.
 * WHY: The companion has grounded feet, eye contact and measured speech poses
 * without an external model CDN, third-party tracker or academic data access.
 * HOW: Locally bundled Three.js, reusable jointed meshes, soft contact shadows,
 * one scene clock and dashboard-leased visitor identities. Reduced motion and
 * WebGL loss degrade gracefully; the Flutter host owns audio and navigation.
 */
import * as T from './vendor/three.module.min.js';
const channel = location.hash.slice(1);
const notify = type => parent.postMessage({channel, type}, location.origin);
let renderer;
try { renderer = new T.WebGLRenderer({alpha:true, antialias:true, powerPreference:'low-power'}); }
catch (_) { notify('fallback'); }
if (renderer) start();
function start() {
  renderer.setPixelRatio(Math.min(devicePixelRatio, 1.5));
  renderer.shadowMap.enabled = true; renderer.shadowMap.type = T.PCFSoftShadowMap;
  renderer.outputColorSpace = T.SRGBColorSpace;
  renderer.toneMapping = T.ACESFilmicToneMapping; renderer.toneMappingExposure = 1.2;
  document.body.appendChild(renderer.domElement);
  const scene = new T.Scene(), camera = new T.PerspectiveCamera(35, 2, .1, 40);
  camera.position.set(0, 2.5, 8.6); camera.lookAt(0, 1.25, 0);
  scene.add(new T.HemisphereLight(0xdaf8ff, 0x687c9e, 2.4));
  const light = new T.DirectionalLight(0xffe2b7, 4); light.position.set(-3,6,5); light.castShadow = true;
  light.shadow.mapSize.set(1024,1024); light.shadow.camera.left=-6; light.shadow.camera.right=6; light.shadow.camera.top=5; light.shadow.camera.bottom=-5; light.shadow.normalBias=.04;
  scene.add(light);
  const fill = new T.DirectionalLight(0x9cd9ff, 2); fill.position.set(4,3,-2); scene.add(fill);
  const mat = (color, metalness=0, roughness=.5) => new T.MeshStandardMaterial({color,metalness,roughness});
  const white=mat(0xf3f9ff,.35,.25), silver=mat(0xaac3d0,.65,.28), dark=mat(0x153b53,.25,.3), teal=mat(0x31b5ba,.45,.28), gold=mat(0xffc456,.5,.28);
  const mesh = (geometry, material, parent, x=0,y=0,z=0) => {
    const m=new T.Mesh(geometry,material); m.position.set(x,y,z); m.castShadow=true; m.receiveShadow=true; parent.add(m); return m;
  };
  const sphere = (p,m,x,y,z,sx,sy=sx,sz=sx) => { const o=mesh(new T.SphereGeometry(1,24,16),m,p,x,y,z); o.scale.set(sx,sy,sz); return o; };
  const capsule=(p,m,x,y,z,r,length)=>mesh(new T.CapsuleGeometry(r,length,6,14),m,p,x,y,z);
  const group=(parent,x=0,y=0,z=0)=>{const g=new T.Group();g.position.set(x,y,z);parent.add(g);return g;};
  const robot=group(scene), body=group(robot,0,.92), head=group(body,0,1.05);
  sphere(body,white,0,0,0,.57,.66,.36);
  sphere(body,teal,0,.06,.32,.35,.36,.08);
  sphere(body,gold,0,.08,.407,.075);
  capsule(body,silver,0,.68,0,.13,.15);
  sphere(head,white,0,0,0,.73,.53,.4);
  sphere(head,dark,0,-.02,.33,.61,.37,.1);
  const eyeMat=new T.MeshStandardMaterial({color:0x9dffff,emissive:0x42cdd5,emissiveIntensity:1.5});
  const eyes=[-.24,.24].map(x=>sphere(head,eyeMat,x,.045,.428,.12,.155,.035));
  const pupils=[-.24,.24].map(x=>sphere(head,dark,x,.045,.461,.047,.074,.012));
  sphere(head,white,-.265,.1,.472,.023); sphere(head,white,.215,.1,.472,.023);
  const brows=[-.24,.24].map(x=>capsule(head,teal,x,.255,.405,.025,.15));
  brows.forEach(b=>b.rotation.z=Math.PI/2);
  const mouth=sphere(head,eyeMat,0,-.19,.434,.16,.038,.018);
  [-1,1].forEach(side=>{sphere(head,silver,side*.71,0,0,.12,.19,.18); sphere(head,teal,side*.8,0,.03,.05,.11,.12);});
  capsule(head,silver,0,.61,0,.035,.18); const antenna=sphere(head,gold,0,.76,0,.08);
  const arms=[-1,1].map(side=>{
    const joint=group(body,side*.58,.25,0); sphere(joint,silver,0,0,0,.14);
    capsule(joint,white,side*.08,-.25,0,.12,.28);
    sphere(joint,teal,side*.1,-.5,0,.13);
    capsule(joint,white,side*.1,-.66,.01,.12,.16);
    sphere(joint,silver,side*.1,-.82,.02,.16,.17,.14); return joint;
  });
  const feet=[-1,1].map(side=>{capsule(robot,silver,side*.25,.35,0,.13,.3);return sphere(robot,dark,side*.25,.12,.12,.23,.12,.34);});
  const floor=mesh(new T.CylinderGeometry(4.1,4.25,.12,64),mat(0xe1f0f6),scene,0,-.08,0);
  const stage=group(scene), accessories=group(head), scarf=group(body), guestRoot=group(scene);
  let guest=null, guestId='', state={theme:'off',emotion:'listening',mouth:0,reduced:false,level:'calm',guests:[],speaker:'robot'}, lastTheme, lastStyle, alive=true, tick=0, entry=0, lastFrame=0, dirty=true;
  const disposal = root => {root.traverse(o=>{o.geometry?.dispose();});root.clear();};
  function present(p,x,z,color=0xe99a39,scale=1){
    const box=mesh(new T.BoxGeometry(.35,.32,.35),mat(color),p,x,.18,z); box.scale.setScalar(scale);
    mesh(new T.BoxGeometry(.07,.335,.36),gold,box); mesh(new T.BoxGeometry(.36,.335,.07),gold,box);
    for(const side of [-1,1]) { const bow=mesh(new T.TorusGeometry(.075,.02,5,16),gold,box,side*.06,.2,0);bow.rotation.x=Math.PI/2; }
  }
  function tree(p,x,z,scale=1){const g=group(p,x,0,z);g.scale.setScalar(scale);capsule(g,mat(0x76513a),0,.2,0,.08,.3);[0,1,2].forEach(i=>{mesh(new T.ConeGeometry(.48-i*.11,.7,20),mat(i%2?0x27876a:0x226e57),g,0,.55+i*.35,0);});sphere(g,gold,0,1.55,0,.09);for(let i=0;i<12;i++)sphere(g,i%2?gold:mat(0xd95f67),Math.sin(i*2.4)*.3,.6+i*.06,Math.cos(i*2.4)*.3,.045);}
  function hat(p,scale=1){const h=group(p,0,.35,0);h.scale.setScalar(scale);mesh(new T.ConeGeometry(.48,.65,24),mat(0xc83d4e),h,.07,.35,0).rotation.z=-.2;sphere(h,white,0,0,0,.5,.09,.39);sphere(h,white,.16,.7,0,.1);}
  function dress() {
    disposal(stage); disposal(accessories); disposal(scarf);
    floor.material.color.set(state.ground||0xe1f0f6);teal.color.set(state.accent||0x31b5ba);
    if((state.style||state.theme)==='christmas'){
      hat(accessories);tree(stage,-2.3,-.4,1);present(stage,1.85,.2);present(stage,2.45,-.4,0x639ad1,.75);
      for(let i=0;i<13;i++)sphere(stage,i%2?gold:teal,-3.2+i*.54,2.65-Math.sin(i/12*Math.PI)*.25,-1.2,.045);
    }
    if(['winter','christmas'].includes(state.style||state.theme)){
      const ribbon=mesh(new T.TorusGeometry(.26,.085,8,28),mat((state.style||state.theme)==='christmas'?0xc83d4e:0x7994c9),scarf,0,.62,0);ribbon.rotation.x=Math.PI/2;
      capsule(scarf,ribbon.material,.23,.35,.3,.07,.35);
      for(let i=0;i<15;i++)sphere(stage,white,Math.sin(i*12)*3.5,.015,Math.cos(i*8)*1.1,.12,.05,.13);
    }
    if((state.style||state.theme)==='kindness'){
      for(const x of [-2.25,2.1]){const g=group(stage,x,.8,0);sphere(g,mat(0xd77b9f),-.14,.13,0,.23);sphere(g,mat(0xd77b9f),.14,.13,0,.23);mesh(new T.ConeGeometry(.31,.43,4),mat(0xd77b9f),g,0,-.1,0).rotation.z=Math.PI;}
    }
    if((state.style||state.theme)==='easter'){
      for(let i=0;i<5;i++)sphere(stage,mat([0xeeb2ce,0xa2baf1,0xffd978][i%3]),-2.5+i*1.25,.18,-.3,.13,.2,.13);
      const bunny=group(stage,2,.02,.3);sphere(bunny,white,0,.25,0,.2,.27,.2);sphere(bunny,white,0,.58,0,.18);[-1,1].forEach(s=>sphere(bunny,white,s*.08,.85,0,.055,.2,.055));
    }
    if(!['christmas','winter','kindness','easter'].includes(state.style||state.theme)){
      for(const x of [-2.4,2.4])sphere(stage,teal,x,.17,0,.19,.17,.19);
    }
  }
  function visitor(info){
    disposal(guestRoot); guestId=info?.id||'';guest=null;entry=tick;
    if(!info || state.theme!=='christmas' || state.level!=='interactive' || state.reduced) return;
    const g=group(guestRoot,-4,0,0), santa=info.kind==='santa', bunny=info.kind==='bunny';
    const coat=mat(santa?0xc83d4e:info.id==='fern'?0x34937c:0x458b61), skin=mat(0xf4bd98);
    const torso=group(g,0,.6);sphere(torso,bunny?white:coat,0,0,0,.35,.47,.27);
    const face=group(torso,0,.63);sphere(face,bunny?white:skin,0,0,0,.3,.3,.26);
    if(bunny) [-1,1].forEach(s=>sphere(face,white,s*.12,.37,0,.08,.33,.08));else hat(face,.65);
    if(santa) sphere(face,white,0,-.18,.13,.3,.25,.19);
    const ey=[];for(const x of [-.1,.1])ey.push(sphere(face,dark,x,.035,.25,.037,.047,.025));
    sphere(face,mat(0xdf8e8c),0,-.04,.27,.065,.05,.045);
    const gm=sphere(face,dark,0,-.12,.295,.065,.02,.012);
    const legs=[-1,1].map(s=>{const l=group(g,s*.16,.25,0);capsule(l,coat,0,0,0,.085,.25);sphere(l,dark,0,-.17,.08,.13,.09,.2);return l;});
    const ga=[-1,1].map(s=>{const a=group(torso,s*.34,.13,0);capsule(a,coat,s*.02,-.18,0,.08,.2);sphere(a,bunny?white:skin,s*.02,-.36,0,.09);return a;});
    const parcel=group(torso,.26,-.2,.28);
    if(info.carriedObject || info.kind==='elf')present(parcel,0,0,0xf1b64e,.65);
    g.scale.setScalar(bunny ? .78 : 1.06);guest={g,face,legs,arms:ga,mouth:gm,eyes:ey,parcel,info};
  }
  function update(event){
    // WHY: The renderer receives cosmetic poses only, from its own parent and
    // channel. Authentication and private text never cross this frame boundary.
    if(event.source!==parent||event.origin!==location.origin||event.data?.channel!==channel)return;
    const next=event.data.state;if(!next)return;
    state={...state,...next};dirty=true;
    if(lastTheme!==state.theme || lastStyle!==state.style){lastTheme=state.theme;lastStyle=state.style;dress();visitor(null);}
    const candidate=state.theme==='christmas' && state.level==='interactive' && !state.reduced ? state.guests?.find(x=>x.id===state.guestId) : null;
    if((candidate?.id||'')!==guestId)visitor(candidate);
  }
  window.addEventListener('message',update);
  const resize=()=>{dirty=true;const w=innerWidth,h=innerHeight;renderer.setSize(w,h,false);camera.aspect=w/Math.max(1,h);camera.position.z=w<360?11:8.6;camera.updateProjectionMatrix();};
  addEventListener('resize',resize);resize();
  renderer.domElement.addEventListener('webglcontextlost',e=>{e.preventDefault();notify('fallback');});
  document.addEventListener('visibilitychange',()=>{alive=!document.hidden;});
  renderer.setAnimationLoop(ms=>{
    if(!alive||ms-lastFrame<33)return;
    if((state.reduced || state.level==='off') && !dirty)return;
    dirty=false;
    const dt=Math.min(.06,(ms-lastFrame)/1000||0);lastFrame=ms;tick+=dt;
    const motion=!state.reduced&&state.level!=='off', t=motion?tick:0, talking=state.speaker==='robot'&&state.mouth>0;
    body.scale.y=1+(motion?Math.sin(t*1.7)*.009:0);
    head.rotation.y=guest && !talking ? -.2 : Math.sin(t*.45)*.06;
    head.rotation.z=state.emotion==='thinking'?-.13:Math.sin(t*.7)*.025;
    head.rotation.x=state.emotion==='support' ? .06 : 0;
    const blink=motion&&(t%4.7<.12)? .12:1;
    brows.forEach((b,i)=>b.rotation.z=Math.PI/2+(state.emotion==='thinking'?(i?-.2:.2):state.emotion==='support'?(i ? .12 : -.12):0));
    pupils.forEach(p=>p.position.y=state.emotion==='thinking' ? .10 : .045);
    eyes.forEach(e=>e.scale.y=.155*blink);pupils.forEach(e=>e.scale.y=.074*blink);
    mouth.scale.y=.035+(state.speaker==='robot'?state.mouth*.17:0);
    arms[0].rotation.z=state.emotion==='wave'&&motion?-1.6+Math.sin(t*6)*.22:state.emotion==='celebrate'&&motion?-1.2:Math.sin(t*1.3)*.035;
    arms[1].rotation.z=state.emotion==='celebrate'&&motion?1.2:talking && motion ? .22+Math.sin(t*3)*.16 : 0;
    antenna.material.emissive.set(talking?0x665022:0x000000);
    if(guest){
      const age=tick-entry, duration=22;
      const x=age<2?-4+age*1.1:age>duration?Math.min(4,-1.8+(age-duration)*1.4):-1.8;
      guest.g.position.x=state.reduced || state.speaker===guestId ? -1.8 : x;
      const walking=motion&&(age<2||age>duration);
      guest.legs.forEach((l,i)=>l.rotation.x=walking?Math.sin(t*9+i*Math.PI)*.35:0);
      guest.g.position.y=walking?Math.abs(Math.sin(t*9))*.025:0;
      guest.parcel.rotation.y=motion && !talking ? Math.sin(age*.7)*.12 : 0;
      guest.parcel.position.y=-.2+(motion && age>5 && age<8 ? Math.sin((age-5)/3*Math.PI)*.12 : 0);
      guest.face.rotation.y=talking ? .45 : 0;
      guest.mouth.scale.y=.02+(state.speaker===guestId?state.mouth*.12:0);
      guest.arms.forEach((a,i)=>a.rotation.z=state.emotion==='celebrate'&&motion?(i?1:-1)*.8:0);
    }
    renderer.render(scene,camera);
  });
  addEventListener('pagehide',()=>{renderer.setAnimationLoop(null);scene.traverse(o=>{o.geometry?.dispose();if(o.material&&!Array.isArray(o.material))o.material.dispose();});renderer.dispose();});
  notify('ready');
}
