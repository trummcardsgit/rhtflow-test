import {timingSafeEqual} from "node:crypto";
// TEST-only read-only Exchange import. No mail write/send endpoints are used.
const project = "https://cpycfxolqpidfjbhhsmr.supabase.co";
const graph = "https://graph.microsoft.com";
const cors = {
  "Access-Control-Allow-Origin":"https://trummcardsgit.github.io",
  "Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods":"POST, OPTIONS",
  "Vary":"Origin",
};
const secret = (key: string) => Deno.env.get(key) ?? "";
const guid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
function response(status: number, body: object, headers = {}) {
  return Response.json(body, { status, headers:{...cors,...headers} });
}
async function matchSecret(given: string, expected: string) {
  if (expected.length < 32 || given.length > 256) return false;
  const bytes = new TextEncoder();
  const [a,b] = await Promise.all([given,expected].map(x => crypto.subtle.digest("SHA-256",bytes.encode(x))));
  return timingSafeEqual(new Uint8Array(a),new Uint8Array(b));
}
Deno.serve(async req => {
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
  if (req.method !== "POST") return response(405,{error:"Method not allowed"});
  if (secret("SUPABASE_URL").replace(/\/$/,"") !== project) return response(503,{error:"Nur im Testsystem verfügbar"});
  const scheduled=await matchSecret(req.headers.get("x-exchange-sync-key") ?? "",secret("EXCHANGE_SYNC_KEY"));
  if(!scheduled){
    const jwt=req.headers.get("Authorization");
    if(!jwt?.startsWith("Bearer ")||jwt.length>8192)return response(401,{error:"Nicht autorisiert"});
    try{
      const permission=await fetch(project+"/rest/v1/rpc/tp_exchange_inbox_can_sync",{
        method:"POST",headers:{apikey:secret("SUPABASE_ANON_KEY"),Authorization:jwt,"Content-Type":"application/json"},
        body:"{}",signal:AbortSignal.timeout(6000),redirect:"error"
      });
      if(!permission.ok||await permission.json()!==true)return response(403,{error:"Nur aktive TEST-Benutzer mit bestätigter Zwei-Faktor-Anmeldung dürfen den Abruf starten"});
    }catch{return response(503,{error:"Testberechtigung konnte nicht geprüft werden"});}
  }
  const tenant=secret("EXCHANGE_TENANT_ID"),client=secret("EXCHANGE_CLIENT_ID"),credential=secret("EXCHANGE_CLIENT_SECRET");
  const mailbox=secret("EXCHANGE_TEST_MAILBOX").trim().toLowerCase(),folderName=secret("EXCHANGE_TEST_FOLDER_NAME").trim();
  const validFolder=(value: string)=>/^[A-Za-z0-9_=+\/-]{8,1024}$/.test(value);
  let folder=secret("EXCHANGE_TEST_FOLDER_ID").trim();
  const cutoff=secret("EXCHANGE_IMPORT_FROM");
  const since=cutoff?Date.parse(cutoff):scheduled?NaN:Date.now()-86400000;
  const serverKey=secret("SUPABASE_SERVICE_ROLE_KEY");
  if ((scheduled&&secret("EXCHANGE_ENABLED")!=="true")||!guid.test(tenant)||!guid.test(client)||!credential||!serverKey||
      !/^[^\s@]+@[^\s@]+$/.test(mailbox)||!(validFolder(folder)||(!folder&&folderName==="TESTSYSTEM"))||!Number.isFinite(since)) {
    return response(503,{error:"Testimport ist nicht eingerichtet"});
  }
  const lease=crypto.randomUUID();
  const account=graph+"/v1.0/users/"+encodeURIComponent(mailbox);
  let source="",base="",select="";
  function safeCursor(raw: string): string {
    const u=new URL(raw);
    if(u.origin!==graph||u.username||u.password||u.hash)throw Error("Invalid Graph cursor");
    // Graph emits both slash paths and canonical OData paths such as mailfolders('ID').
    const path=decodeURIComponent(u.pathname).replace(/\/(users|mailfolders)\('([^']+)'\)/gi,"/$1/$2");
    const route=/^\/v1\.0\/users\/([^/]+)\/mailfolders\/(.+)\/messages\/delta$/i.exec(path);
    if(!route||route[2]!==folder||(!u.searchParams.get("$skiptoken")&&!u.searchParams.get("$deltatoken")))throw Error("Invalid Graph cursor");
    // Keep the opaque query intact, but pin every request to the configured mailbox and folder.
    return graph+base+"/delta"+u.search;
  }
  async function rpc(name: string,args: object){
    const res=await fetch(project+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:serverKey,Authorization:"Bearer "+serverKey,"Content-Type":"application/json"},body:JSON.stringify(args),signal:AbortSignal.timeout(8000),redirect:"error"});
    if(!res.ok)throw Error("Test database request failed");return await res.json();
  }
  let locked=false,cursor:string|null=null,imported=0,retrySeconds=0,stage="Datenbank",upstream=0,oauthCode=0,reason="unbekannt";
  const save=(rows:object[],next:string|null,release:boolean)=>rpc("tp_exchange_sync_page",{p_source:source,p_lease:lease,p_mailbox:mailbox,p_messages:rows,p_cursor:next,p_release:release});
  try{
    stage="Microsoft-Anmeldung";
    const token=await fetch("https://login.microsoftonline.com/"+tenant+"/oauth2/v2.0/token",{method:"POST",body:new URLSearchParams({client_id:client,client_secret:credential,grant_type:"client_credentials",scope:graph+"/.default"}),signal:AbortSignal.timeout(8000),redirect:"error"});
    if(!token.ok){
      upstream=token.status;reason="oauth";
      try{const item=(await token.json()).error_codes?.[0];if(Number.isInteger(item)&&item>0&&item<100000000)oauthCode=item;}catch{}
      throw Error("Token request failed");
    }
    const {access_token}=await token.json();
    if(typeof access_token!=="string"||!access_token)throw Error("Missing token");
    // Reject visible Entra-wide mail grants before calling Graph. The Exchange-side scope remains authoritative.
    try{
      const encoded=access_token.split(".")[1];
      if(encoded){
        const claims=JSON.parse(atob(encoded.replace(/-/g,"+").replace(/_/g,"/")));
        if(Array.isArray(claims.roles)&&claims.roles.some((role:unknown)=>typeof role==="string"&&/^(mail[.-]|exchange\.manageasapp|full_access_as_app)/i.test(role))){
          return response(412,{error:"Mandantenweite Mailrechte erkannt. Bitte nur Exchange Application RBAC verwenden."});
        }
      }
    }catch{/* Graph credentials may be opaque; the tenant's actual resource scope is still required. */}
    const headers={Authorization:"Bearer "+access_token,Prefer:'IdType="ImmutableId", outlook.body-content-type="text", odata.maxpagesize=20'};
    async function readGraph(url:string) {
      const r=await fetch(url,{headers,signal:AbortSignal.timeout(8000),redirect:"error"});
      upstream=r.status;
      if(r.status===429||r.status===503){
        const val=r.headers.get("Retry-After")??"";
        retrySeconds=Math.max(60,Number(val)||Math.ceil((Date.parse(val)-Date.now())/1000)||60);
      }
      return r;
    }
    if(!folder){
      // Resolve the test folder by name, never read inbox messages or use the Inbox as a fallback.
      stage="TESTSYSTEM-Ordner finden";
      const paths=["/mailFolders","/mailFolders/inbox/childFolders"];
      const matches=new Set<string>();
      for(const path of paths){
        const url=new URL(account+path);
        url.searchParams.set("$select","id,displayName");
        url.searchParams.set("$filter","displayName eq 'TESTSYSTEM'");
        const r=await readGraph(url.href);
        if(!r.ok){reason="folder_http";throw Error("Test folder lookup failed");}
        const data=await r.json();
        if(!Array.isArray(data.value)||data["@odata.nextLink"])throw Error("Ambiguous test folder lookup");
        for(const row of data.value){if(row.displayName===folderName&&typeof row.id==="string"&&validFolder(row.id))matches.add(row.id);}
      }
      if(matches.size!==1){reason=matches.size?"folder_ambiguous":"folder_missing";throw Error("Test folder missing or ambiguous");}
      folder=[...matches][0];
    }
    source=mailbox+":"+folder;
    base="/v1.0/users/"+encodeURIComponent(mailbox)+"/mailFolders/"+encodeURIComponent(folder)+"/messages";
    const initial=new URL(graph+base+"/delta");
    initial.searchParams.set("$select","id,subject,from,receivedDateTime,body");
    select=initial.href;
    stage="Datenbank";
    const claim=await rpc("tp_exchange_sync_begin",{p_source:source,p_lease:lease});
    if(!claim.locked)return response(200,{imported:0,busy:true});
    locked=true;cursor=claim.cursor;
    const started=Date.now();
    for(let i=0;i<3;i++){
      stage="Exchange-Testordner";
      reason="stored_cursor";
      const r=await readGraph(cursor?safeCursor(cursor):select);
      reason="delta_response";
      if(r.status===410&&cursor){cursor=null;await save([],null,true);locked=false;return response(200,{imported,reset:true});}
      if(!r.ok){reason="delta_http";throw Error("Folder request failed");}
      const data=await r.json();
      const raw=data["@odata.nextLink"]||data["@odata.deltaLink"];
      if(!Array.isArray(data.value)||data.value.length>50||typeof raw!=="string")throw Error("Invalid Graph result");
      reason="returned_cursor";
      const next=safeCursor(raw),rows=[];
      reason="message_body";
      for(const row of data.value){
        if(row["@removed"]||typeof row.id!=="string"||!row.id||row.id.length>2048)continue;
        const received=Date.parse(row.receivedDateTime);
        if(!Number.isFinite(received)||received<since)continue;
        let body=row.body;
        if(body?.contentType?.toLowerCase()!=="text"){
          const details=await readGraph(graph+base+"/"+encodeURIComponent(row.id)+"?$select=body");
          if(details.status===404)continue; // Item left the designated folder.
          if(!details.ok)throw Error("Message request failed");
          body=(await details.json()).body;
          if(body?.contentType?.toLowerCase()!=="text")throw Error("No plaintext available");
        }
        rows.push({id:row.id,sender:String(row.from?.emailAddress?.address??"").slice(0,320),subject:String(row.subject??"").slice(0,200),body:String(body.content??"").slice(0,20000),received_at:new Date(received).toISOString()});
      }
      const done=!data["@odata.nextLink"]||i===2||Date.now()-started>14000;
      stage="Datenbank";
      imported+=Number(await save(rows,next,done))||0;cursor=next;
      if(done){locked=false;break;}
    }
    return response(200,{imported});
  }catch{
    console.warn("Exchange TEST import: "+JSON.stringify({stage,upstream,oauthCode,reason}));
    if(locked)try{await save([],cursor,true);}catch{/* Lease expires without advancing the cursor. */}
    if(retrySeconds)return response(429,{error:"Exchange drosselt den Abruf"},{"Retry-After":String(retrySeconds)});
    return response(502,{error:"Testimport fehlgeschlagen",stage,upstream,oauthCode,reason});
  }
});
