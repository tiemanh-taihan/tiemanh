// Giữ web chạy được khi mạng yếu: file của web được lưu lại sau lần mở đầu tiên.
const V='cuahang-v29';
const CORE=['./','index.html','quan-ly.html','chung.js','supabase.js','manifest.webmanifest','icon-192.png','icon-512.png','mau/logo.jpg'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(V).then(c=>c.addAll(CORE)).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k!==V).map(k=>caches.delete(k)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const r=e.request,u=new URL(r.url);
  if(r.method!=='GET')return;
  const own=u.origin===location.origin,font=/fonts\.(googleapis|gstatic)\.com$/.test(u.hostname);
  if(!own&&!font)return; // Supabase luôn lấy từ mạng
  e.respondWith(caches.open(V).then(async c=>{
    const hit=await c.match(r,{ignoreSearch:own});
    // trang web và mã: lấy bản mới nhất khi có mạng, bản đã lưu khi mất mạng
    if(r.mode==='navigate'||/\.(html|js|sql)$/.test(u.pathname)){
      try{let res=await fetch(r.url,{cache:'no-store',credentials:'same-origin'});if(res.redirected)res=await fetch(r);if(res.ok)c.put(r,res.clone());return res}catch(err){return hit||c.match('index.html')}
    }
    const net=fetch(r).then(res=>{if(res&&(res.ok||res.type==='opaque'))c.put(r,res.clone());return res}).catch(()=>hit);
    return hit||net;
  }));
});
