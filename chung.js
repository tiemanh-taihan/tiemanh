// Phần dùng chung cho trang khách (index.html) và trang quản lý (quan-ly.html).
const SB_URL='https://kpudxfyrvniqukpfeuav.supabase.co',SB_KEY='sb_publishable_DWVWHVLppZeGORCtWecdwQ_qt-lel3p';
let sb=null;try{if(window.supabase)sb=window.supabase.createClient(SB_URL,SB_KEY)}catch(e){}

const $=(s,r=document)=>r.querySelector(s),$$=(s,r=document)=>[...r.querySelectorAll(s)];
const esc=s=>String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const uid=(p='')=>p+Date.now().toString(36)+Math.random().toString(36).slice(2,7);
const digits=s=>String(s||'').replace(/\D/g,'');
const safeUrl=u=>/^(https?:|mailto:|tel:)/i.test(String(u||'').trim())?String(u).trim():'';
const imgUrl=u=>{u=String(u||'').trim();return /^(https?:|data:image\/)/i.test(u)||/^[\w\-./]+\.(jpe?g|png|webp|gif|svg)$/i.test(u)?u:''};
function money(n,cur){cur=cur||(STORE&&STORE.shop&&STORE.shop.cur)||'₩';n=Math.round(Number(n)||0);const s=n.toLocaleString('vi-VN');return cur==='đ'?s+'đ':cur+s}
function fmtDate(d,withTime=true){d=new Date(d);const p=x=>String(x).padStart(2,'0');return `${p(d.getDate())}/${p(d.getMonth()+1)}/${d.getFullYear()}`+(withTime?` ${p(d.getHours())}:${p(d.getMinutes())}`:'')}
const orderCode=id=>String(id||'').replace(/-/g,'').slice(0,6).toUpperCase();
function toast(msg,ms=2600){let t=$('#toast');if(!t){t=document.createElement('div');t.id='toast';document.body.append(t)}t.textContent=msg;t.classList.add('on');clearTimeout(toast.t);toast.t=setTimeout(()=>t.classList.remove('on'),ms)}

const STATUS={new:'Mới',printing:'Đang làm',done:'Xong',delivered:'Đã giao',cancelled:'Đã huỷ'};
const SHIP={pickup:'Nhận tại tiệm',main:'Gửi 택배 trong đất liền',island:'Gửi 택배 ra đảo'};
const PAY={bank:'Chuyển khoản',cod:'Trả khi nhận hàng'};

