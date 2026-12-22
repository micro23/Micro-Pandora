// Isolated WebGL2 proxy, not a measurement of Android/EGL or Fire TV FPS.
const result = document.querySelector('pre');
(async function run() {
  const gl = document.createElement('canvas').getContext('webgl2', {alpha:true, antialias:false});
  if (!gl) throw Error('WebGL2 unavailable');
  const dbg = gl.getExtension('WEBGL_debug_renderer_info');
  const timer = gl.getExtension('EXT_disjoint_timer_query_webgl2');
  const renderer = dbg ? gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
  const opts = new URLSearchParams(location.search);
  const scales = (opts.get('scale') || '2,4').split(',').map(Number);
  const repeats = Number(opts.get('repeats') || 24);
  const pos = '#version 300 es\nout vec2 qt_TexCoord0;void main(){vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));qt_TexCoord0=vec2(p.x,1.-p.y);gl_Position=vec4(p*2.-1.,0.,1.);}';
  const variant = flag => assets.candidate.replace('#version 300 es', '#version 300 es\n#define ' + flag);
  function compile(type, text) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, text);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader));
    return shader;
  }
  function program(fragment) {
    const p = gl.createProgram(), v = compile(gl.VERTEX_SHADER, pos), f = compile(gl.FRAGMENT_SHADER, fragment);
    gl.attachShader(p, v); gl.attachShader(p, f); gl.linkProgram(p);
    gl.deleteShader(v); gl.deleteShader(f);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(p));
    const slots = new Map();
    return {p, set(name, type, ...values) {
      if (!slots.has(name)) slots.set(name, gl.getUniformLocation(p, name));
      gl['uniform' + type](slots.get(name), ...values);
    }};
  }
  const programs = {
    baseline:program(assets.baseline), fallback:program(assets.candidate),
    fullscreen:program(variant('NEBULA_FULLSCREEN')), columns:program(variant('NEBULA_COLUMN_PASS'))
  };
  function bind(unit, texture) {
    gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, texture);
  }
  function texture(unit, w, h, pixels, filter = gl.LINEAR, wrap = gl.CLAMP_TO_EDGE) {
    const t = gl.createTexture(); bind(unit, t);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, wrap);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, wrap);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
    return t;
  }
  function image(unit, [w, h, body], wrap) {
    return texture(unit, w, h, Uint8Array.from(atob(body), c => c.charCodeAt(0)), gl.LINEAR, wrap);
  }
  function target(unit, w, h) {
    const t = texture(unit, w, h, null, gl.NEAREST), f = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, f);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) throw Error('RGBA8 framebuffer incomplete');
    return {t, f};
  }
  gl.bindVertexArray(gl.createVertexArray());
  const palette = new Uint8Array(512 * 4 * 4);
  const colors = [[26,11,45],[107,21,147],[227,41,97],[249,142,54],[47,104,194],[20,151,174],[27,43,91]];
  for (let row=0; row<4; ++row) for (let x=0; x<512; ++x) {
    const p=x/511*(colors.length-1), i=Math.min(colors.length-2,Math.floor(p)), t=p-i, j=4*(512*row+x);
    colors[i].forEach((v,k) => palette[j+k]=Math.min(255,Math.round(v+(colors[i+1][k]-v)*t+row*7)));
    palette[j+3]=255;
  }
  texture(0, 512, 4, palette);
  // Same java.util.Random(931) byte sequence as Field's ALPHA_8 lattice.
  const noise = new Uint8Array(256*256*4);
  let r = 931n ^ 0x5DEECE66Dn;
  for (let i=0; i<256*256;) {
    r=(r*0x5DEECE66Dn+11n)&((1n<<48n)-1n);
    let n=Number(r>>16n);
    for (let b=0;b<4;b++,i++) { noise[4*i+3]=n&255; n>>>=8; }
  }
  texture(1, 256, 256, noise, gl.LINEAR, gl.REPEAT);
  image(4, assets.dust, gl.REPEAT); image(6, assets.cloud, gl.CLAMP_TO_EDGE);
  const full = {x:2, h:452, w:956, bottom:454, space:452, title:0, full:true, playing:1};
  const panel = {x:14, h:421, w:932, bottom:467, space:95, title:234, full:false, playing:1};
  const scenarios = [
    {...full, name:'Fullscreen'},
    {...full, name:'Fullscreen with lyrics', h:377, bottom:379, space:377},
    {...full, name:'Fullscreen paused', playing:0},
    {...panel, name:'Embedded panel'},
    {...panel, name:'Drawer with lyrics', x:289, w:657, h:311, bottom:357, space:50, title:350}
  ];
  const play = [
    {name:'singer', t:15.048, level:[.39,.43,.18], attack:[.46,.31,.41,.59], bands:[.45,.37,.44,.85,.30,.61,.66,.24]},
    {name:'kick', t:16.968, level:[.81,.24,.78], attack:[.94,.18,.73,.09], bands:[.99,.82,.37,.68,.41,.82,.14,.61]},
    {name:'quiet', t:41.264, level:[.18,.26,.67], attack:[.20,.33,.27,.51], bands:[.47,.62,.84,.15,.54,.27,.82,.69]}
  ];
  function audio(p, s, frame, at) {
    p.set('motion','4f',s.t+at,...s.level); p.set('nebulaAttacks','4f',...s.attack);
    p.set('lowerBands','4f',...s.bands.slice(0,4)); p.set('upperBands','4f',...s.bands.slice(4));
    p.set('playing','1f',frame.playing);
  }
  function draw(choice, k, f, s, at, surface, row, scissor=true) {
    const x = f.x*k, y = (540-f.bottom)*k, w = f.w*k, h = f.h*k;
    const fast = choice === 'candidate' && f.full;
    if (fast) {
      const p=programs.columns;
      gl.bindFramebuffer(gl.FRAMEBUFFER,row.f); bind(7,null); gl.viewport(0,0,w,1);
      gl.useProgram(p.p); audio(p,s,f,at); gl.disable(gl.DITHER);
      gl.drawArrays(gl.TRIANGLES,0,3); gl.enable(gl.DITHER);
      bind(7,row.t);
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER,surface.f); gl.clear(gl.COLOR_BUFFER_BIT);
    gl.viewport(x,y,w,h);
    const p=programs[fast?'fullscreen':choice==='baseline'?'baseline':'fallback'];
    gl.useProgram(p.p);
    for (const [name,i] of [['paletteStrip',0],['noiseMap',1],['dustMap',4],['cloudMap',6],['nebulaColumns',7]]) p.set(name,'1i',i);
    p.set('viewportX','1i',x); p.set('fieldSize','2f',f.w,f.h);
    p.set('geom','4f',f.w/2,f.title,f.space,f.w/2);
    p.set('immersive','1f',f.full?1:0); p.set('qt_Opacity','1f',1); audio(p,s,f,at);
    const clip=choice==='candidate' && !f.full && scissor;
    if (clip) {
      const edge=Math.min(f.h*.76,f.space*1.76), core=f.title>0?f.space*1.21:edge;
      const x0=Math.max(0,Math.floor(w*.008)-2), x1=Math.min(w,Math.ceil(w*.992)+2);
      const y0=Math.max(0,Math.floor(h*.01*Math.max(1,Math.min(edge,core))/f.h)-2);
      const y1=Math.min(h,Math.ceil(h*1.06*Math.max(1,Math.max(edge,core))/f.h)+2);
      gl.enable(gl.SCISSOR_TEST); gl.scissor(x+x0,y+y0,x1-x0,y1-y0);
    }
    gl.drawArrays(gl.TRIANGLES,0,3);
    if (clip) gl.disable(gl.SCISSOR_TEST);
  }
  function read(w,h) {
    const data=new Uint8Array(w*h*4); gl.readPixels(0,0,w,h,gl.RGBA,gl.UNSIGNED_BYTE,data); return data;
  }
  function cmp(a,b) {
    let max=0,sq=0,above1=0,above2=0;
    for(let i=0;i<a.length;i++){
      const d=Math.abs(a[i]-b[i]);
      max=Math.max(max,d); sq+=d*d; above1+=d>1; above2+=d>2;
    }
    return {max,above1,above2,psnr:sq?20*Math.log10(255/Math.sqrt(sq/a.length)):null};
  }
  const pctl=(a,p) => +(a.slice().sort((x,y)=>x-y)[Math.floor((a.length-1)*p)]).toFixed(3);
  const timings=[], parity=[], barrier=new Uint8Array(4);
  for (const k of scales) {
    const w=960*k,h=540*k,res=w+'x'+h;
    const surface=target(10,w,h);
    for(const f of scenarios){
      if (opts.get('scene')==='full' && !f.full || opts.get('scene')==='embedded' && f.full) continue;
      const row=target(7,f.w*k,1), key=['baseline','candidate'];
      const times={baseline:[],candidate:[]}, queries={baseline:[],candidate:[]};
      for(let i=0;i<repeats;i++) for(let j=0;j<key.length;j++){
        const choice=key[(i+j)%key.length], scene=play[i%play.length];
        const query=timer&&i>=4?gl.createQuery():null;
        if(query) gl.beginQuery(timer.TIME_ELAPSED_EXT,query);
        const time=performance.now();
        draw(choice,k,f,scene,i*.016,surface,row);
        if(query) { gl.endQuery(timer.TIME_ELAPSED_EXT); queries[choice].push(query); }
        gl.readPixels(w>>1,h>>1,1,1,gl.RGBA,gl.UNSIGNED_BYTE,barrier);
        if(i>=4) times[choice].push(performance.now()-time);
      }
      const all=Object.values(queries).flat();
      for(let i=0;i<100&&!all.every(q=>gl.getQueryParameter(q,gl.QUERY_RESULT_AVAILABLE));i++) {
        await new Promise(resolve=>setTimeout(resolve,15));
      }
      const disjoint=timer&&gl.getParameter(timer.GPU_DISJOINT_EXT);
      for(const choice of key) {
        const gpu=disjoint?[]:queries[choice].filter(q=>gl.getQueryParameter(q,gl.QUERY_RESULT_AVAILABLE))
          .map(q=>gl.getQueryParameter(q,gl.QUERY_RESULT)/1e6).filter(x=>x>0);
        timings.push({choice,res,view:f.name,p50:pctl(times[choice],.5),p90:pctl(times[choice],.9),
                      gpuP50:gpu.length?pctl(gpu,.5):null,gpuP90:gpu.length?pctl(gpu,.9):null});
      }
      all.forEach(q=>gl.deleteQuery(q));
      for(const scene of play) {
        draw('baseline',k,f,scene,0,surface,row); const base=read(w,h);
        draw('candidate',k,f,scene,0,surface,row); const optimized=read(w,h);
        const distance=cmp(base,optimized);
        if (!f.full) {
          draw('candidate',k,f,scene,0,surface,row,false);
          if(cmp(optimized,read(w,h)).max!==0) throw Error('Embedded scissor removed visible pixels');
        }
        if(distance.max>2 || distance.psnr!==null && distance.psnr<65) {
          throw Error('Nebula visual parity exceeded budget: '+JSON.stringify({view:f.name,scene:scene.name,res,...distance}));
        }
        parity.push({res,view:f.name,scene:scene.name,...distance});
      }
      gl.deleteFramebuffer(row.f);gl.deleteTexture(row.t);
    }
    gl.deleteFramebuffer(surface.f);gl.deleteTexture(surface.t);
  }
  if(gl.getError()) throw Error('WebGL error while replaying the renderer');
  result.textContent=JSON.stringify({renderer, timings, parity});
})().catch(error => { result.textContent='ERROR '+error.stack; });
