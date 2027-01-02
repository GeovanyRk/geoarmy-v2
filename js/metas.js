/* GEO ARMY · Metas. Personal records private; wall projection exposes explicitly shared titles only. */
(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const CATS = {personal:'Personal',salud:'Bienestar',aprendizaje:'Aprendizaje',finanzas:'Finanzas',proyectos:'Proyectos',otros:'Otros'};
  const STATES = {active:'En progreso',completed:'Completada',paused:'En pausa'};
  const KIND = {milestone:'Avances y notas',metric:'Medida numérica',weight:'Registro de peso'};
  const number = new Intl.NumberFormat('es', {maximumFractionDigits:4});
  const dateFormat = new Intl.DateTimeFormat('es',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'});
  const goalTable='ga_metas_goals', entryTable='ga_metas_entries', wallTable='ga_metas_wall';
  let sb, uid=null, generation=0, ready=false, busy=false, goals=[], entries=[], selected=null, editGoal=null, editEntry=null, pendingGoalId=null, pendingEntryId=null, confirmAction=null, currentView="wall",wallOffset=0,wallToken=0,wallLoading=false,wallManageOpen=false;
  const wallGroups=new Map();
  const el=(tag,cls,txt)=>{const x=document.createElement(tag);if(cls)x.className=cls;if(txt!==undefined)x.textContent=txt;return x;};
  const button=(txt,cls,fn)=>{const x=el('button',cls,txt);x.type='button';x.addEventListener('click',fn);return x;};
  const format=n=>number.format(Number(n));
  const displayDate=d=>dateFormat.format(new Date(d+'T12:00:00Z'));
  const today=()=>{const d=new Date();return `${d.getFullYear()}-${String(d.getMonth()+1).padStart(2,'0')}-${String(d.getDate()).padStart(2,'0')}`;};
  const activeGoal=()=>goals.find(g=>g.id===selected);
  const goalEntries=id=>entries.filter(e=>e.goal_id===id).sort((a,b)=>a.recorded_on.localeCompare(b.recorded_on)||a.created_at.localeCompare(b.created_at)||a.id.localeCompare(b.id));
  const sessionCurrent=(token,id)=>token===generation && uid===id && ready;
  function clearSensitive(){
    ++wallToken;wallOffset=0;wallGroups.clear();wallLoading=false;currentView='wall';$('wall-list').replaceChildren();$('wall-count').textContent='';$('wall-status').textContent='Consultando metas…';$('wall-status').hidden=false;for(const id of ['wall-more','wall-retry','wall-create'])$(id).hidden=true;$('detail-share').textContent='';
    wallManageOpen=false;$('wall-own').hidden=true;$('wall-own-list').replaceChildren();$('wall-manage').hidden=true;$('wall-manage').setAttribute('aria-expanded','false');
    ready=false;goals=[];entries=[];selected=null;editGoal=null;editEntry=null;pendingGoalId=null;pendingEntryId=null;confirmAction=null;
    $('goals-list').replaceChildren();$('history-list').replaceChildren();$('detail-stats').replaceChildren();$('chart').replaceChildren();$('detail-title').textContent='';$('detail-description').textContent='';$('detail-category').textContent='';$('detail-status').textContent='';$('chart-label').textContent='';$('history-count').textContent='';$('chart-empty').textContent='';$('chart').setAttribute('aria-label','Gráfica de mediciones');for(const id of ['active-count','complete-count','paused-count','entry-count'])$(id).textContent='0';$('goal-form').reset();$('entry-form').reset();$('confirm-message').textContent='';$('notice').hidden=true;$('notice').textContent='';$('form-error').hidden=true;$('form-error').textContent='';
    for(const d of ['goal-dialog','confirm-dialog'])if($(d).open)$(d).close();$('workspace').hidden=true;
  }
  function showGate(title,message,{login=false,retry=false}={}){
    $('workspace').hidden=true;$('gate').hidden=false;$('gate-title').textContent=title;$('gate-message').textContent=message;$('login').hidden=!login;$('retry').hidden=!retry;
  }
  function notice(message,error=false){$('notice').hidden=!message;$('notice').textContent=message||'';$('notice').classList.toggle('error',error);}
  function setBusy(value){busy=value;for(const id of ['new-goal','start-goal','wall-create','wall-manage','edit-goal','delete-goal','pause-goal','complete-goal','entry-submit','save-goal','confirm-delete'])$(id).disabled=value;for(const control of $('wall-own-list').querySelectorAll('button'))control.disabled=value;}
  async function fetchAll(table){const all=[],size=200;for(let start=0;;start+=size){const {data,error}=await sb.from(table).select('*').order('created_at',{ascending:true}).order('id',{ascending:true}).range(start,start+size-1);if(error)throw error;all.push(...data);if(data.length<size)break;}return all;}
  async function verifySession(){const {data,error}=await sb.auth.getSession();if(error)throw error;return data?.session||null;}
  async function sync(){
    const t=++generation;const previous=uid;
    try{
      const session=await verifySession();if(t!==generation)return;const id=session?.user?.id||null;
      if(id!==previous){clearSensitive();uid=id;}
      if(!id){showGate('Tus metas, contigo','Inicia sesión para acceder a tu espacio personal.',{login:true});return;}
      const {data:allowed,error}=await sb.rpc('ga_metas_access_v1');if(t!==generation)return;
      if(error)throw error;
      if(allowed!==true){clearSensitive();uid=id;showGate('Metas · Acceso pendiente','La apertura es el 26 de diciembre a las 12:00 a. m. (hora del Este). Después, necesitas una cuenta de Twitch vinculada a GEO ARMY.',{retry:true});return;}
      // Data comes exclusively through the user JWT and RLS, never from fixtures.
      const [g,e]=await Promise.all([fetchAll(goalTable),fetchAll(entryTable)]);if(t!==generation)return;
      const current=await verifySession();if(t!==generation)return;
      if(current?.user?.id!==id){clearSensitive();uid=null;void sync();return;}
      goals=g;entries=e;ready=true;uid=id;
      if(!goals.some(x=>x.id===selected))selected=goals[0]?.id||null;
      $('gate').hidden=true;$('workspace').hidden=false;render();renderWallManagement();paintView();if(currentView==='wall')void loadWall(true);
    }catch(_){if(t!==generation)return;clearSensitive();showGate('No se pudo conectar','No mostramos datos hasta que se confirme el acceso. Intenta nuevamente.',{retry:true});}
  }
  function paintView(){
    const wall=currentView==='wall';$('wall-view').hidden=!wall;$('personal-view').hidden=wall;
    $('wall-tab').setAttribute('aria-pressed',String(wall));$('personal-tab').setAttribute('aria-pressed',String(!wall));
  }
  function switchView(view){if(!ready||view===currentView)return;currentView=view;paintView();if(view==='wall')void loadWall(true);else{++wallToken;wallLoading=false;}}
  // Use only IDs from the user's private, RLS-filtered goals. Never match public titles or logins to IDs.
  const ownSharedGoals=()=>goals.filter(g=>g.profile_id===uid&&g.community_visible===true);
  function currentSharedGoal(id,account){return ready&&uid===account?ownSharedGoals().find(g=>g.id===id):undefined;}
  function renderWallManagement(){
    const shared=ready?ownSharedGoals():[],account=uid;
    $('wall-manage').hidden=!shared.length;
    if(!shared.length)wallManageOpen=false;
    $('wall-manage').setAttribute('aria-expanded',String(wallManageOpen));
    $('wall-own').hidden=!wallManageOpen;
    const host=$('wall-own-list');host.replaceChildren();
    if(!wallManageOpen)return;
    for(const g of shared){
      const row=el('li','wall-own-row'),actions=el('div','wall-own-actions');
      const withGoal=action=>()=>{if(busy)return;const own=currentSharedGoal(g.id,account);if(own)action(own);};
      const controls=[
        button('Editar','ghost',withGoal(openGoal)),
        button('Quitar del muro','ghost',withGoal(own=>confirmDelete('Quitar del muro','El título dejará de aparecer en el muro. Tu meta y todos sus registros seguirán en Mis metas.',()=>{const latest=currentSharedGoal(own.id,account);if(latest)void runMutation(()=>sb.from(goalTable).update({community_visible:false}).eq('id',latest.id).eq('profile_id',account).select('id').single(),{success:'Título retirado del muro.'});},'Quitar del muro'))),
        button('Eliminar','ghost danger',withGoal(confirmGoalRemoval))
      ];
      for(const control of controls){control.disabled=busy;control.setAttribute('aria-label',control.textContent+': '+g.title);actions.append(control);}
      row.append(el('span','wall-own-title',g.title),actions);host.append(row);
    }
  }
  $('wall-manage').addEventListener('click',()=>{if(!ready||busy)return;wallManageOpen=!wallManageOpen;renderWallManagement();});
  async function loadWall(reset=false){
    if(!ready||currentView!=='wall'||(wallLoading&&!reset))return;
    const request=++wallToken,sessionGeneration=generation,account=uid;
    if(reset){wallOffset=0;wallGroups.clear();$('wall-list').replaceChildren();$('wall-count').textContent='';}
    wallLoading=true;$('wall-status').hidden=false;$('wall-status').textContent='Consultando metas…';$('wall-more').hidden=true;$('wall-retry').hidden=true;$('wall-create').hidden=true;
    const still=()=>request===wallToken&&sessionCurrent(sessionGeneration,account)&&currentView==='wall';
    try{
      const batch=100;
      const {data,error}=await sb.from(wallTable).select('member_login,public_title').order('member_login',{ascending:true}).order('public_title',{ascending:true}).range(wallOffset,wallOffset+batch-1);
      if(!still())return;if(error||!Array.isArray(data))throw Error('wall');
      for(const row of data){
        const login=row.member_login;let group=wallGroups.get(login);
        if(!group){
          const card=el('article','wall-card');
          const head=el('div','wall-member-head');
          const mark=el('span','wall-initial',String(login||'').slice(0,1).toUpperCase());mark.setAttribute('aria-hidden','true');
          const body=el('div','wall-copy'),count=el('p','wall-member-count'),list=el('ul','wall-goals');
          body.append(el('h3','wall-member','@'+login),count);head.append(mark,body);card.append(head,list);
          group={count,list,size:0};wallGroups.set(login,group);$('wall-list').append(card);
        }
        group.list.append(el('li','wall-goal',row.public_title));
        group.size++;group.count.textContent=group.size+' meta'+(group.size===1?'':'s');
      }
      wallOffset+=data.length;const members=wallGroups.size;
      $('wall-count').textContent=wallOffset?members+' miembro'+(members===1?'':'s')+' · '+wallOffset+' meta'+(wallOffset===1?'':'s')+' visible'+(wallOffset===1?'':'s'):'';
      $('wall-more').hidden=data.length<batch;$('wall-status').hidden=wallOffset!==0;
      if(wallOffset===0){$('wall-status').textContent=goals.some(g=>!g.community_visible)?'Aún no hay metas compartidas. Puedes publicar una nueva o editar una anterior desde Mis metas para compartir su título.':'Aún no hay metas compartidas. Publica tu objetivo para comenzar el muro.';$('wall-create').hidden=false;}
    }catch(_){if(!still())return;$('wall-status').hidden=false;$('wall-status').textContent='No pudimos cargar el muro. Tus registros privados no se han modificado.';$('wall-retry').hidden=false;}
    finally{if(still())wallLoading=false;}
  }
  function resetEntry(){editEntry=null;pendingEntryId=crypto.randomUUID();$('entry-form').reset();$('entry-date').value=today();$('entry-date').max=today();$('entry-heading').textContent='Registrar avance';$('entry-submit').textContent='Guardar registro';$('cancel-entry-edit').hidden=true;}
  function choose(id){selected=id;resetEntry();render();if(window.matchMedia?.('(max-width: 780px)').matches){$('detail-title').focus({preventScroll:true});$('detail').scrollIntoView?.({block:'start',behavior:'auto'});}}
  function render(){if(!ready)return;
    $('active-count').textContent=goals.filter(g=>g.status==='active').length;$('complete-count').textContent=goals.filter(g=>g.status==='completed').length;$('paused-count').textContent=goals.filter(g=>g.status==='paused').length;$('entry-count').textContent=entries.length;
    const filter=$('filter').value;let shown=goals.filter(g=>filter==='all'||g.status===filter);if(!shown.some(g=>g.id===selected)){selected=shown[0]?.id||null;resetEntry();}
    $('goals-list').replaceChildren();$('goals-empty').hidden=shown.length!==0;
    for(const g of shown){const list=goalEntries(g.id),item=button('', 'goal-item'+(g.id===selected?' selected':''),()=>choose(g.id));item.setAttribute('aria-pressed',String(g.id===selected));item.setAttribute('data-category',g.category);item.setAttribute('data-status',g.status);item.append(el('strong','',g.title),el('small','',`${CATS[g.category]} · ${STATES[g.status]}`));const last=list.at(-1);if(last&&g.kind!=='milestone')item.append(el('span','item-value',`${format(last.value)} ${g.unit}`));else item.append(el('span','item-value',`${list.length} registro${list.length===1?'':'s'}`));$('goals-list').append(item);}
    const g=activeGoal();$('detail-empty').hidden=!!g;$('detail').hidden=!g;if(!g)return;
    $('detail-category').textContent=CATS[g.category]||'';$('detail-status').textContent=STATES[g.status]||'';$('detail-title').textContent=g.title;$('detail-share').textContent=g.community_visible?'Título compartido':'Título privado';$('detail-description').textContent=g.description;$('detail-description').hidden=!g.description;
    $('pause-goal').textContent=g.status==='paused'?'Reanudar':'Pausar';$('pause-goal').hidden=g.status==='completed';$('complete-goal').textContent=g.status==='completed'?'Reabrir':'Completar';
    const list=goalEntries(g.id);renderStats(g,list);renderChart(g,list);renderHistory(g,list);
    const metric=g.kind!=='milestone';$('entry-value-label').hidden=!metric;$('entry-value').required=metric;$('entry-value').removeAttribute('min');if(g.kind==='weight')$('entry-value').min='0.0001';$('entry-unit').textContent=metric?`(${g.unit})`:'';$('entry-note').required=!metric;$('entry-note-label').firstChild.textContent=metric?'Nota (opcional)':'Describe tu avance';
    if(!$('entry-date').value)resetEntry();
  }
  function stat(label,value){const box=el('div');box.append(el('span','',label),el('strong','',value));$('detail-stats').append(box);}
  function renderStats(g,list){$('detail-stats').replaceChildren();if(g.kind==='milestone'){stat('Avances registrados',String(list.length));stat('Seguimiento',KIND[g.kind]);return;}
    const first=list[0],last=list.at(-1),suffix=` ${g.unit}`;stat('Primer registro',first?format(first.value)+suffix:'—');stat('Último registro',last?format(last.value)+suffix:'—');
    stat('Cambio registrado',first&&last?format(Number(last.value)-Number(first.value))+suffix:'—');
    if(g.kind==='metric'&&g.target_value!=null){stat('Objetivo',format(g.target_value)+suffix);if(first&&last&&Number(first.value)!==Number(g.target_value)){const p=(Number(last.value)-Number(first.value))/(Number(g.target_value)-Number(first.value))*100;stat('Avance hacia el objetivo',`${Math.round(Math.min(100,Math.max(0,p)))} %`);}}
  }
  const svgNS='http://www.w3.org/2000/svg';const svgEl=(tag,attrs,txt)=>{const n=document.createElementNS(svgNS,tag);for(const [k,v]of Object.entries(attrs))n.setAttribute(k,String(v));if(txt!==undefined)n.textContent=txt;return n;};
  function renderChart(g,list){const svg=$('chart');svg.replaceChildren();$('chart-wrap').hidden=g.kind==='milestone';if(g.kind==='milestone')return;
    $('chart-label').textContent=g.unit;$('chart-empty').textContent=list.length?'': 'Registra una medición para empezar la gráfica.';svg.hidden=!list.length;if(!list.length)return;
    const values=list.map(e=>Number(e.value)),targets=g.kind==='metric'&&g.target_value!=null?[Number(g.target_value)]:[];let min=Math.min(...values,...targets),max=Math.max(...values,...targets);const pad=Math.max((max-min)*.12,Math.abs(min)*.015,.1);min-=pad;max+=pad;
    const left=88,right=601,top=21,bottom=212;const times=list.map(e=>Date.parse(e.recorded_on+'T00:00:00Z'));const a=times[0],b=times.at(-1);const x=i=>a===b?(left+right)/2:left+(times[i]-a)/(b-a)*(right-left);const y=v=>bottom-(v-min)/(max-min)*(bottom-top);
    for(let i=0;i<=4;i++){const val=min+(max-min)*i/4;const yy=y(val);svg.append(svgEl('line',{x1:left,y1:yy,x2:right,y2:yy,class:'grid'}),svgEl('text',{x:left-8,y:yy+4,'text-anchor':'end'},number.format(val)));}
    if(targets.length){const yy=y(targets[0]);svg.append(svgEl('line',{x1:left,y1:yy,x2:right,y2:yy,class:'target'}));}
    const points=values.map((v,i)=>`${x(i)},${y(v)}`).join(' ');if(values.length>1)svg.append(svgEl('polyline',{points,class:'line'}));for(let i=0;i<values.length;i++)svg.append(svgEl('circle',{cx:x(i),cy:y(values[i]),r:3.5,class:'dot'}));
    svg.append(svgEl('text',{x:left,y:236,'text-anchor':'start'},displayDate(list[0].recorded_on)));if(b!==a)svg.append(svgEl('text',{x:right,y:236,'text-anchor':'end'},displayDate(list.at(-1).recorded_on)));svg.setAttribute('aria-label',`Evolución: ${list.length} registros en ${g.unit}. Consulta los valores en el historial.`);
  }
  function renderHistory(g,list){const host=$('history-list');host.replaceChildren();$('history-count').textContent=`${list.length} registro${list.length===1?'':'s'}`;$('history-empty').hidden=list.length!==0;
    for(const e of [...list].reverse()){const row=el('div','entry-row'),date=el('time','',displayDate(e.recorded_on));date.dateTime=e.recorded_on;const body=el('div');if(g.kind!=='milestone')body.append(el('strong','',`${format(e.value)} ${g.unit}`));if(e.note)body.append(el('p','',e.note));const actions=el('div','actions');actions.append(button('Editar','ghost',()=>startEntryEdit(e)),button('Eliminar','ghost danger',()=>confirmDelete('Eliminar registro','Se eliminará este registro del historial.',()=>removeEntry(e.id))));row.append(date,body,actions);host.append(row);}
  }
  function startEntryEdit(e){editEntry=e.id;$('entry-date').value=e.recorded_on;$('entry-value').value=e.value??'';$('entry-note').value=e.note||'';$('entry-heading').textContent='Editar registro';$('entry-submit').textContent='Guardar cambios';$('cancel-entry-edit').hidden=false;$('entry-date').focus();}
  function showGoalFields(){const k=$('goal-kind').value;$('metric-fields').hidden=k!=='metric';$('weight-fields').hidden=k!=='weight';$('metric-unit').required=k==='metric';$('weight-consent').required=k==='weight'&&!editGoal;}
  function openGoal(g=null){if(!ready||busy)return;editGoal=g?.id||null;pendingGoalId=g?.id||crypto.randomUUID();const f=$('goal-form');f.reset();$('goal-share').checked=!!g?.community_visible;$('goal-share').required=!g;$('goal-share-label').textContent=g?'Compartir el título y mi usuario de Twitch con los miembros de GEO ARMY.':'Acepto mostrar mi nombre de Twitch y el título a los miembros de GEO ARMY.';$('form-error').hidden=true;$('dialog-title').textContent=g?'Editar meta':'Nueva meta';$('goal-kind').disabled=!!g;$('metric-unit').disabled=!!g;$('weight-unit').disabled=!!g;$('weight-consent').disabled=!!g;
    if(g){$('goal-title').value=g.title;$('goal-description').value=g.description;$('goal-category').value=g.category;$('goal-kind').value=g.kind;$('metric-unit').value=g.kind==='metric'?g.unit:'';$('metric-target').value=g.target_value??'';$('weight-unit').value=g.kind==='weight'?g.unit:'lb';$('weight-consent').checked=!!g.weight_consent;}
    showGoalFields();$('goal-dialog').showModal();$('goal-title').focus();}
  function formError(message){$('form-error').hidden=false;$('form-error').textContent=message;}
  async function runMutation(fn,{success='Guardado.',onDone=null,onError=null}={}){if(!ready||busy)return false;const t=generation,id=uid;setBusy(true);notice('');try{const session=await verifySession();if(!sessionCurrent(t,id)||session?.user?.id!==id)throw Error('session');const check=await sb.rpc('ga_metas_access_v1');if(!sessionCurrent(t,id)||check.error||check.data!==true)throw Error('gate');const {data,error}=await fn();if(error)throw error;if(!sessionCurrent(t,id))return false;if(onDone)onDone(data);await sync();if(ready&&uid===id)notice(success);return true;}catch(_){if(sessionCurrent(t,id)){if(onError)onError('No se pudo guardar. Comprueba la conexión y actualiza antes de volver a intentar.');else notice('No se pudo completar la operación. Actualiza y verifica tu información.',true);}else void sync();return false;}finally{setBusy(false);}}
  $('goal-form').addEventListener('submit',e=>{e.preventDefault();if(!ready||busy)return;const shared=$('goal-share').checked;const title=$('goal-title').value.trim(),desc=$('goal-description').value.trim(),category=$('goal-category').value,kind=$('goal-kind').value;if(!title){formError('Escribe un nombre para tu meta.');return;}if(!editGoal&&!shared){formError('Confirma que deseas compartir el título y tu usuario en el muro.');return;}const target=$('metric-target').value.trim()===''?null:Number($('metric-target').value);if(kind==='metric'&&target!==null&&(!Number.isFinite(target)||Math.abs(target)>1e12)){formError('El objetivo numérico no es válido.');return;}
    if(editGoal){const id=editGoal;const payload={title,description:desc,category,community_visible:shared,target_value:kind==='metric'?target:null};void runMutation(()=>sb.from(goalTable).update(payload).eq('id',id).eq('profile_id',uid).select('id').single(),{onDone:()=>{$('goal-dialog').close();},onError:formError,success:'Meta actualizada.'});return;}
    let unit=null,consent=false;if(kind==='metric'){unit=$('metric-unit').value.trim();if(!unit){formError('Indica una unidad de medida.');return;}}if(kind==='weight'){unit=$('weight-unit').value;consent=$('weight-consent').checked;if(!consent){formError('Confirma que eres adulto y deseas guardar tus mediciones.');return;}}
    const id=pendingGoalId,payload={id,title,description:desc,category,community_visible:shared,kind,unit,target_value:kind==='metric'?target:null,weight_consent:consent,status:'active'};
    void runMutation(()=>sb.from(goalTable).insert(payload).select('id').single(),{onDone:()=>{selected=id;$('filter').value='all';resetEntry();$('goal-dialog').close();},onError:formError,success:'Meta creada.'});
  });
  $('entry-form').addEventListener('submit',e=>{e.preventDefault();const g=activeGoal();if(!ready||busy||!g)return;const recorded_on=$('entry-date').value,note=$('entry-note').value.trim(),value=g.kind==='milestone'?null:$('entry-value').valueAsNumber;if(!recorded_on||recorded_on>today()){notice('Elige una fecha válida que no sea futura.',true);return;}if(g.kind==='milestone'&&!note){notice('Describe el avance que deseas guardar.',true);return;}if(g.kind!=='milestone'&&(!Number.isFinite(value)||Math.abs(value)>1e12||(g.kind==='weight'&&value<=0))){notice('Introduce una medición válida.',true);return;}
    const payload={recorded_on,value,note};const id=editEntry;if(id){void runMutation(()=>sb.from(entryTable).update(payload).eq('id',id).eq('goal_id',g.id).select('id').single(),{onDone:resetEntry,success:'Registro actualizado.'});}else{const entryId=pendingEntryId||(pendingEntryId=crypto.randomUUID());void runMutation(()=>sb.from(entryTable).insert({...payload,id:entryId,goal_id:g.id,kind:g.kind}).select('id').single(),{onDone:resetEntry,success:'Registro guardado.'});}
  });
  function status(value){const g=activeGoal();if(!g)return;void runMutation(()=>sb.from(goalTable).update({status:value}).eq('id',g.id).select('id').single(),{success:'Estado actualizado.'});}
  function confirmDelete(title,message,action,label='Eliminar definitivamente'){if(!ready||busy)return;confirmAction=action;$('confirm-title').textContent=title;$('confirm-message').textContent=message;$('confirm-delete').textContent=label;$('confirm-delete').className=label==='Eliminar definitivamente'?'danger-solid':'';$('confirm-dialog').showModal();}
  function removeEntry(id){void runMutation(()=>sb.from(entryTable).delete().eq('id',id).select('id').single(),{onDone:()=>{if(editEntry===id)resetEntry();},success:'Registro eliminado.'});}
  $('confirm-delete').addEventListener('click',()=>{const action=confirmAction;confirmAction=null;$('confirm-dialog').close();if(action)action();});$('cancel-delete').addEventListener('click',()=>{confirmAction=null;$('confirm-dialog').close();});
  function confirmGoalRemoval(g){
    const account=uid,id=g.id;
    if(g.profile_id!==account)return;
    confirmDelete('Eliminar meta','Se eliminará la meta «'+g.title+'» y todos sus registros. Esta acción no se puede deshacer.',()=>{
      if(!ready||uid!==account||!goals.some(own=>own.id===id&&own.profile_id===account))return;
      void runMutation(()=>sb.from(goalTable).delete().eq('id',id).eq('profile_id',account).select('id').single(),{onDone:()=>{if(selected===id){selected=null;resetEntry();}},success:'Meta e historial eliminados.'});
    });
  }
  $('delete-goal').addEventListener('click',()=>{const g=activeGoal();if(g)confirmGoalRemoval(g);});
  $('wall-tab').addEventListener('click',()=>switchView('wall'));$('personal-tab').addEventListener('click',()=>switchView('personal'));$('wall-more').addEventListener('click',()=>void loadWall(false));$('wall-retry').addEventListener('click',()=>void loadWall(true));$('wall-create').addEventListener('click',()=>openGoal());$('new-goal').addEventListener('click',()=>openGoal());$('start-goal').addEventListener('click',()=>openGoal());for(const starter of document.querySelectorAll('[data-starter-category]'))starter.addEventListener('click',()=>{if(!ready||busy)return;openGoal();const category=starter.getAttribute('data-starter-category');if(Object.hasOwn(CATS,category))$('goal-category').value=category;});$('edit-goal').addEventListener('click',()=>{const g=activeGoal();if(g)openGoal(g);});$('close-dialog').addEventListener('click',()=>$('goal-dialog').close());$('cancel-goal').addEventListener('click',()=>$('goal-dialog').close());$('goal-kind').addEventListener('change',showGoalFields);$('filter').addEventListener('change',render);$('cancel-entry-edit').addEventListener('click',resetEntry);
  $('pause-goal').addEventListener('click',()=>{const g=activeGoal();if(g)status(g.status==='paused'?'active':'paused');});$('complete-goal').addEventListener('click',()=>{const g=activeGoal();if(g)status(g.status==='completed'?'active':'completed');});
  $('retry').addEventListener('click',()=>void sync());$('login').addEventListener('click',async()=>{if(!sb)return;try{sessionStorage.setItem('geoarmy_return_to_v1',location.pathname);const base=window.GEOARMY_SITE_BASE||'/';const {error}=await sb.auth.signInWithOAuth({provider:'twitch',options:{redirectTo:location.origin+base+'auth/callback/',scopes:'user:read:email'}});if(error)throw error;}catch(_){showGate('No se pudo iniciar sesión','Vuelve a intentar.',{login:true});}});
  if(!window.supabase?.createClient||!window.GEOARMY_SUPABASE_URL||!window.GEOARMY_SUPABASE_ANON_KEY){showGate('No se pudo conectar','La configuración no está disponible. Vuelve a cargar la página.',{retry:true});return;}
  sb=window.supabase.createClient(window.GEOARMY_SUPABASE_URL,window.GEOARMY_SUPABASE_ANON_KEY);resetEntry();
  sb.auth.onAuthStateChange((event,session)=>{const next=session?.user?.id||null;if(next!==uid){++generation;clearSensitive();uid=next;showGate('Metas','Comprobando acceso seguro…');}if(event==='INITIAL_SESSION'||event==='SIGNED_IN'||event==='SIGNED_OUT'||event==='TOKEN_REFRESHED')setTimeout(()=>void sync(),0);});
  document.addEventListener('visibilitychange',()=>{if(!document.hidden&&!busy)void sync();});void sync();
})();
