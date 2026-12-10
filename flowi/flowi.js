// TEST only: no database access or stored conversations.
export const CONNECTIONS=Object.freeze({
 company:Object.freeze({url:"https://flowi.rhtflow.test:11435",space:"local",label:"Firmenserver"}),
 local:Object.freeze({url:"http://127.0.0.1:11435",space:"loopback",label:"Dieser PC"})
});
const ASSETS={vice:"./flowi-vice.webp",winter:"./flowi-winter.webp",space:"./flowi-space.webp"};
export function avatarFor(name){return /winter|schnee|snow|\bice\b/i.test(name)?"winter":/space|galax|kosmos|astro/i.test(name)?"space":"vice";}
export function mountFlowi(doc=document,win=window){
 const app=doc.getElementById("app");if(!app||doc.getElementById("flowi-root"))return;
 const root=doc.createElement("div");root.id="flowi-root";root.hidden=true;
 root.innerHTML=`<button id="flowi-orb" type="button" aria-label="FLOWI öffnen oder verschieben" aria-expanded="false" aria-controls="flowi-panel"><img alt=""><span class="fi-dot"></span></button>
 <section id="flowi-panel" hidden role="region" aria-label="FLOWI Chat">
 <header class="fi-head"><img alt=""><div class="fi-title"><strong>FLOWI</strong><small>Dein RHTFLOW Assistent</small></div><button class="fi-tool" data-action="pair" title="Lokale Verbindung" aria-label="Lokale Verbindung">⚙</button><button class="fi-tool" data-action="clear" title="Neuer Chat" aria-label="Neuer Chat">＋</button><button class="fi-tool" data-action="max" title="Vergrößern" aria-label="Vergrößern">⛶</button><button class="fi-tool" data-action="close" title="Minimieren" aria-label="Minimieren">✕</button></header>
 <div class="fi-status" role="status"><span class="fi-dot"></span><span id="fi-status-text">Nicht verbunden · lokale KI</span></div>
 <div class="fi-pair" hidden><p>Verbinde dich mit dem zentralen FLOWI-Server im Firmennetz oder VPN. Gib deinen persönlichen Verbindungscode ein. <a href="./flowi-setup.html" target="_blank" rel="noopener noreferrer">Einrichtung</a></p><label for="fi-mode">Verbindung</label><select id="fi-mode" aria-label="FLOWI Verbindung"><option value="company">Firmenserver</option><option value="local">Dieser PC (lokaler Test)</option></select><input type="password" id="fi-token" autocomplete="off" spellcheck="false" placeholder="Verbindungscode" aria-label="Verbindungscode"><button class="fi-send" data-action="connect">Verbinden</button><button class="fi-tool" data-action="disconnect">Verbindung trennen</button></div>
 <div class="fi-log" role="log" aria-live="polite"></div><form class="fi-compose"><textarea maxlength="4000" aria-label="Nachricht" placeholder="Nachricht an FLOWI …" rows="1"></textarea><button class="fi-send" type="submit" disabled aria-label="Senden">➤</button><button class="fi-tool" type="button" data-action="stop" hidden aria-label="Antwort stoppen">■</button></form>
 <div class="fi-help">TEST · keine automatische Übertragung von Ticket- oder Kundendaten.</div></section>`;
 doc.body.append(root);
 const q=s=>root.querySelector(s),orb=q("#flowi-orb"),panel=q("#flowi-panel"),log=q(".fi-log"),form=q("form"),input=q("textarea"),send=q("[type=submit]"),pair=q(".fi-pair"),tokenInput=q("#fi-token"),mode=q("#fi-mode"),stop=q('[data-action="stop"]'),status=q("#fi-status-text");
 let connection=CONNECTIONS.company,token="",history=[],request=null,online=false,busy=false,epoch=0,avatar="vice",drag=null,ignoreClick=false,position=null,health=null;
 try{const p=JSON.parse(win.localStorage.getItem("rhtflow-test-flowi-position")||"null");if(Number.isFinite(p?.x)&&Number.isFinite(p?.y))position=p;}catch{}
 const updateAvatar=()=>{avatar=avatarFor(doc.documentElement.dataset.flowiSeason||"");root.querySelectorAll("img").forEach(i=>i.src=ASSETS[avatar]);};
 const setStatus=(value,text)=>{online=value;root.dataset.online=String(value);status.textContent=text;send.disabled=!online||busy||!input.value.trim();};
 const setBusy=value=>{busy=value;root.dataset.busy=String(value);stop.hidden=!value;send.disabled=!online||value||!input.value.trim();};
 function place(){
  const w=orb.offsetWidth||76,h=orb.offsetHeight||76;
  const x=Math.max(8,Math.min(position?.x??win.innerWidth-w-20,win.innerWidth-w-8));
  const y=Math.max(8,Math.min(position?.y??win.innerHeight-h-90,win.innerHeight-h-8));
  orb.style.left=x+"px";orb.style.top=y+"px";
  if(!panel.hidden){const pw=panel.offsetWidth,ph=panel.offsetHeight;let px=x>=pw+20?x-pw-12:x+w+12;if(px+pw>win.innerWidth-8)px=win.innerWidth-pw-10;panel.style.left=Math.max(8,px)+"px";panel.style.top=Math.max(8,Math.min(y+Math.round(h/2)-ph/2,win.innerHeight-ph-8))+"px";}
 }
 function open(value){panel.hidden=!value;orb.setAttribute("aria-expanded",String(value));if(value){pair.hidden=online;place();if(!online)tokenInput.focus();else input.focus();}}
 function add(role,text){const m=doc.createElement("div");m.className="fi-msg "+role;if(role==="assistant"){const img=doc.createElement("img");img.alt="FLOWI";img.src=ASSETS[avatar];m.append(img);}const body=doc.createElement("div");body.className="fi-bubble";const t=doc.createElement("span");t.textContent=text;body.append(t);const time=doc.createElement("small");time.className="fi-time";time.textContent=new Date().toLocaleTimeString("de-AT",{hour:"2-digit",minute:"2-digit"});body.append(time);m.append(body);log.append(m);log.scrollTop=log.scrollHeight;return t;}
 function resetChat(){epoch++;request?.abort();request=null;history=[];setBusy(false);log.replaceChildren();input.value="";add("assistant","Servus! Ich bin FLOWI, dein lokaler RHTFLOW-Assistent. Wie kann ich dir helfen?");send.disabled=true;}
 function disconnect(){health?.abort();health=null;token="";tokenInput.value="";resetChat();setStatus(false,"Nicht verbunden · lokale KI");pair.hidden=false;}
 mode.addEventListener("change",()=>{disconnect();connection=CONNECTIONS[mode.value]||CONNECTIONS.company;});
 function auth(){const visible=!app.hidden&&!app.classList.contains("hidden");if(!visible&&!root.hidden){disconnect();open(false);}root.hidden=!visible;if(visible)place();}
 doc.addEventListener("flowi-auth-boundary",()=>{disconnect();open(false);queueMicrotask(auth);});
 new win.MutationObserver(auth).observe(app,{attributes:true,attributeFilter:["class","hidden"]});
 new win.MutationObserver(updateAvatar).observe(doc.documentElement,{attributes:true,attributeFilter:["data-flowi-season"]});
 win.addEventListener("resize",place);win.visualViewport?.addEventListener("resize",place);
 win.addEventListener("pagehide",disconnect);
 orb.addEventListener("pointerdown",e=>{if(e.button!==0)return;ignoreClick=false;drag={id:e.pointerId,x:e.clientX,y:e.clientY,left:orb.offsetLeft,top:orb.offsetTop,moved:false};orb.setPointerCapture?.(e.pointerId);});
 orb.addEventListener("pointermove",e=>{if(!drag||drag.id!==e.pointerId)return;const dx=e.clientX-drag.x,dy=e.clientY-drag.y;if(Math.hypot(dx,dy)>5)drag.moved=true;if(drag.moved){position={x:drag.left+dx,y:drag.top+dy};place();}});
 function release(e){if(!drag||drag.id!==e.pointerId)return;ignoreClick=drag.moved;if(drag.moved){position={x:orb.offsetLeft,y:orb.offsetTop};try{win.localStorage.setItem("rhtflow-test-flowi-position",JSON.stringify(position));}catch{}}drag=null;}
 orb.addEventListener("pointerup",release);orb.addEventListener("pointercancel",release);
 orb.addEventListener("click",()=>{if(ignoreClick){ignoreClick=false;return;}open(panel.hidden);});
 input.addEventListener("input",()=>send.disabled=!online||busy||!input.value.trim());
 input.addEventListener("keydown",e=>{if(e.key==="Enter"&&!e.shiftKey&&!e.isComposing){e.preventDefault();if(!send.disabled)form.requestSubmit();}});
 root.addEventListener("keydown",e=>{if(e.key==="Escape"&&!panel.hidden){open(false);orb.focus();}});
 async function connect(){
  const value=tokenInput.value.trim();if(!/^[A-Za-z0-9_-]{32,100}$/.test(value)){setStatus(false,"Bitte den vollständigen Verbindungscode eingeben.");return;}
  health?.abort();const controller=new AbortController();health=controller;const timer=setTimeout(()=>controller.abort(),10000);
  try{setStatus(false,"Prüfe "+connection.label+" …");const r=await win.fetch(connection.url+"/health",{headers:{Authorization:"Bearer "+value},targetAddressSpace:connection.space,credentials:"omit",cache:"no-store",redirect:"error",signal:controller.signal});if(!r.ok)throw Error(r.status===403?"Verbindungscode oder Netzwerk nicht zugelassen":r.status===503?"Ollama oder KI-Modell nicht erreichbar":"HTTP "+r.status);const data=await r.json();if(data.model!=="qwen3.5:2b"||data.ready!==true)throw Error();if(health!==controller||root.hidden)return;token=value;tokenInput.value="";setStatus(true,"Online · "+connection.label+" · Qwen 3.5 2B");pair.hidden=true;input.focus();}
  catch(e){if(health===controller){token="";setStatus(false,"Offline · "+(e instanceof TypeError?(connection.space==="local"?"Firmennetz/VPN, DNS, Zertifikat oder Netzwerkfreigabe prüfen":"Connector oder Loopback-Freigabe prüfen"):(e.name==="AbortError"?"Zeitüberschreitung":e.message||"Verbindung prüfen")));}}finally{clearTimeout(timer);if(health===controller)health=null;}
 }
 root.addEventListener("click",e=>{const a=e.target.closest("[data-action]")?.dataset.action;if(a==="close")open(false);if(a==="pair")pair.hidden=!pair.hidden;if(a==="max"){panel.classList.toggle("fi-max");place();}if(a==="clear")resetChat();if(a==="connect")void connect();if(a==="disconnect")disconnect();if(a==="stop")request?.abort();});
 form.addEventListener("submit",async e=>{
  e.preventDefault();const text=input.value.trim();if(!text||!online||busy||!token)return;
  input.value="";add("user",text);const answer=add("assistant","");const controller=new AbortController();request=controller;const current=epoch;setBusy(true);let output="",done=false;
  try{
   const r=await win.fetch(connection.url+"/chat",{targetAddressSpace:connection.space,method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({messages:[...history.slice(-6),{role:"user",content:text}]}),credentials:"omit",cache:"no-store",redirect:"error",signal:controller.signal});
   if(r.status===429){if(epoch===current){answer.textContent="FLOWI beantwortet gerade eine andere Anfrage. Bitte versuche es erneut.";input.value=text;}return;}
   if(!r.ok||!r.body)throw Error();
   const reader=r.body.getReader(),decoder=new TextDecoder();let buffer="";
   const processLine=line=>{if(!line.trim())return;const item=JSON.parse(line);if(item.error)throw Error();if(typeof item.message?.content==="string"){output+=item.message.content;if(epoch===current){answer.textContent=output;log.scrollTop=log.scrollHeight;}}if(item.done===true)done=true;};
   try{while(true){const {value,done:end}=await reader.read();if(end)break;buffer+=decoder.decode(value,{stream:true});let i;while((i=buffer.indexOf("\n"))>=0){processLine(buffer.slice(0,i));buffer=buffer.slice(i+1);}}buffer+=decoder.decode();if(buffer.trim())processLine(buffer);}finally{await reader.cancel().catch(()=>{});}
   if(!done||!output.trim())throw Error();
   if(epoch===current)history=[...history,{role:"user",content:text},{role:"assistant",content:output.slice(0,4000)}].slice(-6);
  }catch(err){if(epoch===current){answer.textContent=(output?output+"\n\n":"")+(controller.signal.aborted?"Antwort gestoppt.":"Keine vollständige Antwort. Prüfe Connector und Ollama.");if(!controller.signal.aborted){setStatus(false,"Offline · bitte neu verbinden");pair.hidden=false;}}}
  finally{if(epoch===current){request=null;setBusy(false);}}
 });
 updateAvatar();resetChat();auth();
 return root;
}
if(typeof document!=="undefined")mountFlowi();
