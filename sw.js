// Keeps the app working without internet: the app's own files are cached on first visit.
const V='ghep-anh-v32';
const CORE=['./','index.html','supabase.js','manifest.webmanifest','icon-192.png','icon-512.png',
  'mp/model.js','mp/selfie_segmentation.js','mp/selfie_segmentation_solution_simd_wasm_bin.js','mp/selfie_segmentation_solution_simd_wasm_bin.wasm'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(V).then(c=>c.addAll(CORE)).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k!==V).map(k=>caches.delete(k)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const r=e.request,u=new URL(r.url);
  if(r.method!=='GET')return;
  const own=u.origin===location.origin,font=/fonts\.(googleapis|gstatic)\.com$/.test(u.hostname);
  if(!own&&!font)return; // Supabase and others always go to the network
  e.respondWith(caches.open(V).then(async c=>{
    const hit=await c.match(r,{ignoreSearch:own});
    // the page itself: newest from the network when online, the saved copy when offline
    if(r.mode==='navigate'||u.pathname.endsWith('.html')){
      try{let res=await fetch(r.url,{cache:'no-store',credentials:'same-origin'});if(res.redirected)res=await fetch(r);if(res.ok)c.put(r,res.clone());return res}catch(err){return hit||c.match('index.html')}
    }
    const net=fetch(r).then(res=>{if(res&&(res.ok||res.type==='opaque'))c.put(r,res.clone());return res}).catch(()=>hit);
    return hit||net;
  }));
});
