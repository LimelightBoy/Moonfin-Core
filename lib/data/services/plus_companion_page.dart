import 'dart:convert';

/// Lenny: the phone companion page. One self-contained page; everything it
/// shows comes from the TV's `api/...` addresses beside it.
String plusCompanionPage(String keyboardUrl) => _page.replaceAll(
  '__KEYBOARD__',
  const HtmlEscape(HtmlEscapeMode.attribute).convert(keyboardUrl),
);

const _page = r'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover, user-scalable=no">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="Lenny">
<meta name="theme-color" content="#0E0B16">
<link rel="manifest" href="manifest.json">
<title>Lenny</title>
<style>
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;background:#0E0B16;color:#F4F1FA;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Inter,sans-serif}
body{padding-bottom:calc(76px + env(safe-area-inset-bottom))}
button{font:inherit;color:inherit;border:0;background:none;cursor:pointer;padding:0}
h1{margin:0;font-size:24px;font-weight:700}
h2{margin:0 0 10px;font-size:16px;font-weight:600}
.top{padding:calc(16px + env(safe-area-inset-top)) 20px 10px;display:flex;align-items:center;justify-content:space-between}
.top small{display:block;font-size:12px;color:#B8AFCB}
.top b{font-size:20px}
.pill{display:flex;align-items:center;gap:6px;font-size:12px;font-weight:600;padding:6px 10px;border-radius:999px;background:rgba(80,200,140,.14);color:#7FE0AE}
.pill i{width:8px;height:8px;border-radius:50%;background:currentColor}
.pill.off{background:rgba(229,56,59,.16);color:#FF9C9E}
.search{margin:0 20px 12px;display:flex;align-items:center;gap:10px;background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.1);border-radius:14px;padding:0 14px;height:46px}
.search input{flex:1;background:transparent;border:0;color:#F4F1FA;font:inherit;font-size:16px;outline:none;min-width:0}
.chips{display:flex;gap:8px;padding:0 20px 14px;overflow-x:auto;scrollbar-width:none}
.chips::-webkit-scrollbar,.row::-webkit-scrollbar{display:none}
.chip{flex:0 0 auto;height:36px;padding:0 14px;border-radius:999px;background:rgba(255,255,255,.08);color:#DCD5EA;font-size:13px;font-weight:600}
.chip.on{background:#A06CF0;color:#fff}
.sec{margin-bottom:22px}
.sec h2{padding:0 20px}
.row{display:flex;gap:12px;overflow-x:auto;padding:0 20px;scrollbar-width:none;scroll-snap-type:x proximity}
.wide{flex:0 0 220px;text-align:left;scroll-snap-align:start}
.wide .pic{height:124px;border-radius:12px;position:relative;overflow:hidden;background:#231C33}
.pic img{width:100%;height:100%;object-fit:cover;display:block}
.pic .t{position:absolute;left:10px;right:10px;bottom:12px;font-weight:700;font-size:16px;text-shadow:0 1px 6px rgba(0,0,0,.7)}
.pic .shade{position:absolute;inset:0;background:linear-gradient(0deg,rgba(0,0,0,.65),transparent 60%)}
.bar{position:absolute;left:0;right:0;bottom:0;height:4px;background:rgba(255,255,255,.25)}
.bar div{height:4px;background:#A06CF0}
.sub{font-size:12px;color:#B8AFCB;margin-top:6px}
.poster{flex:0 0 104px;text-align:left;scroll-snap-align:start}
.poster .pic{height:156px;border-radius:10px;background:#231C33;position:relative;overflow:hidden}
.poster .nm{font-size:12px;color:#DCD5EA;margin-top:6px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px;padding:0 20px}
.grid .poster{flex:none}
.ch{display:flex;align-items:center;gap:12px;width:calc(100% - 40px);margin:0 20px 8px;background:rgba(255,255,255,.05);border-radius:14px;padding:10px 12px;text-align:left}
.logo{flex:0 0 44px;height:44px;border-radius:10px;background:#2A2140;display:flex;align-items:center;justify-content:center;font-size:11px;font-weight:700;overflow:hidden;color:#DCD5EA}
.logo img{max-width:100%;max-height:100%;object-fit:contain}
.ch .mid{flex:1;min-width:0}
.ch .mid b{display:block;font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ch .mid span{display:block;font-size:12px;color:#B8AFCB;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:3px}
.ch .go{font-size:12px;font-weight:600;color:#C9A8FF}
.chw{position:relative;margin:0 20px 8px}.chw .ch{margin:0;width:100%;padding-right:118px}
.gobtn{position:absolute;right:50px;top:50%;transform:translateY(-50%);height:34px;padding:0 12px;border-radius:17px;border:0;background:rgba(201,168,255,.16);color:#C9A8FF;font:inherit;font-size:13px;font-weight:600}
.gobtn.edge{right:12px}
.dots{position:absolute;right:4px;top:50%;transform:translateY(-50%);width:44px;height:44px;display:flex;align-items:center;justify-content:center;border-radius:12px}
.sheet{position:fixed;inset:0;z-index:20}.sbg{position:absolute;inset:0;background:rgba(0,0,0,.55)}
.sbox{position:absolute;left:12px;right:12px;bottom:calc(12px + env(safe-area-inset-bottom));background:#1C1628;border:1px solid rgba(255,255,255,.1);border-radius:20px;padding:18px;display:flex;flex-direction:column;gap:10px}
.sbox b{font-size:17px}.sbox span{font-size:13px;color:#B8AFCB;margin-top:-6px}.sbox .btn{flex:none;height:48px;font-size:15px}
.chlogo{width:56px;height:56px;border-radius:12px;background:#fff;overflow:hidden;margin-bottom:10px;display:flex;align-items:center;justify-content:center}
.chlogo img{width:100%;height:100%;object-fit:contain}
.btn.blue{background:#2F7DF6;color:#fff;border-color:#2F7DF6}
.ontv{position:relative;margin:2px 20px 14px;border-radius:16px;background:linear-gradient(135deg,#2A2140,#17112A);display:flex;align-items:center;overflow:hidden}
.ontv-main{flex:1;min-width:0;display:flex;align-items:center;gap:12px;padding:12px;background:none;border:0;color:inherit;font:inherit}
.ontv .pic{flex:0 0 46px;height:46px;border-radius:10px;background:#231C33;overflow:hidden;display:flex;align-items:center;justify-content:center}
.ontv .pic img{width:100%;height:100%;object-fit:cover}
.ontv b{display:block;font-size:15px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ontv span:not(.lbl){display:block;font-size:13px;color:#B8AFCB;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ontv-pp{flex:none;width:44px;height:44px;margin-right:12px;border-radius:50%;border:0;background:#C9A8FF;color:#17112A;display:flex;align-items:center;justify-content:center}
.ontv-bar{position:absolute;left:0;right:0;bottom:0;height:3px;background:rgba(255,255,255,.1)}
.ontv-bar div{height:100%;background:#C9A8FF}
.tvdot{width:12px;height:12px;border-radius:50%;background:#E5383B;box-shadow:0 0 0 4px rgba(229,56,59,.25)}
.nowcard{margin:0 20px 14px;border-radius:16px;background:linear-gradient(135deg,#2A2140,#17112A);padding:14px;display:flex;flex-direction:column;gap:8px}
.lbl{font-size:11px;font-weight:600;letter-spacing:.06em;color:#C9A8FF}
.prog{height:4px;border-radius:2px;background:rgba(255,255,255,.15)}
.prog div{height:4px;border-radius:2px;background:#A06CF0}
.btns{display:flex;gap:8px;margin-top:4px}
.btn{flex:1;height:42px;border-radius:12px;background:rgba(255,255,255,.1);font-size:13px;font-weight:600}
.btn.rec{background:rgba(229,56,59,.18);color:#FF9C9E}
.btn.main{background:#A06CF0;color:#fff;height:48px;font-size:15px;display:flex;align-items:center;justify-content:center;gap:8px;border-radius:14px}
.hero{height:250px;position:relative;background:#231C33;overflow:hidden}
.hero img{width:100%;height:100%;object-fit:cover}
.hero .shade{position:absolute;inset:0;background:linear-gradient(0deg,#0E0B16 0%,rgba(14,11,22,.2) 55%,rgba(14,11,22,.4) 100%)}
.back{position:absolute;left:16px;top:calc(16px + env(safe-area-inset-top));width:44px;height:44px;border-radius:50%;background:rgba(0,0,0,.45);display:flex;align-items:center;justify-content:center}
.hero .info{position:absolute;left:20px;right:20px;bottom:14px}
.hero h1{font-size:28px}
.meta{font-size:13px;color:#DCD5EA;margin-top:6px}
.pad{padding:16px 20px 0;display:flex;flex-direction:column;gap:14px}
.ov{margin:0;font-size:13px;line-height:1.5;color:#CFC7DE}
.ep{display:flex;gap:12px;align-items:center;width:calc(100% - 40px);margin:0 20px 8px;text-align:left;background:rgba(255,255,255,.05);border-radius:14px;padding:8px 10px}
.ep .pic{flex:0 0 112px;height:64px;border-radius:8px;background:#231C33;position:relative;overflow:hidden}
.ep .bar{height:3px}.ep .bar div{height:3px}
.ep .mid{flex:1;min-width:0}
.ep b{display:block;font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.ep span{display:block;font-size:12px;color:#B8AFCB;margin-top:3px}
.remote{display:flex;flex-direction:column;align-items:center;gap:26px;padding:8px 20px 20px}
.dpad{position:relative;width:260px;height:260px;border-radius:50%;background:rgba(255,255,255,.06);border:1px solid rgba(255,255,255,.1)}
.dpad button{position:absolute;width:64px;height:64px;display:flex;align-items:center;justify-content:center;border-radius:50%}
.dpad button:active{background:rgba(255,255,255,.1)}
.dpad .ok{left:80px;top:80px;width:100px;height:100px;background:#A06CF0;color:#fff;font-size:17px;font-weight:700}
.dpad .ok:active{background:#8B55DE}
.rrow{display:flex;gap:12px;justify-content:center;flex-wrap:wrap}
.rk{min-width:64px;height:54px;padding:0 14px;border-radius:16px;background:rgba(255,255,255,.08);display:flex;align-items:center;justify-content:center;font-size:13px;font-weight:600}
.rk:active{background:rgba(255,255,255,.18)}
.col{width:68px;height:44px;border-radius:12px}
.col:active{filter:brightness(1.25)}
.mini{display:flex;align-items:center;gap:12px;padding:calc(16px + env(safe-area-inset-top)) 20px 8px}
.mini .pic{flex:0 0 52px;height:52px;border-radius:12px;background:#231C33;overflow:hidden}
.mini b{display:block;font-size:15px}
.mini span{font-size:12px;color:#B8AFCB}
.nav{position:fixed;left:0;right:0;bottom:0;display:flex;justify-content:space-around;padding:10px 8px calc(12px + env(safe-area-inset-bottom));background:rgba(20,16,30,.94);border-top:1px solid rgba(255,255,255,.08);backdrop-filter:blur(12px);-webkit-backdrop-filter:blur(12px)}
.nav button{display:flex;flex-direction:column;align-items:center;gap:4px;font-size:11px;color:#B8AFCB;min-width:72px;min-height:44px}
.nav button.on{color:#C9A8FF}
.toast{position:fixed;left:50%;bottom:calc(96px + env(safe-area-inset-bottom));transform:translateX(-50%);background:#2A2140;border:1px solid rgba(160,108,240,.4);color:#F4F1FA;padding:10px 16px;border-radius:12px;font-size:13px;opacity:0;transition:opacity .2s;pointer-events:none;max-width:86%;text-align:center}
.toast.show{opacity:1}
.empty{padding:30px 20px;color:#B8AFCB;font-size:14px;text-align:center}
.more{display:block;margin:6px auto 20px;height:40px;padding:0 18px;border-radius:12px;background:rgba(255,255,255,.08);font-size:13px;font-weight:600}
.hide{display:none!important}
</style>
</head>
<body>
<div id="app"></div>
<nav class="nav">
  <button id="n-lib" class="on" onclick="go('lib')"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/></svg>Library</button>
  <button id="n-live" onclick="go('live')"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="6" width="18" height="13" rx="2"/><path d="M8 2l4 4 4-4"/></svg>Live TV</button>
  <button id="n-remote" onclick="go('remote')"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="7" y="2" width="10" height="20" rx="4"/><circle cx="12" cy="8" r="2"/><path d="M12 14v.01M12 17v.01"/></svg>Remote</button>
</nav>
<div id="toast" class="toast"></div>
<div id="sheet" class="sheet hide"></div>
<script>
var KB='__KEYBOARD__';
var S={tab:'lib',lib:'home',live:'fav',q:'',show:null,season:null,online:true,libItems:[],libMore:false,libStart:0};
var $app=document.getElementById('app');
function esc(s){return String(s==null?'':s).replace(/[&<>"']/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c];});}
function api(path,body){return fetch('api/'+path,body?{method:'POST',body:JSON.stringify(body)}:{}).then(function(r){S.online=true;return r.json();}).catch(function(e){S.online=false;throw e;});}
function toast(t){var el=document.getElementById('toast');el.textContent=t;el.classList.add('show');clearTimeout(toast.t);toast.t=setTimeout(function(){el.classList.remove('show');},2200);}
function img(src,alt){return src?'<img loading="lazy" src="'+esc(src)+'" alt="" onerror="this.remove()">':'';}
function bar(p){return p>0&&p<100?'<div class="bar"><div style="width:'+p+'%"></div></div>':'';}
function hm(ms){var d=new Date(ms);return d.toLocaleTimeString([], {hour:'numeric',minute:'2-digit'});}
function pct(a,b){var n=Date.now();if(!a||!b)return 0;return Math.max(0,Math.min(100,(n-a)*100/(b-a)));}
var DATA={};
function keep(o){var k='k'+Math.random().toString(36).slice(2,9);DATA[k]=o;return k;}
function go(tab){if(tab==='remote')loadVpn();S.tab=tab;S.show=null;['lib','live','remote'].forEach(function(t){document.getElementById('n-'+t).classList.toggle('on',t===tab);});render();window.scrollTo(0,0);}
function topBar(){return '<div class="top"><div><small>Connected to</small><b>Lenny on your TV</b></div><div class="pill'+(S.online?'':' off')+'"><i></i>'+(S.online?'Online':'Offline')+'</div></div>';}
function searchBox(ph){return '<label class="search"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#B8AFCB" stroke-width="2" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg><input id="q" type="search" enterkeyhint="search" placeholder="'+ph+'" value="'+esc(S.q)+'" oninput="typed(this.value)"></label>';}
function typed(v){S.q=v;clearTimeout(typed.t);typed.t=setTimeout(function(){if(S.tab==='lib')loadLib();else loadLive();},350);}
function chips(list,cur,fn){return '<div class="chips">'+list.map(function(c){return '<button class="chip'+(c[0]===cur?' on':'')+'" onclick="'+fn+'(\''+c[0]+'\')">'+c[1]+'</button>';}).join('')+'</div>';}

function wideCard(it){var k=keep(it);var sub=it.type==='Episode'?esc(it.series||'')+' · '+esc(it.se||''):(it.year||'');if(it.left)sub+=' · '+it.left+' min left';
 return '<button class="wide" onclick="tapItem(\''+k+'\')"><div class="pic">'+img(it.wide)+'<div class="shade"></div><div class="t">'+esc(it.type==='Episode'?(it.series||it.name):it.name)+'</div>'+bar(it.pct)+'</div><div class="sub">'+sub+'</div></button>';}
function posterCard(it){var k=keep(it);return '<button class="poster" onclick="tapItem(\''+k+'\')"><div class="pic">'+img(it.poster)+bar(it.pct)+'</div><div class="nm">'+esc(it.name)+'</div></button>';}
function chRow(c){var k=keep(c);var sub=c.now?esc(c.now)+(c.next?' · Next: '+esc(c.next):''):(c.next?'Next: '+esc(c.next):'No listings');
 return '<div class="chw"><button class="ch" onclick="tapChannel(\''+k+'\')"><div class="logo">'+(c.logo?img(c.logo):esc((c.name||'').slice(0,4)))+'</div><div class="mid"><b>'+esc(c.name)+'</b><span>'+sub+'</span></div></button><button class="gobtn'+(c.web?' edge':'')+'" onclick="switchTo(DATA[\''+k+'\'])">Watch</button>'+(c.web?'':'<button class="dots" aria-label="More for '+esc(c.name)+'" onclick="chMenu(\''+k+'\')"><svg width="20" height="20" viewBox="0 0 24 24" fill="#B8AFCB"><circle cx="12" cy="5" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="12" cy="19" r="2"/></svg></button>')+'</div>';}
function chMenu(k){var c=DATA[k];if(!c)return;S.menu=c;renderSheet();}
function renderSheet(){var el=document.getElementById('sheet');var c=S.menu;if(!c){el.className='sheet hide';el.innerHTML='';return;}var k=keep(c);
 el.className='sheet';el.innerHTML='<div class="sbg" onclick="S.menu=null;renderSheet()"></div><div class="sbox"><b>'+esc(c.name)+'</b>'+(c.now?'<span>'+esc(c.now)+'</span>':'')+
 '<button class="btn main" onclick="S.menu=null;renderSheet();tapChannel(\''+k+'\')">Watch on TV</button>'+
 (c.start?'<button class="btn" onclick="S.menu=null;renderSheet();api(\'record\',{id:DATA[\''+k+'\'].id,title:DATA[\''+k+'\'].now,start:DATA[\''+k+'\'].start,end:DATA[\''+k+'\'].end,name:DATA[\''+k+'\'].name}).then(function(d){toast(d.message)})">Record what\'s on</button>':'')+
 '<button class="btn rec" onclick="hideCh(\''+k+'\')">Hide channel</button><button class="btn" onclick="S.menu=null;renderSheet()">Cancel</button></div>';}
function hideCh(k){var c=DATA[k];S.menu=null;renderSheet();if(!c)return;api('hide',{id:c.id,name:c.name}).then(function(d){toast(d.message||'Hidden');if(d.ok){S.chans=(S.chans||[]).filter(function(x){return x.id!==c.id;});if(S.home&&S.home.live)S.home.live=S.home.live.filter(function(x){return x.id!==c.id;});render();}}).catch(function(){toast("Can't reach the TV.");});}

function tapItem(k){var it=DATA[k];if(!it)return;
 if(it.type==='Service'){tapService(it);return;}
 if(it.type==='Series'||it.type==='Movie'||it.type==='Saved'){openShow(it.id);return;}
 play(it.id,it.name);}
function epRow(e){var k=keep(e);var sub=[e.series,e.se].filter(Boolean).join(' · ');
 return '<button class="ep" onclick="var x=DATA[\''+k+'\'];play(x.id,x.name)"><div class="pic">'+img(e.wide)+bar(e.played?100:e.pct)+'</div><div class="mid"><b>'+esc(e.name)+'</b><span>'+esc(sub)+'</span></div><svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#C9A8FF" stroke-width="1.8"><circle cx="12" cy="12" r="10"/><path d="M10 8.5v7l6-3.5z" fill="#C9A8FF" stroke="none"/></svg></button>';}
function progRow(p){var k=keep(p);var when=p.onNow?'On now':(dayName(p.start)+hm(p.start));
 return '<div class="chw"><button class="ch" onclick="tapProg(\''+k+'\')"><div class="logo">'+(p.logo?img(p.logo):esc((p.channel||'').slice(0,4)))+'</div><div class="mid"><b>'+esc(p.name)+'</b><span>'+esc(when+' · '+p.channel)+'</span></div><span class="go">'+(p.onNow?'Watch':'Remind me')+'</span></button></div>';}
function dayName(t){var d=new Date(t),n=new Date();var a=new Date(n.getFullYear(),n.getMonth(),n.getDate()).getTime(),b=new Date(d.getFullYear(),d.getMonth(),d.getDate()).getTime();var days=Math.round((b-a)/864e5);
 return days===0?'':days===1?'Tomorrow ':['Sun','Mon','Tue','Wed','Thu','Fri','Sat'][d.getDay()]+' ';}
// A programme on now: Watch switches the TV to it. One that hasn't started:
// Remind me, and Record where the channel can be recorded.
function tapProg(k){var p=DATA[k];if(!p)return;
 if(p.id){openChannel(p.id,p.url,p.onNow?null:p.start);return;}
 if(p.onNow){api('channel',{id:p.id,url:p.url,name:p.channel}).then(function(){toast('Switching to '+p.channel);setTimeout(loadNow,2500);}).catch(function(){toast("Can't reach the TV.");});return;}
 sheet('<b>'+esc(p.name)+'</b><span>'+esc((dayName(p.start)+hm(p.start)).trim()+' · '+p.channel)+'</span>'+
  '<button class="btn main" onclick="closeSheet();remindProg(\''+k+'\')">Remind me</button>'+
  (p.url?'':'<button class="btn rec" onclick="closeSheet();recProg(\''+k+'\')">Record</button>')+
  '<button class="btn" onclick="closeSheet()">Cancel</button>');}
function remindProg(k){var p=DATA[k];api('remind',{id:p.id,title:p.name,start:p.start,name:p.channel,url:p.url,logo:p.logo}).then(function(d){toast(d.message||'Reminder set');}).catch(function(){toast("Can't reach the TV.");});}
function recProg(k){var p=DATA[k];api('record',{id:p.id,title:p.name,start:p.start,end:p.end,name:p.channel}).then(function(d){toast(d.message||(d.ok?'Recording set':'Could not record'));}).catch(function(){toast("Can't reach the TV.");});}
function sheet(inner){var el=document.getElementById('sheet');el.className='sheet';el.innerHTML='<div class="sbg" onclick="closeSheet()"></div><div class="sbox">'+inner+'</div>';}
function closeSheet(){var el=document.getElementById('sheet');el.className='sheet hide';el.innerHTML='';S.menu=null;}
// A title on a streaming service opens its details here on the phone, with
// Watch on TV going straight to the stream.
function tapService(it){S.svc=it;S.show={loading:true};render();window.scrollTo(0,0);
 api('svcshow?id='+encodeURIComponent(it.id)+'&show='+(it.show?1:0)+'&service='+encodeURIComponent(it.service||'')+'&label='+encodeURIComponent((it.sub||'').replace(/^On /,'')))
  .then(function(d){S.show=d;render();}).catch(function(){S.show={error:"Can't reach the TV."};render();});}
function serviceView(d,back){var s=d.show;var meta=[s.year,s.show?((d.seasons||[]).length+' season'+((d.seasons||[]).length===1?'':'s')):(s.mins?s.mins+' min':''),s.genres,s.rating].filter(Boolean).join(' · ');
 var tk=keep({name:s.name,service:s.service,saved:s.saved});
 var h='<div class="hero">'+img(s.backdrop)+'<div class="shade"></div>'+back+'<div class="info"><h1>'+esc(s.name)+'</h1><div class="meta">'+esc(meta)+'</div></div></div>';
 h+='<div class="pad">'+(s.sub?'<div class="meta" style="margin:0 0 12px;color:#C9A8FF">'+esc(s.sub)+'</div>':'')+'<button class="btn main" onclick="watchService(DATA[\''+tk+'\'])"><svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M7 4.5v15l12-7.5z"/></svg>Watch on TV</button>';
 if(s.overview)h+='<p class="ov">'+esc(s.overview)+'</p>';
 if((s.cast||[]).length)h+='<p class="ov" style="color:#8F86A3">With '+esc(s.cast.join(', '))+'</p>';
 h+='</div>';
 if(s.show){h+='<div style="height:14px"></div>'+chips((d.seasons||[]).map(function(x){return [x.id,'Season '+x.n];}),d.season,'pickSeason');
  h+=(d.episodes||[]).map(function(e){var k=keep(e);var open=S.openEp===k;var sub=[e.mins?e.mins+' min':'',e.aired?new Date(e.aired).toLocaleDateString([], {day:'numeric',month:'short',year:'numeric'}):''].filter(Boolean).join(' · ');
   return '<button class="ep" onclick="S.openEp=(S.openEp===\''+k+'\'?null:\''+k+'\');var y=window.scrollY;render();window.scrollTo(0,y)"><div class="pic">'+img(e.wide)+'</div><div class="mid"><b>'+(e.ep!=null?e.ep+'. ':'')+esc(e.name)+'</b><span>'+esc(sub)+'</span></div></button>'+
    (open&&e.overview?'<p class="ov" style="margin:-4px 20px 12px">'+esc(e.overview)+'</p>':'');}).join('');}
 return h+'<div style="height:16px"></div>';}
function watchService(it){(it.saved?api('watchsaved',{url:it.saved}):api('watchservice',{name:it.name,service:it.service})).then(function(d){toast(d.ok?'Opening on the TV: '+it.name:(d.message||'Lenny needs to be open on the TV.'));setTimeout(loadNow,3000);}).catch(function(){toast("Can't reach the TV.");});}
function openService(it){api('openservice',{name:it.name,show:it.show,service:it.service,poster:it.poster}).then(function(d){toast(d.ok?'Opening on the TV: '+it.name:'Lenny needs to be open on the TV.');}).catch(function(){toast("Can't reach the TV.");});}
function play(id,name){api('play',{id:id}).then(function(){toast('Playing on the TV'+(name?': '+name:''));}).catch(function(){toast("Can't reach the TV.");});}
// A channel opens its page here: what's on now and what's coming up.
function tapChannel(k){var c=DATA[k];if(!c)return;openChannel(c.id,c.url,null);}
function openChannel(id,url,at){S.show={loading:true};render();window.scrollTo(0,0);
 api('chinfo?id='+encodeURIComponent(id)+(url?'&url='+encodeURIComponent(url):'')).then(function(d){if(d.error){S.show={error:d.error};render();return;}d.chan=true;d.at=at;S.show=d;
  (d.shows||[]).forEach(function(p,i){if(at&&p.start===at)S.openEp='p'+i;});render();}).catch(function(){S.show={error:"Can't reach the TV."};render();});}
function switchTo(c){api('channel',{id:c.id,url:c.url,name:c.name}).then(function(){toast('Switching to '+c.name);setTimeout(loadNow,2500);}).catch(function(){toast("Can't reach the TV.");});}
function channelView(d,back){var c=d.channel;var ck=keep(c);var shows=d.shows||[];var now=Date.now();var cur=shows[0]&&shows[0].start<=now?shows[0]:null;
 var h='<div class="hero">'+img(cur&&cur.pic||null)+'<div class="shade"></div>'+back+'<div class="info">'+(c.logo?'<div class="chlogo">'+img(c.logo)+'</div>':'')+'<h1>'+esc(cur?cur.name:c.name)+'</h1><div class="meta">'+esc(cur?[c.name,hm(cur.start)+' – '+hm(cur.end),cur.se].filter(Boolean).join(' · '):'No listings right now')+'</div></div></div>';
 h+='<div class="pad">'+(cur?'<div class="prog" style="margin:0 0 14px"><div style="width:'+pct(cur.start,cur.end)+'%"></div></div>':'')+'<button class="btn main" onclick="switchTo(DATA[\''+ck+'\'])"><svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M7 4.5v15l12-7.5z"/></svg>Watch on TV</button>';
 if(cur&&!c.web){var pk=keep({id:c.id,title:cur.name,start:cur.start,end:cur.end,name:c.name});h+='<button class="btn rec" style="margin-top:10px" onclick="var n=DATA[\''+pk+'\'];api(\'record\',n).then(function(r){toast(r.message||(r.ok?\'Recording set\':\'Could not record\'));})">Record this</button>';}
 if(cur&&(cur.sub||cur.desc))h+='<p class="ov">'+(cur.sub?'<b>'+esc(cur.sub)+'</b><br>':'')+esc(cur.desc||'')+'</p>';
 h+='</div>';
 var later=shows.filter(function(p){return p.start>now;});
 if(later.length){h+='<div class="sec"><h2>Coming up</h2>'+later.map(function(p){var i=shows.indexOf(p);var id='p'+i;var open=S.openEp===id;var pk=keep({id:c.id,url:c.url,logo:c.logo,name:p.name,channel:c.name,start:p.start,end:p.end,web:c.web});
  var h2='<button class="ep" onclick="S.openEp=(S.openEp===\''+id+'\'?null:\''+id+'\');var y=window.scrollY;render();window.scrollTo(0,y)"><div class="mid" style="padding-left:4px"><b>'+esc(p.name)+'</b><span>'+esc([(dayName(p.start)+hm(p.start)).trim(),p.se,p.sub].filter(Boolean).join(' · '))+'</span></div></button>';
  if(open){h2+='<div style="margin:-4px 20px 14px">'+(p.desc?'<p class="ov" style="margin:0 0 10px">'+esc(p.desc)+'</p>':'')+'<div class="btns"><button class="btn" onclick="remindProg(\''+pk+'\')">Remind me</button>'+(c.web?'':'<button class="btn rec" onclick="recProg(\''+pk+'\')">Record</button>')+'</div></div>';}
  return h2;}).join('')+'</div>';}
 return h+'<div style="height:16px"></div>';}

// ---- Library
function loadLib(){if(S.q.trim().length>=2){var q=S.q;
  // The quick half first (your library, saved titles, channels), then the
  // slower half (streaming services, programmes coming up), as on the TV.
  api('search?q='+encodeURIComponent(q)).then(function(d){if(q!==S.q)return;d.services=S.res&&S.res.q===q?S.res.services:null;d.programmes=S.res&&S.res.q===q?S.res.programmes:null;d.q=q;S.res=d;render();});
  api('search/more?q='+encodeURIComponent(q)).then(function(d){if(q!==S.q)return;if(!S.res||S.res.q!==q)S.res={q:q,items:[],episodes:[],channels:[]};S.res.services=d.services||[];S.res.programmes=d.programmes||[];render();});
  return;}S.res=null;
 if(S.lib==='home'){api('home').then(function(d){S.home=d;render();}).catch(render);}else{S.libStart=0;S.libItems=[];moreLib();}}
function moreLib(){api('library?type='+(S.lib==='films'?'movie':'show')+'&start='+S.libStart).then(function(d){S.libItems=S.libItems.concat(d.items||[]);S.libMore=!!d.more;S.libStart+=60;render();}).catch(render);}
function setLib(v){S.lib=v;S.home=v==='home'?S.home:null;render();loadLib();}
function libView(){var h=topBar()+searchBox('Search films, shows and channels')+chips([['home','Home'],['films','Films'],['shows','TV shows']],S.lib,'setLib')+onTv();
 if(S.res){var r=S.res;if(r.services!=null&&!['items','episodes','services','channels','programmes'].some(function(x){return (r[x]||[]).length;}))return h+'<div class="empty">Nothing found.</div>';
  if((r.items||[]).length)h+='<div class="sec"><h2>Films and TV shows</h2><div class="grid">'+r.items.map(posterCard).join('')+'</div></div>';
  if((r.episodes||[]).length)h+='<div class="sec"><h2>Episodes</h2>'+r.episodes.map(epRow).join('')+'</div>';
  if((r.services||[]).length)h+='<div class="sec"><h2>On your services</h2><div class="grid">'+r.services.map(posterCard).join('')+'</div></div>';
  if((r.channels||[]).length)h+='<div class="sec"><h2>Channels</h2>'+r.channels.map(chRow).join('')+'</div>';
  if((r.programmes||[]).length)h+='<div class="sec"><h2>On Live TV soon</h2>'+r.programmes.map(progRow).join('')+'</div>';
  if(r.services==null)h+='<div class="empty" style="padding:12px 20px">Looking on your streaming services…</div>';
  return h;}
 if(S.lib==='home'){var d=S.home;if(!d)return h+'<div class="empty">Loading…</div>';if(d.error)return h+'<div class="empty">'+esc(d.error)+'</div>';
  if((d.continue||[]).length)h+='<div class="sec"><h2>Continue watching</h2><div class="row">'+d.continue.map(wideCard).join('')+'</div></div>';
  if((d.films||[]).length)h+='<div class="sec"><h2>Recently added films</h2><div class="row">'+d.films.map(posterCard).join('')+'</div></div>';
  if((d.shows||[]).length)h+='<div class="sec"><h2>Recently added shows</h2><div class="row">'+d.shows.map(posterCard).join('')+'</div></div>';
  if((d.saved||[]).length)h+='<div class="sec"><h2>Saved to Lenny</h2><div class="row">'+d.saved.map(posterCard).join('')+'</div></div>';
  if((d.live||[]).length)h+='<div class="sec"><h2>On now</h2>'+d.live.map(chRow).join('')+'</div>';return h;}
 if(!S.libItems.length)return h+'<div class="empty">Loading…</div>';
 return h+'<div class="grid">'+S.libItems.map(posterCard).join('')+'</div>'+(S.libMore?'<button class="more" onclick="moreLib()">Show more</button>':'')+'<div style="height:12px"></div>';}

// ---- Show / film details
function openShow(id){S.show={loading:true};render();window.scrollTo(0,0);api('show?id='+encodeURIComponent(id)).then(function(d){S.show=d;render();}).catch(function(){S.show={error:"Can't reach the TV."};render();});}
function pickSeason(id){var sid=S.show&&S.show.show?S.show.show.id:null;if(!sid)return;
 if(S.show.show.type==='Service'&&!S.show.show.saved){var s0=S.show.show;api('svcshow?id='+encodeURIComponent(sid)+'&show=1&season='+encodeURIComponent(id)+'&service='+encodeURIComponent(s0.service||'')+'&label='+encodeURIComponent((s0.sub||'').replace(/^On /,''))).then(function(d){S.show=d;render();});return;}api('show?id='+encodeURIComponent(sid)+'&season='+encodeURIComponent(id)).then(function(d){S.show=d;render();});}
function closeShow(){S.show=null;render();}
function savedView(s,back){var tk=keep({id:s.id,name:s.name});var meta=[s.year,s.show?'TV show':'Film',s.service].filter(Boolean).join(' · ');
 var h='<div class="hero">'+img(s.backdrop)+'<div class="shade"></div>'+back+'<div class="info"><h1>'+esc(s.name)+'</h1><div class="meta">'+esc(meta)+'</div></div></div>';
 h+='<div class="pad"><button class="btn main" onclick="var x=DATA[\''+tk+'\'];openSaved(x.id,x.name)"><svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M7 4.5v15l12-7.5z"/></svg>Open on TV</button>';
 h+='<p class="ov">Saved to Lenny. Its page opens on the TV, where you pick '+(s.show?'the episode':'Play')+'.</p></div>';
 return h+'<div style="height:16px"></div>';}
function openSaved(id,name){api('play',{id:id}).then(function(d){toast(d.ok?'Opening on the TV: '+name:'Lenny needs to be open on the TV.');}).catch(function(){toast("Can't reach the TV.");});}
function showView(){var d=S.show;var back='<button class="back" aria-label="Back" onclick="closeShow()"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 18l-6-6 6-6"/></svg></button>';
 if(d.loading||d.error)return '<div class="hero">'+back+'</div><div class="empty">'+(d.error?esc(d.error):'Loading…')+'</div>';
 if(d.chan)return channelView(d,back);var s=d.show;if(s.type==='Saved')return savedView(s,back);if(s.type==='Service')return serviceView(d,back);var meta=[s.year,s.type==='Series'?((d.seasons||[]).length+' season'+((d.seasons||[]).length===1?'':'s')):(s.mins?s.mins+' min':''),s.genres,s.rating].filter(Boolean).join(' · ');
 var label=s.type==='Series'?(d.next?'Play '+d.next.se+' on TV':'Play on TV'):(s.left?'Resume on TV':'Play on TV');
 var target=s.type==='Series'&&d.next?d.next.id:s.id;var tk=keep({id:target,name:s.name});
 var h='<div class="hero">'+img(s.backdrop)+'<div class="shade"></div>'+back+'<div class="info"><h1>'+esc(s.name)+'</h1><div class="meta">'+esc(meta)+'</div></div></div>';
 h+='<div class="pad"><button class="btn main" onclick="var x=DATA[\''+tk+'\'];play(x.id,x.name)"><svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M7 4.5v15l12-7.5z"/></svg>'+esc(label)+'</button>';
 if(s.overview)h+='<p class="ov">'+esc(s.overview)+'</p>';
 h+='</div>';
 if(s.type==='Series'){h+='<div style="height:14px"></div>'+chips((d.seasons||[]).map(function(x){return [x.id,x.n!=null?'Season '+x.n:esc(x.name)];}),d.season,'pickSeason');
  h+=(d.episodes||[]).map(function(e){var k=keep(e);var sub=[e.mins?e.mins+' min':'',e.played?'Watched':(e.left?e.left+' min left':'')].filter(Boolean).join(' · ');
   return '<button class="ep" onclick="var x=DATA[\''+k+'\'];play(x.id,x.name)"><div class="pic">'+img(e.wide)+bar(e.played?100:e.pct)+'</div><div class="mid"><b>'+(e.ep!=null?e.ep+'. ':'')+esc(e.name)+'</b><span>'+esc(sub)+'</span></div><svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#C9A8FF" stroke-width="1.8"><circle cx="12" cy="12" r="10"/><path d="M10 8.5v7l6-3.5z" fill="#C9A8FF" stroke="none"/></svg></button>';}).join('');}
 return h+'<div style="height:16px"></div>';}

// ---- Live TV
function loadLive(){api('live?f='+S.live+'&q='+encodeURIComponent(S.q)).then(function(d){S.chans=d.channels||[];render();}).catch(render);loadNow();}
function setLive(v){S.live=v;S.chans=null;render();loadLive();}
function nowCard(){var n=S.now;if(!n||n.kind!=='live')return '';var p=pct(n.start,n.end);var k=keep(n);
 return '<div class="nowcard"><span class="lbl">ON THE TV NOW</span><b style="font-size:17px">'+esc(n.title)+'</b><span class="sub" style="margin:0">'+esc(n.channel)+(n.start?' · '+hm(n.start)+' – '+hm(n.end):'')+'</span>'+(n.start?'<div class="prog"><div style="width:'+p+'%"></div></div>':'')+
 '<div class="btns">'+(n.catchup?'<button class="btn blue" onclick="fromStart()">From the start on '+esc(n.catchup)+'</button>':'')+'<button class="btn rec" onclick="recNow(\''+k+'\')">Record</button></div></div>';}
function fromStart(){api('fromstart',{}).then(function(d){toast(d.ok?'Going back to the start on the TV':(d.message||'Not available'));});}
function recNow(k){var n=DATA[k];if(!n)return;api('record',{id:n.id,title:n.title,start:n.start,end:n.end,name:n.channel}).then(function(d){toast(d.message||(d.ok?'Recording set':'Could not record'));});}
function liveView(){var h='<div class="top"><h1>Live TV</h1><div class="pill'+(S.online?'':' off')+'"><i></i>'+(S.online?'Online':'Offline')+'</div></div>'+searchBox('Search channels')+chips([['fav','Favourites'],['all','All'],['web','Websites']],S.live,'setLive')+nowCard();
 if(!S.chans)return h+'<div class="empty">Loading…</div>';if(!S.chans.length)return h+'<div class="empty">'+(S.live==='fav'?'No favourite channels yet. Star some in the guide on the TV.':'No channels found.')+'</div>';
 return h+S.chans.map(chRow).join('');}

// ---- Remote
function key(k){if(navigator.vibrate)navigator.vibrate(12);api('key',{k:k}).then(function(d){if(!d.ok)toast('Lenny needs to be open on the TV.');}).catch(function(){toast("Can't reach the TV.");});}
function rb(k,label,svg,cls){return '<button class="'+(cls||'rk')+'" aria-label="'+label+'" onclick="key(\''+k+'\')">'+(svg||label)+'</button>';}
var ARR=function(d){return '<svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="'+d+'"/></svg>';};
function miniNow(){var n=S.now;if(!n||n.kind==='none')return '<div class="mini"><div><span class="lbl">NOTHING PLAYING</span><b>Lenny on your TV</b></div></div>';
 if(n.kind==='live')return '<div class="mini"><div style="min-width:0"><span class="lbl">LIVE ON TV</span><b>'+esc(n.title)+'</b><span>'+esc(n.channel)+'</span></div></div>';
 var pos=Math.floor(n.pos/60)+':'+('0'+n.pos%60).slice(-2),dur=Math.floor(n.dur/60)+':'+('0'+n.dur%60).slice(-2);
 return '<div class="mini"><div class="pic">'+img(n.poster)+'</div><div style="min-width:0"><span class="lbl">'+(n.playing?'PLAYING ON TV':'PAUSED ON TV')+'</span><b>'+esc(n.type==='Episode'?(n.series||'')+' · '+(n.se||''):n.name)+'</b><span>'+pos+' of '+dur+'</span></div></div>';}
// What's on the TV, under the tabs: tap it for the remote.
function onTv(){var n=S.now;if(!n||n.kind==='none')return '';
 var live=n.kind==='live';var title=live?n.title:(n.type==='Episode'?(n.series||n.name):n.name);
 var sub=live?n.channel:(n.type==='Episode'?[n.se,n.name].filter(Boolean).join(' · '):(n.year||''));
 var p=live?pct(n.start,n.end):(n.dur?Math.round(n.pos*100/n.dur):0);var paused=!live&&!n.playing;
 return '<div class="ontv"><button class="ontv-main" onclick="go(\'remote\')"><div class="pic">'+(live?'<div class="tvdot"></div>':img(n.poster))+'</div><div style="min-width:0;flex:1;text-align:left"><span class="lbl">'+(live?'LIVE ON TV':paused?'PAUSED ON TV':'PLAYING ON TV')+'</span><b>'+esc(title)+'</b><span>'+esc(sub)+'</span></div></button>'+
 '<button class="ontv-pp" aria-label="'+(paused?'Play':'Pause')+'" onclick="ppNow()">'+(paused?'<svg width="22" height="22" viewBox="0 0 24 24" fill="currentColor"><path d="M7 4.5v15l12-7.5z"/></svg>':'<svg width="22" height="22" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="5" width="4" height="14" rx="1"/><rect x="14" y="5" width="4" height="14" rx="1"/></svg>')+'</button>'+
 '<div class="ontv-bar"><div style="width:'+p+'%"></div></div></div>';}
function ppNow(){key('playpause');if(S.now&&S.now.kind==='video'){S.now.playing=!S.now.playing;var y=window.scrollY;render();window.scrollTo(0,y);}setTimeout(loadNow,900);}
function vpnCard(){var v=S.vpn;if(!v)return '';return '<div class="nowcard" style="flex-direction:row;align-items:center;gap:12px;margin:4px 20px 6px"><div class="logo" style="font-size:22px;background:rgba(255,255,255,.08)">'+(v.flag||'🌐')+'</div><div style="flex:1;min-width:0"><span class="lbl">VPN</span><b style="display:block;font-size:15px">'+(v.on?'On':'Off')+(v.country?' · '+esc(v.country):'')+'</b></div><button class="btn" style="flex:none;padding:0 14px" onclick="openVpn()">Open ExpressVPN</button></div>';}
function openVpn(){api('vpn/open',{}).then(function(d){toast(d.ok?'ExpressVPN is open on the TV. Use the remote below to connect.':"ExpressVPN isn't installed on the TV.");setTimeout(loadVpn,8000);});}
function loadVpn(){api('vpn').then(function(d){S.vpn=d;if(S.tab==='remote'&&!S.show){var y=window.scrollY;render();window.scrollTo(0,y);}}).catch(function(){});}
function remoteView(){return miniNow()+vpnCard()+'<div class="remote"><div class="dpad">'+
 '<button style="left:98px;top:8px" aria-label="Up" onclick="key(\'up\')">'+ARR('M6 15l6-6 6 6')+'</button>'+
 '<button style="left:98px;bottom:8px" aria-label="Down" onclick="key(\'down\')">'+ARR('M6 9l6 6 6-6')+'</button>'+
 '<button style="left:8px;top:98px" aria-label="Left" onclick="key(\'left\')">'+ARR('M15 6l-6 6 6 6')+'</button>'+
 '<button style="right:8px;top:98px" aria-label="Right" onclick="key(\'right\')">'+ARR('M9 6l6 6-6 6')+'</button>'+
 '<button class="ok" onclick="key(\'ok\')">OK</button></div>'+
 '<div class="rrow">'+rb('back','Back','<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 14L4 9l5-5"/><path d="M4 9h10a6 6 0 0 1 0 12h-3"/></svg>')+rb('rew','Rewind','−10s')+rb('playpause','Play or pause','<svg width="22" height="22" viewBox="0 0 24 24" fill="currentColor"><path d="M5 4.5v15l9-7.5z"/><rect x="15" y="5" width="3" height="14" rx="1"/></svg>')+rb('ff','Fast forward','+10s')+'</div>'+
 '<div class="rrow"><button class="col" style="background:#E5383B" aria-label="Red" onclick="key(\'red\')"></button><button class="col" style="background:#2BB673" aria-label="Green" onclick="key(\'green\')"></button><button class="col" style="background:#F4C430" aria-label="Yellow" onclick="key(\'yellow\')"></button><button class="col" style="background:#2F7BFF" aria-label="Blue" onclick="key(\'blue\')"></button></div>'+
 '<div class="rrow">'+rb('chup','Channel up','CH +')+rb('chdown','Channel down','CH −')+rb('menu','Menu')+rb('guide','Guide')+rb('home','Home')+'<a class="rk" style="text-decoration:none;color:inherit" href="'+KB+'">Keyboard</a></div></div>';}

function loadNow(){api('now').then(function(d){var was=JSON.stringify(S.now);S.now=d;if(S.show||was===JSON.stringify(d))return;
 // On Home only the bar is redrawn, so the posters underneath don't flicker.
 if(S.tab==='lib'){var el=document.querySelector('.ontv'),html=onTv();if(el&&html){el.outerHTML=html;return;}if(!el&&!html)return;}
 var y=window.scrollY;render();window.scrollTo(0,y);}).catch(function(){});}
function render(){var focused=document.activeElement&&document.activeElement.id==='q';var pos=focused?document.activeElement.selectionStart:null;
 DATA={};
 $app.innerHTML=S.show?showView():S.tab==='lib'?libView():S.tab==='live'?liveView():remoteView();
 if(focused){var q=document.getElementById('q');if(q){q.focus();try{q.setSelectionRange(pos,pos);}catch(e){}}}}
go('lib');loadLib();loadNow();
setInterval(function(){if(document.hidden)return;loadNow();},5000);
setInterval(function(){if(!document.hidden&&S.tab==='remote')loadVpn();},15000);
setInterval(function(){if(!document.hidden&&S.tab==='live'&&!S.show)loadLive();},60000);
document.addEventListener('visibilitychange',function(){if(!document.hidden){loadNow();if(S.tab==='lib'&&S.lib==='home'&&!S.q)loadLib();}});
</script>
</body>
</html>
''';