// Dữ liệu mẫu ban đầu. Tiệm sửa hết trong trang quản lý; khi đã lưu, web dùng dữ liệu đã lưu.
const STORE0={
  v:1,
  shop:{name:'Tiệm in Việt tại Hàn',slogan:'In ảnh, khung ảnh, chibi, móc khoá từ ảnh của bạn',
    intro:'📸 Tiệm ảnh nhỏ xinh tại Hàn 🇰🇷\n🌷 Ảnh nét, màu xinh · ⏰ 1–2 ngày nhận hàng',
    logo:'mau/logo.jpg',cur:'₩',phone:'',zalo:'',kakao:'',fb:'https://www.facebook.com/profile.php?id=61583116689170',
    msg:'https://m.me/61583116689170',ig:'https://www.instagram.com/tieminanhtaihan28/',tiktok:'https://www.tiktok.com/@tieminanhtaihan28',
    addr:'',hours:'9:00 – 21:00 mỗi ngày',map:'',bankName:'',bankAcct:'',bankHolder:'',qr:''},
  ship:{main:4000,island:7000},
  season:{title:'Hàng hot mùa Giáng sinh 🎄',sub:'Quà tặng xinh cho người thương'},
  banners:[
    {id:'b1',on:true,img:'mau/khung-den-be.jpg',title:'Quà Giáng sinh từ ảnh của bạn 🎄',sub:'Khung ảnh, chibi, móc khoá in theo yêu cầu',link:'#/sp'},
    {id:'b2',on:true,img:'mau/chibi-doi.jpg',title:'Chibi đôi cho ngày kỷ niệm 💕',sub:'Gửi ảnh, tiệm làm trong 1–2 ngày',link:'#/sp?c=chibi'}
  ],
  groups:{loyal:3,vip:300000},
  cats:[
    {id:'in',name:'In ảnh',icon:'📸'},{id:'mockhoa',name:'Móc khoá 2 mặt',icon:'🔑'},
    {id:'khung',name:'Khung ảnh',icon:'🖼️'},{id:'guong',name:'Khung ảnh gương',icon:'🪞'},
    {id:'chibi',name:'Chibi tiệc, kỷ niệm',icon:'🎉'},{id:'so',name:'Sổ tay kỷ niệm',icon:'📔'},
    {id:'thiep',name:'Thiệp chúc mừng',icon:'💌'},{id:'conlac',name:'Con lắc chibi',icon:'🚗'}
  ],
  products:[
    {id:'p-in',cat:'in',name:'In ảnh thường',price:0,on:true,hot:false,imgs:[],
      desc:'In ảnh giấy bóng hoặc giấy lụa, nhiều kích thước. Có thể ép plastic để ảnh bền, không thấm nước.',
      photos:{min:1,max:50},note:'Cỡ nào in mấy tấm, ghi chú thêm nếu cần',
      opts:[{id:'o1',name:'Kích thước',choices:[{id:'c1',label:'6 × 9 cm',add:1000},{id:'c2',label:'9 × 13 cm',add:2000},{id:'c3',label:'10 × 15 cm',add:3000},{id:'c4',label:'13 × 18 cm',add:4000},{id:'c5',label:'15 × 20 cm',add:5000},{id:'c6',label:'A4',add:8000}]},
            {id:'o2',name:'Ép plastic',choices:[{id:'c1',label:'Không ép',add:0},{id:'c2',label:'Có ép plastic',add:1000}]}],qtyLabel:'Số tấm'},
    {id:'p-mockhoa',cat:'mockhoa',name:'Móc khoá 2 mặt',price:5000,on:true,hot:true,imgs:[],
      desc:'Móc khoá mica in 2 mặt, mỗi mặt một ảnh. Chọn hình dạng bạn thích.',photos:{min:1,max:2},slots:[{name:'Mặt trước',req:true},{name:'Mặt sau',req:false}],note:'Mặt trước, mặt sau dùng ảnh nào, có in chữ không',
      opts:[{id:'o1',name:'Hình dạng',choices:[{id:'c1',label:'Tròn',add:0,stock:'s06'},{id:'c2',label:'Trái tim',add:0,stock:'s06'},{id:'c3',label:'Vuông bo góc',add:0,stock:'s06'},{id:'c4',label:'Ngôi sao',add:0,stock:'s06'},{id:'c5',label:'Cắt theo dáng người',add:1000,stock:'s06'}]}]},
    {id:'p-khung',cat:'khung',name:'Khung ảnh',price:10000,on:true,hot:false,imgs:[],
      desc:'Khung ảnh để bàn hoặc treo tường, đã kèm in ảnh.',photos:{min:1,max:1},note:'Ghi chữ muốn in thêm (tên, ngày)',
      opts:[{id:'o1',name:'Kích thước',choices:[{id:'c1',label:'4×6 inch',add:0,stock:'s00'},{id:'c2',label:'5×7 inch',add:3000,stock:'s01'},{id:'c3',label:'6×8 inch',add:5000,stock:'s02'},{id:'c4',label:'8×10 inch',add:8000,stock:'s03'},{id:'c5',label:'A4',add:10000,stock:'s04'}]}]},
    {id:'p-guong',cat:'guong',name:'Khung ảnh gương',price:25000,on:true,hot:true,imgs:[],
      desc:'Khung gương phản chiếu, ảnh hiện lên khi bật đèn. Nhiều màu khung.',photos:{min:1,max:1},note:'Tên, ngày, lời chúc muốn in',
      opts:[{id:'o1',name:'Màu khung',choices:[{id:'c1',label:'Trắng',add:0,stock:'s07'},{id:'c2',label:'Hồng',add:0,stock:'s07'},{id:'c3',label:'Vàng gold',add:0,stock:'s07'},{id:'c4',label:'Đen',add:0,stock:'s07'},{id:'c5',label:'Bạc',add:0,stock:'s07'}]}]},
    {id:'p-chibi',cat:'chibi',name:'Hình chibi tiệc, kỷ niệm',price:5000,on:true,hot:true,imgs:['mau/chibi-doi.jpg','mau/chibi-day-thang.jpg'],
      desc:'Hình chibi từ ảnh thật, dùng cho tiệc sinh nhật, đầy tháng, thôi nôi, ngày cưới, kỷ niệm.',photos:{min:1,max:5},note:'Dịp gì, tên, ngày, chữ muốn ghi',
      opts:[{id:'o1',name:'Kiểu',choices:[{id:'c1',label:'Cầm tay (gắn que)',add:0},{id:'c2',label:'Để bàn (có đế)',add:2000}]}]},
    {id:'p-so',cat:'so',name:'Sổ tay kỷ niệm',price:55000,on:true,hot:false,imgs:[],
      desc:'Sổ ảnh kỷ niệm in theo ảnh của bạn, làm quà cho người yêu, gia đình, bạn bè.',photos:{min:5,max:40},note:'Tên sổ, lời nhắn ở trang đầu',opts:[]},
    {id:'p-thiep',cat:'thiep',name:'Thiệp chúc mừng',price:3000,on:true,hot:true,imgs:[],
      desc:'Thiệp in ảnh kèm lời chúc: sinh nhật, Giáng sinh, Tết, cảm ơn.',photos:{min:1,max:2},note:'Lời chúc muốn in trên thiệp',
      opts:[{id:'o1',name:'Dịp',choices:[{id:'c1',label:'Sinh nhật',add:0},{id:'c2',label:'Giáng sinh',add:0},{id:'c3',label:'Tết',add:0},{id:'c4',label:'Cảm ơn',add:0}]}]},
    {id:'p-conlac',cat:'conlac',name:'Con lắc chibi',price:9000,on:true,hot:false,imgs:[],
      desc:'Chibi lắc đầu dễ thương, để trên taplo ô tô hoặc bàn làm việc.',photos:{min:1,max:5},note:'Mấy người, chữ muốn ghi',
      opts:[{id:'o1',name:'Dùng để',choices:[{id:'c1',label:'Để trên ô tô',add:0,stock:'s05'},{id:'c2',label:'Trang trí bàn',add:0,stock:'s05'}]},
            {id:'o2',name:'Số người',choices:[{id:'c1',label:'1 người',add:0},{id:'c2',label:'2 người',add:4000},{id:'c3',label:'3 người',add:8000}]}]}
  ]
};
let STORE=null;
function fixStore(s){
  s=s&&typeof s==='object'?s:{};const d=JSON.parse(JSON.stringify(STORE0));
  const o={...d,...s,shop:{...d.shop,...(s.shop||{})},ship:{...d.ship,...(s.ship||{})},season:{...d.season,...(s.season||{})},groups:{...d.groups,...(s.groups||{})}};
  o.cats=Array.isArray(s.cats)?s.cats:d.cats;o.products=Array.isArray(s.products)?s.products:d.products;o.banners=Array.isArray(s.banners)?s.banners:d.banners;
  o.products.forEach(p=>{p.opts=Array.isArray(p.opts)?p.opts:[];p.imgs=Array.isArray(p.imgs)?p.imgs:[];p.photos=p.photos||{min:0,max:10};p.opts.forEach(op=>op.choices=Array.isArray(op.choices)?op.choices:[])});
  return o;
}
async function loadStore(){
  try{STORE=fixStore(JSON.parse(localStorage.getItem('cuahangStore')||'null'))}catch(e){STORE=fixStore(null)}
  if(!sb)return STORE;
  try{const{data,error}=await sb.from('settings').select('value').eq('key','store').maybeSingle();
    if(!error){STORE=fixStore(data&&data.value);try{localStorage.setItem('cuahangStore',JSON.stringify(data&&data.value||null))}catch(e){}}}catch(e){}
  return STORE;
}
// Kho: {id:{qty,low,name}}. null nghĩa là chưa có bảng kho, coi như còn hàng.
let STOCK=null;
async function loadStock(){
  if(!sb)return STOCK;
  try{const{data,error}=await sb.from('stock_items').select('id,name,qty,low,sort').order('sort');if(!error){STOCK={};(data||[]).forEach(r=>STOCK[r.id]=r)}}catch(e){}
  return STOCK;
}
// Một sản phẩm hay lựa chọn có thể dùng một hoặc nhiều loại hàng trong kho
const sids=x=>(Array.isArray(x)?x:[x]).filter(Boolean);
const stockLeft=x=>{const a=sids(x).filter(id=>STOCK&&STOCK[id]);return a.length?Math.min(...a.map(id=>STOCK[id].qty)):Infinity};
function choiceOut(c){return stockLeft(c&&c.stock)<=0}
function productOut(p){
  if(p.soldout)return true;
  if(stockLeft(p.stock)<=0)return true;
  return p.opts.some(op=>op.choices.length&&op.choices.every(choiceOut));
}
function catOf(id){return STORE.cats.find(c=>c.id===id)}
function priceFrom(p){let n=Number(p.price)||0;p.opts.forEach(op=>{const a=op.choices.map(c=>Number(c.add)||0);if(a.length)n+=Math.min(...a)});return n}
function cover(p){return imgUrl(p.imgs&&p.imgs[0])}
function thumbHtml(p,cls='ph'){const u=cover(p);const c=catOf(p.cat);return u?`<img class="${cls}" src="${esc(u)}" alt="" loading="lazy">`:`<div class="${cls} noimg"><span>${esc(c&&c.icon||'🌸')}</span></div>`}
function stars(n){n=Math.round(n);return '<span class="stars" aria-label="'+n+' sao">'+'★'.repeat(n)+'<i>'+'★'.repeat(5-n)+'</i></span>'}

// Thu nhỏ ảnh trước khi tải lên (ảnh sản phẩm, banner, ảnh đánh giá)
function shrink(file,max=1400,q=.85){return new Promise((res,rej)=>{const u=URL.createObjectURL(file),im=new Image();im.onload=()=>{let w=im.naturalWidth,h=im.naturalHeight,k=Math.min(1,max/Math.max(w,h));const c=document.createElement('canvas');c.width=Math.round(w*k);c.height=Math.round(h*k);c.getContext('2d').drawImage(im,0,0,c.width,c.height);URL.revokeObjectURL(u);c.toBlob(b=>b?res(b):rej(new Error('ảnh lỗi')),'image/jpeg',q)};im.onerror=()=>{URL.revokeObjectURL(u);rej(new Error('Không đọc được ảnh'))};im.src=u})}
function blobToDataUrl(b){return new Promise(r=>{const f=new FileReader();f.onload=()=>r(f.result);f.readAsDataURL(b)})}
// Tải ảnh công khai lên kho "media"; nếu chưa có kho thì lưu thẳng ảnh nhỏ vào dữ liệu.
async function uploadPublic(file,folder,max=1400){
  const b=await shrink(file,max);
  if(sb){const path=`${folder}/${uid()}.jpg`;try{const{error}=await sb.storage.from('media').upload(path,b,{contentType:'image/jpeg'});if(!error)return sb.storage.from('media').getPublicUrl(path).data.publicUrl}catch(e){}}
  return blobToDataUrl(await shrink(file,Math.min(max,700),.8));
}

// Đăng ký service worker để web mở nhanh và chạy được khi mạng yếu
function regSW(){try{if('serviceWorker' in navigator&&location.protocol==='https:')navigator.serviceWorker.register('sw.js',{updateViaCache:'none'}).then(r=>r.update())}catch(e){}}
